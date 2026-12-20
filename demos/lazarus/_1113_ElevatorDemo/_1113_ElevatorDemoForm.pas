unit _1113_ElevatorDemoForm;

{ 1113 - elevator remote monitoring, Lazarus/FPC edition.

  Pain point
  ----------
  An elevator that traps passengers has to raise an alarm that reaches the
  maintenance desk exactly once and is not lost when the cabin link dies. The
  desk also has to know, without polling, whether a unit is reachable at all -
  a silent elevator and a healthy one look identical unless the broker keeps a
  last known state for late subscribers.

  What the four steps prove
  -------------------------
    1  120 telemetry frames from 8 cars over QoS0: fine while online, and the
       bench shows the volume a real portfolio produces.
    2  a trapped-passenger alarm over QoS2 reaches the desk once, not twice,
       even though QoS2 is the path that guarantees exactly-once delivery.
    3  the car loses power (socket abort, no DISCONNECT): its retained will
       flips the status topic to "offline", and a desk that subscribes only
       afterwards still sees it immediately.
    4  the car comes back and publishes "online" with QoS1; the retained value
       is replaced, so the next late subscriber sees the current state.

  The window, the four step table, the counters, the log pane and the buttons
  come from the shared kit and this form's .lfm; this unit only supplies the
  scenario and its captions.

  Port note: the will payload is built with Utf8BytesOf, not
  TEncoding.UTF8.GetBytes, so the unit keeps one UTF-8 helper for the whole
  port and the payload never depends on the platform code page. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormElevator = class(TKitForm)
  protected
    function Code: string; override;
    function Title: string; override;
    function Subtitle: string; override;
    function PurposeText: string; override;
    function ClickPath: string; override;
    function StepName(const Index: Integer): string; override;
    function StatName(const Index: Integer): string; override;
    procedure ResetScenario; override;
    procedure RunScenario(Ctx: TDemoCtx); override;
  end;

var
  FormElevator: TFormElevator;

implementation

{ Links the streamed form: without this include the resource is never bound and
  the window comes up empty and zero sized. }
{$R *.lfm}

const
  CTopicTelemetry = 'ele/%s/telemetry';
  CTopicAlarm = 'ele/%s/alarm';
  CTopicStatus = 'ele/%s/status';

function TFormElevator.Code: string;
begin
  Result := '1113';
end;

function TFormElevator.Title: string;
begin
  Result := '电梯远程监控';
end;

function TFormElevator.Subtitle: string;
begin
  Result := '行业：电梯物联 / 痛点：困人告警必须恰好一次送达，断电失联必须让晚到的维保终端一眼看出';
end;

function TFormElevator.PurposeText: string;
begin
  { Every line is written to fit the 272 px operator card at 12 pt: a full-width
    punctuation mark that does not fit wraps alone onto the next line. }
  Result :=
    '真实内嵌 Broker + 真实客户端：' + sLineBreak +
    '1) 遥测走 QoS0，够用且最省；' + sLineBreak +
    '2) 困人告警 QoS2 恰好一次；' + sLineBreak +
    '3) 断电遗嘱留 offline，' + sLineBreak +
    '   恢复覆盖 online。' + sLineBreak +
    '数字全部来自本机真实收发。';
end;

function TFormElevator.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完，看四行 PASS；' + sLineBreak +
    '② 重置清空；' + sLineBreak +
    '③ 切 MQTT 3.1.1 再跑一遍；' + sLineBreak +
    '④ 停止再启动，验证可重启。';
end;

function TFormElevator.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '8 台电梯遥测 qos0';
    2: Result := '困人告警 qos2 只到 1 次';
    3: Result := '断电遗嘱 retain offline';
  else
    Result := '恢复上线覆盖 online';
  end;
end;

function TFormElevator.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '遥测样本';
    1: Result := '告警到达';
    2: Result := '晚订阅看到';
  else
    Result := '恢复后状态';
  end;
end;

procedure TFormElevator.ResetScenario;
begin
  { Nothing is cached between runs: every step builds its own clients, so the
    only state to clear is what the kit already resets (grid and counters). }
end;

procedure TFormElevator.RunScenario(Ctx: TDemoCtx);
var
  Desk, Car, Late: TMqttClient;
  DeskSink, CarSink, LateSink: TKitSink;
  N, Frames, i, r, Sent: Integer;
  Ok: Boolean;
begin
  N := Ctx.ParamInt(8);
  if N < 1 then
    N := 1;
  if N > 20 then
    N := 20;
  Frames := 15;
  DeskSink := TKitSink.Create;
  CarSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Desk := nil;
  Car := nil;
  Late := nil;
  try
    { ---- step 1: fleet telemetry over QoS0 ------------------------------ }
    Desk := Ctx.NewClient(Ctx.UniqueID('ele-desk'), True, DeskSink);
    Ok := Ctx.ConnectWait(Desk, DeskSink, 3000);
    if Ok then
    begin
      { The desk listens to both the telemetry stream and the alarm stream: one
        filter per concern keeps the alarm out of the telemetry backlog. }
      Desk.Subscribe('ele/+/telemetry', mqAtMostOnce);
      Desk.Subscribe('ele/+/alarm', mqAtMostOnce);
      Ctx.Pump(150);
    end;
    Car := Ctx.NewClient(Ctx.UniqueID('ele-car-1'), True, CarSink);
    Ok := Ok and Ctx.ConnectWait(Car, CarSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'client connect failed');
      Exit;
    end;
    Sent := 0;
    for r := 1 to Frames do
      for i := 1 to N do
      begin
        Car.PublishText(Format(CTopicTelemetry, [Format('C%d', [i])]),
          Format('floor=%d load=%d', [r, 400 + i * 7]), mqAtMostOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(DeskSink, Sent, 6000);
    Ctx.Stat(0, IntToStr(DeskSink.Received));
    if DeskSink.Received >= Sent then
      Ctx.Step(1, 'PASS', Format('%d/%d telemetry frames, %d bytes',
        [DeskSink.Received, Sent, DeskSink.PayloadBytes]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/%d telemetry frames',
        [DeskSink.Received, Sent]));

    { ---- step 2: trapped passenger alarm over QoS2 ---------------------- }
    DeskSink.Reset;
    Car.PublishText(Format(CTopicAlarm, ['C1']), 'TRAPPED floor=7',
      mqExactlyOnce, False);
    Ok := Ctx.WaitCount(DeskSink, 1, 4000);
    { Exactly once means the desk must not see it a second time either. }
    Ctx.Pump(700);
    Ctx.Stat(1, IntToStr(DeskSink.Received));
    if Ok and (DeskSink.Received = 1) and (Pos('TRAPPED', DeskSink.LastText) = 1) then
      Ctx.Step(2, 'PASS', 'qos2 alarm delivered exactly once')
    else
      Ctx.Step(2, 'FAIL', Format('alarm deliveries=%d text=%s',
        [DeskSink.Received, DeskSink.LastText]));

    { ---- step 3: power loss, retained will ------------------------------ }
    Car.Disconnect;
    FreeAndNil(Car);
    CarSink.Reset;
    Car := Ctx.NewClient(Ctx.UniqueID('ele-car-7'), True, CarSink);
    { The will travels inside CONNECT, so it must be complete before the call. }
    Car.Options.Will.Topic := Utf8ToMqttText(Format(CTopicStatus, ['C7']));
    Car.Options.Will.Payload := Utf8BytesOf('offline');
    Car.Options.Will.QoS := mqAtLeastOnce;
    Car.Options.Will.Retain := True;
    Ok := Ctx.ConnectWait(Car, CarSink, 3000);
    if Ok then
    begin
      Car.PublishText(Format(CTopicStatus, ['C7']), 'online', mqAtLeastOnce, True);
      Ctx.Pump(250);
    end;
    if Ok then
    begin
      { No DISCONNECT: the peer sees an abnormal close, the will fires. }
      Car.AbortConnection;
      FreeAndNil(Car);
      Ctx.Pump(600);
    end;
    Late := Ctx.NewClient(Ctx.UniqueID('ele-late'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(Format(CTopicStatus, ['C7']), mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      Ctx.Stat(2, LateSink.LastText);
      if Ok and SameText(LateSink.LastText, 'offline') and LateSink.LastRetain then
        Ctx.Step(3, 'PASS', 'late desk saw retained "offline" on first subscribe')
      else
        Ctx.Step(3, 'FAIL', Format('late desk saw "%s" retain=%s',
          [LateSink.LastText, BoolToStr(LateSink.LastRetain, True)]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;

    { ---- step 4: recovery replaces the retained state ------------------- }
    CarSink.Reset;
    Car := Ctx.NewClient(Ctx.UniqueID('ele-car-7'), True, CarSink);
    Ok := Ctx.ConnectWait(Car, CarSink, 3000);
    if Ok then
    begin
      Car.PublishText(Format(CTopicStatus, ['C7']), 'online', mqAtLeastOnce, True);
      Ctx.Pump(350);
    end;
    LateSink.Reset;
    Late := Ctx.NewClient(Ctx.UniqueID('ele-late2'), True, LateSink);
    try
      Ok := Ok and Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(Format(CTopicStatus, ['C7']), mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      Ctx.Stat(3, LateSink.LastText);
      if Ok and SameText(LateSink.LastText, 'online') and LateSink.LastRetain then
        Ctx.Step(4, 'PASS', 'recovery replaced the retained state with "online"')
      else
        Ctx.Step(4, 'FAIL', Format('after recovery late desk saw "%s"',
          [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
  finally
    { Clients must be released before their sinks: a live client keeps a pointer
      to the sink and would call into freed memory on close. }
    if Desk <> nil then
    begin
      Desk.Disconnect;
      Desk.Free;
    end;
    if Car <> nil then
    begin
      Car.Disconnect;
      Car.Free;
    end;
    DeskSink.Free;
    CarSink.Free;
    LateSink.Free;
  end;
end;

end.
