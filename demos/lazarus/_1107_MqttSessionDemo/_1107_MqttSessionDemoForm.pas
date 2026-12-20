unit _1107_MqttSessionDemoForm;

{ Demo 1107 - session and offline queue bench, Lazarus/FPC edition.

  Ported from demos/delphi/_1107_MqttSessionDemo. One embedded broker and one
  ClientID reused across four steps, so the window can show the rule MQTT
  actually cares about:

    STEP 1  connect with CleanStart=False, subscribe QoS1, disconnect -> kept
    STEP 2  publish while nobody is listening                        -> queued
    STEP 3  reconnect with CleanStart=False                          -> backlog
    STEP 4  the same but with CleanStart=True                        -> wiped

  QoS0 messages are dropped instead of queued, which the log makes visible.

  Port decisions worth knowing:
  * The window is streamed from _1107_MqttSessionDemoForm.lfm; no control is
    created in code.
  * The original statistics row was a TGridPanel. LCL drops its column weights on
    conversion, so the five cells are laid out by LayoutStats instead.
  * Broker queries take a TMqttText ClientID, which on FPC must be built with
    Utf8ToMqttText: assigning a plain string to TMqttText goes through the system
    code page and mangles non-ASCII client ids.
  * The grid draws itself with LCL TextRect (no GDI clip regions), keeping 12 pt
    text and an end ellipsis in narrow columns.
  * All four steps stay synchronous on the UI thread with the message pump
    running between them, so -click can assert on the grid right after the click.

  Switches: -shot / -shot:<file>, -selftest / -selftest:<file>, -size:<W>x<H>,
  -click / -click:<file>. Closing the window writes <exe>_run.log next to the
  .exe. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, StrUtils, DateUtils, Math,
  Forms, Controls, Graphics, StdCtrls, ExtCtrls, Grids,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker,
  _1100_Common;

type
  TFormSession = class;

  { Sink shared by every client this demo connects: one connect flag, one ack
    flag and a running receive counter are enough for the four steps. }
  TSubSink = class
  public
    Connected: Boolean;
    Acked: Boolean;
    Received: Integer;
    LastText: string;
    ErrorText: string;
    procedure Conn(Sender: TObject);
    procedure Ack(Sender: TObject; const PacketID: Word; const Codes: TBytes);
    procedure Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
    procedure Err(Sender: TObject; const Text: string);
  end;

  TFormSession = class(TForm)
    { Published: streamed from _1107_MqttSessionDemoForm.lfm. The names are the
      object names in the .lfm; the compiler binds them at load time. }
    FHead: TPanel;
    FTitle: TLabel;
    FSubtitle: TLabel;
    FProtoCap: TLabel;
    FCbProto: TComboBox;
    FStats: TPanel;
    FStatCell0: TPanel;
    FStatCell1: TPanel;
    FStatCell2: TPanel;
    FStatCell3: TPanel;
    FStatCell4: TPanel;
    FStatCap0: TLabel;
    FStatCap1: TLabel;
    FStatCap2: TLabel;
    FStatCap3: TLabel;
    FStatCap4: TLabel;
    FStatVal0: TLabel;
    FStatVal1: TLabel;
    FStatVal2: TLabel;
    FStatVal3: TLabel;
    FStatVal4: TLabel;
    FBody: TPanel;
    FLeftCol: TPanel;
    FCardCtl: TPanel;
    FCardCap: TLabel;
    FCapClientID: TLabel;
    FEdClientID: TEdit;
    FCapTopic: TLabel;
    FEdTopic: TEdit;
    FCapCount: TLabel;
    FEdCount: TEdit;
    FChkClean: TCheckBox;
    FHint: TLabel;
    FCardLog: TPanel;
    FLogCap: TLabel;
    FLog: TMemo;
    FCardGrid: TPanel;
    FGridCap: TLabel;
    FGrid: TStringGrid;
    FBottom: TPanel;
    FBtnAll: TButton;
    FBtnReset: TButton;
    FBtnStart: TButton;
    FBtnStop: TButton;
    FLight: TShape;
    FStateText: TLabel;
    FTimer: TTimer;
    { Event handlers, bound from the .lfm as well. }
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure BtnAllClick(Sender: TObject);
    procedure BtnResetClick(Sender: TObject);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure GridDrawCell(Sender: TObject; ACol, ARow: Integer; Rect: TRect;
      State: TGridDrawState);
  private
    FStatCell: array[0..4] of TPanel;
    FStatCap: array[0..4] of TLabel;
    FStatVal: array[0..4] of TLabel;
    FBroker: TMqttBroker;
    FSink: TSubSink;
    FPort: Word;
    FClosing: Boolean;
    FRunning: Boolean;
    FBusy: Boolean;
    FAutoRan: Boolean;
    FShotPath: string;
    FSelfTestPath: string;
    FShotDone: Boolean;
    FStartTick: TDateTime;
    FSessionKept: Boolean;
    FQueued: Integer;
    FDelivered: Integer;
    FExpected: Integer;
    { Window size asked for on the command line; applied in OnShow. }
    FWantW: Integer;
    FWantH: Integer;
    { -click:<file> presses the session buttons instead of calling the steps, so
      the wiring a visitor touches is what gets verified. }
    FClickPath: string;
    FClickDone: Boolean;
    procedure RunClickPass(const FileName: string);
    function DefaultClickPath: string;
    procedure InitGrid;
    procedure StartBroker;
    procedure StopBroker;
    procedure UiLog(const Text_: string);
    procedure UpdateStats;
    procedure Pump(Ms: Integer);
    function WaitFlag(var Flag: Boolean; TimeoutMs: Integer): Boolean;
    function ClientID: string;
    function ClientIDText: TMqttText;
    function VersionFromCombo: TMqttVersion;
    function NewSubscriber: TMqttClient;
    function NewPublisher: TMqttClient;
    function ConnectAndWait(C: TMqttClient; const Why: string): Boolean;
    function CreateSessionStep: Boolean;
    function QueueOfflineStep(Count: Integer): Boolean;
    function ReconnectStep(Clean: Boolean; out Got: Integer): Boolean;
    function ResetSession: Boolean;
    procedure RunAll;
    procedure SetStep(Row: Integer; const Verdict, Detail: string);
    procedure WriteSelfTest(const FileName: string);
    procedure Snapshot(const FileName: string);
    { Artifact / command line plumbing shared with the rest of the suite. }
    procedure ParseCommandLine;
    function DefaultShotPath: string;
    function RunLogPath: string;
    procedure SaveArtifacts;
    { Layout: statistics cells and the two body columns. }
    procedure LayoutStats;
    procedure LayoutBody;
    procedure LayoutGrid;
    procedure LayoutAll;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  FormSession: TFormSession;

implementation

const
  CMaxLogLines = 400;

{$R *.lfm}

{ TSubSink }

procedure TSubSink.Conn(Sender: TObject);
begin
  Connected := True;
end;

procedure TSubSink.Ack(Sender: TObject; const PacketID: Word; const Codes: TBytes);
begin
  Acked := True;
end;

procedure TSubSink.Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
  const QoS: TMqttQoS; const Retain: Boolean);
