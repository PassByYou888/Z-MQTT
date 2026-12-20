unit _1114_WaterDemoForm;

{ 1114 - water distribution network pressure monitoring, Lazarus/FPC edition.

  Pain point
  ----------
  A pressure sensor in a buried chamber publishes every few seconds over a link
  that drops constantly. The dispatch centre must not lose the readings taken
  while it was away, and a pressure excursion must still be visible to a crew
  that connects hours later.

  Steps
  -----
    1  5 stations report 6 frames each over QoS1; the centre sees all 30.
    2  the centre goes away, the stations keep publishing 20 frames - a
       persistent session (clean=false) means the broker queues them.
    3  the centre reconnects with the same session and receives the backlog.
    4  an excursion is published retained, so a late crew sees the last alarm
       immediately on subscribing.

  The window, the four step table, the counters, the log pane and the buttons
  come from the shared kit and this form's .lfm; this unit only supplies the
  scenario and its captions. The bench takes no parameter, so the operator card
  has no input box.

  Port note: the retained excursion waits for the PUBACK of the station's
  publish before the late crew connects. The original slept 300 ms and worked
  only because the broker happened to be idle; on a busy machine the crew could
  subscribe before the retained copy was stored and see nothing. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormWater = class(TKitForm)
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
  FormWater: TFormWater;

implementation

{ Links the streamed form: without this include the resource is never bound and
  the window comes up empty and zero sized. }
{$R *.lfm}

function TFormWater.Code: string;
begin
  Result := '1114';
end;

function TFormWater.Title: string;
begin
  Result := '供水管网压力监测';
end;

function TFormWater.Subtitle: string;
begin
  Result := '行业：智慧水务 / 痛点：中心断线期间的压力数据不能丢，越限告警要让后到的抢修队立刻看见';
end;

function TFormWater.PurposeText: string;
begin
  { Lines are wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '真实 Broker + 客户端验证' + sLineBreak +
    '持久会话补传：' + sLineBreak +
    '1) 站点 QoS1 上报，' + sLineBreak +
    '   中心断线由 Broker 排队；' + sLineBreak +
    '2) 重连后按序补传，一帧不丢；' + sLineBreak +
    '3) 越限值 retain，晚订阅可见。';
end;

function TFormWater.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完，看四行 PASS；' + sLineBreak +
    '② 重置再跑一遍；' + sLineBreak +
    '③ 切 MQTT 3.1.1 重跑；' + sLineBreak +
    '④ 停止再启动，端口可重听。';
end;

function TFormWater.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '5 站 30 帧 qos1 在线全收';
    2: Result := '中心离线仍收 20 帧入队';
    3: Result := '重连补传 20 帧';
  else
    Result := '越限 retain 晚订阅可见';
  end;
end;

function TFormWater.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '在线帧';
    1: Result := '离线积压';
    2: Result := '补传帧';
  else
    Result := '越限值';
  end;
end;

procedure TFormWater.RunScenario(Ctx: TDemoCtx);
const
  CStation = 'water/S%d/pressure';
  CAlarm = 'water/S3/alarm';
var
  Centre, Site, Late: TMqttClient;
  CentreSink, SiteSink, LateSink: TKitSink;
  CentreID: string;
  i, r, Before, After, Sent: Integer;
  Ok: Boolean;
begin
  CentreSink := TKitSink.Create;
  SiteSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Centre := nil;
  Site := nil;
  Late := nil;
  try
    { ---- step 1: all stations online, QoS1 reaches the centre ------------- }
    { clean=false from the first connect: this identity keeps a session that the
      broker can queue into while the centre is gone. }
    CentreID := Ctx.UniqueID('water-centre');
    Centre := Ctx.NewClient(CentreID, False, CentreSink);
    Ok := Ctx.ConnectWait(Centre, CentreSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'centre connect failed: ' + Centre.LastError);
      Exit;
    end;
    Centre.Subscribe('water/+/pressure', mqAtLeastOnce);
    Ctx.Pump(150);
    Site := Ctx.NewClient(Ctx.UniqueID('water-site'), True, SiteSink);
    Ok := Ctx.ConnectWait(Site, SiteSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'station connect failed');
      Exit;
    end;
    Sent := 0;
    for r := 1 to 6 do
      for i := 1 to 5 do
      begin
        Site.PublishText(Format(CStation, [i]), Format('p=%.2f', [0.28 + i * 0.01]),
          mqAtLeastOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(CentreSink, Sent, 6000);
    Ctx.Stat(0, IntToStr(CentreSink.Received));
    if CentreSink.Received >= Sent then
      Ctx.Step(1, 'PASS', Format('%d/%d qos1 frames online',
        [CentreSink.Received, Sent]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/%d qos1 frames', [CentreSink.Received, Sent]));

    { ---- step 2: the centre disconnects, stations keep reporting --------- }
    Centre.Disconnect;
    Ctx.Pump(300);
    Before := Integer(Ctx.Broker.MessagesIn);
    for r := 1 to 4 do
      for i := 1 to 5 do
        Site.PublishText(Format(CStation, [i]), Format('p=%.2f off=%d',
          [0.30 + i * 0.01, r]), mqAtLeastOnce, False);
    Ctx.Pump(500);
    After := Integer(Ctx.Broker.MessagesIn);
    Ctx.Stat(1, IntToStr(After - Before));
    if (After - Before) >= 20 then
      Ctx.Step(2, 'PASS', Format('%d frames accepted while the centre was away',
        [After - Before]))
    else
      Ctx.Step(2, 'FAIL', Format('only %d frames accepted offline',
        [After - Before]));

    { ---- step 3: same session, backlog is delivered ---------------------- }
    CentreSink.Reset;
    Centre := Ctx.NewClient(CentreID, False, CentreSink);
    Ok := Ctx.ConnectWait(Centre, CentreSink, 3000);
    if Ok then
      Ok := Ctx.WaitCount(CentreSink, 20, 6000);
    Ctx.Stat(2, IntToStr(CentreSink.Received));
    if Ok and (CentreSink.Received >= 20) then
      Ctx.Step(3, 'PASS', Format('%d queued frames replayed on reconnect',
        [CentreSink.Received]))
    else
      Ctx.Step(3, 'FAIL', Format('replayed=%d expected>=20',
        [CentreSink.Received]));

    { ---- step 4: retained excursion for whoever arrives later ----------- }
    SiteSink.Reset;
    Site.PublishText(CAlarm, 'pressure=0.92MPa OVER LIMIT', mqAtLeastOnce, True);
    { The retained copy exists only after the broker has processed the PUBLISH,
      so wait for the acknowledgement instead of a fixed sleep. }
    Ctx.WaitPubAck(SiteSink, 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('water-crew'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(CAlarm, mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      { Keep the counter short: the payload is longer than the stat strip. }
      Ctx.Stat(3, '0.92MPa');
      if Ok and LateSink.LastRetain and (Pos('OVER LIMIT', LateSink.LastText) > 0) then
        Ctx.Step(4, 'PASS', 'late crew saw the retained excursion on first subscribe')
      else
        Ctx.Step(4, 'FAIL', Format('late crew got "%s" retain=%s',
          [LateSink.LastText, BoolToStr(LateSink.LastRetain, True)]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
  finally
    { Clients must be released before their sinks: a live client keeps a pointer
      to the sink and would call into freed memory on close. }
    if Centre <> nil then
    begin
      Centre.Disconnect;
      Centre.Free;
    end;
    if Site <> nil then
    begin
      Site.Disconnect;
      Site.Free;
    end;
    CentreSink.Free;
    SiteSink.Free;
    LateSink.Free;
  end;
end;

end.
