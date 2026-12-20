unit _1105_MqttSuiteDemoForm;

{ Demo 1105 - full MQTT feature suite, Lazarus/FPC edition.

  Ported from demos/delphi/_1105_MqttSuiteDemo. The checks are the same ones the
  original Windows runner performed: two protocol versions, QoS 0/1/2, wildcard
  routing, retained delivery, will publishing, offline queue for a persistent
  session, shared subscriptions and unsubscribe. A real broker runs inside the
  process and real TCP clients drive it.

  Port decisions worth knowing:
  * The window is streamed from _1105_MqttSuiteDemoForm.lfm - no control is
    created in code.
  * The original passed the progress sink as an anonymous method. FPC in objfpc
    mode has no closures, so TSuiteLineEvent is a plain object method and the
    worker forwards text to the UI with Z.Core's MainThreadPost (PostM2), which
    is the same queue the other demos drain from Application.OnIdle.
  * The suite thread is freed only after it has really finished (checked in the
    UI timer), so a late post can never touch a destroyed object.
  * Everything written to disk lands next to the .exe and is named after it. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, SyncObjs, DateUtils, StrUtils, Math,
  Forms, Controls, Graphics, StdCtrls, ExtCtrls,
  Z.Core, Z.MQTT.Types, Z.MQTT.Broker, Z.MQTT.Client,
  _1100_Common;

type
  { One line of progress output. A method, not a closure: see the unit header. }
  TSuiteLineEvent = procedure(const S: string) of object;

  { What the worker sends to the UI thread. }
  TSuitePostKind = (spLine, spFinish);

  TSuitePost = class
  public
    Kind: TSuitePostKind;
    Text_: string;
    Passed: Integer;
    Failed: Integer;
  end;

  TFormSuite = class;

  { One client plus the events the suite waits on. }
  TClientProbe = class
  public
    Client: TMqttClient;
    Connected: TEvent;
    GotMessage: TEvent;
    SubAcked: TEvent;
    Msgs: Integer;
    LastTopic: string;
    LastPayload: string;
    LastQoS: Integer;
    LastRetain: Boolean;
    LastSubCodes: TBytes;
    constructor Create(const AVersion: TMqttVersion; const AClientID: string);
    destructor Destroy; override;
    procedure OnConnected(Sender: TObject);
    procedure OnMessage(Sender: TObject; const Topic: string;
      const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
    procedure OnSubAck(Sender: TObject; const PacketID: Word;
      const Codes: TBytes);
    procedure ResetMessage;
  end;

  { Runs the whole suite off the UI thread and pushes lines back safely. }
  TSuiteThread = class(TThread)
  private
    FForm: TFormSuite;
    FText: TStringList;
    FPassed: Integer;
    FFailed: Integer;
    procedure Line(const S: string);
    procedure Finish;
  protected
    procedure Execute; override;
  public
    constructor Create(const AForm: TFormSuite);
    destructor Destroy; override;
    property Text: TStringList read FText;
    property Passed: Integer read FPassed;
    property Failed: Integer read FFailed;
  end;

  TFormSuite = class(TForm)
    { Published: streamed from _1105_MqttSuiteDemoForm.lfm. }
    FHead: TPanel;
    FTitle: TLabel;
    FSubtitle: TLabel;
    FBanner: TLabel;
    FParams: TPanel;
    FBtnRun: TButton;
    FBtnStop: TButton;
    FBtnClear: TButton;
    FLight: TShape;
    FState: TLabel;
    FStats: TPanel;
    FStatCell0: TPanel;
    FStatCell1: TPanel;
    FStatCell2: TPanel;
    FStatCap0: TLabel;
    FStatCap1: TLabel;
    FStatCap2: TLabel;
    FStatVal0: TLabel;
    FStatVal1: TLabel;
    FStatVal2: TLabel;
    FLogPanel: TPanel;
    FLogCaption: TLabel;
    FMemo: TMemo;
    FTimer: TTimer;
    { Event handlers bound from the .lfm; only published methods can be bound. }
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure BtnRunClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure BtnClearClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
  private
    FStatCell: array[0..2] of TPanel;
    FStatCap: array[0..2] of TLabel;
    FStatVal: array[0..2] of TLabel;
    FThread: TSuiteThread;
    FStartTick: TDateTime;
    FClosing: Boolean;
    FShotPath: string;
    FShotDone: Boolean;
    FAutoRun: Boolean;
    { Window size asked for on the command line; applied in OnShow. }
    FWantW: Integer;
    FWantH: Integer;
    { -click:<file> presses run, clear and stop instead of starting the suite
      directly, so the button wiring is exercised the way a user exercises it. }
    FClickPath: string;
    FClickDone: Boolean;
    FLastPassed: Integer;
    FLastFailed: Integer;
    FVerdict: string;
    procedure AppIdle(Sender: TObject; var Done: Boolean);
    procedure RunClickPass(const FileName: string);
    procedure StartSuite;
    procedure StopSuite;
    procedure LayoutStats;
    { Runs on the UI thread; MainThreadPost delivers every queued worker post. }
    procedure HandlePost(Data: Pointer);
    procedure AppendLine(const S: string);
    procedure SuiteFinished(const Passed, Failed: Integer; const FullText: string);
    procedure UpdateState;
    procedure Snapshot(const FileName: string);
    function ResultPath: string;
    { Artifact / command line plumbing, same contract as the other demos. }
    procedure ParseCommandLine;
    function DefaultShotPath: string;
    function RunLogPath: string;
    function DefaultClickPath: string;
    procedure SaveArtifacts;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  FormSuite: TFormSuite;

{ Runs the whole suite against a broker inside this process. Returns True when
  every check passed. Line may be nil. }
function RunMqttSuite(const Line: TSuiteLineEvent;
  out Passed, Failed: Integer): Boolean;

implementation

uses
  Z.MQTT;

{$R *.lfm}

const
  CMaxLog = 4000;

{$IFDEF MSWINDOWS}
  CPlatformTag = 'Windows (FPC/LCL)';
{$ELSE}
  CPlatformTag = 'Unix (FPC/LCL)';
{$ENDIF}

function TextBytes(const S: string): TBytes;
var
  u: UTF8String;
begin
  u := MqttUtf8Encode(S);
  SetLength(Result, Length(u));
  if Length(u) > 0 then
    Move(u[1], Result[0], Length(u));
end;

function BytesText(const B: TBytes): string;
var
  u: UTF8String;
begin
  Result := '';
  if Length(B) = 0 then
    Exit;
  SetLength(u, Length(B));
  Move(B[0], u[1], Length(B));
  Result := MqttUtf8Decode(u);
end;

{ TEvent.WaitFor returns wrSignaled or wrTimeout; anything but a timeout counts
  as "it happened". }
function Ev(E: TEvent; Timeout: Integer): Boolean;
begin
  Result := E.WaitFor(Timeout) <> wrTimeout;
end;

{ TClientProbe }

constructor TClientProbe.Create(const AVersion: TMqttVersion;
  const AClientID: string);
begin
  inherited Create;
  Connected := TEvent.Create(nil, True, False, '');
  GotMessage := TEvent.Create(nil, True, False, '');
  SubAcked := TEvent.Create(nil, True, False, '');
  Client := TMqttClient.Create;
  Client.Options.Version := AVersion;
  Client.Options.ClientID := Utf8ToMqttText(AClientID);
  Client.Options.CleanStart := True;
  Client.Options.KeepAlive := 30;
  Client.LogLevel := mllWarning;
  Client.OnConnected := @OnConnected;
  Client.OnMessage := @OnMessage;
  Client.OnSubAck := @OnSubAck;
  Msgs := 0;
end;

destructor TClientProbe.Destroy;
begin
  Client.Free;
  Connected.Free;
  GotMessage.Free;
  SubAcked.Free;
  inherited Destroy;
end;

procedure TClientProbe.OnConnected(Sender: TObject);
begin
  Connected.SetEvent;
end;

procedure TClientProbe.OnMessage(Sender: TObject; const Topic: string;
  const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
begin
  Inc(Msgs);
  LastTopic := Topic;
  LastPayload := BytesText(Payload);
  LastQoS := Ord(QoS);
  LastRetain := Retain;
  GotMessage.SetEvent;
end;

procedure TClientProbe.OnSubAck(Sender: TObject; const PacketID: Word;
  const Codes: TBytes);
begin
  LastSubCodes := Copy(Codes);
  SubAcked.SetEvent;
end;

procedure TClientProbe.ResetMessage;
begin
  GotMessage.ResetEvent;
  Msgs := 0;
end;

{ The suite itself: identical checks to the original runner, only the platform
  line changed because this build is a Lazarus/FPC binary. }

function RunMqttSuite(const Line: TSuiteLineEvent;
  out Passed, Failed: Integer): Boolean;
var
  Broker: TMqttBroker;
  A, B, C, D, E, F, G, H, I, J: TClientProbe;
  Err: string;
  Port: Word;
  StartTick: UInt64;
  k: Integer;

  procedure Say(const S: string);
  begin
    if Assigned(Line) then
      Line(S);
  end;

  procedure Check(const Cond: Boolean; const Name: string);
  begin
    if Cond then
    begin
      Inc(Passed);
      Say('PASS  ' + Name);
    end
    else
    begin
      Inc(Failed);
      Say('FAIL  ' + Name);
    end;
  end;

begin
  Passed := 0;
  Failed := 0;
  Say('Z.MQTT ' + MqttLibraryVersion);
  Say('platform: ' + CPlatformTag);
  Check(MqttLibraryVersion <> '', 'library version reported');

  Broker := TMqttBroker.Create;
  try
    Broker.LogLevel := mllWarning;
    if not Broker.Start('127.0.0.1', 0, Err) then
    begin
      Say('broker start failed: ' + Err);
      Check(False, 'broker bound to a port');
      Result := False;
      Exit;
    end;
    Port := Broker.Port;
    Say('broker on 127.0.0.1:' + IntToStr(Port));
    Say('transport: ' + Broker.TransportBackend + ' (' + Broker.TransportDetail +
      ') err=' + Broker.TransportError);
    Check(Port <> 0, 'broker bound to a port');

    A := TClientProbe.Create(mvMqtt5, 'suite-a');
    B := TClientProbe.Create(mvMqtt5, 'suite-b');
    C := TClientProbe.Create(mvMqtt5, 'suite-c');
    try
      A.Client.Connect('127.0.0.1', Port);
      Check(Ev(A.Connected, 5000) and A.Client.Connected,
        'client A connected over TCP');
      B.Client.Connect('127.0.0.1', Port);
      Check(Ev(B.Connected, 5000) and B.Client.Connected,
        'client B connected over TCP');

      B.Client.Subscribe('test/+', mqAtLeastOnce);
      Check(Ev(B.SubAcked, 5000), 'SUBACK received');
      Check((Length(B.LastSubCodes) = 1) and (B.LastSubCodes[0] = 1),
        'QoS 1 granted');

      B.ResetMessage;
      A.Client.PublishText('test/a', 'hello', mqAtLeastOnce, False);
      Check(Ev(B.GotMessage, 5000), 'QoS1 message delivered');
      Check((B.LastTopic = 'test/a') and (B.LastPayload = 'hello') and
        (B.LastQoS = 1), 'QoS1 payload intact');

      A.Client.PublishText('test/r', 'kept', mqAtMostOnce, True);
      Sleep(150);
      C.Client.Connect('127.0.0.1', Port);
      Check(Ev(C.Connected, 5000), 'late subscriber connected');
      C.ResetMessage;
      C.Client.Subscribe('test/#', mqAtMostOnce);
      Check(Ev(C.GotMessage, 5000), 'retained message replayed');
      Check((C.LastTopic = 'test/r') and (C.LastPayload = 'kept') and
        C.LastRetain, 'retained flag and payload');
      C.Client.Unsubscribe('test/#');

      B.Client.Subscribe('q2/#', mqExactlyOnce);
      Sleep(150);
      B.ResetMessage;
      A.Client.PublishText('q2/x', 'exactly', mqExactlyOnce, False);
      Check(Ev(B.GotMessage, 5000), 'QoS2 message delivered');
      Sleep(250);
      Check(B.Msgs = 1, 'QoS2 delivered exactly once');

      B.Client.Unsubscribe('test/+');
      Sleep(200);
      B.ResetMessage;
      A.Client.PublishText('test/a', 'after-unsub', mqAtLeastOnce, False);
      Sleep(400);
      Check(B.Msgs = 0, 'no delivery after unsubscribe');

      E := TClientProbe.Create(mvMqtt5, 'suite-e');
      D := TClientProbe.Create(mvMqtt5, 'suite-d');
      try
        E.Client.Connect('127.0.0.1', Port);
        Check(Ev(E.Connected, 5000), 'will watcher connected');
        E.Client.Subscribe('will/#', mqAtLeastOnce);
        Sleep(150);
        E.ResetMessage;
        D.Client.Options.Will.Topic := Utf8ToMqttText('will/x');
        D.Client.Options.Will.Payload := TextBytes('gone');
        D.Client.Options.Will.QoS := mqAtLeastOnce;
        D.Client.Connect('127.0.0.1', Port);
        Check(Ev(D.Connected, 5000), 'will owner connected');
        Sleep(150);
        { AbortConnection closes the socket without DISCONNECT, which is exactly
          the case the broker has to answer with the will message. }
        D.Client.AbortConnection;
        Check(Ev(E.GotMessage, 5000), 'will published on abnormal close');
        Check((E.LastTopic = 'will/x') and (E.LastPayload = 'gone'),
          'will payload');
      finally
        D.Free;
        E.Free;
      end;

      F := TClientProbe.Create(mvMqtt5, 'suite-f');
      try
        F.Client.Options.CleanStart := False;
        F.Client.Options.SessionExpiryInterval := 120;
        F.Client.Connect('127.0.0.1', Port);
        Check(Ev(F.Connected, 5000), 'persistent session connected');
        F.Client.Subscribe('off/#', mqAtLeastOnce);
        Sleep(200);
        F.Client.Disconnect;
        Sleep(300);
        A.Client.PublishText('off/1', 'queued', mqAtLeastOnce, False);
        Sleep(250);
        F.ResetMessage;
        F.Client.Connect('127.0.0.1', Port);
        Check(Ev(F.Connected, 5000), 'persistent session resumed');
        Check(Ev(F.GotMessage, 5000), 'offline message delivered on resume');
        Check((F.LastTopic = 'off/1') and (F.LastPayload = 'queued'),
          'offline payload');
      finally
        F.Free;
      end;

      G := TClientProbe.Create(mvMqtt5, 'suite-g');
      H := TClientProbe.Create(mvMqtt5, 'suite-h');
      try
        G.Client.Connect('127.0.0.1', Port);
        H.Client.Connect('127.0.0.1', Port);
        Check(Ev(G.Connected, 5000) and Ev(H.Connected, 5000),
          'shared group connected');
        G.Client.Subscribe('$share/grp/sh/#', mqAtMostOnce);
        H.Client.Subscribe('$share/grp/sh/#', mqAtMostOnce);
        Sleep(250);
        G.ResetMessage;
        H.ResetMessage;
        for k := 1 to 4 do
          A.Client.PublishText('sh/' + IntToStr(k), 'm', mqAtMostOnce, False);
        StartTick := MqttTickMs;
        while (MqttTickMs - StartTick < 4000) and ((G.Msgs + H.Msgs) < 4) do
          Sleep(50);
        Check(G.Msgs + H.Msgs = 4, 'shared group saw every message once');
        Check((G.Msgs > 0) and (H.Msgs > 0), 'shared group balanced load');
      finally
        G.Free;
        H.Free;
      end;

      I := TClientProbe.Create(mvMqtt311, 'suite-i');
      try
        I.Client.Connect('127.0.0.1', Port);
        Check(Ev(I.Connected, 5000), 'MQTT 3.1.1 client connected');
        I.Client.Subscribe('v3/#', mqAtLeastOnce);
        Sleep(200);
        I.ResetMessage;
        A.Client.PublishText('v3/x', 'legacy', mqAtMostOnce, False);
        Check(Ev(I.GotMessage, 5000), 'v3.1.1 client received message');
        Check(I.LastPayload = 'legacy', 'v3.1.1 payload');
      finally
        I.Free;
      end;

      Check(Broker.ClientCount >= 1, 'broker reports live clients');

      { MQTT 3.1 (MQIsdp/3) is the oldest client the broker still accepts; the
        name and level bytes differ from 3.1.1, so it gets its own probe. }
      J := TClientProbe.Create(mvMqtt31, 'suite-j');
      try
        J.Client.Connect('127.0.0.1', Port);
        Check(Ev(J.Connected, 5000), 'MQTT 3.1 (MQIsdp) client connected');
        J.Client.Subscribe('v31/#', mqAtLeastOnce);
        Sleep(200);
        J.ResetMessage;
        A.Client.PublishText('v31/x', 'oldest', mqAtMostOnce, False);
        Check(Ev(J.GotMessage, 5000), 'v3.1 client received message');
        Check(J.LastPayload = 'oldest', 'v3.1 payload');
      finally
        J.Free;
      end;
    finally
      A.Free;
      B.Free;
      C.Free;
    end;

    Sleep(300);
    Say('transport-final: ' + Broker.TransportBackend + ' err=' +
      Broker.TransportError);
    Broker.Stop;
    Check(Broker.ClientCount = 0, 'clients removed after broker stop');
  finally
    Broker.Free;
  end;

  Result := Failed = 0;
end;

{ TSuiteThread }

constructor TSuiteThread.Create(const AForm: TFormSuite);
begin
  FForm := AForm;
  FText := TStringList.Create;
  FreeOnTerminate := False;
  inherited Create(True);
end;

destructor TSuiteThread.Destroy;
begin
  FText.Free;
  inherited Destroy;
end;

procedure TSuiteThread.Line(const S: string);
var
  P: TSuitePost;
begin
  FText.Add(S);
  { Queue, never touch the UI from this thread. PostM2 hands one heap object to
    the main thread, which frees it after HandlePost returns. }
  P := TSuitePost.Create;
  P.Kind := spLine;
  P.Text_ := S;
  MainThreadPost.PostM2(P, @FForm.HandlePost);
end;

procedure TSuiteThread.Finish;
var
  P: TSuitePost;
begin
  P := TSuitePost.Create;
  P.Kind := spFinish;
  P.Text_ := FText.Text;
  P.Passed := FPassed;
  P.Failed := FFailed;
  MainThreadPost.PostM2(P, @FForm.HandlePost);
end;

procedure TSuiteThread.Execute;
var
  { Local names must differ from the Passed/Failed properties above. }
  P, F: Integer;
  Ok: Boolean;
begin
  try
    Ok := RunMqttSuite(@Line, P, F);
    FPassed := P;
    FFailed := F;
    if Ok then
      Line(Format('passed=%d failed=%d  ALL PASS', [P, F]))
    else
      Line(Format('passed=%d failed=%d  HAS FAILURES', [P, F]));
  except
    on E: Exception do
    begin
      Line('suite crashed: ' + E.ClassName + ': ' + E.Message);
      Inc(FFailed);
    end;
  end;
  Finish;
end;

{ TFormSuite }

constructor TFormSuite.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FStatCell[0] := FStatCell0;
  FStatCell[1] := FStatCell1;
  FStatCell[2] := FStatCell2;
  FStatCap[0] := FStatCap0;
  FStatCap[1] := FStatCap1;
  FStatCap[2] := FStatCap2;
  FStatVal[0] := FStatVal0;
  FStatVal[1] := FStatVal1;
  FStatVal[2] := FStatVal2;
  FStartTick := Now;
  ParseCommandLine;
  UpdateState;
  // MainThreadPost delivers worker posts from the idle handler.
  Application.OnIdle := @AppIdle;
end;

destructor TFormSuite.Destroy;
begin
  FClosing := True;
  Application.OnIdle := nil;
  if FTimer <> nil then
    FTimer.Enabled := False;
  if FThread <> nil then
  begin
    FThread.Terminate;
    FThread.WaitFor;
    FreeAndNil(FThread);
  end;
  inherited Destroy;
end;

procedure TFormSuite.AppIdle(Sender: TObject; var Done: Boolean);
begin
  { One idle event must drain the whole queue. A single Progress call moves one
    posted item, so a 33 check run ended with an empty output pane while the
    result file was complete - the worker had posted every line, the UI had
    only read the last few. }
  while MainThreadProgress.Progress > 0 do
    ;
  Done := False;
end;

procedure TFormSuite.LayoutStats;
var
  i, W, Base, Extra, x: Integer;
begin
  if (FStats = nil) or (FStatCell[0] = nil) then
    Exit;
  W := FStats.ClientWidth;
  if W < 90 then
    Exit;
  Base := W div 3;
  Extra := W - Base * 3;
  x := 0;
  for i := 0 to 2 do
  begin
    FStatCell[i].Left := x;
    FStatCell[i].Top := 0;
    FStatCell[i].Width := Base + Ord(i = 2) * Extra;
    FStatCell[i].Height := FStats.ClientHeight;
    Inc(x, FStatCell[i].Width);
  end;
end;

procedure TFormSuite.FormResize(Sender: TObject);
begin
  LayoutStats;
end;

function TFormSuite.DefaultShotPath: string;
begin
  Result := ExeSideFile('_screen.png');
end;

function TFormSuite.RunLogPath: string;
begin
  Result := ExeSideFile('_run.log');
end;

function TFormSuite.DefaultClickPath: string;
begin
  Result := ExeSideFile('_click.txt');
end;

function TFormSuite.ResultPath: string;
begin
  Result := ExeSideFile('_result.txt');
end;

procedure TFormSuite.ParseCommandLine;
var
  i, Sep, W, H: Integer;
  P, S: string;
begin
  for i := 1 to ParamCount do
  begin
    P := ParamStr(i);
    if StartsText('-shot', P) then
    begin
      if (Length(P) > 5) and (P[6] = ':') then
        FShotPath := Copy(P, 7, MaxInt)
      else
        FShotPath := DefaultShotPath;
      FStartTick := Now;
      FAutoRun := True;
    end
    else if StartsText('-run', P) then
      FAutoRun := True
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := DefaultClickPath
    else if StartsText('-size:', P) then
    begin
      S := LowerCase(Copy(P, Length('-size:') + 1, MaxInt));
      Sep := Pos('x', S);
      if Sep > 1 then
        try
          W := StrToInt(Copy(S, 1, Sep - 1));
          H := StrToInt(Copy(S, Sep + 1, MaxInt));
          if (W >= 320) and (H >= 240) then
          begin
            FWantW := W;
            FWantH := H;
          end;
        except
          { A malformed -size is ignored on purpose: the .lfm size still wins. }
        end;
    end;
  end;
end;

procedure TFormSuite.FormShow(Sender: TObject);
begin
  { -size has to be applied once the handle exists; setting ClientWidth in the
    constructor makes LCL open the window at desktop size instead. }
  if (FWantW > 0) and (FWantH > 0) then
  begin
    if FWantW < Constraints.MinWidth then
      Constraints.MinWidth := FWantW;
    if FWantH < Constraints.MinHeight then
      Constraints.MinHeight := FWantH;
    ClientWidth := FWantW;
    ClientHeight := FWantH;
  end;
  LayoutStats;
  if FAutoRun then
  begin
    FAutoRun := False;
    StartSuite;
  end;
end;

procedure TFormSuite.StartSuite;
begin
  if FThread <> nil then
  begin
    AppendLine('suite already running');
    Exit;
  end;
  FMemo.Clear;
  FLastPassed := 0;
  FLastFailed := 0;
  FVerdict := '';
  FBanner.Caption := '运行中…';
  FBanner.Font.Color := $00D08000;
  FStartTick := Now;
  FLight.Brush.Color := $00D08000;
  FState.Caption := '运行中';
  FState.Font.Color := $00D08000;
  FBtnRun.Enabled := False;
  FBtnStop.Enabled := True;
  UpdateState;
  AppendLine('--- suite start ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) +
    ' ---');

  FThread := TSuiteThread.Create(Self);
  FThread.Start;
end;

procedure TFormSuite.StopSuite;
begin
  if FThread = nil then
    Exit;
  { The suite is a sequence of blocking waits; terminating it is the only way
    to abandon a run, and the result file is left to the interrupted state. }
  FThread.Terminate;
  FThread.WaitFor;
  FreeAndNil(FThread);
  AppendLine('--- suite stopped by user ---');
  FBanner.Caption := '已中止';
  FBanner.Font.Color := $00606060;
  FLight.Brush.Color := $00BDBDBD;
  FState.Caption := '空闲';
  FState.Font.Color := $00606060;
  FBtnRun.Enabled := True;
  FBtnStop.Enabled := False;
  UpdateState;
end;

procedure TFormSuite.HandlePost(Data: Pointer);
var
  P: TSuitePost;
begin
  P := TSuitePost(Data);
  if P = nil then
    Exit;
  try
    case P.Kind of
      spLine: AppendLine(P.Text_);
      spFinish: SuiteFinished(P.Passed, P.Failed, P.Text_);
    end;
  finally
    P.Free;
  end;
end;

procedure TFormSuite.AppendLine(const S: string);
begin
  if (FMemo = nil) or FClosing then
    Exit;
  FMemo.Lines.Add(S);
  while FMemo.Lines.Count > CMaxLog do
    FMemo.Lines.Delete(0);
end;

procedure TFormSuite.SuiteFinished(const Passed, Failed: Integer;
  const FullText: string);
var
  L: TStringList;
begin
  if FClosing then
    Exit;
  FLastPassed := Passed;
  FLastFailed := Failed;
  if Failed = 0 then
  begin
    FVerdict := 'PASS';
    FBanner.Caption := Format('PASS  %d/%d', [Passed, Passed + Failed]);
    FBanner.Font.Color := $0040A040;
    FLight.Brush.Color := $0040A040;
  end
  else
  begin
    FVerdict := 'FAIL';
    FBanner.Caption := Format('FAIL  %d/%d 失败 %d',
      [Passed, Passed + Failed, Failed]);
    FBanner.Font.Color := $002828C8;
    FLight.Brush.Color := $002828C8;
  end;
  FState.Caption := '已完成';
  FState.Font.Color := $00606060;
  { The worker object is released by the timer once Execute really returned; a
    free here would race the thread that just posted this message. }
  FBtnRun.Enabled := True;
  FBtnStop.Enabled := False;
  UpdateState;
  // Park the caret at the top so the reader starts at the version/transport
  // lines rather than at the tail of a finished run.
  FMemo.SelStart := 0;
  FMemo.SelLength := 0;

  L := TStringList.Create;
  try
    L.Text := FullText;
    L.Insert(0, 'verdict  : ' + FVerdict);
    L.Insert(1, 'passed   : ' + IntToStr(Passed));
    L.Insert(2, 'failed   : ' + IntToStr(Failed));
    L.Insert(3, 'platform : FPC / LCL');
    L.Insert(4, 'finished : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    SaveTextFile(L, ResultPath);
  finally
    L.Free;
  end;

  if FShotPath <> '' then
  begin
    FShotDone := True;
    // Give the window one paint cycle to show the final banner.
    Application.ProcessMessages;
    Snapshot(FShotPath);
    Close;
  end;
end;

procedure TFormSuite.UpdateState;
var
  Elapsed: Double;
begin
  if FStatVal[0] = nil then
    Exit;
  FStatVal[0].Caption := IntToStr(FLastPassed);
  FStatVal[1].Caption := IntToStr(FLastFailed);
  Elapsed := MilliSecondsBetween(FStartTick, Now) / 1000;
  if Elapsed < 0 then
    Elapsed := 0;
  FStatVal[2].Caption := Format('%.1f s', [Elapsed]);
end;

{ Clicks run, then clear, then stop, and waits for the verdict the worker posts
  back to the banner. The verdict is the same text a person reads. }
procedure TFormSuite.RunClickPass(const FileName: string);
var
  SL: TStringList;
  Pass, Fail: Integer;
  T0: TDateTime;

  procedure Check(const Name, Detail: string; const OK: Boolean);
  var
    Verdict: string;
  begin
    if OK then
    begin
      Inc(Pass);
      Verdict := 'PASS';
    end
    else
    begin
      Inc(Fail);
      Verdict := 'FAIL';
    end;
    SL.Add(Format('  [%s] %s  %s', [Verdict, Name, Detail]));
  end;

begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('=== ' + ExeBaseName + ' / button pass ===');
    SL.Add(Format('wiring: run=%s stop=%s clear=%s',
      [BoolToStr(FBtnRun.Enabled, True), BoolToStr(FBtnStop.Enabled, True),
       BoolToStr(FBtnClear.Enabled, True)]));

    FBtnRun.Click;
    PumpMessages(300);
    Check('run button starts the suite',
      Format('state="%s" stop=%s',
        [FState.Caption, BoolToStr(FBtnStop.Enabled, True)]),
      (FThread <> nil) and FBtnStop.Enabled);

    { The suite is a chain of protocol waits; wait for the verdict, not a
      clock. }
    T0 := Now;
    while (FVerdict = '') and (MilliSecondsBetween(T0, Now) < 120000) do
      PumpMessages(250);
    Check('suite finishes with a verdict',
      Format('verdict=%s banner="%s" passed=%d failed=%d',
        [FVerdict, FBanner.Caption, FLastPassed, FLastFailed]),
      (FVerdict = 'PASS') and (FLastFailed = 0) and (FLastPassed > 0));
    Check('run button is enabled again after the verdict', 'run=' +
      BoolToStr(FBtnRun.Enabled, True), FBtnRun.Enabled);

    FBtnClear.Click;
    PumpMessages(200);
    Check('clear button empties the log',
      Format('lines=%d', [FMemo.Lines.Count]), FMemo.Lines.Count = 0);

    FBtnStop.Click;
    PumpMessages(200);
    Check('stop button is harmless when idle',
      Format('state="%s" run=%s',
        [FState.Caption, BoolToStr(FBtnRun.Enabled, True)]), FBtnRun.Enabled);

    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormSuite.TimerTick(Sender: TObject);
begin
  if FClosing then
    Exit;

  if (not FClickDone) and (FClickPath <> '') and
     (MilliSecondsBetween(FStartTick, Now) >= 1200) then
  begin
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

  // Reap a finished worker once its last post has been handled.
  if (FThread <> nil) and FThread.Finished and (FVerdict <> '') then
    FreeAndNil(FThread);

  UpdateState;
end;

procedure TFormSuite.BtnRunClick(Sender: TObject);
begin
  StartSuite;
end;

procedure TFormSuite.BtnStopClick(Sender: TObject);
begin
  StopSuite;
end;

procedure TFormSuite.BtnClearClick(Sender: TObject);
begin
  FMemo.Clear;
end;

procedure TFormSuite.Snapshot(const FileName: string);
begin
  SnapshotForm(Self, FileName);
end;

{ Writes "<exe>_run.log": verdict, counters and the whole suite output. }
procedure TFormSuite.SaveArtifacts;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ExeBaseName);
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    L.Add('verdict    : ' + FVerdict);
    L.Add('passed     : ' + IntToStr(FLastPassed));
    L.Add('failed     : ' + IntToStr(FLastFailed));
    L.Add('--- suite output ---');
    L.AddStrings(FMemo.Lines);
    SaveTextFile(L, RunLogPath);
  finally
    L.Free;
  end;

  { The click pass clears the panes before it closes, so a close-time picture
    would show an empty window. Only a plain run or -shot owns this file. }
  if (FShotPath = '') and (FClickPath = '') then
    Snapshot(DefaultShotPath);
end;

procedure TFormSuite.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FClosing then
    Exit;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  SaveArtifacts;
end;

end.
