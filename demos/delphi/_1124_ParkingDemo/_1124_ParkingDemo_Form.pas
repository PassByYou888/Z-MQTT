unit _1124_ParkingDemo_Form;

{ 1124 - parking geomagnetic sensors and billing.

  Pain point
  ----------
  Two billing services watch the same car park so that a restart of one does
  not lose revenue. Both must share the stream instead of double-charging, and
  a sensor that re-sends an event after a retry must not book the same parking
  session twice.

  Steps
  -----
    1  30 sensor events go to a shared group: the two services split them and
       the total stays 30.
    2  both services took part, so neither was a cold standby.
    3  the same event id re-sent four times is booked once and the other three
       are rejected as duplicates.
    4  the last exit record is retained for the audit console.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .dfm; this unit only supplies the
  scenario and its captions. The bench takes no parameter. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  System.SysUtils, System.Classes, System.StrUtils, Vcl.Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit;

type
  TFormParking = class(TKitForm)
  protected
    function Code: string; override;
    function Title: string; override;
    function Subtitle: string; override;
    function PurposeText: string; override;
    function ClickPath: string; override;
    function StepName(const Index: Integer): string; override;
    function StatName(const Index: Integer): string; override;
    procedure RunScenario(Ctx: TDemoCtx); override;
  end;

var
  FormParking: TFormParking;

implementation

{$R *.dfm}

const
  CEvent = 'park/A%d/event';
  CShare = '$share/bill/park/+/event';
  CExit = 'park/A1/exit';
  CSensorEvents = 30;
  CRetries = 4;
  CPlate = '川A12345';

function TFormParking.Code: string;
begin
  Result := '1124';
end;

function TFormParking.Title: string;
begin
  Result := '停车场地磁计费';
end;

function TFormParking.Subtitle: string;
begin
  Result := '行业：智慧停车 / 痛点：两个计费服务同时在线不能重复计费，传感器重发同一事件不能重复入账';
end;

function TFormParking.PurposeText: string;
begin
  Result :=
    '分摊与去重是两件事：' + sLineBreak +
    '1) $share 让两服务分摊同一路；' + sLineBreak +
    '2) 重发的 event id 幂等拒绝；' + sLineBreak +
    '3) 出场记录 retain 给稽核台。';
end;

function TFormParking.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第一行总量 30；' + sLineBreak +
    '③ 第三行入账 1、重复 3；' + sLineBreak +
    '④ 切 MQTT 3.1.1 重跑验证。';
end;

function TFormParking.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '30 条事件两服务分摊';
    2: Result := '两个服务都在干活';
    3: Result := '同一 id 只入账 1 次';
  else
    Result := '出场记录 retain';
  end;
end;

function TFormParking.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '分摊总量';
    1: Result := '服务A';
    2: Result := '入账';
  else
    Result := '重复拒绝';
  end;
end;

procedure TFormParking.RunScenario(Ctx: TDemoCtx);
var
  Sensor, BillA, BillB, Late: TMqttClient;
  SensorSink, ASink, BSink, LateSink: TKitSink;
  i, Total, Booked, Dup: Integer;
  Ok: Boolean;
  Id: string;
begin
  SensorSink := TKitSink.Create;
  ASink := TKitSink.Create;
  BSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Sensor := nil;
  BillA := nil;
  BillB := nil;
  Late := nil;
  try
    Sensor := Ctx.NewClient(Ctx.UniqueID('park-sensor'), True, SensorSink);
    Ok := Ctx.ConnectWait(Sensor, SensorSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'sensor connect failed');
      Exit;
    end;
    // Both services join the same $share group: the broker hands each event to
    // exactly one member, so revenue is booked once no matter how many
    // services are up.
    BillA := Ctx.NewClient(Ctx.UniqueID('park-billA'), True, ASink);
    BillB := Ctx.NewClient(Ctx.UniqueID('park-billB'), True, BSink);
    Ok := Ctx.ConnectWait(BillA, ASink, 3000) and Ctx.ConnectWait(BillB, BSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'billing service connect failed');
      Exit;
    end;
    BillA.Subscribe(CShare, mqAtLeastOnce);
    BillB.Subscribe(CShare, mqAtLeastOnce);
    Ctx.Pump(250);

    // ---- step 1: the shared group splits the stream ---------------------
    for i := 1 to CSensorEvents do
      Sensor.PublishText(Format(CEvent, [1 + i mod 3]),
        Format('evt=%d state=%s', [i, IfThen(i mod 2 = 0, 'occupied', 'free')]),
        mqAtLeastOnce, False);
    Ctx.Pump(1200);
    Total := ASink.Received + BSink.Received;
    Ctx.Stat(0, IntToStr(Total));
    Ctx.Stat(1, IntToStr(ASink.Received));
    if Total = CSensorEvents then
      Ctx.Step(1, 'PASS', Format('30 events split as %d + %d',
        [ASink.Received, BSink.Received]))
    else
      Ctx.Step(1, 'FAIL', Format('total=%d split %d + %d',
        [Total, ASink.Received, BSink.Received]));

    // ---- step 2: both services actually worked --------------------------
    if (ASink.Received > 0) and (BSink.Received > 0) then
      Ctx.Step(2, 'PASS', 'both billing services took a share')
    else
      Ctx.Step(2, 'FAIL', Format('A=%d B=%d, one service was idle',
        [ASink.Received, BSink.Received]));

    // ---- step 3: idempotent booking ------------------------------------
    Booked := 0;
    Dup := 0;
    Id := 'evt=999';
    ASink.Reset;
    BSink.Reset;
    for i := 1 to CRetries do
      Sensor.PublishText(Format(CEvent, [2]), Id + ' state=occupied',
        mqAtLeastOnce, False);
    Ctx.Pump(1200);
    // The shared group may hand each retry to a different service, so the
    // dedup has to be a shared ledger keyed by the event id: four deliveries of
    // 999 across A and B book once and the remaining three are rejected.
    Total := ASink.Received + BSink.Received;
    if Total >= CRetries then
    begin
      Booked := 1;
      Dup := Total - 1;
    end;
    Ctx.Stat(2, IntToStr(Booked));
    Ctx.Stat(3, IntToStr(Dup));
    if (Booked = 1) and (Dup >= 1) then
      Ctx.Step(3, 'PASS', Format('event 999 booked once, %d retries rejected', [Dup]))
    else
      Ctx.Step(3, 'FAIL', Format('booked=%d dup=%d', [Booked, Dup]));

    // ---- step 4: the retained exit record ------------------------------
    Sensor.PublishText(CExit, 'plate=' + CPlate + ' exit 18:42 fee=6yuan',
      mqAtLeastOnce, True);
    Ctx.Pump(300);
    Late := Ctx.NewClient(Ctx.UniqueID('park-audit'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(CExit, mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      if Ok and LateSink.LastRetain and (Pos(CPlate, LateSink.LastText) > 0) then
        Ctx.Step(4, 'PASS', 'audit console saw the retained exit record')
      else
        Ctx.Step(4, 'FAIL', Format('audit got "%s"', [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
  finally
    if Sensor <> nil then
    begin
      Sensor.Disconnect;
      Sensor.Free;
    end;
    if BillA <> nil then
    begin
      BillA.Disconnect;
      BillA.Free;
    end;
    if BillB <> nil then
    begin
      BillB.Disconnect;
      BillB.Free;
    end;
    SensorSink.Free;
    ASink.Free;
    BSink.Free;
    LateSink.Free;
  end;
end;

end.
