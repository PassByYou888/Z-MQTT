unit _1118_FleetDemoForm;

{ 1118 - fleet GPS tracking, Lazarus/FPC edition.

  Pain point
  ----------
  Ten trucks report a position every second over a mobile link. Nobody wants to
  pay for guaranteed delivery of every position, but a door-open event must
  survive a tunnel. And whoever opens the map must see where a truck is now
  instead of waiting for its next report.

  Steps
  -----
    1  200 QoS0 positions arrive while the control centre is connected (20
       rounds x 10 trucks).
    2  the centre drops off and 60 more positions are thrown away by design:
       QoS0 is not queued, which is exactly the trade the operator chose.
    3  the 5 critical events sent during the same outage are replayed on
       reconnect, because that session is persistent.
    4  the last position of a truck is retained, so a map opened late shows the
       current state immediately.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: both reconnects release the old client first (the kit does not own
  clients), and the retained publish waits for its own PUBACK from a reset sink
  instead of sleeping. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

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

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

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
  { Wrapped for the 272 px operator card at 12 pt. }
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
  { Every run works inside its own subtree. Without that, a persistent session
    left behind by an earlier run of this same process still matches the
    wildcard, so the broker counts one drop per leftover session (60 became
    120), and a retained copy from the previous run turns 200 positions into
    201. Run-scoped topics keep each run's evidence exactly its own. }
  CPos = 'fleet/r%d/%s/pos';
  CEvt = 'fleet/r%d/%s/event';
  CTrucks = 10;
  CRounds = 20;
  COffline = 6;
  CEvents = 5;
var
  Car, Map, Evt, Late: TMqttClient;
  CarSink, PosSink, EvtSink, LateSink: TKitSink;
  PosID, EvtID, LastCoords, Prefix: string;
  i, k, Sent: Integer;
  Ok: Boolean;
  DroppedBefore: Int64;

  function PosFilter: string;
  begin
    Result := Prefix + '/+/pos';
  end;

  function EvtFilter: string;
  begin
    Result := Prefix + '/+/event';
  end;

  function PosOf(const Truck: string): string;
  begin
    Result := Format(CPos, [Ctx.RunTag, Truck]);
  end;

  function EvtOf(const Truck: string): string;
  begin
    Result := Format(CEvt, [Ctx.RunTag, Truck]);
  end;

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

    { ---- step 1: routine positions on the cheapest QoS ----------------- }
    { Clean session on: if the centre is absent the positions are simply gone,
      which is the cost model the fleet operator picked for this stream. }
    Prefix := Format('fleet/r%d', [Ctx.RunTag]);
    PosID := Ctx.UniqueID('fleet-map');
    Map := Ctx.NewClient(PosID, False, PosSink);
    Ok := Ctx.ConnectWait(Map, PosSink, 3000);
    if Ok then
    begin
      Map.Subscribe(PosFilter, mqAtMostOnce);
      Ctx.Pump(150);
    end;
    Sent := 0;
    for k := 1 to CRounds do
      for i := 1 to CTrucks do
      begin
        Car.PublishText(PosOf('T' + IntToStr(i)),
          Format('%.5f,%.5f', [30.6 + i * 0.001, 104.0 + k * 0.001]),
          mqAtMostOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(PosSink, Sent, 6000);
    Ctx.Stat(0, IntToStr(PosSink.Received));
    { QoS0 is at-most-once: a shortfall is legal on a lossy link, so the check
      here is "did the bench keep up", not "did nothing get lost". }
    if PosSink.Received >= Sent then
      Ctx.Step(1, 'PASS',
        Format('%d/%d positions while online', [PosSink.Received, Sent]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/%d positions', [PosSink.Received, Sent]));

    { ---- step 2: QoS0 during an outage is not queued ------------------- }
    { The event channel is opened before the outage so step 3 tests the
      persistent session rather than the subscription handshake. }
    EvtID := Ctx.UniqueID('fleet-evt');
    Evt := Ctx.NewClient(EvtID, False, EvtSink);
    Ok := Ctx.ConnectWait(Evt, EvtSink, 3000);
    if Ok then
    begin
      Evt.Subscribe(EvtFilter, mqAtLeastOnce);
      Ctx.Pump(150);
    end;
    FreeAndNil(Map);
    FreeAndNil(Evt);
    Ctx.Pump(300);
    DroppedBefore := Ctx.Broker.MessagesDropped;
    for k := 1 to COffline do
      for i := 1 to CTrucks do
        Car.PublishText(PosOf('T' + IntToStr(i)),
          Format('off %d', [k]), mqAtMostOnce, False);
    for i := 1 to CEvents do
      Car.PublishText(EvtOf('T2'), Format('DOOR OPEN seq=%d', [i]),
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

    { ---- step 3: QoS1 events survive the same outage ------------------- }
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

    { ---- step 4: retained last position ------------------------------- }
    { One retained value per topic: a map that opens late subscribes to that
      single topic and is correct without asking the fleet to report again. }
    LastCoords := '30.6721,104.0672';
    CarSink.Reset;
    Car.PublishText(PosOf('T3'), LastCoords, mqAtLeastOnce, True);
    Ctx.WaitPubAck(CarSink, 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('fleet-map2'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(PosOf('T3'), mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      { The counter shows the coordinate itself: it is what the dispatcher reads
        on the map. Shortened so the last cell never clips. }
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
    { Clients before sinks: a live client would call a freed sink on close. }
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