begin
  Inc(Received);
  { The original used TEncoding.UTF8.GetString; Utf8TextOf is the same thing
    without pulling System.NetEncoding into an FPC build. }
  LastText := Utf8TextOf(Payload);
end;

procedure TSubSink.Err(Sender: TObject; const Text: string);
begin
  ErrorText := Text;
end;

{ TFormSession }

constructor TFormSession.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FStatCell[0] := FStatCell0;
  FStatCell[1] := FStatCell1;
  FStatCell[2] := FStatCell2;
  FStatCell[3] := FStatCell3;
  FStatCell[4] := FStatCell4;
  FStatCap[0] := FStatCap0;
  FStatCap[1] := FStatCap1;
  FStatCap[2] := FStatCap2;
  FStatCap[3] := FStatCap3;
  FStatCap[4] := FStatCap4;
  FStatVal[0] := FStatVal0;
  FStatVal[1] := FStatVal1;
  FStatVal[2] := FStatVal2;
  FStatVal[3] := FStatVal3;
  FStatVal[4] := FStatVal4;
  FSink := TSubSink.Create;
  FStartTick := Now;
  ParseCommandLine;
  InitGrid;
  FCbProto.ItemIndex := 1;
  LayoutStats;
  UpdateStats;
end;

destructor TFormSession.Destroy;
begin
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
  FSink.Free;
  inherited Destroy;
end;

procedure TFormSession.ParseCommandLine;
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
    end
    else if StartsText('-selftest', P) then
    begin
      if (Length(P) > 9) and (P[10] = ':') then
        FSelfTestPath := Copy(P, 11, MaxInt)
      else
        FSelfTestPath := ExeSideFile('_session.txt');
    end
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
            { Stored, not applied: setting ClientWidth here makes LCL open the
              window at desktop size. }
            FWantW := W;
            FWantH := H;
          end;
        except
          { Malformed -size: the .lfm geometry stays as designed. }
        end;
    end
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := DefaultClickPath;
  end;
