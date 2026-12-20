unit _1105_MqttSuiteDemoForm;

{ Demo 1105 - full MQTT feature suite, interactive VCL edition.

  History: this demo used to be an Android-only FMX runner (logcat + adb + the
  app documents folder). It could not run on this machine at all, so the theme
  was rebuilt as a normal Windows window: the same feature checks, driven by the
  person in front of the screen.

  What the window does:
    - starts a real broker on 127.0.0.1 (ephemeral port) inside the process
    - a worker thread drives real TCP clients through it: both protocol
      versions, QoS 0/1/2, wildcard routing, retained delivery, will
      publishing, offline queue for a persistent session, shared subscriptions
      and unsubscribe
    - every check appends one PASS/FAIL line, the banner shows the verdict and
      the same text is also written to <exe>_result.txt

  Switches (all optional):
    -shot / -shot:<file>  run the suite, save a PNG and exit
    -size:<W>x<H>         open with that client size
    -run                  start the suite immediately
    -click / -click:<file> press run, clear and stop, write the result
  Closing the window writes <exe>_run.log next to the .exe. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Winapi.Windows, Winapi.Messages,
  System.SysUtils, System.Classes, System.SyncObjs, System.DateUtils,
  System.StrUtils, System.Math, System.IOUtils, System.Generics.Collections,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.Imaging.pngimage,
  Z.MQTT.Types, Z.MQTT.Broker, Z.MQTT.Client;

type
  { One line of progress output. The worker passes a collector, the UI queues
    the text into the memo. }
  TMqttSuiteLine = reference to procedure(const S: string);

  TFormSuite = class;

  /// One client plus the events the suite waits on.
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
    procedure OnSubAck(Sender: TObject; const PacketID: Word; const Codes: TBytes);
    procedure ResetMessage;
  end;

  /// Runs the whole suite off the UI thread and pushes lines back safely.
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
    { Published: streamed from _1105_MqttSuiteDemoForm.dfm. }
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
    FStats: TGridPanel;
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
    { Event handlers bound from the .dfm; only published methods can be bound. }
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormShow(Sender: TObject);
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
    /// -click:<file> presses run, clear and stop instead of starting the suite
    /// directly, so the button wiring is exercised the way a user exercises it.
    FClickPath: string;
    FClickDone: Boolean;
    FLastPassed: Integer;
    FLastFailed: Integer;
    FVerdict: string;
    procedure Pump(const Ms: Integer);
    procedure RunClickPass(const FileName: string);
    function DefaultClickPath: string;
    procedure StartSuite;
    procedure StopSuite;
    /// Called on the UI thread by the worker only, never directly.
    procedure AppendLine(const S: string);
    procedure SuiteFinished(const Passed, Failed: Integer; const FullText: string);
    procedure UpdateState;
    procedure Snapshot(const FileName: string);
    function ResultPath: string;
    { Artifact / command line plumbing, same contract as the other demos. }
    procedure ParseCommandLine;
    function ExeBaseName: string;
    function DefaultShotPath: string;
    function RunLogPath: string;
    procedure SaveArtifacts;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    /// Starts the suite unless one is already running; used by -run and -shot.
    procedure AutoStart;
    property Verdict: string read FVerdict;
  end;

var
  FormSuite: TFormSuite;

{ Runs the whole suite against a broker inside this process. Returns True when
  every check passed. Line may be nil. }
function RunMqttSuite(const Line: TMqttSuiteLine; out Passed, Failed: Integer): Boolean;

implementation

uses
  Z.MQTT;

{$R *.dfm}

const
  CMaxLog = 4000;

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

function Ev(E: TEvent; Timeout: Integer): Boolean;
begin
  Result := E.WaitFor(Timeout) <> wrTimeout;
end;

{ TClientProbe }

constructor TClientProbe.Create(const AVersion: TMqttVersion; const AClientID: string);
begin
  inherited Create;
  Connected := TEvent.Create(nil, True, False, '');
  GotMessage := TEvent.Create(nil, True, False, '');
  SubAcked := TEvent.Create(nil, True, False, '');
  Client := TMqttClient.Create;
  Client.Options.Version := AVersion;
  Client.Options.ClientID := AClientID;
  Client.Options.CleanStart := True;
  Client.Options.KeepAlive := 30;
  Client.LogLevel := mllWarning;
  Client.OnConnected := OnConnected;
  Client.OnMessage := OnMessage;
  Client.OnSubAck := OnSubAck;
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

{ The suite itself: identical checks to the old Android runner, only the
  platform line changed because this build is a Windows binary. }

function RunMqttSuite(const Line: TMqttSuiteLine; out Passed, Failed: Integer): Boolean;
var
  Broker: TMqttBroker;
  A, B, C, D, E, F, G, H, I, J: TClientProbe;
  Err: string;
  Port: Word;
  StartTick: UInt64;
  k: Integer;

  procedure Check(const Cond: Boolean; const Name: string);
  begin
    if Cond then
    begin
      Inc(Passed);
      Line('PASS  ' + Name);
    end
    else
    begin
      Inc(Failed);
      Line('FAIL  ' + Name);
    end;
  end;

begin
  Passed := 0;
  Failed := 0;
  Line('Z.MQTT ' + MqttLibraryVersion);
  Line('platform: Windows ' + TOSVersion.ToString);
  Check(MqttLibraryVersion <> '', 'library version reported');

  Broker := TMqttBroker.Create;
  try
    Broker.LogLevel := mllWarning;
    if not Broker.Start('127.0.0.1', 0, Err) then
    begin
      Line('broker start failed: ' + Err);
      Check(False, 'broker bound to a port');
      Result := False;
      Exit;
    end;
    Port := Broker.Port;
    Line('broker on 127.0.0.1:' + IntToStr(Port));
    Line('transport: ' + Broker.TransportBackend + ' (' + Broker.TransportDetail +
      ') err=' + Broker.TransportError);
    Check(Port <> 0, 'broker bound to a port');

    A := TClientProbe.Create(mvMqtt5, 'suite-a');
    B := TClientProbe.Create(mvMqtt5, 'suite-b');
    C := TClientProbe.Create(mvMqtt5, 'suite-c');
    try
      A.Client.Connect('127.0.0.1', Port);
      Check(Ev(A.Connected, 5000) and A.Client.Connected, 'client A connected over TCP');
      B.Client.Connect('127.0.0.1', Port);
      Check(Ev(B.Connected, 5000) and B.Client.Connected, 'client B connected over TCP');

      B.Client.Subscribe('test/+', mqAtLeastOnce);
      Check(Ev(B.SubAcked, 5000), 'SUBACK received');
      Check((Length(B.LastSubCodes) = 1) and (B.LastSubCodes[0] = 1), 'QoS 1 granted');

      B.ResetMessage;
      A.Client.PublishText('test/a', 'hello', mqAtLeastOnce, False);
      Check(Ev(B.GotMessage, 5000), 'QoS1 message delivered');
      Check((B.LastTopic = 'test/a') and (B.LastPayload = 'hello') and (B.LastQoS = 1),
        'QoS1 payload intact');

      A.Client.PublishText('test/r', 'kept', mqAtMostOnce, True);
      Sleep(150);
      C.Client.Connect('127.0.0.1', Port);
      Check(Ev(C.Connected, 5000), 'late subscriber connected');
      C.ResetMessage;
      C.Client.Subscribe('test/#', mqAtMostOnce);
      Check(Ev(C.GotMessage, 5000), 'retained message replayed');
      Check((C.LastTopic = 'test/r') and (C.LastPayload = 'kept') and C.LastRetain,
        'retained flag and payload');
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
        D.Client.Options.Will.Topic := 'will/x';
        D.Client.Options.Will.Payload := TextBytes('gone');
        D.Client.Options.Will.QoS := mqAtLeastOnce;
        D.Client.Connect('127.0.0.1', Port);
        Check(Ev(D.Connected, 5000), 'will owner connected');
        Sleep(150);
        // AbortConnection closes the socket without DISCONNECT, which is exactly
        // the case the broker has to answer with the will message.
        D.Client.AbortConnection;
        Check(Ev(E.GotMessage, 5000), 'will published on abnormal close');
        Check((E.LastTopic = 'will/x') and (E.LastPayload = 'gone'), 'will payload');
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
        Check((F.LastTopic = 'off/1') and (F.LastPayload = 'queued'), 'offline payload');
      finally
        F.Free;
      end;

      G := TClientProbe.Create(mvMqtt5, 'suite-g');
      H := TClientProbe.Create(mvMqtt5, 'suite-h');
      try
        G.Client.Connect('127.0.0.1', Port);
        H.Client.Connect('127.0.0.1', Port);
        Check(Ev(G.Connected, 5000) and Ev(H.Connected, 5000), 'shared group connected');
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

      // MQTT 3.1 (MQIsdp/3) is the oldest client the broker still accepts; the
      // name and level bytes differ from 3.1.1, so it gets its own probe.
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
    Line('transport-final: ' + Broker.TransportBackend + ' err=' + Broker.TransportError);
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
begin
  FText.Add(S);
  // Queue, never touch the VCL from this thread.
  TThread.Queue(nil,
    procedure
    begin
      FForm.AppendLine(S);
    end);
end;

procedure TSuiteThread.Finish;
var
  Passed, Failed: Integer;
  Full: string;
begin
  Passed := FPassed;
  Failed := FFailed;
  Full := FText.Text;
  TThread.Queue(nil,
    procedure
    begin
      FForm.SuiteFinished(Passed, Failed, Full);
    end);
end;

procedure TSuiteThread.Execute;
var
  Passed, Failed: Integer;
  Ok: Boolean;
begin
  try
    Ok := RunMqttSuite(
      procedure(const S: string)
      begin
        Line(S);
      end, Passed, Failed);
    FPassed := Passed;
    FFailed := Failed;
    if Ok then
      Line(Format('passed=%d failed=%d  ALL PASS', [Passed, Failed]))
    else
      Line(Format('passed=%d failed=%d  HAS FAILURES', [Passed, Failed]));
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
  ParseCommandLine;
  UpdateState;
end;

destructor TFormSuite.Destroy;
begin
  FClosing := True;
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

function TFormSuite.ExeBaseName: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
end;

function TFormSuite.DefaultShotPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_screen.png';
end;

function TFormSuite.RunLogPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_run.log';
end;

function TFormSuite.DefaultClickPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_click.txt';
end;

function TFormSuite.ResultPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_result.txt';
end;

procedure TFormSuite.ParseCommandLine;
var
  i, Sep, W, H: Integer;
  P, S: string;
begin
  FStartTick := Now;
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
            if W < Constraints.MinWidth then
              Constraints.MinWidth := W;
            if H < Constraints.MinHeight then
              Constraints.MinHeight := H;
            ClientWidth := W;
            ClientHeight := H;
          end;
        except
          // A malformed -size is ignored on purpose: the .dfm size still wins.
        end;
    end;
  end;
end;

procedure TFormSuite.FormShow(Sender: TObject);
begin
  if FAutoRun then
  begin
    FAutoRun := False;
    StartSuite;
  end;
end;

procedure TFormSuite.AutoStart;
begin
  StartSuite;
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
  AppendLine('--- suite start ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' ---');

  FThread := TSuiteThread.Create(Self);
  FThread.Start;
end;

procedure TFormSuite.StopSuite;
begin
  if FThread = nil then
    Exit;
  // The suite is a sequence of blocking waits; terminating it is the only way
  // to abandon a run, and the result file is left to the interrupted state.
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
    FBanner.Caption := Format('FAIL  %d/%d 失败 %d', [Passed, Passed + Failed, Failed]);
    FBanner.Font.Color := $002828C8;
    FLight.Brush.Color := $002828C8;
  end;
  FState.Caption := '已完成';
  FState.Font.Color := $00606060;
  if FThread <> nil then
  begin
    // The worker has queued its last line before this one, so it is safe to
    // drop it here and let the UI own the rest.
    FreeAndNil(FThread);
  end;
  FBtnRun.Enabled := True;
  FBtnStop.Enabled := False;
  UpdateState;

  L := TStringList.Create;
  try
    L.Text := FullText;
    L.Insert(0, 'verdict  : ' + FVerdict);
    L.Insert(1, 'passed   : ' + IntToStr(Passed));
    L.Insert(2, 'failed   : ' + IntToStr(Failed));
    L.Insert(3, 'platform : Windows');
    L.Insert(4, 'finished : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.SaveToFile(ResultPath, TEncoding.UTF8);
  finally
    L.Free;
  end;

  if not FShotPath.IsEmpty then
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

procedure TFormSuite.Pump(const Ms: Integer);
var
  T0: TDateTime;
begin
  T0 := Now;
  while MilliSecondsBetween(T0, Now) < Ms do
  begin
    Sleep(20);
    Application.ProcessMessages;
  end;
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
    Pump(300);
    Check('run button starts the suite',
      Format('state="%s" stop=%s', [FState.Caption, BoolToStr(FBtnStop.Enabled, True)]),
      (FThread <> nil) and FBtnStop.Enabled);

    // The suite is a chain of protocol waits; wait for the verdict, not a clock.
    T0 := Now;
    while (FVerdict = '') and (MilliSecondsBetween(T0, Now) < 120000) do
      Pump(250);
    Check('suite finishes with a verdict',
      Format('verdict=%s banner="%s" passed=%d failed=%d',
        [FVerdict, FBanner.Caption, FLastPassed, FLastFailed]),
      (FVerdict = 'PASS') and (FLastFailed = 0) and (FLastPassed > 0));
    Check('run button is enabled again after the verdict', 'run=' +
      BoolToStr(FBtnRun.Enabled, True), FBtnRun.Enabled);

    FBtnClear.Click;
    Pump(200);
    Check('clear button empties the log',
      Format('lines=%d', [FMemo.Lines.Count]), FMemo.Lines.Count = 0);

    FBtnStop.Click;
    Pump(200);
    Check('stop button is harmless when idle',
      Format('state="%s" run=%s', [FState.Caption, BoolToStr(FBtnRun.Enabled, True)]),
      FBtnRun.Enabled);

    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SL.SaveToFile(FileName, TEncoding.UTF8);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormSuite.TimerTick(Sender: TObject);
begin
  if FClosing then
    Exit;

  if (not FClickDone) and (not FClickPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 1200) then
  begin
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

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
var
  Bmp: TBitmap;
  Png: TPngImage;
begin
  Bmp := TBitmap.Create;
  Png := TPngImage.Create;
  try
    // Paint the live window, then store PNG: a raw BMP of this size is ~3 MB.
    Bmp.PixelFormat := pf24bit;
    Bmp.Width := ClientWidth;
    Bmp.Height := ClientHeight;
    PaintTo(Bmp.Canvas, 0, 0);
    Png.Assign(Bmp);
    ForceDirectories(ExtractFileDir(FileName));
    Png.SaveToFile(FileName);
  finally
    Png.Free;
    Bmp.Free;
  end;
end;

/// Writes "<exe>_run.log": verdict, counters and the whole suite output.
procedure TFormSuite.SaveArtifacts;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ParamStr(0));
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    L.Add('verdict    : ' + FVerdict);
    L.Add('passed     : ' + IntToStr(FLastPassed));
    L.Add('failed     : ' + IntToStr(FLastFailed));
    L.Add('--- suite output ---');
    L.AddStrings(FMemo.Lines);
    L.SaveToFile(RunLogPath, TEncoding.UTF8);
  finally
    L.Free;
  end;

  if FShotPath.IsEmpty then
    Snapshot(ChangeFileExt(ParamStr(0), '') + '_screen.png');
end;

procedure TFormSuite.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  if FClosing then
    Exit;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  SaveArtifacts;
end;

end.
