unit _1122_LampDemoForm;

{ 1122 - smart street lighting, Lazarus/FPC edition.

  Pain point
  ----------
  A street has hundreds of lamps. Operations wants one command for "whole zone
  on" and one for "this lamp only", without a hand-maintained topic list per
  lamp. A zone topic plus per-lamp subscription gives the group command, and a
  retained state per lamp gives the control room the switching state without
  asking every lamp.

  Steps
  -----
    1  one command on the zone topic reaches all 10 lamps through their own
       subscriptions.
    2  a command on a single lamp topic reaches exactly that lamp.
    3  each lamp publishes its state retained; a late console sees all 10.
    4  a zone-off rewrites every retained state, verified on one lamp.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: each lamp's connect result is kept in its own slot (the original
  folded them into one `Ok`, and short-circuit evaluation silently skipped the
  remaining connects after the first failure), and the retained writes are
  confirmed by PUBACK before the late console connects. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormLamp = class(TKitForm)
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
  FormLamp: TFormLamp;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

const
  CLampCount = 10;
  CGroupCmd = 'lamp/zoneA/cmd';
  CLampCmd = 'lamp/zoneA/L3/cmd';
  CStateAll = 'lamp/zoneA/+/state';
  CStateL1 = 'lamp/zoneA/L1/state';
  CState = 'lamp/zoneA/%s/state';
  CCmd = 'lamp/zoneA/%s/cmd';

function TFormLamp.Code: string;
begin
  Result := '1122';
end;

function TFormLamp.Title: string;
begin
  Result := '智慧路灯分组控制';
end;

function TFormLamp.Subtitle: string;
begin
  Result := '行业：城市照明 / 痛点：整街开关一条指令下达，单灯检修不能惊动整街，控制台要看每盏灯状态';
end;

function TFormLamp.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '通配符加保留状态做分组控制：' + sLineBreak +
    '1) 整组指令一次到 10 盏；' + sLineBreak +
    '2) 单灯指令只到那一盏；' + sLineBreak +
    '3) 每盏灯状态 retain 可全景看。';
end;

function TFormLamp.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第一行 10 盏、第二行 1 盏；' + sLineBreak +
    '③ 第三行状态 10 条；' + sLineBreak +
    '④ 切 MQTT 3.1.1 重跑验证。';
end;

function TFormLamp.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '整组指令 10 盏全到';
    2: Result := '单灯指令只到 1 盏';
    3: Result := '10 盏状态 retain';
  else
    Result := '整组关闭并更新状态';
  end;
end;

function TFormLamp.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '组控到达';
    1: Result := '单灯到达';
    2: Result := '状态条数';
  else
    Result := '关闭后状态';
  end;
end;

procedure TFormLamp.RunScenario(Ctx: TDemoCtx);
var
  Console: TMqttClient;
  ConsoleSink, LateSink: TKitSink;
  Lamp: array [0 .. CLampCount - 1] of TMqttClient;
  LampSink: array [0 .. CLampCount - 1] of TKitSink;
  LampOk: array [0 .. CLampCount - 1] of Boolean;
  Late: TMqttClient;
  i, GroupCount, SingleCount: Integer;
  Ok: Boolean;