end;

function TFormSession.DefaultClickPath: string;
begin
  Result := ExeSideFile('_click.txt');
end;

function TFormSession.DefaultShotPath: string;
begin
  Result := ExeSideFile('_screen.png');
end;

function TFormSession.RunLogPath: string;
begin
  Result := ExeSideFile('_run.log');
end;

procedure TFormSession.InitGrid;
begin
  FGrid.FixedRows := 0;
  FGrid.FixedCols := 0;
  FGrid.RowCount := 5;
  FGrid.ColCount := 3;
  FGrid.Cells[0, 0] := '步骤';
  FGrid.Cells[1, 0] := '结果';
  FGrid.Cells[2, 0] := '依据';
  FGrid.Cells[0, 1] := '1 建会话后断开';
  FGrid.Cells[0, 2] := '2 离线投递';
  FGrid.Cells[0, 3] := '3 CleanStart=False 重连';
  FGrid.Cells[0, 4] := '4 CleanStart=True 反例';
  FGrid.Cells[1, 1] := '-';
  FGrid.Cells[1, 2] := '-';
  FGrid.Cells[1, 3] := '-';
  FGrid.Cells[1, 4] := '-';
  FGrid.Cells[2, 1] := '服务端是否保留会话';
  FGrid.Cells[2, 2] := '队列里压了几条';
  FGrid.Cells[2, 3] := '补发条数是否等于压入条数';
  FGrid.Cells[2, 4] := '应为 0 条且会话消失';
end;

{ Layout }

procedure TFormSession.LayoutStats;
var
  i, W, Base, Extra, x: Integer;
begin
  if (FStats = nil) or (FStatCell0 = nil) then
    Exit;
  W := FStats.ClientWidth;
  if W < 100 then
    Exit;
  Base := W div 5;
  Extra := W - Base * 5;
  x := 0;
  for i := 0 to 4 do
  begin
    FStatCell[i].Left := x;
    FStatCell[i].Top := 0;
    { The last cell takes the rounding remainder so the row always fills. }
    FStatCell[i].Width := Base + Ord(i = 4) * Extra;
    FStatCell[i].Height := FStats.ClientHeight;
    Inc(x, FStatCell[i].Width);
  end;
end;

{ The left column holds the parameter card (alTop) and the log card (alClient of
  the column). It follows the window with a floor of 384 px: the parameter edits
  are 356 px wide in the designer. }
procedure TFormSession.LayoutBody;
var
  W: Integer;
begin
  if (FBody = nil) or (FLeftCol = nil) then
    Exit;
  W := FBody.ClientWidth;
  if W < 200 then
    Exit;
  FLeftCol.Width := Max(384, Round(W * 0.30));
end;

{ The cards are placed by anchors; only the grid internals need arithmetic,
  because its column proportions and row height follow the card. }
procedure TFormSession.LayoutGrid;
begin
  if (FGrid = nil) or (FGrid.ClientWidth <= 0) then
    Exit;
  FGrid.ColWidths[0] := Round((FGrid.ClientWidth - 4) * 0.42);
  FGrid.ColWidths[1] := Round((FGrid.ClientWidth - 4) * 0.20);
  FGrid.ColWidths[2] := FGrid.ClientWidth - 4 - FGrid.ColWidths[0] -
    FGrid.ColWidths[1];
  if FGrid.ColWidths[2] < 120 then
    FGrid.ColWidths[2] := 120;

  { Five rows have to fit whatever height the card got. The upper bound is
    generous so a tall window does not leave a white gap under the table. }
  FGrid.DefaultRowHeight := (FGrid.ClientHeight - 4) div 5;
  if FGrid.DefaultRowHeight < 30 then
    FGrid.DefaultRowHeight := 30;
  if FGrid.DefaultRowHeight > 120 then
    FGrid.DefaultRowHeight := 120;
end;

procedure TFormSession.LayoutAll;
begin
  LayoutStats;
  LayoutBody;
  LayoutGrid;
end;

procedure TFormSession.FormResize(Sender: TObject);
begin
  LayoutAll;
end;

