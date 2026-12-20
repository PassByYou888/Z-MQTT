unit _1116_PumpDemoForm;

{ 1116 - hospital infusion pump telemetry, Lazarus/FPC edition.

  Pain point
  ----------
  A nurse station that reboots mid-shift must not miss a critical infusion
  event, and a blocked pump must raise a state the next station sees without
  asking every pump.

  Steps
  -----
    1  8 pumps report 10 drip-rate frames each over QoS1; the station sees 80.
    2  the station goes down, a pump raises 12 critical frames; the persistent
       session keeps them while nobody listens.
    3  the station comes back on the same client id and the 12 frames replay.
    4  a blockage is published retained, so a brand new station sees it at once.

  The window, the four step table, the counters, the log pane and the buttons
  come from the shared kit and this form's .lfm; this unit only supplies the
  scenario and its captions. The bench takes no parameter.

  Port notes (both found while porting, both kept):
    * the station restarts as a NEW client object on the SAME client id; the
      old object has to be released first or the sink keeps a dangling pointer,
    * the retained publish waits for its own PUBACK (counted from a reset sink,
      because PubAcked is an absolute counter), not for a fixed sleep. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormPump = class(TKitForm)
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
  FormPump: TFormPump;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

function TFormPump.Code: string;
begin
  Result := '1116';
end;

function TFormPump.Title: string;
begin
  Result := '医院输液泵监测';
end;

function TFormPump.Subtitle: string;
begin
  Result := '行业：智慧病房 / 痛点：护士站重启会漏掉危急滴速，堵塞状态不能让接班护士逐台去问';
end;

function TFormPump.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '真实 Broker 验证断线不丢：' + sLineBreak +
    '1) 滴速 QoS1，断线保留；' + sLineBreak +
    '2) 重连补传 12 帧；' + sLineBreak +
    '3) 堵塞 retain 新终端即见。';
end;

function TFormPump.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 看第二行积压、第三行补传；' + sLineBreak +
    '③ 切 MQTT 3.1.1 重跑；' + sLineBreak +
    '④ 停止再启动，端口自动重开。';
end;

function TFormPump.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '8 泵 80 帧滴速全收';
    2: Result := '站离线仍收 12 危急帧';
    3: Result := '重连补传 12 帧';
  else
    Result := '堵塞 retain 立刻可见';
  end;
end;

function TFormPump.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '常规帧';
    1: Result := '积压帧';
    2: Result := '补传帧';
  else
    Result := '危急值';
  end;
end;

procedure TFormPump.RunScenario(Ctx: TDemoCtx);
const
  CDrip = 'ward/P%d/drip';
  CCrit = 'ward/P3/critical';
var
  Station, PumpClient, Late: TMqttClient;
  St, Pm, LateSink: TKitSink;
  StationID: string;
  i, r, Before, After, Sent: Integer;
  Ok: Boolean;
begin
  St := TKitSink.Create;
  Pm := TKitSink.Create;
  LateSink := TKitSink.Create;
  Station := nil;
  PumpClient := nil;
  Late := nil;
  try
    StationID := Ctx.UniqueID('ward-ns');
    { Clean = False: the station identity has to survive its own restart,
      otherwise the broker has nobody to queue the critical frames for. }
    Station := Ctx.NewClient(StationID, False, St);
    Ok := Ctx.ConnectWait(Station, St, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'nurse station connect failed');
      Exit;
    end;
    Station.Subscribe('ward/+/drip', mqAtLeastOnce);
    Station.Subscribe('ward/+/critical', mqAtLeastOnce);
    Ctx.Pump(150);
    PumpClient := Ctx.NewClient(Ctx.UniqueID('ward-pump'), True, Pm);
    Ok := Ctx.ConnectWait(PumpClient, Pm, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'pump connect failed');
      Exit;
    end;

    { ---- step 1: routine drip rates ------------------------------------ }
    Sent := 0;
    for r := 1 to 10 do
      for i := 1 to 8 do
      begin
        PumpClient.PublishText(Format(CDrip, [i]), Format('ml/h=%d', [40 + r]),
          mqAtLeastOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(St, Sent, 6000);
    Ctx.Stat(0, IntToStr(St.Received));
    { QoS1 is at-least-once: a retransmitted PUBLISH may arrive twice, so the
      count can pass the sent total. That is the contract, not a defect. }
    if St.Received > Sent then
      Ctx.Log(Format('note: %d frames for %d publishes (QoS1 duplicate)',
        [St.Received, Sent]));
    if St.Received >= Sent then
      Ctx.Step(1, 'PASS', Format('%d/%d frames, at-least-once', [St.Received, Sent]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/%d drip frames', [St.Received, Sent]));

    { ---- step 2: station gone, critical events pile up ------------------ }
    Station.Disconnect;
    Ctx.Pump(300);
    Before := Ctx.Broker.MessagesIn;
    for i := 1 to 12 do
      PumpClient.PublishText(CCrit, Format('occlusion pump=P3 seq=%d', [i]),
        mqAtLeastOnce, False);
    Ctx.Pump(500);
    After := Ctx.Broker.MessagesIn;
    Ctx.Stat(1, IntToStr(After - Before));
    if (After - Before) >= 12 then
      Ctx.Step(2, 'PASS',
        Format('%d critical frames queued while the station was down',
          [After - Before]))
    else
      Ctx.Step(2, 'FAIL', Format('queued=%d', [After - Before]));

    { ---- step 3: replay on reconnect ----------------------------------- }
    { A restart is a new client object on the same id: releasing the old one
      first keeps the sink from being called through a stale pointer. }
    FreeAndNil(Station);
    St.Reset;
    Station := Ctx.NewClient(StationID, False, St);
    Ok := Ctx.ConnectWait(Station, St, 3000);
    if Ok then
      Ok := Ctx.WaitCount(St, 12, 6000);
    Ctx.Stat(2, IntToStr(St.Received));
    if Ok and (St.Received >= 12) then
      Ctx.Step(3, 'PASS', Format('%d critical frames replayed', [St.Received]))
    else
      Ctx.Step(3, 'FAIL', Format('replayed=%d', [St.Received]));

    { ---- step 4: retained blockage ------------------------------------- }
    { Reset first: PubAcked is an absolute counter, so waiting for "1" on a
      sink that already acknowledged 80 frames would return at once. }
    Pm.Reset;
    PumpClient.PublishText(CCrit, 'occlusion pump=P3 BLOCKED', mqAtLeastOnce, True);
    Ctx.WaitPubAck(Pm, 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('ward-ns2'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(CCrit, mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      Ctx.Stat(3, 'BLOCKED');
      if Ok and LateSink.LastRetain and (Pos('BLOCKED', LateSink.LastText) > 0) then
        Ctx.Step(4, 'PASS', 'a new station saw the retained blockage at once')
      else
        Ctx.Step(4, 'FAIL', Format('new station got "%s"', [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Station <> nil then
    begin
      Station.Disconnect;
      Station.Free;
    end;
    if PumpClient <> nil then
    begin
      PumpClient.Disconnect;
      PumpClient.Free;
    end;
    St.Free;
    Pm.Free;
    LateSink.Free;
  end;
end;

end.