begin
  ConsoleSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Console := nil;
  Late := nil;
  for i := 0 to High(Lamp) do
  begin
    Lamp[i] := nil;
    LampOk[i] := False;
    LampSink[i] := TKitSink.Create;
  end;
  try
    Console := Ctx.NewClient(Ctx.UniqueID('lamp-ops'), True, ConsoleSink);
    Ok := Ctx.ConnectWait(Console, ConsoleSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'console connect failed');
      Exit;
    end;
    { Each lamp listens on the zone command topic and on its own private one.
      The zone topic is a fixed string, so a single publish reaches the whole
      street without the console knowing how many lamps exist. }
    for i := 0 to High(Lamp) do
    begin
      Lamp[i] := Ctx.NewClient(Ctx.UniqueID('lamp-L' + IntToStr(i)), True,
        LampSink[i]);
      { One result per lamp, not one shared flag: with short-circuit evaluation a
        single failure would leave the remaining lamps unconnected and the
        counters would blame the wrong lamp. }
      LampOk[i] := Ctx.ConnectWait(Lamp[i], LampSink[i], 3000);
      if LampOk[i] then
      begin
        Lamp[i].Subscribe(CGroupCmd, mqAtLeastOnce);
        Lamp[i].Subscribe(Format(CCmd, ['L' + IntToStr(i)]), mqAtLeastOnce);
      end
      else
        Ctx.Log(Format('lamp L%d connect failed', [i]));
    end;
    Ctx.Pump(250);

    { ---- step 1: the zone command reaches every lamp -------------------- }
    Console.PublishText(CGroupCmd, 'switch=on', mqAtLeastOnce, False);
    Ctx.Pump(900);
    GroupCount := 0;
    for i := 0 to High(Lamp) do
      if LampSink[i].Received > 0 then
        Inc(GroupCount);
    Ctx.Stat(0, IntToStr(GroupCount));
    if GroupCount = CLampCount then
      Ctx.Step(1, 'PASS', 'one zone command reached all 10 lamps')
    else
      Ctx.Step(1, 'FAIL',
        Format('%d/10 lamps got the zone command', [GroupCount]));

    { ---- step 2: a single lamp command stays on that lamp --------------- }
    for i := 0 to High(Lamp) do
      LampSink[i].Reset;
    Console.PublishText(CLampCmd, 'switch=off', mqAtLeastOnce, False);
    Ctx.Pump(700);
    SingleCount := 0;
    for i := 0 to High(Lamp) do
      if LampSink[i].Received > 0 then
        Inc(SingleCount);
    Ctx.Stat(1, IntToStr(SingleCount));
    if (SingleCount = 1) and (LampSink[3].Received = 1) then
      Ctx.Step(2, 'PASS', 'single lamp command reached only L3')
    else
      Ctx.Step(2, 'FAIL',
        Format('%d lamps reacted to a single command', [SingleCount]));

    { ---- step 3: retained state per lamp -------------------------------- }
    for i := 0 to High(Lamp) do
      Lamp[i].PublishText(Format(CState, ['L' + IntToStr(i)]), 'on',
        mqAtLeastOnce, True);
    { Every state must be stored before the late console subscribes, so wait for
      each lamp's own PUBACK instead of guessing a delay. }
    for i := 0 to High(Lamp) do
      Ctx.WaitPubAck(LampSink[i], 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('lamp-view'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(CStateAll, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, CLampCount, 4000);
    end;
    Ctx.Stat(2, IntToStr(LateSink.Received));
    if Ok and (LateSink.Received >= CLampCount) then
      Ctx.Step(3, 'PASS',
        Format('%d retained states on first subscribe', [LateSink.Received]))
    else
      Ctx.Step(3, 'FAIL', Format('retained states=%d', [LateSink.Received]));

    { ---- step 4: zone off rewrites every retained state ---------------- }
    for i := 0 to High(Lamp) do
      LampSink[i].Reset;
    for i := 0 to High(Lamp) do
      Lamp[i].PublishText(Format(CState, ['L' + IntToStr(i)]), 'off',
        mqAtLeastOnce, True);
    for i := 0 to High(Lamp) do
      Ctx.WaitPubAck(LampSink[i], 1, 2000);
    Late.Disconnect;
    FreeAndNil(Late);
    LateSink.Reset;
    Late := Ctx.NewClient(Ctx.UniqueID('lamp-view2'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      { One lamp is enough here: every lamp rewrote its own retained value in the
        loop above, and the console reads the current value of L1. }
      Late.Subscribe(CStateL1, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, 1, 3000);
    end;
    Ctx.Stat(3, LateSink.LastText);
    if Ok and SameText(LateSink.LastText, 'off') and LateSink.LastRetain then
      Ctx.Step(4, 'PASS', 'zone-off updated the retained state to off')
    else
      Ctx.Step(4, 'FAIL', Format('L1 state is "%s"', [LateSink.LastText]));
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Console <> nil then
    begin
      Console.Disconnect;
      Console.Free;
    end;
    if Late <> nil then
    begin
      Late.Disconnect;
      Late.Free;
    end;
    for i := 0 to High(Lamp) do
    begin
      if Lamp[i] <> nil then
      begin
        Lamp[i].Disconnect;
        Lamp[i].Free;
      end;
      LampSink[i].Free;
    end;
    ConsoleSink.Free;
    LateSink.Free;
  end;
end;

end.