procedure TFormSession.FormShow(Sender: TObject);
begin
  { -size has to be applied once the handle exists; see ParseCommandLine. }
  if (FWantW > 0) and (FWantH > 0) then
  begin
    if FWantW < Constraints.MinWidth then
      Constraints.MinWidth := FWantW;
    if FWantH < Constraints.MinHeight then
      Constraints.MinHeight := FWantH;
    ClientWidth := FWantW;
    ClientHeight := FWantH;
  end;
  LayoutAll;
  StartBroker;
  if FShotPath <> '' then
    UiLog('shot mode: the four steps run once the window is on screen')
  else if FSelfTestPath <> '' then
    UiLog('selftest mode: both protocol versions run once the window is on screen');
  UpdateStats;
end;

{ broker }

procedure TFormSession.StartBroker;
var
  Err: string;
begin
  if FRunning then
    Exit;
  FBroker := TMqttBroker.Create;
  FBroker.WorkerCount := 4;
  { 1883 first so an external client could join, but never fail on it: the demo
    must run where something else already owns the port. }
  if not FBroker.Start('127.0.0.1', 1883, Err) then
  begin
    UiLog(Format('port 1883 unavailable (%s), using an ephemeral port', [Err]));
    FreeAndNil(FBroker);
    FBroker := TMqttBroker.Create;
    FBroker.WorkerCount := 4;
    if not FBroker.Start('127.0.0.1', 0, Err) then
    begin
      UiLog('broker start failed: ' + Err);
      FreeAndNil(FBroker);
      Exit;
    end;
  end;
  FPort := FBroker.Port;
  FRunning := True;
  FLight.Brush.Color := $0040A040;
  FStateText.Font.Color := $0040A040;
  FStateText.Caption := Format('监听 127.0.0.1:%d', [FPort]);
  FBtnStart.Enabled := False;
  FBtnStop.Enabled := True;
  UiLog(Format('broker listening on 127.0.0.1:%d backend=%s',
    [FPort, FBroker.TransportBackend]));
end;

procedure TFormSession.StopBroker;
begin
  if FRunning then
    UiLog('broker stopping');
  if FBroker <> nil then
  begin
    FBroker.Stop;
    FreeAndNil(FBroker);
  end;
  FRunning := False;
  FPort := 0;
  if FClosing then
    Exit;
  FLight.Brush.Color := $00BDBDBD;
  FStateText.Font.Color := $00606060;
  FStateText.Caption := '已停止';
  FBtnStart.Enabled := True;
  FBtnStop.Enabled := False;
end;

{ helpers }

function TFormSession.ClientID: string;
begin
  Result := Trim(FEdClientID.Text);
  if Result = '' then
    Result := 'demo-1107-sub';
end;

{ Broker session queries take TMqttText; build it from UTF-8 bytes so a client id
  with non-ASCII characters survives (see the unit header). }
function TFormSession.ClientIDText: TMqttText;
begin
  Result := Utf8ToMqttText(ClientID);
end;

function TFormSession.VersionFromCombo: TMqttVersion;
begin
  if FCbProto.ItemIndex = 0 then
    Result := mvMqtt311
  else
    Result := mvMqtt5;
end;

procedure TFormSession.Pump(Ms: Integer);
begin
  PumpMessages(Ms);
end;

function TFormSession.WaitFlag(var Flag: Boolean; TimeoutMs: Integer): Boolean;
var
  Deadline: TDateTime;
begin
  Deadline := IncMilliSecond(Now, TimeoutMs);
  while (not FClosing) and (Now < Deadline) do
  begin
    Application.ProcessMessages;
    if Flag then
      Exit(True);
    Sleep(5);
  end;
  Result := Flag;
end;

function TFormSession.NewSubscriber: TMqttClient;
begin
  Result := TMqttClient.Create;
  Result.LogLevel := mllWarning;
  Result.OnConnected := @FSink.Conn;
  Result.OnSubAck := @FSink.Ack;
  Result.OnMessage := @FSink.Msg;
  Result.OnError := @FSink.Err;
  Result.Options.ClientID := ClientIDText;
  Result.Options.KeepAlive := 30;
  Result.Options.Version := VersionFromCombo;
end;

function TFormSession.NewPublisher: TMqttClient;
begin
  Result := TMqttClient.Create;
  Result.LogLevel := mllWarning;
  { Without OnConnected the wait-for-CONNACK loop never sees the flag and the
    publish step times out even though the TCP connect succeeded. }
  Result.OnConnected := @FSink.Conn;
  Result.OnError := @FSink.Err;
  Result.Options.ClientID := Utf8ToMqttText(ClientID + '-pub');
  Result.Options.CleanStart := True;
  Result.Options.KeepAlive := 30;
  Result.Options.Version := VersionFromCombo;
end;

