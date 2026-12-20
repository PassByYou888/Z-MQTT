unit _1120_SmokeDemoForm;

{ 1120 - smoke detector estate, Lazarus/FPC edition.

  Pain point
  ----------
  A building has hundreds of detectors reporting to one panel. A panel restart
  must not swallow an alarm raised during the restart, and once the fire is out
  the alarm must be removable from the retained state - otherwise every new
  panel shows a fire that ended hours ago.

  Steps
  -----
    1  20 detectors send 3 heartbeats each over QoS1: 60 frames at the panel.
    2  the panel goes down and two detectors raise alarms; the persistent session
       queues them and the reconnect replays both.
    3  the active alarm is retained, so a fresh panel sees it at once.
    4  an empty retained payload clears it: a later panel receives nothing.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: the rebooted panel is a new client object on the same id, so the
  old one is released first; and the retained alarm waits for its own PUBACK
  from a reset sink before the fresh panel connects. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormSmoke = class(TKitForm)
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
  FormSmoke: TFormSmoke;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

function TFormSmoke.Code: string;
begin
  Result := '1120';
end;

function TFormSmoke.Title: string;
begin
  Result := '消防烟感集中告警';
end;

function TFormSmoke.Subtitle: string;
begin
  Result := '行业：消防物联 / 痛点：主机重启时的火警不能丢，火灭后残留告警必须能清掉';
end;

function TFormSmoke.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '演示一条告警的完整生命周期：' + sLineBreak +
    '1) 心跳 QoS1 汇总到主机；' + sLineBreak +
    '2) 重启期间火警由会话补传；' + sLineBreak +
    '3) 火警 retain，处置后清空。';
end;

function TFormSmoke.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第二行应有 2 条补传；' + sLineBreak +
    '③ 第四行清除后为 0；' + sLineBreak +
    '④ 切 MQTT 3.1.1 重跑验证。';
end;

function TFormSmoke.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '20 探头 60 帧心跳';
    2: Result := '离线补传 2 条火警';
    3: Result := '火警 retain 新主机可见';
  else
    Result := '空载荷清除假火警';
  end;
end;

function TFormSmoke.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '心跳帧';
    1: Result := '补传告警';
    2: Result := '告警状态';
  else
    Result := '清除后';
  end;
end;

procedure TFormSmoke.RunScenario(Ctx: TDemoCtx);
const
  CBeat = 'smoke/%s/beat';
  CAlarm = 'smoke/%s/alarm';
  CDetectors = 20;
  CRounds = 3;
var
  Panel, Det, Late: TMqttClient;
  PanelSink, DetSink, LateSink: TKitSink;
  PanelID, AlarmD3: string;
  i, r, Sent: Integer;
  Ok: Boolean;
  Empty: TBytes;
begin
  PanelSink := TKitSink.Create;
  DetSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Panel := nil;
  Det := nil;
  Late := nil;
  try
    { Clean session off: the whole point of step 2 is that the panel keeps its
      identity across the reboot, so the broker still queues for it. }
    PanelID := Ctx.UniqueID('smoke-panel');
    Panel := Ctx.NewClient(PanelID, False, PanelSink);
    Ok := Ctx.ConnectWait(Panel, PanelSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'panel connect failed');
      Exit;
    end;
    Panel.Subscribe('smoke/+/beat', mqAtLeastOnce);
    Panel.Subscribe('smoke/+/alarm', mqAtLeastOnce);
    Ctx.Pump(150);
    Det := Ctx.NewClient(Ctx.UniqueID('smoke-det'), True, DetSink);
    Ok := Ctx.ConnectWait(Det, DetSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'detector connect failed');
      Exit;
    end;

    { ---- step 1: routine heartbeats ------------------------------------- }
    Sent := 0;
    for r := 1 to CRounds do
      for i := 1 to CDetectors do
      begin
        Det.PublishText(Format(CBeat, ['D' + IntToStr(i)]),
          Format('ok seq=%d', [r]), mqAtLeastOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(PanelSink, Sent, 6000);
    Ctx.Stat(0, IntToStr(PanelSink.Received));
    if PanelSink.Received >= Sent then
      Ctx.Step(1, 'PASS',
        Format('%d/%d heartbeat frames', [PanelSink.Received, Sent]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/%d heartbeats', [PanelSink.Received, Sent]));

    { ---- step 2: alarms raised while the panel reboots ------------------ }
    AlarmD3 := Format(CAlarm, ['D3']);
    { Release before replacing: the kit does not own clients, and a freed sink
      reached through a stale pointer is the classic crash in this pattern. }
    FreeAndNil(Panel);
    Ctx.Pump(300);
    Det.PublishText(Format(CAlarm, ['D3']), 'SMOKE D3', mqAtLeastOnce, False);
    Det.PublishText(Format(CAlarm, ['D7']), 'SMOKE D7', mqAtLeastOnce, False);
    Ctx.Pump(500);
    PanelSink.Reset;
    Panel := Ctx.NewClient(PanelID, False, PanelSink);
    Ok := Ctx.ConnectWait(Panel, PanelSink, 3000);
    if Ok then
      Ok := Ctx.WaitCount(PanelSink, 2, 5000);
    Ctx.Stat(1, IntToStr(PanelSink.Received));
    if Ok and (PanelSink.Received >= 2) then
      Ctx.Step(2, 'PASS',
        Format('%d alarms replayed after reboot', [PanelSink.Received]))
    else
      Ctx.Step(2, 'FAIL', Format('replayed=%d', [PanelSink.Received]));

    { ---- step 3: the active alarm is retained --------------------------- }
    DetSink.Reset;
    Det.PublishText(AlarmD3, 'SMOKE D3 ACTIVE', mqAtLeastOnce, True);
    Ctx.WaitPubAck(DetSink, 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('smoke-panel2'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(AlarmD3, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, 1, 3000);
    end;
    Ctx.Stat(2, 'ACTIVE');
    if Ok and LateSink.LastRetain and (Pos('ACTIVE', LateSink.LastText) > 0) then
      Ctx.Step(3, 'PASS', 'a fresh panel saw the retained alarm')
    else
      Ctx.Step(3, 'FAIL', Format('fresh panel got "%s"', [LateSink.LastText]));

    { ---- step 4: clear the retained alarm ------------------------------- }
    { A zero length payload on a retained publish deletes the stored value, which
      is how a resolved fire leaves no trace for the next panel. }
    SetLength(Empty, 0);
    DetSink.Reset;
    Det.Publish(AlarmD3, Empty, mqAtLeastOnce, True);
    Ctx.WaitPubAck(DetSink, 1, 2000);
    Late.Disconnect;
    FreeAndNil(Late);
    LateSink.Reset;
    Late := Ctx.NewClient(Ctx.UniqueID('smoke-panel3'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(AlarmD3, mqAtLeastOnce);
      Ctx.Pump(1200);
    end;
    if Ok and (LateSink.Received = 0) then
    begin
      Ctx.Stat(3, 'CLEAR');
      Ctx.Step(4, 'PASS', 'empty retained payload cleared the ended alarm');
    end
    else
    begin
      Ctx.Stat(3, IntToStr(LateSink.Received));
      Ctx.Step(4, 'FAIL', Format('later panel still got %d', [LateSink.Received]));
    end;
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Panel <> nil then
    begin
      Panel.Disconnect;
      Panel.Free;
    end;
    if Det <> nil then
    begin
      Det.Disconnect;
      Det.Free;
    end;
    if Late <> nil then
    begin
      Late.Disconnect;
      Late.Free;
    end;
    PanelSink.Free;
    DetSink.Free;
    LateSink.Free;
  end;
end;

end.
