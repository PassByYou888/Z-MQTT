unit _1125_BoilerDemoForm;

{ 1125 - industrial boiler pressure safety, Lazarus/FPC edition.

  Pain point
  ----------
  Over-pressure records are the evidence an inspector asks for, so the safety desk
  must receive each one exactly once, and a boiler room that loses power must
  still look offline to the plant room without anybody polling it.

  Steps
  -----
    1  4 boilers report 8 pressure frames each over QoS1 (32 frames).
    2  a 2.7 MPa excursion goes out over QoS2 and is recorded exactly once.
    3  the plant gateway loses power: its retained will marks it offline.
    4  the gateway returns, publishes online, and the three over-pressure records
       raised during the outage are replayed to the desk.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: the will topic/payload go through the UTF-8 helpers (TMqttText and
  TBytes), the retained state is confirmed by PUBACK before the power cut, and the
  desk is released before it is reopened on the same client id. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormBoiler = class(TKitForm)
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
  FormBoiler: TFormBoiler;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

const
  CPress = 'boiler/B%d/pressure';
  COver = 'boiler/B2/over';
  CState = 'boiler/gw/state';
  CBoilers = 4;
  CRounds = 8;
  COutageRecords = 3;

function TFormBoiler.Code: string;
begin
  Result := '1125';
end;

function TFormBoiler.Title: string;
begin
  Result := '锅炉压力安全联锁';
end;

function TFormBoiler.Subtitle: string;
begin
  Result := '行业：流程工业 / 痛点：超压记录是检查依据，不能重复也不能缺；锅炉房断电要让中控立刻看到失联';
end;

function TFormBoiler.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '一条可追溯的证据链：' + sLineBreak +
    '1) 压力 QoS1，超压 QoS2；' + sLineBreak +
    '2) 断电由遗嘱留 offline；' + sLineBreak +
    '3) 恢复后补传 3 条超压。';
end;

function TFormBoiler.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第二行必须恰好 1 次；' + sLineBreak +
    '③ 第三行 offline；' + sLineBreak +
    '④ 第四行补传 3 条。';
end;

function TFormBoiler.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '4 炉 32 帧压力全收';
    2: Result := '2.7MPa 超压 QoS2 一次';
    3: Result := '断电遗嘱 retain offline';
  else
    Result := '恢复并补传 3 条超压';
  end;
end;

function TFormBoiler.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '压力帧';
    1: Result := '超压次数';
    2: Result := '失联状态';
  else
    Result := '补传记录';
  end;
end;

procedure TFormBoiler.RunScenario(Ctx: TDemoCtx);
var
  Desk, Gateway, Late: TMqttClient;
  DeskSink, GWSink, LateSink: TKitSink;
  DeskID: string;
  i, r, Sent: Integer;
  Ok, GwOk, DeskOk: Boolean;
begin
  DeskSink := TKitSink.Create;
  GWSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Desk := nil;
  Gateway := nil;
  Late := nil;
  try
    { The safety desk keeps its session: the records raised while it is down have
      to reach it after the reconnect. }
    DeskID := Ctx.UniqueID('boiler-desk');
    Desk := Ctx.NewClient(DeskID, False, DeskSink);
    Ok := Ctx.ConnectWait(Desk, DeskSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'safety desk connect failed');
      Exit;
    end;
    Desk.Subscribe('boiler/+/pressure', mqAtLeastOnce);
    Desk.Subscribe(COver, mqAtLeastOnce);
    Ctx.Pump(150);
    Gateway := Ctx.NewClient(Ctx.UniqueID('boiler-gw'), True, GWSink);
    Ok := Ctx.ConnectWait(Gateway, GWSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'gateway connect failed');
      Exit;
    end;

    { ---- step 1: routine pressure frames -------------------------------- }
    Sent := 0;
    for r := 1 to CRounds do
      for i := 1 to CBoilers do
      begin
        Gateway.PublishText(Format(CPress, [i]), Format('MPa=1.%d', [r]),
          mqAtLeastOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(DeskSink, Sent, 6000);
    Ctx.Stat(0, IntToStr(DeskSink.Received));
    if DeskSink.Received >= Sent then
      Ctx.Step(1, 'PASS',
        Format('%d/%d pressure frames', [DeskSink.Received, Sent]))
    else
      Ctx.Step(1, 'FAIL',
        Format('%d/%d pressure frames', [DeskSink.Received, Sent]));

    { ---- step 2: the over-pressure trip, exactly once ------------------- }
    DeskSink.Reset;
    Gateway.PublishText(COver, 'B2 2.7MPa TRIP', mqExactlyOnce, False);
    Ok := Ctx.WaitCount(DeskSink, 1, 4000);
    { The extra pump lets a duplicated QoS2 delivery show up in the count. }
    Ctx.Pump(600);
    Ctx.Stat(1, IntToStr(DeskSink.Received));
    if Ok and (DeskSink.Received = 1) and (Pos('TRIP', DeskSink.LastText) > 0) then
      Ctx.Step(2, 'PASS', 'trip recorded exactly once')
    else
      Ctx.Step(2, 'FAIL', Format('trip records=%d', [DeskSink.Received]));

    { ---- step 3: power loss, the will fires ----------------------------- }
    FreeAndNil(Gateway);
    GWSink.Reset;
    Gateway := Ctx.NewClient(Ctx.UniqueID('boiler-gw'), True, GWSink);
    { Will.Topic is TMqttText and Will.Payload is TBytes: a plain string here is
      stored as system ANSI and the plant room would read mojibake. }
    Gateway.Options.Will.Topic := Utf8ToMqttText(CState);
    Gateway.Options.Will.Payload := Utf8BytesOf('offline');
    Gateway.Options.Will.QoS := mqAtLeastOnce;
    Gateway.Options.Will.Retain := True;
    GwOk := Ctx.ConnectWait(Gateway, GWSink, 3000);
    if GwOk then
    begin
      Gateway.PublishText(CState, 'online', mqAtLeastOnce, True);
      { Prove the "online" copy exists before the power cut, otherwise the will
        has nothing to replace and the plant room may read the old value. }
      Ctx.WaitPubAck(GWSink, 1, 2000);
      { Abort skips DISCONNECT, like a dead supply; the broker then publishes the
        stored will by itself. }
      Gateway.AbortConnection;
      FreeAndNil(Gateway);
      Ctx.Pump(600);
    end;
    Late := Ctx.NewClient(Ctx.UniqueID('boiler-plant'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(CState, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, 1, 3000);
    end;
    Ctx.Stat(2, LateSink.LastText);
    if Ok and SameText(LateSink.LastText, 'offline') and LateSink.LastRetain then
      Ctx.Step(3, 'PASS', 'plant room saw the retained offline')
    else
      Ctx.Step(3, 'FAIL', Format('state="%s"', [LateSink.LastText]));

    { ---- step 4: recovery replays the outage records -------------------- }
    Late.Disconnect;
    FreeAndNil(Late);
    { Same client id, new object: release the old one first or the sink would be
      called through a stale pointer. }
    FreeAndNil(Desk);
    Ctx.Pump(300);
    GWSink.Reset;
    Gateway := Ctx.NewClient(Ctx.UniqueID('boiler-gw'), True, GWSink);
    GwOk := Ctx.ConnectWait(Gateway, GWSink, 3000);
    if GwOk then
    begin
      Gateway.PublishText(CState, 'online', mqAtLeastOnce, True);
      for i := 1 to COutageRecords do
        Gateway.PublishText(COver, Format('B2 2.65MPa TRIP seq=%d', [i]),
          mqAtLeastOnce, False);
      Ctx.Pump(500);
    end;
    DeskSink.Reset;
    Desk := Ctx.NewClient(DeskID, False, DeskSink);
    DeskOk := Ctx.ConnectWait(Desk, DeskSink, 3000);
    if DeskOk then
      DeskOk := Ctx.WaitCount(DeskSink, COutageRecords, 5000);
    Ctx.Stat(3, IntToStr(DeskSink.Received));
    LateSink.Reset;
    Late := Ctx.NewClient(Ctx.UniqueID('boiler-plant2'), True, LateSink);
    if Ctx.ConnectWait(Late, LateSink, 3000) then
    begin
      Late.Subscribe(CState, mqAtLeastOnce);
      Ctx.WaitCount(LateSink, 1, 3000);
    end;
    if GwOk and DeskOk and (DeskSink.Received >= COutageRecords) and
       SameText(LateSink.LastText, 'online') then
      Ctx.Step(4, 'PASS', Format('online again, %d records replayed',
        [DeskSink.Received]))
    else
      Ctx.Step(4, 'FAIL', Format('records=%d state=%s',
        [DeskSink.Received, LateSink.LastText]));
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Desk <> nil then
    begin
      Desk.Disconnect;
      Desk.Free;
    end;
    if Gateway <> nil then
    begin
      Gateway.Disconnect;
      Gateway.Free;
    end;
    if Late <> nil then
    begin
      Late.Disconnect;
      Late.Free;
    end;
    DeskSink.Free;
    GWSink.Free;
    LateSink.Free;
  end;
end;

end.