function TFormSession.ConnectAndWait(C: TMqttClient; const Why: string): Boolean;
begin
  FSink.Connected := False;
  if not C.Connect('127.0.0.1', FPort) then
  begin
    UiLog(Why + ': connect failed ' + C.LastError);
    Exit(False);
  end;
  Result := WaitFlag(FSink.Connected, 3000);
  if not Result then
    UiLog(Why + ': no CONNACK');
end;

function TFormSession.CreateSessionStep: Boolean;
var
  Sub: TMqttClient;
  PID: Word;
begin
  Result := False;
  FSink.Acked := False;
  Sub := NewSubscriber;
  try
    Sub.Options.CleanStart := False;
    { 5.0 keeps a session only when the CONNECT carries a session expiry
      interval; 3.1.1 has no such property (CleanSession=0 is enough). }
    if Sub.Options.Version = mvMqtt5 then
      Sub.Options.SessionExpiryInterval := 3600;
    if not ConnectAndWait(Sub, 'step1') then
      Exit;
    PID := Sub.Subscribe(Trim(FEdTopic.Text), mqAtLeastOnce);
    if PID = 0 then
    begin
      UiLog('step1: subscribe failed ' + Sub.LastError);
      Exit;
    end;
    if not WaitFlag(FSink.Acked, 3000) then
    begin
      UiLog('step1: no SUBACK');
      Exit;
    end;
    Sub.Disconnect;
    Pump(200);
    FSessionKept := FBroker.HasSession(ClientIDText);
    UiLog(Format('step1: session kept=%s (broker has %d session(s))',
      [BoolToStr(FSessionKept, True), FBroker.SessionCount]));
    Result := FSessionKept;
  finally
    Sub.Free;
  end;
end;

function TFormSession.QueueOfflineStep(Count: Integer): Boolean;
var
  Pub: TMqttClient;
  i: Integer;
  P: string;
begin
  Result := False;
  Pub := NewPublisher;
  try
    if not ConnectAndWait(Pub, 'step2') then
      Exit;
    for i := 1 to Count do
    begin
      P := Format('offline msg %d', [i]);
      if Pub.PublishText(Trim(FEdTopic.Text), P, mqAtLeastOnce, False) = 0 then
      begin
        UiLog('step2: publish failed ' + Pub.LastError);
        Exit;
      end;
    end;
    Pump(400);
    FQueued := FBroker.SessionPending(ClientIDText);
    UiLog(Format('step2: published %d QoS1 message(s), broker queues %d for %s' +
      ' (in=%d out=%d dropped=%d)',
      [Count, FQueued, ClientID, FBroker.MessagesIn, FBroker.MessagesOut,
       FBroker.MessagesDropped]));
    Result := FQueued > 0;
  finally
    Pub.Free;
  end;
end;

function TFormSession.ReconnectStep(Clean: Boolean; out Got: Integer): Boolean;
var
  Sub: TMqttClient;
begin
  Result := False;
  Got := 0;
  FSink.Connected := False;
  FSink.Received := 0;
  Sub := NewSubscriber;
  try
    Sub.Options.CleanStart := Clean;
    if (not Clean) and (Sub.Options.Version = mvMqtt5) then
      Sub.Options.SessionExpiryInterval := 3600;
    if not ConnectAndWait(Sub, 'step3') then
      Exit;
    { Give the broker a moment to flush the backlog, then read the counters. }
    Pump(700);
    Got := FSink.Received;
    FDelivered := Got;
    FSessionKept := FBroker.HasSession(ClientIDText);
    UiLog(Format('reconnect cleanstart=%s: received %d, pending now %d',
      [BoolToStr(Clean, True), Got, FBroker.SessionPending(ClientIDText)]));
    Sub.Disconnect;
    Pump(200);
    Result := True;
  finally
    Sub.Free;
  end;
end;

function TFormSession.ResetSession: Boolean;
var
  Sub: TMqttClient;
begin
  Result := False;
  if not FRunning then
    Exit;
  Sub := NewSubscriber;
  try
    Sub.Options.CleanStart := True;
    if not ConnectAndWait(Sub, 'reset') then
      Exit;
    Sub.Disconnect;
    Pump(200);
    UiLog(Format('reset: clean session for %s, broker has %d session(s)',
      [ClientID, FBroker.SessionCount]));
    Result := not FBroker.HasSession(ClientIDText);
  finally
    Sub.Free;
  end;
end;

procedure TFormSession.SetStep(Row: Integer; const Verdict, Detail: string);
begin
  FGrid.Cells[1, Row] := Verdict;
  if Detail <> '' then
    FGrid.Cells[2, Row] := Detail;
  FGrid.Invalidate;
  UpdateStats;
