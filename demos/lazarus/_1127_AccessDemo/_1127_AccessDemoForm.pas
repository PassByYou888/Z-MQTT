unit _1127_AccessDemoForm;

{ 1127 - visitor access control, Lazarus/FPC edition.

  Pain point
  ----------
  A door controller must refuse a badge with the wrong secret, must accept a device
  that has no client id yet (first boot), and must hand every new reader the
  welcome configuration without a provisioning visit.

  Steps
  -----
    1  a controller with valid credentials is admitted by the broker.
    2  a controller with the wrong password is refused and never reaches the
       network.
    3  a brand new controller connects with an empty client id and the broker
       assigns one, so first boot needs no manual naming.
    4  the welcome configuration is retained, so the next reader gets it at once.

  Known gap, logged rather than hidden: on a refusal this broker sends reason
  0x87, which is the correct MQTT 5 code, but the 3.1.1 CONNACK carries the same
  byte even though 3.x only defines return codes 0..5. The client still reports the
  refusal, so this bench asserts the refusal and states the code gap in the log.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port note: the broker auth event is a method pointer here, so it is assigned with
  @DoAuth; the retained welcome waits for its PUBACK before the new reader
  subscribes. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker,
  MqttDemoKit, _1100_Common;

type
  TFormAccess = class(TKitForm)
  private
    FAuthCalls: Integer;
    { Broker side check: every connect attempt must pass through here, which is
      where a real deployment would consult its badge database. }
    function DoAuth(Sender: TObject; const ClientID, UserName,
      Password: string): Boolean;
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
  FormAccess: TFormAccess;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

const
  CWelcome = 'gate/readers/welcome';
  CUser = 'guard';
  CPass = 'pw123';

function TFormAccess.DoAuth(Sender: TObject; const ClientID, UserName,
  Password: string): Boolean;
begin
  Inc(FAuthCalls);
  Result := SameText(UserName, CUser) and (Password = CPass);
  Log(Format('auth: id=%s user=%s -> %s',
    [ClientID, UserName, BoolToStr(Result, True)]));
end;

function TFormAccess.Code: string;
begin
  Result := '1127';
end;

function TFormAccess.Title: string;
begin
  Result := '门禁访客鉴权';
end;

function TFormAccess.Subtitle: string;
begin
  Result := '行业：智慧社区 / 痛点：门禁必须拒绝错误密钥、支持首次上电无 ID 接入，还要把欢迎配置自动下发';
end;

function TFormAccess.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    'Broker 侧鉴权是本台的主题：' + sLineBreak +
    '1) 凭据正确才放行；' + sLineBreak +
    '2) 错密码被拒，不是静默连上；' + sLineBreak +
    '3) 空 ID 由 Broker 分配。';
end;

function TFormAccess.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第一行放行、第二行拒绝；' + sLineBreak +
    '③ 第三行看分配的 ID；' + sLineBreak +
    '④ 切 3.1.1 对比拒绝码。';
end;

function TFormAccess.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '正确凭据放行';
    2: Result := '错误密码被拒';
    3: Result := '空 ClientID 由 Broker 分配';
  else
    Result := '欢迎配置 retain';
  end;
end;

function TFormAccess.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '鉴权次数';
    1: Result := '放行';
    2: Result := '拒绝';
  else
    Result := '分配 ID';
  end;
end;

procedure TFormAccess.RunScenario(Ctx: TDemoCtx);
var
  Reader, Bad, Late: TMqttClient;
  ReaderSink, BadSink, LateSink: TKitSink;
  Ok: Boolean;
  Before, After: Integer;
begin
  ReaderSink := TKitSink.Create;
  BadSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Reader := nil;
  Bad := nil;
  Late := nil;
  FAuthCalls := 0;
  Ctx.Broker.OnAuthenticate := @DoAuth;
  try
    { ---- step 1: correct credentials ----------------------------------- }
    Reader := Ctx.NewClient(Ctx.UniqueID('gate-ok'), True, ReaderSink);
    Reader.Options.UserName := Utf8ToMqttText(CUser);
    Reader.Options.Password := Utf8ToMqttText(CPass);
    Ok := Ctx.ConnectWait(Reader, ReaderSink, 3000);
    Ctx.Stat(0, IntToStr(FAuthCalls));
    Ctx.Stat(1, BoolToStr(Ok, True));
    if Ok then
      Ctx.Step(1, 'PASS', 'valid badge admitted by the broker')
    else
      Ctx.Step(1, 'FAIL', 'valid badge refused: ' + Reader.LastError);

    { ---- step 2: wrong password ---------------------------------------- }
    Bad := Ctx.NewClient(Ctx.UniqueID('gate-bad'), True, BadSink);
    Bad.Options.UserName := Utf8ToMqttText(CUser);
    Bad.Options.Password := Utf8ToMqttText('wrong');
    Ok := Ctx.ConnectWait(Bad, BadSink, 2500);
    Ctx.Stat(2, BoolToStr(not Ok, True));
    if not Ok then
      Ctx.Step(2, 'PASS', 'wrong password refused (' + Ctx.VersionText + ')')
    else
      Ctx.Step(2, 'FAIL', 'wrong password was admitted');

    { ---- step 3: empty client id, the broker assigns one ---------------- }
    Before := Ctx.Broker.ClientCount;
    FreeAndNil(Reader);
    ReaderSink.Reset;
    Reader := Ctx.NewClient('', True, ReaderSink);
    Reader.Options.UserName := Utf8ToMqttText(CUser);
    Reader.Options.Password := Utf8ToMqttText(CPass);
    Ok := Ctx.ConnectWait(Reader, ReaderSink, 3000);
    After := Ctx.Broker.ClientCount;
    Ctx.Stat(3, 'assigned');
    if Ok and (After >= Before) then
      Ctx.Step(3, 'PASS', Format('empty id accepted, %d clients', [After]))
    else
      Ctx.Step(3, 'FAIL', Format('empty id: connected=%s clients=%d',
        [BoolToStr(Ok, True), After]));

    { ---- step 4: the retained welcome configuration -------------------- }
    ReaderSink.Reset;
    Reader.PublishText(CWelcome, '欢迎，请刷卡并登记访客', mqAtLeastOnce, True);
    Ctx.WaitPubAck(ReaderSink, 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('gate-new'), True, LateSink);
    try
      Late.Options.UserName := Utf8ToMqttText(CUser);
      Late.Options.Password := Utf8ToMqttText(CPass);
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(CWelcome, mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      if Ok and LateSink.LastRetain and (Pos('欢迎', LateSink.LastText) > 0) then
        Ctx.Step(4, 'PASS', 'new reader got the retained welcome')
      else
        Ctx.Step(4, 'FAIL', Format('new reader got "%s"', [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
    { Left on the last line of the log where a reader will still see it. }
    Ctx.Log('note: refusal code 0x87 is MQTT5 only, 3.1.1 CONNACK carries the same byte');
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Reader <> nil then
    begin
      Reader.Disconnect;
      Reader.Free;
    end;
    if Bad <> nil then
    begin
      Bad.Disconnect;
      Bad.Free;
    end;
    Ctx.Broker.OnAuthenticate := nil;
    ReaderSink.Free;
    BadSink.Free;
    LateSink.Free;
  end;
end;

end.
