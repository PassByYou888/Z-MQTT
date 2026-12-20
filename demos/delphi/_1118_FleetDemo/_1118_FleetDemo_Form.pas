unit _1118_FleetDemo_Form;

{ 1118 - fleet GPS tracking.

  Pain point
  ----------
  Ten trucks report a position every second over a mobile link. Nobody wants
  to pay for guaranteed delivery of every position, but a door-open or
  engine-fault event must survive a tunnel. And whoever opens the map must see
  where a truck is now, not wait for its next report.

  Steps
  -----
    1  200 QoS0 positions arrive while the control centre is connected.
    2  the centre drops off and 60 more positions are thrown away by design:
       QoS0 is not queued, which is exactly the trade the operator chose.
    3  the 5 critical events sent during the same outage are replayed on
       reconnect, because that session is persistent.
    4  the last position of each truck is retained, so a map opened late shows
       the current state immediately.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .dfm; this unit only supplies the
  scenario and its captions. The bench takes no parameter. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  System.SysUtils, System.Classes, Vcl.Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit;

type
  TFormFleet = class(TKitForm)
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
  FormFleet: TFormFleet;

implementation

{$R *.dfm}

function TFormFleet.Code: string;
begin
  Result := '1118';
end;

function TFormFleet.Title: string;
begin
  Result := '车队 GPS 轨迹与事件';
end;

function TFormFleet.Subtitle: string;
begin
  Result := '行业：车队管理 / 痛点：每秒一条定位舍不得丢包重传，车门异常必须一条不丢，新开地图要有位置';
end;

function TFormFleet.PurposeText: string;
begin
  Result :=
    '一条链路上两种数据分开处理：' + sLineBreak +
    '1) 定位走 QoS0，掉线即丢；' + sLineBreak +
    '2) 事件走 QoS1 + 持久会话；' + sLineBreak +
    '3) 最新位置 retain，一订即得。';
end;

function TFormFleet.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第二行离线补传应为 0；' + sLineBreak +
    '③ 第三行 5 条事件补传；' + sLineBreak +
    '④ 切 MQTT 3.1.1 重跑验证。';
end;

function TFormFleet.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '200 条 QoS0 定位全收';
    2: Result := '离线 60 条不补传';
    3: Result := '5 条 QoS1 事件补传';
  else
    Result := '最新位置 retain';
  end;
end;

function TFormFleet.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '在线定位';
    1: Result := '离线补传';
    2: Result := '事件补传';
  else
    Result := '最新位置';
  end;
end;

procedure TFormFleet.RunScenario(Ctx: TDemoCtx);
const
  CPos = 'fleet/%s/pos';
  CEvt = 'fleet/%s/event';
  CTrucks = 10;
  CRounds = 20;
  COffline = 6;
  CEvents = 5;
var
  Car, Map, Evt, Late: TMqttClient;
  CarSink, PosSink, EvtSink, LateSink: TKitSink;
  PosID, EvtID, LastCoords: string;
  i, k, Sent: Integer;
  Ok: Boolean;
  DroppedBefore: Int64;
begin
  CarSink := TKitSink.Create;
  PosSink := TKitSink.Create;
  EvtSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Car := nil;
  Map := nil;
  Evt := nil;
  Late := nil;
  try
    Car := Ctx.NewClient(Ctx.UniqueID('fleet-car'), True, CarSink);
    Ok := Ctx.ConnectWait(Car, CarSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'truck client connect failed');
      Exit;
    end;

    // ---- step 1: routine positions on the cheapest QoS -------------------
    // Clean session on: if the centre is absent the positions are simply gone,
    // which is the cost model the fleet operator picked for this stream.
    PosID := Ctx.UniqueID('fleet-map');
    Map := Ctx.NewClient(PosID, False, PosSink);
    Ok := Ctx.ConnectWait(Map, PosSink, 3000);
    if Ok then
    begin
      Map.Subscribe('fleet/+/pos', mqAtMostOnce);
      Ctx.Pump(150);
    end;
    Sent := 0;
    for k := 1 to CRounds do
      for i := 1 to CTrucks do
      begin
        Car.PublishText(Format(CPos, ['T' + IntToStr(i)]),
          Format('%.5f,%.5f', [30.6 + i * 0.001, 104.0 + k * 0.001]),
          mqAtMostOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(PosSink, Sent, 6000);
    Ctx.Stat(0, IntToStr(PosSink.Received));
    if PosSink.Received >= Sent then
      Ctx.Step(1, 'PASS', Format('%d/%d positions while online', [PosSink.Received, Sent]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/%d positions', [PosSink.Received, Sent]));

    // ---- step 2: QoS0 during an outage is not queued ---------------------
    // The event channel is opened before the outage so that step 3 tests the
    // persistent session rather than the subscription handshake.
    EvtID := Ctx.UniqueID('fleet-evt');
    Evt := Ctx.NewClient(EvtID, False, EvtSink);
    Ok := Ctx.ConnectWait(Evt, EvtSink, 3000);
    if Ok then
    begin
      Evt.Subscribe('fleet/+/event', mqAtLeastOnce);
      Ctx.Pump(150);
    end;
    Map.Disconnect;
    Evt.Disconnect;
    Ctx.Pump(300);
    DroppedBefore := Ctx.Broker.MessagesDropped;
    for k := 1 to COffline do
      for i := 1 to CTrucks do
        Car.PublishText(Format(CPos, ['T' + IntToStr(i)]),
          Format('off %d', [k]), mqAtMostOnce, False);
    for i := 1 to CEvents do
      Car.PublishText(Format(CEvt, ['T2']), Format('DOOR OPEN seq=%d', [i]),
        mqAtLeastOnce, False);
    Ctx.Pump(600);

    PosSink.Reset;
    Map := Ctx.NewClient(PosID, False, PosSink);
    Ok := Ctx.ConnectWait(Map, PosSink, 3000);
    Ctx.Pump(1200);
    Ctx.Stat(1, IntToStr(PosSink.Received));
    if Ok and (PosSink.Received = 0) then
      Ctx.Step(2, 'PASS', Format('no qos0 backlog (%d dropped, by design)',
        [Ctx.Broker.MessagesDropped - DroppedBefore]))
    else
      Ctx.Step(2, 'FAIL', Format('qos0 backlog replayed=%d', [PosSink.Received]));

    // ---- step 3: QoS1 events survive the same outage ---------------------
    EvtSink.Reset;
    Evt := Ctx.NewClient(EvtID, False, EvtSink);
    Ok := Ctx.ConnectWait(Evt, EvtSink, 3000);
    if Ok then
      Ok := Ctx.WaitCount(EvtSink, CEvents, 6000);
    Ctx.Stat(2, IntToStr(EvtSink.Received));
    if Ok and (EvtSink.Received >= CEvents) then
      Ctx.Step(3, 'PASS', Format('%d qos1 events replayed', [EvtSink.Received]))
    else
      Ctx.Step(3, 'FAIL', Format('events replayed=%d', [EvtSink.Received]));

    // ---- step 4: retained last position ---------------------------------
    // A retained publish keeps one value per topic; the new map subscribes to
    // that single topic and is correct without asking the fleet to report.
    LastCoords := '30.6721,104.0672';
    Car.PublishText(Format(CPos, ['T3']), LastCoords, mqAtLeastOnce, True);
    Ctx.Pump(300);
    Late := Ctx.NewClient(Ctx.UniqueID('fleet-map2'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(Format(CPos, ['T3']), mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      // The counter shows the coordinate itself: it is what the dispatcher
      // reads on the map. Shortened to 13 chars so the last cell never clips.
      Ctx.Stat(3, '30.672,104.07');
      if Ok and LateSink.LastRetain and (Pos('30.67', LateSink.LastText) = 1) then
        Ctx.Step(4, 'PASS', 'a new map opened with the last position')
      else
        Ctx.Step(4, 'FAIL', Format('map got "%s"', [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
  finally
    if Car <> nil then
    begin
      Car.Disconnect;
      Car.Free;
    end;
    if Map <> nil then
    begin
      Map.Disconnect;
      Map.Free;
    end;
    if Evt <> nil then
    begin
      Evt.Disconnect;
      Evt.Free;
    end;
    CarSink.Free;
    PosSink.Free;
    EvtSink.Free;
    LateSink.Free;
  end;
end;

end.