end;

procedure TFormSession.RunAll;
var
  N, Got, Pass, Fail, DeliveredA: Integer;
  Ok: Boolean;
  StartT: TDateTime;
begin
  if not FRunning then
  begin
    UiLog('scenario skipped: broker not running');
    Exit;
  end;
  StartT := Now;
  Pass := 0;
  Fail := 0;
  DeliveredA := 0;
  N := StrToIntDef(Trim(FEdCount.Text), 5);
  if N < 1 then
    N := 1;
  FExpected := N;
  FDelivered := 0;
  UiLog(Format('scenario start: clientid=%s topic=%s count=%d version=%s',
    [ClientID, Trim(FEdTopic.Text), N,
     IfThen(FCbProto.ItemIndex = 0, '3.1.1', '5.0')]));

  Ok := ResetSession;
  if not Ok then
    UiLog('pre-reset did not clear the session (continuing)');

  { --- part A: session kept, backlog delivered --------------------------- }
  Ok := CreateSessionStep;
  if Ok then
  begin
    Inc(Pass);
    SetStep(1, 'PASS', '服务端保留会话');
  end
  else
  begin
    Inc(Fail);
    SetStep(1, 'FAIL', '会话没有保留');
  end;

  Ok := Ok and QueueOfflineStep(N);
  if Ok then
  begin
    Inc(Pass);
    SetStep(2, 'PASS', Format('压入 %d 条', [FQueued]));
  end
  else
  begin
    Inc(Fail);
    SetStep(2, 'FAIL', Format('队列 %d 条', [FQueued]));
  end;

  if Ok then
  begin
    Ok := ReconnectStep(False, Got);
    DeliveredA := Got;
    if Ok and (Got = N) then
    begin
      Inc(Pass);
      SetStep(3, 'PASS', Format('补发 %d/%d', [Got, N]));
    end
    else
    begin
      Inc(Fail);
      SetStep(3, 'FAIL', Format('补发 %d/%d', [Got, N]));
    end;
  end
  else
  begin
    Inc(Fail);
    SetStep(3, 'SKIP', '前两步未通过');
  end;

  { --- part B: CleanStart=True wipes it --------------------------------- }
  UiLog('--- negative control: CleanStart=True ---');
  ResetSession;
  if CreateSessionStep then
    QueueOfflineStep(N);
  Ok := ReconnectStep(True, Got);
  if Ok and (Got = 0) and (not FBroker.HasSession(ClientIDText)) then
  begin
    Inc(Pass);
    SetStep(4, 'PASS', '0 条，会话已消失');
    UiLog('clean-start control: PASS (0 delivered, session gone)');
  end
  else
  begin
    Inc(Fail);
    SetStep(4, 'FAIL', Format('%d 条', [Got]));
    UiLog(Format('clean-start control: FAIL (delivered %d, hasSession=%s)',
      [Got, BoolToStr(FBroker.HasSession(ClientIDText), True)]));
  end;

  { The header stats describe part A, the real flow. }
  FDelivered := DeliveredA;
  UiLog(Format('scenario done: %d pass / %d fail, %.1f s',
    [Pass, Fail, MilliSecondsBetween(StartT, Now) / 1000]));
  UpdateStats;
end;

{ ui events }

procedure TFormSession.BtnAllClick(Sender: TObject);
begin
  RunAll;
end;

procedure TFormSession.BtnResetClick(Sender: TObject);
var
  r: Integer;
begin
  ResetSession;
  for r := 1 to FGrid.RowCount - 1 do
    FGrid.Cells[1, r] := '-';
  FGrid.Invalidate;
  FDelivered := 0;
  FQueued := 0;
  FSessionKept := False;
  UpdateStats;
end;

procedure TFormSession.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TFormSession.BtnStopClick(Sender: TObject);
begin
  StopBroker;
end;

{ Presses all, reset, stop and start. The four steps run synchronously inside the
  first click, so the grid already carries the verdict when the click returns. }
procedure TFormSession.RunClickPass(const FileName: string);
var
  SL: TStringList;
  Pass, Fail: Integer;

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

  function AllStepsPass: Boolean;
  var
    rr: Integer;
  begin
    Result := True;
    for rr := 1 to FGrid.RowCount - 1 do
      if FGrid.Cells[1, rr] <> 'PASS' then
        Exit(False);
  end;

  function StepsReset: Boolean;
  var
    rr: Integer;
  begin
    Result := True;
    for rr := 1 to FGrid.RowCount - 1 do
      if FGrid.Cells[1, rr] <> '-' then
        Exit(False);
  end;

begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('=== ' + ExeBaseName + ' / button pass ===');
    SL.Add(Format('wiring: all=%s reset=%s start=%s stop=%s',
      [BoolToStr(FBtnAll.Enabled, True), BoolToStr(FBtnReset.Enabled, True),
       BoolToStr(FBtnStart.Enabled, True), BoolToStr(FBtnStop.Enabled, True)]));

    FBtnAll.Click;
    Pump(200);
    Check('all button runs the four session steps',
      Format('1=%s 2=%s 3=%s 4=%s', [FGrid.Cells[1, 1], FGrid.Cells[1, 2],
        FGrid.Cells[1, 3], FGrid.Cells[1, 4]]),
      AllStepsPass);

    FBtnReset.Click;
    Pump(200);
    Check('reset button clears the verdicts',
      Format('1=%s 2=%s 3=%s 4=%s', [FGrid.Cells[1, 1], FGrid.Cells[1, 2],
        FGrid.Cells[1, 3], FGrid.Cells[1, 4]]),
      StepsReset);

    FBtnStop.Click;
    Pump(300);
    Check('stop button stops the broker',
      Format('state="%s" start=%s', [FStateText.Caption,
        BoolToStr(FBtnStart.Enabled, True)]),
      (not FRunning) and FBtnStart.Enabled);

    FBtnStart.Click;
    Pump(600);
    Check('start button restarts the broker',
      Format('state="%s" stop=%s', [FStateText.Caption,
        BoolToStr(FBtnStop.Enabled, True)]),
      FRunning and FBtnStop.Enabled);

    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormSession.TimerTick(Sender: TObject);
begin
  if FClosing or FBusy then
    Exit;

  if (not FClickDone) and (FClickPath <> '') and
     (MilliSecondsBetween(FStartTick, Now) >= 1200) then
  begin
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

  UpdateStats;
  if ((FShotPath = '') and (FSelfTestPath = '')) or FShotDone then
    Exit;

  { Two-stage auto mode: stage 1 runs the scenario, stage 2 (next tick, after the
    window has painted) captures and exits. Capturing first would photograph a
    window that never had a chance to draw. }
  FBusy := True;
  try
    if not FAutoRan then
    begin
      FAutoRan := True;
      if FSelfTestPath <> '' then
      begin
        UiLog('auto mode: running both protocol versions');
        WriteSelfTest(FSelfTestPath);
      end
      else
      begin
        UiLog('auto mode: running the four steps');
        RunAll;
      end;
      UpdateStats;
    end
    else
    begin
      FShotDone := True;
      if FShotPath <> '' then
        Snapshot(FShotPath);
      Close;
    end;
  finally
    FBusy := False;
  end;
end;

{ Row 0 is the header and column 2 is the "why" column, so both are painted grey.
  The verdict column is green/blue/grey by outcome, and the cell text is clipped
  with an end ellipsis instead of bleeding into the neighbour column. }
procedure TFormSession.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
  Rect: TRect; State: TGridDrawState);
var
  Txt: string;
  TS: TTextStyle;
begin
  Txt := FGrid.Cells[ACol, ARow];
  if (ACol = 2) or (ARow = 0) or (ACol = 0) then
  begin
    FGrid.Canvas.Brush.Color := $00EDEDED;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [fsBold];
    FGrid.Canvas.Font.Color := $00404040;
  end
  else if Txt = 'PASS' then
  begin
    FGrid.Canvas.Brush.Color := $00E8F6E8;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [fsBold];
    FGrid.Canvas.Font.Color := $00308030;
  end
  else if Txt = 'FAIL' then
  begin
    FGrid.Canvas.Brush.Color := $00EEEEFF;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [fsBold];
    FGrid.Canvas.Font.Color := $002020C0;
  end
  else if Txt = 'SKIP' then
  begin
    FGrid.Canvas.Brush.Color := $00F2F2F2;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [fsBold];
    FGrid.Canvas.Font.Color := $00808080;
  end
  else
  begin
    FGrid.Canvas.Brush.Color := clWhite;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [];
    FGrid.Canvas.Font.Color := $00808080;
  end;

  if Txt = '' then
    Exit;

  TS := FGrid.Canvas.TextStyle;
  TS.Alignment := taCenter;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.EndEllipsis := True;
  TS.Clipping := True;
  TS.WordBreak := False;
  FGrid.Canvas.TextRect(Rect, Rect.Left, Rect.Top, Txt, TS);
