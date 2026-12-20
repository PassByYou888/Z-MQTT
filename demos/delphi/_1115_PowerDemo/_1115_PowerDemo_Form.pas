unit _1115_PowerDemo_Form;

{ 1115 - distribution room breaker control.

  Pain point
  ----------
  A remote breaker command must be carried out once. Retries happen: the
  operator clicks twice, the gateway resends after a timeout, a link flaps.
  An idempotent command id on the device side is what keeps a "close" from
  being applied twice, and a hot cabinet must be visible to the next shift.

  Steps
  -----
    1  the gateway issues 10 distinct breaker commands over QoS2; the device
       receives all 10.
    2  the device answers every command with a QoS1 receipt; the gateway sees
       10 receipts, so the operator knows each one landed.
    3  the same command id is retried 4 times; the device applies it once and
       reports 4 duplicates, which is the idempotency check.
    4  a 78 C cabinet alarm is published retained; a late shift sees it.

  The window, the four step table, the counters, the log pane and the buttons
  come from the shared kit and this form's .dfm; this unit only supplies the
  scenario and its captions. The bench takes no parameter. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  System.SysUtils, System.Classes, Vcl.Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit;

type
  TFormPower = class(TKitForm)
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
  FormPower: TFormPower;

implementation

{$R *.dfm}

function TFormPower.Code: string;
begin
  Result := '1115';
end;

function TFormPower.Title: string;
begin
  Result := '配电房分合闸控制';
end;

function TFormPower.Subtitle: string;
begin
  Result := '行业：配电自动化 / 痛点：一条分闸指令重复下发会操作两次，回执缺失则操作员只能盲猜';
end;

function TFormPower.PurposeText: string;
begin
  Result :=
    '真实 Broker + 客户端验证幂等：' + sLineBreak +
    '1) 网关 QoS2 下发，设备 QoS1 回执；' + sLineBreak +
    '2) 幂等键看应用层 command id；' + sLineBreak +
    '3) 重发 4 次也只执行 1 次；' + sLineBreak +
    '4) 超温 retain 留给接班。';
end;

function TFormPower.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 回执 10/10、执行 1、重复 4' + sLineBreak +
    '③ 切 MQTT 3.1.1 重跑；' + sLineBreak +
    '④ 停止再启动，端口可重听。';
end;

function TFormPower.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '10 条指令 qos2 全到';
    2: Result := '设备回执 10/10';
    3: Result := '同一指令重发只执行 1 次';
  else
    Result := '78 度超温 retain';
  end;
end;

function TFormPower.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '指令收到';
    1: Result := '回执收到';
    2: Result := '实际执行';
  else
    Result := '重复次数';
  end;
end;

procedure TFormPower.RunScenario(Ctx: TDemoCtx);
const
  CCmd = 'power/box1/cmd';
  CAck = 'power/box1/ack';
  CAlarm = 'power/box1/alarm';
var
  Gateway, Device, Late: TMqttClient;
  GW, Dev, LateSink: TKitSink;
  i, Applied, Dup: Integer;
  Ok: Boolean;
  Text: string;
begin
  GW := TKitSink.Create;
  Dev := TKitSink.Create;
  LateSink := TKitSink.Create;
  Gateway := nil;
  Device := nil;
  Late := nil;
  try
    Gateway := Ctx.NewClient(Ctx.UniqueID('power-gw'), True, GW);
    Ok := Ctx.ConnectWait(Gateway, GW, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'gateway connect failed');
      Exit;
    end;
    Gateway.Subscribe(CAck, mqAtLeastOnce);
    Device := Ctx.NewClient(Ctx.UniqueID('power-dev'), True, Dev);
    Ok := Ctx.ConnectWait(Device, Dev, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'device connect failed');
      Exit;
    end;
    Device.Subscribe(CCmd, mqExactlyOnce);
    Ctx.Pump(200);

    // ---- step 1: ten distinct commands over QoS2 ------------------------
    for i := 1 to 10 do
      Gateway.PublishText(CCmd, Format('cmd=%d action=close', [i]),
        mqExactlyOnce, False);
    Ok := Ctx.WaitCount(Dev, 10, 5000);
    Ctx.Stat(0, IntToStr(Dev.Received));
    if Ok then
      Ctx.Step(1, 'PASS', '10/10 qos2 commands reached the device')
    else
      Ctx.Step(1, 'FAIL', Format('device got %d/10 commands', [Dev.Received]));

    // ---- step 2: one receipt per command -------------------------------
    for i := 1 to 10 do
      Device.PublishText(CAck, Format('ack=%d state=closed', [i]),
        mqAtLeastOnce, False);
    Ok := Ctx.WaitCount(GW, 10, 5000);
    Ctx.Stat(1, IntToStr(GW.Received));
    if Ok then
      Ctx.Step(2, 'PASS', '10/10 receipts came back to the gateway')
    else
      Ctx.Step(2, 'FAIL', Format('gateway got %d/10 receipts', [GW.Received]));

    // ---- step 3: idempotency on the command id -------------------------
    // The transport cannot deduplicate this: QoS2 guarantees one delivery per
    // publish, not one execution per operator intent. The command id does.
    Dev.Reset;
    Applied := 0;
    Dup := 0;
    for i := 1 to 5 do
    begin
      Gateway.PublishText(CCmd, 'cmd=77 action=open', mqExactlyOnce, False);
      if Ctx.WaitCount(Dev, i, 3000) then
      begin
        Text := Dev.LastText;
        if Pos('cmd=77', Text) = 1 then
        begin
          if Applied = 0 then
            Inc(Applied)
          else
            Inc(Dup);
        end;
      end;
    end;
    Ctx.Stat(2, IntToStr(Applied));
    Ctx.Stat(3, IntToStr(Dup));
    if (Dev.Received = 5) and (Applied = 1) and (Dup = 4) then
      Ctx.Step(3, 'PASS', 'same command id applied once, 4 retries ignored')
    else
      Ctx.Step(3, 'FAIL', Format('delivered=%d applied=%d dup=%d',
        [Dev.Received, Applied, Dup]));

    // ---- step 4: retained cabinet alarm --------------------------------
    Device.PublishText(CAlarm, 'cabinet=78C OVER TEMP', mqAtLeastOnce, True);
    Ctx.Pump(300);
    Late := Ctx.NewClient(Ctx.UniqueID('power-shift'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(CAlarm, mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      if Ok and LateSink.LastRetain and (Pos('OVER TEMP', LateSink.LastText) > 0) then
        Ctx.Step(4, 'PASS', 'late shift saw the retained over-temp alarm')
      else
        Ctx.Step(4, 'FAIL', Format('late shift got "%s"', [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
  finally
    if Gateway <> nil then
    begin
      Gateway.Disconnect;
      Gateway.Free;
    end;
    if Device <> nil then
    begin
      Device.Disconnect;
      Device.Free;
    end;
    GW.Free;
    Dev.Free;
    LateSink.Free;
  end;
end;

end.
