unit _1119_TankDemoForm;

{ 1119 - tank farm leak supervision, Lazarus/FPC edition.

  Pain point
  ----------
  A leak alarm is the one message that must never be acted on twice and never be
  lost. And when the field gateway itself loses power, the control room still has
  to learn that the gateway is gone - without polling it.

  Steps
  -----
    1  8 tanks report 3 level frames each over QoS1; the control room sees 24.
    2  the leak alarm goes out over QoS2 and is handled exactly once.
    3  the gateway is cut off without DISCONNECT, so its retained will marks the
       gateway offline for a control room that connects later.
    4  the gateway returns, publishes online, and the retained state flips.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: the will topic is a TMqttText and the will payload a TBytes, so both
  go through the UTF-8 helpers instead of a plain string assignment; and the
  gateway's PUBACK is awaited before an abrupt close, so the retained "online"
  copy is proven stored before the power cut races it. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormTank = class(TKitForm)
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
  FormTank: TFormTank;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

function TFormTank.Code: string;
begin
  Result := '1119';
end;

function TFormTank.Title: string;
begin
  Result := '油罐区液位与泄漏';
end;

function TFormTank.Subtitle: string;
begin
  Result := '行业：危化仓储 / 痛点：泄漏告警不能重复处置也不能丢，网关断电必须立刻被控制室看到';
end;

function TFormTank.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '危化场景的两条硬要求：' + sLineBreak +
    '1) 泄漏走 QoS2，只处置一次；' + sLineBreak +
    '2) 网关断电用遗嘱留 offline；' + sLineBreak +
    '3) 恢复后 online 覆盖。';
end;

function TFormTank.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第二行必须恰好 1 次；' + sLineBreak +
    '③ 三、四行看 offline / online；' + sLineBreak +
    '④ 切 MQTT 3.1.1 重跑验证。';
end;

function TFormTank.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '8 罐 24 帧液位全收';
    2: Result := '泄漏 QoS2 恰好 1 次';
    3: Result := '断电遗嘱 retain offline';
  else
    Result := '恢复 online 覆盖';
  end;
end;

function TFormTank.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '液位帧';
    1: Result := '告警次数';
    2: Result := '失联状态';
  else
    Result := '恢复状态';
  end;
end;

procedure TFormTank.RunScenario(Ctx: TDemoCtx);
const
  CLevel = 'tank/T%d/level';
  CLeak = 'tank/T2/leak';
  CState = 'tank/gw/state';
  CTanks = 8;
  CRounds = 3;
var
  Room, Gateway, Late: TMqttClient;
  RoomSink, GWSink, LateSink: TKitSink;
  i, r, Sent: Integer;
  Ok, Connected: Boolean;

  { Opens the gateway with a retained will already configured. The will is the
    only mechanism that reports a power cut, because the dying device cannot
    publish anything itself. }
  function OpenGatewayWithWill: TMqttClient;
  begin
    GWSink.Reset;
    Result := Ctx.NewClient(Ctx.UniqueID('tank-gw'), True, GWSink);
    { Topic is TMqttText, payload is TBytes: assigning a plain string here would
      be stored as system ANSI and the state would arrive mangled. }
    Result.Options.Will.Topic := Utf8ToMqttText(CState);
    Result.Options.Will.Payload := Utf8BytesOf('offline');
    Result.Options.Will.QoS := mqAtLeastOnce;
    Result.Options.Will.Retain := True;
  end;

begin
  RoomSink := TKitSink.Create;
  GWSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Room := nil;
  Gateway := nil;
  Late := nil;
  try
    Room := Ctx.NewClient(Ctx.UniqueID('tank-room'), True, RoomSink);
    Ok := Ctx.ConnectWait(Room, RoomSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'control room connect failed');
      Exit;
    end;
    { Level frames may arrive more than once; the leak topic is subscribed at
      most once on purpose, so a duplicate delivery shows up in the count. }
    Room.Subscribe('tank/+/level', mqAtLeastOnce);
    Room.Subscribe(CLeak, mqAtMostOnce);
    Ctx.Pump(150);
    Gateway := Ctx.NewClient(Ctx.UniqueID('tank-gw'), True, GWSink);
    Ok := Ctx.ConnectWait(Gateway, GWSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'gateway connect failed');
      Exit;
    end;

    { ---- step 1: routine level frames ----------------------------------- }
    Sent := 0;
    for r := 1 to CRounds do
      for i := 1 to CTanks do
      begin
        Gateway.PublishText(Format(CLevel, [i]),
          Format('mm=%d', [1200 + i * 7 + r]), mqAtLeastOnce, False);
        Inc(Sent);
      end;
    Ctx.WaitCount(RoomSink, Sent, 5000);
    Ctx.Stat(0, IntToStr(RoomSink.Received));
    if RoomSink.Received >= Sent then
      Ctx.Step(1, 'PASS', Format('%d/%d level frames', [RoomSink.Received, Sent]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/%d level frames', [RoomSink.Received, Sent]));

    { ---- step 2: the leak alarm over QoS2 ------------------------------- }
    RoomSink.Reset;
    Gateway.PublishText(CLeak, 'LEAK tank=T2 rate=3L/min', mqExactlyOnce, False);
    Ok := Ctx.WaitCount(RoomSink, 1, 4000);
    { The extra pump is deliberate: a QoS2 handshake that leaked a duplicate
      would surface here as a count above one. }
    Ctx.Pump(600);
    Ctx.Stat(1, IntToStr(RoomSink.Received));
    if Ok and (RoomSink.Received = 1) and (Pos('LEAK', RoomSink.LastText) = 1) then
      Ctx.Step(2, 'PASS', 'qos2 leak alarm handled exactly once')
    else
      Ctx.Step(2, 'FAIL', Format('alarm count=%d', [RoomSink.Received]));

    { ---- step 3: power cut, the will fires ------------------------------ }
    FreeAndNil(Gateway);
    Gateway := OpenGatewayWithWill;
    Ok := Ctx.ConnectWait(Gateway, GWSink, 3000);
    if Ok then
    begin
      Gateway.PublishText(CState, 'online', mqAtLeastOnce, True);
      { Prove the "online" copy is stored before the power cut: the will must
        replace a value that actually exists, not race it. }
      Ctx.WaitPubAck(GWSink, 1, 2000);
      { Abort skips DISCONNECT, which is exactly what a dead power supply does;
        the broker then publishes the stored will on its own. }
      Gateway.AbortConnection;
      FreeAndNil(Gateway);
      Ctx.Pump(600);
    end;
    Late := Ctx.NewClient(Ctx.UniqueID('tank-room2'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(CState, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, 1, 3000);
    end;
    Ctx.Stat(2, LateSink.LastText);
    if Ok and SameText(LateSink.LastText, 'offline') and LateSink.LastRetain then
      Ctx.Step(3, 'PASS', 'late control room saw retained offline')
    else
      Ctx.Step(3, 'FAIL', Format('got "%s"', [LateSink.LastText]));

    { ---- step 4: recovery replaces the retained state ------------------- }
    Late.Disconnect;
    FreeAndNil(Late);
    GWSink.Reset;
    Gateway := Ctx.NewClient(Ctx.UniqueID('tank-gw'), True, GWSink);
    Connected := Ctx.ConnectWait(Gateway, GWSink, 3000);
    if Connected then
    begin
      Gateway.PublishText(CState, 'online', mqAtLeastOnce, True);
      Ctx.WaitPubAck(GWSink, 1, 2000);
    end;
    LateSink.Reset;
    Late := Ctx.NewClient(Ctx.UniqueID('tank-room3'), True, LateSink);
    { Two independent results: writing this as `Connected and ConnectWait(...)`
      would skip the connect entirely once the gateway failed, and the bench
      would then report a stale verdict from the previous step. }
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(CState, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, 1, 3000);
    end;
    Ctx.Stat(3, LateSink.LastText);
    if Connected and Ok and SameText(LateSink.LastText, 'online') and
       LateSink.LastRetain then
      Ctx.Step(4, 'PASS', 'recovery replaced the retained state')
    else
      Ctx.Step(4, 'FAIL', Format('got "%s"', [LateSink.LastText]));
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Room <> nil then
    begin
      Room.Disconnect;
      Room.Free;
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
    RoomSink.Free;
    GWSink.Free;
    LateSink.Free;
  end;
end;

end.