end;

procedure TFormSession.UiLog(const Text_: string);
begin
  if (FLog = nil) or FClosing then
    Exit;
  FLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + Text_);
  while FLog.Lines.Count > CMaxLogLines do
    FLog.Lines.Delete(0);
end;

procedure TFormSession.UpdateStats;
begin
  if FStatVal[0] = nil then
    Exit;
  if FSessionKept then
    FStatVal[0].Caption := '是'
  else
    FStatVal[0].Caption := '否';
  FStatVal[1].Caption := IntToStr(FQueued);
  FStatVal[2].Caption := IntToStr(FDelivered);
  FStatVal[3].Caption := IntToStr(FExpected);
  if FBroker <> nil then
    FStatVal[4].Caption := Format('%d / %d', [FBroker.MessagesIn, FBroker.MessagesOut])
  else
    FStatVal[4].Caption := '0 / 0';
end;

procedure TFormSession.Snapshot(const FileName: string);
begin
  SnapshotForm(Self, FileName);
end;

procedure TFormSession.WriteSelfTest(const FileName: string);
var
  SL: TStringList;
  r, v: Integer;
  Pass, Fail: Integer;
  VName: string;
begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    { Both versions: 5.0 needs a session expiry interval, 3.1.1 must keep the
      session on CleanSession=0 alone. Running both proves the broker rule. }
    for v := 1 downto 0 do
    begin
      FCbProto.ItemIndex := v;
      if v = 0 then
        VName := '3.1.1'
      else
        VName := '5.0';
      RunAll;
      SL.Add(Format('== MQTT %s ==', [VName]));
      for r := 1 to FGrid.RowCount - 1 do
      begin
        SL.Add(Format('[%s] %s  %s', [FGrid.Cells[0, r], FGrid.Cells[1, r],
          FGrid.Cells[2, r]]));
        if FGrid.Cells[1, r] = 'PASS' then
          Inc(Pass)
        else if FGrid.Cells[1, r] = 'FAIL' then
          Inc(Fail);
      end;
      SL.Add('');
    end;
    SL.Add(Format('passed=%d failed=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
    UiLog(Format('selftest written: %d pass / %d fail', [Pass, Fail]));
  finally
    SL.Free;
  end;
end;

procedure TFormSession.SaveArtifacts;
var
  L: TStringList;
  r: Integer;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ExeBaseName);
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    { Panel bounds in the log: the unattended pass proves the three bands tile the
      client area instead of trusting the picture. }
    L.Add(Format('layout     : head %d..%d  stats %d..%d  body %d..%d  bottom %d..%d',
      [FHead.Top, FHead.Top + FHead.Height,
       FStats.Top, FStats.Top + FStats.Height,
       FBody.Top, FBody.Top + FBody.Height,
       FBottom.Top, FBottom.Top + FBottom.Height]));
    if FRunning then
      L.Add(Format('broker     : 127.0.0.1:%d', [FPort]))
    else
      L.Add('broker     : stopped');
    L.Add(Format('session    : clientid=%s kept=%s queued=%d delivered=%d expected=%d',
      [ClientID, BoolToStr(FSessionKept, True), FQueued, FDelivered, FExpected]));
    L.Add('--- four steps ---');
    for r := 0 to FGrid.RowCount - 1 do
      L.Add(Format('  [%s] %s  %s', [FGrid.Cells[0, r], FGrid.Cells[1, r],
        FGrid.Cells[2, r]]));
    { Grid geometry is diagnostic evidence: column and row sizes are computed, so
      the log records what the window actually ended up with. }
    L.Add(Format('grid       : %dx%d row=%d col0=%d col1=%d col2=%d',
      [FGrid.Width, FGrid.Height, FGrid.DefaultRowHeight, FGrid.ColWidths[0],
       FGrid.ColWidths[1], FGrid.ColWidths[2]]));
    L.Add('--- log ---');
    L.AddStrings(FLog.Lines);
    SaveTextFile(L, RunLogPath);
  finally
    L.Free;
  end;
  { Only a plain run or -shot owns this picture. The click and self-test passes
    end with a cleared matrix or a half finished run, and their evidence is the
    verdict file they write, so they must not overwrite the picture. }
  if (FShotPath = '') and (FClickPath = '') and (FSelfTestPath = '') then
    Snapshot(DefaultShotPath);
end;

procedure TFormSession.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FClosing then
    Exit;
  SaveArtifacts;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
end;

end.
