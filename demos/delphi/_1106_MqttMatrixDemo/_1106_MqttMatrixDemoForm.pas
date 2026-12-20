unit _1106_MqttMatrixDemoForm;

{ Demo 1106 - MQTT interop matrix bench (VCL).

  One embedded broker, nine client pairs: 3.1 / 3.1.1 / 5.0 as publisher rows and
  the same three as subscriber columns. Every cell is a real connect + subscribe
  + publish + receive round trip, so the table answers one question directly:
  can a 3.1 publisher talk to a 5.0 subscriber (and the other combinations)
  through the same broker?

  The window also carries a single-shot panel (pick both versions by hand) and a
  protocol cheat sheet, because the version switch is the feature people come
  here to look at.

  The whole layout lives in the .dfm; nothing is created in code, so the form
  designer and the running window cannot drift apart.

  Switches: -shot / -shot:<file> (run the matrix, save PNG, exit),
  -selftest:<txt> (run and dump the 3x3 result), -size:<W>x<H>,
  -click / -click:<file> (press run, single shot, clear, stop, start). Closing
  the window writes <exe>_run.log next to the .exe. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Winapi.Windows, Winapi.Messages,
  System.SysUtils, System.Classes, System.StrUtils, System.DateUtils,
  System.Diagnostics, System.Math,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Grids,
  Vcl.Imaging.pngimage,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker;

type
  TFormMatrix = class;

  /// Event sink for one matrix cell. The subscriber of a cell owns one of these;
  /// connect/ack/message flags are enough to drive the run.
  TCellSink = class
  public
    Connected: Boolean;
    Acked: Boolean;
    Got: Boolean;
    GrantedQoS: Integer;
    MsgText: string;
    ErrorText: string;
    procedure Conn(Sender: TObject);
    procedure Ack(Sender: TObject; const PacketID: Word; const Codes: TBytes);
    procedure Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
    procedure Err(Sender: TObject; const Text: string);
  end;

  TFormMatrix = class(TForm)
    { Published: streamed from _1106_MqttMatrixDemoForm.dfm. A published field is
      how the .dfm binds an object to this class, so the names must match it. }
    FHead: TPanel;
    FTitle: TLabel;
    FSubtitle: TLabel;
    FProtoCap: TLabel;
    FCbProto: TComboBox;
    FStats: TGridPanel;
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
    FCardShot: TPanel;
    FCardGrid: TPanel;
    FCardLog: TPanel;
    FShotCap: TLabel;
    FCapPub: TLabel;
    FCapSub: TLabel;
    FCapTopic: TLabel;
    FCapPayload: TLabel;
    FCapQoS: TLabel;
    FCbPubVer: TComboBox;
    FCbSubVer: TComboBox;
    FCbQoS: TComboBox;
    FEdTopic: TEdit;
    FEdPayload: TEdit;
    FBtnShot: TButton;
    FShotHint: TLabel;
    FAboutCaption: TLabel;
    FAbout: TMemo;
    FGridCap: TLabel;
    FGrid: TStringGrid;
    FLogCap: TLabel;
    FLog: TMemo;
    FBottom: TPanel;
    FBtnRun: TButton;
    FBtnClear: TButton;
    FBtnStart: TButton;
    FBtnStop: TButton;
    FLight: TShape;
    FStateText: TLabel;
    FTimer: TTimer;
    { Event handlers, also bound by the .dfm. }
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure BtnRunClick(Sender: TObject);
    procedure BtnClearClick(Sender: TObject);
    procedure BtnShotClick(Sender: TObject);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure ProtoChanged(Sender: TObject);
    procedure GridDrawCell(Sender: TObject; ACol, ARow: Integer; Rect: TRect;
      State: TGridDrawState);
    procedure FormResize(Sender: TObject);
    procedure TimerTick(Sender: TObject);
  private
    FStatCell: array[0..4] of TPanel;
    FStatCap: array[0..4] of TLabel;
    FStatVal: array[0..4] of TLabel;
    FBroker: TMqttBroker;
    FPass: Integer;
    FFail: Integer;
    FPort: Word;
    FClosing: Boolean;
    FRunning: Boolean;
    FShotPath: string;
    FSelfTestPath: string;
    FShotDone: Boolean;
    FStartTick: TDateTime;
    FLastMs: Integer;
    FBusy: Boolean;
    FAutoRan: Boolean;
    /// -click:<file> presses run, single shot and clear, so the buttons a visitor
    /// uses are the ones under test, not the internals behind them.
    FClickPath: string;
    FClickDone: Boolean;
    procedure RunClickPass(const FileName: string);
    function DefaultClickPath: string;
    procedure StartBroker;
    procedure StopBroker;
    procedure UiLog(const Text: string);
    procedure UpdateStats;
    procedure Pump(Ms: Integer);
    function WaitFlag(var Flag: Boolean; TimeoutMs: Integer): Boolean;
    function VersionFromCombo(const C: TComboBox): TMqttVersion;
    function RunCell(PubV, SubV: TMqttVersion; const Topic, Payload: string;
      const Q: TMqttQoS; out Ms: Integer; out Why: string): Boolean;
    procedure RunMatrix;
    procedure RunSingle;
    procedure ClearMatrix;
    procedure WriteSelfTest(const FileName: string);
    procedure Snapshot(const FileName: string);
    { Artifact / command line plumbing shared with the rest of the suite. }
    procedure InitGrid;
    procedure ParseCommandLine;
    function DefaultShotPath: string;
    function RunLogPath: string;
    procedure SaveArtifacts;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  FormMatrix: TFormMatrix;

implementation

// This Delphi's Winapi.Windows does not expose PrintWindow, so bind it here.
// nFlags = 2 is PW_RENDERFULLCONTENT: render the composed window, themed
// children included.
function PrintWindow(hwnd: HWND; hdcBlt: HDC; nFlags: UINT): BOOL; stdcall;
  external 'user32.dll' name 'PrintWindow';

const
  CTopic = 'matrix/demo';
  CPayload = 'payload from 1106';
  CTag: array[0..2] of string = ('3.1', '3.1.1', '5.0');
  CVer: array[0..2] of TMqttVersion = (mvMqtt31, mvMqtt311, mvMqtt5);
  CMaxLogLines = 500;

{$R *.dfm}

function VerIndex(const V: TMqttVersion): Integer;
begin
  case V of
    mvMqtt31: Result := 0;
    mvMqtt311: Result := 1;
  else
    Result := 2;
  end;
end;

{ TCellSink }

procedure TCellSink.Conn(Sender: TObject);
begin
  Connected := True;
end;

procedure TCellSink.Ack(Sender: TObject; const PacketID: Word; const Codes: TBytes);
begin
  Acked := True;
  if Length(Codes) > 0 then
    GrantedQoS := Codes[0] and $03
  else
    GrantedQoS := -1;
end;

procedure TCellSink.Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
  const QoS: TMqttQoS; const Retain: Boolean);
begin
  Got := True;
  MsgText := TEncoding.UTF8.GetString(Payload);
end;

procedure TCellSink.Err(Sender: TObject; const Text: string);
begin
  ErrorText := Text;
end;

{ TFormMatrix }

constructor TFormMatrix.Create(AOwner: TComponent);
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
  FStartTick := Now;
  ParseCommandLine;
  InitGrid;
  FCbProto.ItemIndex := 2;
  FCbPubVer.ItemIndex := 0;
  FCbSubVer.ItemIndex := 2;
  FCbQoS.ItemIndex := 1;
  FormResize(nil);
  UpdateStats;
end;

destructor TFormMatrix.Destroy;
begin
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
  inherited Destroy;
end;

procedure TFormMatrix.ParseCommandLine;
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
      // Plain -selftest keeps its report next to the .exe like every other
      // artifact; the colon form is only for a deliberate override.
      if (Length(P) > 9) and (P[10] = ':') then
        FSelfTestPath := Copy(P, 11, MaxInt)
      else
        FSelfTestPath := ChangeFileExt(ParamStr(0), '') + '_matrix.txt';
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
            if W < Constraints.MinWidth then
              Constraints.MinWidth := W;
            if H < Constraints.MinHeight then
              Constraints.MinHeight := H;
            ClientWidth := W;
            ClientHeight := H;
          end;
        except
          // Malformed -size: the .dfm geometry stays as designed.
        end;
    end
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := DefaultClickPath;
  end;
end;

procedure TFormMatrix.InitGrid;
var
  i: Integer;
begin
  FGrid.RowCount := 4;
  FGrid.ColCount := 4;
  FGrid.FixedRows := 1;
  FGrid.FixedCols := 1;
  FGrid.Cells[0, 0] := '发布 \ 订阅';
  for i := 0 to 2 do
  begin
    FGrid.Cells[i + 1, 0] := CTag[i];
    FGrid.Cells[0, i + 1] := CTag[i];
  end;
end;

function TFormMatrix.DefaultShotPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_screen.png';
end;

function TFormMatrix.RunLogPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_run.log';
end;

function TFormMatrix.DefaultClickPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_click.txt';
end;

procedure TFormMatrix.FormShow(Sender: TObject);
begin
  StartBroker;
  if not FShotPath.IsEmpty then
    UiLog('shot mode: the matrix runs once the window is on screen')
  else if not FSelfTestPath.IsEmpty then
    UiLog('selftest mode: the matrix runs once the window is on screen');
  UpdateStats;
end;

{ broker }


procedure TFormMatrix.StartBroker;
var
  Err: string;
begin
  if FRunning then
    Exit;
  FBroker := TMqttBroker.Create;
  FBroker.WorkerCount := 4;
  // 1883 first so an external client could join in, but never fail on it: the
  // demo must run on a machine where something else already owns the port.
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

procedure TFormMatrix.StopBroker;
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

{ matrix }

function TFormMatrix.VersionFromCombo(const C: TComboBox): TMqttVersion;
begin
  case C.ItemIndex of
    0: Result := mvMqtt31;
    1: Result := mvMqtt311;
  else
    Result := mvMqtt5;
  end;
end;

procedure TFormMatrix.Pump(Ms: Integer);
var
  Deadline: TDateTime;
begin
  Deadline := IncMillisecond(Now, Ms);
  while (not FClosing) and (Now < Deadline) do
  begin
    Application.ProcessMessages;
    Sleep(5);
  end;
end;

function TFormMatrix.WaitFlag(var Flag: Boolean; TimeoutMs: Integer): Boolean;
var
  Deadline: TDateTime;
begin
  Deadline := IncMillisecond(Now, TimeoutMs);
  while (not FClosing) and (Now < Deadline) do
  begin
    Application.ProcessMessages;
    if Flag then
      Exit(True);
    Sleep(5);
  end;
  Result := Flag;
end;

function TFormMatrix.RunCell(PubV, SubV: TMqttVersion; const Topic, Payload: string;
  const Q: TMqttQoS; out Ms: Integer; out Why: string): Boolean;
var
  Sub, Pub: TMqttClient;
  SubSink, PubSink: TCellSink;
  W: TStopwatch;
  PID: Word;
begin
  Result := False;
  Ms := 0;
  Why := '';
  if not FRunning then
  begin
    Why := 'broker not running';
    Exit;
  end;
  SubSink := TCellSink.Create;
  PubSink := TCellSink.Create;
  Sub := TMqttClient.Create;
  Pub := nil;
  try
    Sub.LogLevel := mllWarning;
    Sub.OnConnected := SubSink.Conn;
    Sub.OnSubAck := SubSink.Ack;
    Sub.OnMessage := SubSink.Msg;
    Sub.OnError := SubSink.Err;
    Sub.Options.ClientID := 'mx-sub-' + CTag[VerIndex(SubV)];
    Sub.Options.CleanStart := True;
    Sub.Options.KeepAlive := 30;
    Sub.Options.Version := SubV;
    if not Sub.Connect('127.0.0.1', FPort) then
    begin
      Why := 'sub connect: ' + Sub.LastError;
      Exit;
    end;
    if not WaitFlag(SubSink.Connected, 3000) then
    begin
      Why := 'no CONNACK from ' + CTag[VerIndex(SubV)] + ' subscriber';
      Exit;
    end;
    PID := Sub.Subscribe(Topic, Q);
    if PID = 0 then
    begin
      Why := 'subscribe: ' + Sub.LastError;
      Exit;
    end;
    if not WaitFlag(SubSink.Acked, 3000) then
    begin
      Why := 'no SUBACK';
      Exit;
    end;

    Pub := TMqttClient.Create;
    Pub.LogLevel := mllWarning;
    Pub.OnConnected := PubSink.Conn;
    Pub.OnError := PubSink.Err;
    Pub.Options.ClientID := 'mx-pub-' + CTag[VerIndex(PubV)];
    Pub.Options.CleanStart := True;
    Pub.Options.KeepAlive := 30;
    Pub.Options.Version := PubV;
    if not Pub.Connect('127.0.0.1', FPort) then
    begin
      Why := 'pub connect: ' + Pub.LastError;
      Exit;
    end;
    if not WaitFlag(PubSink.Connected, 3000) then
    begin
      Why := 'no CONNACK from publisher';
      Exit;
    end;

    W := TStopwatch.StartNew;
    // QoS 0 publishes carry no packet id, so a 0 result is normal there; only a
    // non-zero return plus a real LastError means failure.
    if (Pub.PublishText(Topic, Payload, Q, False) = 0) and
       (Q <> mqAtMostOnce) and (Pub.LastError <> '') then
    begin
      Why := 'publish: ' + Pub.LastError;
      Exit;
    end;
    if not WaitFlag(SubSink.Got, 3000) then
    begin
      Why := 'published but nothing arrived';
      Exit;
    end;
    Ms := Integer(W.ElapsedMilliseconds);
    if SubSink.MsgText <> Payload then
    begin
      Why := 'payload mismatch: got "' + SubSink.MsgText + '"';
      Exit;
    end;
    Result := True;
  finally
    if Pub <> nil then
      Pub.Free;
    Sub.Free;
    SubSink.Free;
    PubSink.Free;
  end;
end;

procedure TFormMatrix.ClearMatrix;
var
  c, r: Integer;
begin
  for c := 1 to FGrid.ColCount - 1 do
    for r := 1 to FGrid.RowCount - 1 do
      FGrid.Cells[c, r] := '';
  FPass := 0;
  FFail := 0;
  FLastMs := 0;
  FGrid.Invalidate;
  UpdateStats;
end;

procedure TFormMatrix.RunMatrix;
var
  p, s, Ms, Pass, Fail, Slow: Integer;
  Why, Payload, Topic: string;
  Q: TMqttQoS;
begin
  if not FRunning then
  begin
    UiLog('matrix skipped: broker not running');
    Exit;
  end;
  Q := mqAtLeastOnce;
  case FCbQoS.ItemIndex of
    0: Q := mqAtMostOnce;
    2: Q := mqExactlyOnce;
  end;
  Pass := 0;
  Fail := 0;
  Slow := 0;
  ClearMatrix;
  UiLog(Format('matrix start: 3 x 3, QoS%d', [Ord(Q)]));
  for p := 0 to 2 do
    for s := 0 to 2 do
    begin
      if FClosing then
        Exit;
      Topic := Format('mx/%s/%s', [CTag[p], CTag[s]]);
      Payload := Format('mx %s -> %s', [CTag[p], CTag[s]]);
      FGrid.Cells[s + 1, p + 1] := '...';
      FGrid.Invalidate;
      Application.ProcessMessages;
      if RunCell(CVer[p], CVer[s], Topic, Payload, Q, Ms, Why) then
      begin
        Inc(Pass);
        FGrid.Cells[s + 1, p + 1] := Format('PASS %d ms', [Ms]);
        if Ms > Slow then
          Slow := Ms;
        UiLog(Format('%s -> %s  PASS  %d ms  (%s)', [CTag[p], CTag[s], Ms, Topic]));
      end
      else
      begin
        Inc(Fail);
        FGrid.Cells[s + 1, p + 1] := 'FAIL';
        UiLog(Format('%s -> %s  FAIL  %s', [CTag[p], CTag[s], Why]));
      end;
      FPass := Pass;
      FFail := Fail;
      FLastMs := Slow;
      FGrid.Invalidate;
      UpdateStats;
      Pump(50);
    end;
  UiLog(Format('matrix done: %d pass / %d fail, slowest %d ms', [Pass, Fail, Slow]));
end;

procedure TFormMatrix.RunSingle;
var
  Ms: Integer;
  Why: string;
  PubV, SubV: TMqttVersion;
  Q: TMqttQoS;
begin
  if not FRunning then
  begin
    UiLog('single shot skipped: broker not running');
    Exit;
  end;
  PubV := VersionFromCombo(FCbPubVer);
  SubV := VersionFromCombo(FCbSubVer);
  Q := mqAtLeastOnce;
  case FCbQoS.ItemIndex of
    0: Q := mqAtMostOnce;
    2: Q := mqExactlyOnce;
  end;
  UiLog(Format('single: %s -> %s, QoS%d, %s', [CTag[VerIndex(PubV)],
    CTag[VerIndex(SubV)], Ord(Q), Trim(FEdTopic.Text)]));
  if RunCell(PubV, SubV, Trim(FEdTopic.Text), FEdPayload.Text, Q, Ms, Why) then
    UiLog(Format('single: PASS  %d ms', [Ms]))
  else
    UiLog('single: FAIL  ' + Why);
  UpdateStats;
end;

{ ui events }

procedure TFormMatrix.BtnRunClick(Sender: TObject);
begin
  RunMatrix;
end;

procedure TFormMatrix.BtnClearClick(Sender: TObject);
begin
  ClearMatrix;
  UiLog('matrix cleared');
end;

procedure TFormMatrix.BtnShotClick(Sender: TObject);
begin
  RunSingle;
end;

procedure TFormMatrix.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TFormMatrix.BtnStopClick(Sender: TObject);
begin
  StopBroker;
end;

procedure TFormMatrix.ProtoChanged(Sender: TObject);
begin
  // Shortcut: point both single-shot combos at the same version.
  if FCbPubVer <> nil then
    FCbPubVer.ItemIndex := FCbProto.ItemIndex;
  if FCbSubVer <> nil then
    FCbSubVer.ItemIndex := FCbProto.ItemIndex;
end;

procedure TFormMatrix.FormResize(Sender: TObject);
var
  i, W0, Rest: Integer;
begin
  // Keep the matrix readable at any width: the version column shrinks last and
  // the three data columns share whatever is left.
  if (FGrid = nil) or (FGrid.ColCount < 2) or (FGrid.ClientWidth <= 0) then
    Exit;
  W0 := Round(FGrid.ClientWidth * 0.22);
  if W0 < 92 then
    W0 := 92;
  if W0 > FGrid.ClientWidth - 90 * (FGrid.ColCount - 1) then
    W0 := Max(60, FGrid.ClientWidth div FGrid.ColCount);
  FGrid.ColWidths[0] := W0;
  Rest := FGrid.ClientWidth - W0 - 2;
  for i := 1 to FGrid.ColCount - 1 do
    FGrid.ColWidths[i] := Max(56, Rest div (FGrid.ColCount - 1));
end;

{ Presses run, single shot, clear, stop and start. The matrix run is synchronous
  inside the click, so the grid is already filled when the click returns. }
procedure TFormMatrix.RunClickPass(const FileName: string);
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

  function LogHas(const Needle: string): Boolean;
  var
    k: Integer;
  begin
    Result := False;
    for k := 0 to FLog.Lines.Count - 1 do
      if Pos(Needle, FLog.Lines[k]) > 0 then
        Exit(True);
  end;

  function CellsPass: Boolean;
  var
    cc, rr: Integer;
  begin
    Result := True;
    for cc := 1 to FGrid.ColCount - 1 do
      for rr := 1 to FGrid.RowCount - 1 do
        if Pos('PASS', FGrid.Cells[cc, rr]) <> 1 then
          Exit(False);
  end;

  function CellsEmpty: Boolean;
  var
    cc, rr: Integer;
  begin
    Result := True;
    for cc := 1 to FGrid.ColCount - 1 do
      for rr := 1 to FGrid.RowCount - 1 do
        if FGrid.Cells[cc, rr] <> '' then
          Exit(False);
  end;

begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('=== ' + ChangeFileExt(ExtractFileName(ParamStr(0)), '') + ' / button pass ===');
    SL.Add(Format('wiring: run=%s clear=%s single=%s start=%s stop=%s',
      [BoolToStr(FBtnRun.Enabled, True), BoolToStr(FBtnClear.Enabled, True),
       BoolToStr(FBtnShot.Enabled, True), BoolToStr(FBtnStart.Enabled, True),
       BoolToStr(FBtnStop.Enabled, True)]));

    FBtnRun.Click;
    Pump(300);
    Check('run button fills the 3x3 matrix',
      Format('pass=%d fail=%d, cells="%s"', [FPass, FFail, FGrid.Cells[1, 1]]),
      (FPass = 9) and (FFail = 0) and CellsPass);

    FBtnShot.Click;
    Pump(300);
    Check('single shot button produces a verdict', 'last log="' +
      FLog.Lines[FLog.Lines.Count - 1] + '"',
      LogHas('single: PASS'));

    FBtnClear.Click;
    Pump(200);
    Check('clear button empties the matrix',
      Format('pass=%d fail=%d', [FPass, FFail]),
      (FPass = 0) and (FFail = 0) and CellsEmpty);

    FBtnStop.Click;
    Pump(300);
    Check('stop button stops the broker', Format('state="%s" start=%s',
      [FStateText.Caption, BoolToStr(FBtnStart.Enabled, True)]),
      (not FRunning) and FBtnStart.Enabled);

    FBtnStart.Click;
    Pump(600);
    Check('start button restarts the broker', Format('state="%s" stop=%s',
      [FStateText.Caption, BoolToStr(FBtnStop.Enabled, True)]),
      FRunning and FBtnStop.Enabled);

    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SL.SaveToFile(FileName, TEncoding.UTF8);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormMatrix.TimerTick(Sender: TObject);
begin
  if FClosing or FBusy then
    Exit;

  if (not FClickDone) and (not FClickPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 1200) then
  begin
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

  UpdateStats;
  if FShotPath.IsEmpty and FSelfTestPath.IsEmpty then
    Exit;
  if FShotDone then
    Exit;

  // Two-stage auto mode. Stage 0 runs the matrix; stage 1 (one timer tick
  // later, i.e. after the window has actually painted) captures the result and
  // closes. Snapshotting before the first paint produces an empty image,
  // because windowed controls only draw once they are on screen.
  FBusy := True;
  try
    if not FAutoRan then
    begin
      FAutoRan := True;
      UiLog('auto mode: running the full matrix');
      RunMatrix;
      UpdateStats;
    end
    else
    begin
      FShotDone := True;
      if not FSelfTestPath.IsEmpty then
        WriteSelfTest(FSelfTestPath);
      if not FShotPath.IsEmpty then
        Snapshot(FShotPath);
      Close;
    end;
  finally
    FBusy := False;
  end;
end;

procedure TFormMatrix.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
  Rect: TRect; State: TGridDrawState);
var
  Txt: string;
begin
  Txt := FGrid.Cells[ACol, ARow];
  if (ACol = 0) or (ARow = 0) then
  begin
    FGrid.Canvas.Brush.Color := $00EDEDED;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [fsBold];
    FGrid.Canvas.Font.Color := $00404040;
  end
  else if StartsText('PASS', Txt) then
  begin
    FGrid.Canvas.Brush.Color := $00E8F6E8;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [fsBold];
    FGrid.Canvas.Font.Color := $00308030;
  end
  else if StartsText('FAIL', Txt) then
  begin
    FGrid.Canvas.Brush.Color := $00EEEEFF;
    FGrid.Canvas.FillRect(Rect);
    FGrid.Canvas.Font.Style := [fsBold];
    FGrid.Canvas.Font.Color := $002020C0;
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

  // A narrow window means narrow columns; step the font down and clip the cell
  // so a long "PASS 6 ms" can never bleed into the neighbour column.
  if Rect.Width < 100 then
    FGrid.Canvas.Font.Size := 9
  else
    FGrid.Canvas.Font.Size := 12;

  IntersectClipRect(FGrid.Canvas.Handle, Rect.Left, Rect.Top, Rect.Right, Rect.Bottom);
  try
    DrawText(FGrid.Canvas.Handle, PChar(Txt), Length(Txt), Rect,
      DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS);
  finally
    SelectClipRgn(FGrid.Canvas.Handle, 0);
  end;
end;

procedure TFormMatrix.UiLog(const Text: string);
begin
  if (FLog = nil) or FClosing then
    Exit;
  FLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text);
  while FLog.Lines.Count > CMaxLogLines do
    FLog.Lines.Delete(0);
end;

procedure TFormMatrix.UpdateStats;
begin
  if FStatVal[0] = nil then
    Exit;
  FStatVal[0].Caption := IntToStr(FPass);
  FStatVal[1].Caption := IntToStr(FFail);
  FStatVal[2].Caption := Format('%d ms', [FLastMs]);
  if FBroker <> nil then
  begin
    FStatVal[3].Caption := IntToStr(FBroker.ClientCount);
    FStatVal[4].Caption := Format('%d / %d', [FBroker.MessagesIn, FBroker.MessagesOut]);
  end
  else
  begin
    FStatVal[3].Caption := '0';
    FStatVal[4].Caption := '0 / 0';
  end;
end;

procedure TFormMatrix.Snapshot(const FileName: string);
var
  Bmp: TBitmap;
  Png: TPngImage;
begin
  // The project runs without a visual-styles manifest on purpose: themed
  // controls ignore WM_PRINT, so PaintTo would drop every button and combo box.
  // Classic controls print correctly, which keeps this demo's snapshot as
  // reliable as the rest of the suite.
  Bmp := TBitmap.Create;
  Png := TPngImage.Create;
  try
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

procedure TFormMatrix.WriteSelfTest(const FileName: string);
var
  SL: TStringList;
  c, r, Pass, Fail: Integer;
begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    for r := 1 to FGrid.RowCount - 1 do
      for c := 1 to FGrid.ColCount - 1 do
      begin
        SL.Add(Format('[%s -> %s] %s', [FGrid.Cells[0, r], FGrid.Cells[c, 0],
          FGrid.Cells[c, r]]));
        if StartsText('PASS', FGrid.Cells[c, r]) then
          Inc(Pass)
        else
          Inc(Fail);
      end;
    SL.Add('');
    SL.Add(Format('passed=%d failed=%d', [Pass, Fail]));
    try
      SL.SaveToFile(FileName, TEncoding.UTF8);
      UiLog(Format('selftest written: %d pass / %d fail', [Pass, Fail]));
    except
      on E: Exception do
        UiLog('selftest write failed: ' + E.Message);
    end;
  finally
    SL.Free;
  end;
end;

procedure TFormMatrix.SaveArtifacts;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ParamStr(0));
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    L.Add('broker     : ' + IfThen(FRunning,
      Format('127.0.0.1:%d', [FPort]), 'stopped'));
    L.Add(Format('matrix     : pass=%d fail=%d slowest=%d ms', [FPass, FFail, FLastMs]));
    L.Add('--- matrix cells ---');
    L.Add('            ' + FGrid.Cells[1, 0] + '   ' + FGrid.Cells[2, 0] + '   ' +
      FGrid.Cells[3, 0]);
    L.Add(Format('%-10s  %-10s %-10s %-10s', [FGrid.Cells[0, 1], FGrid.Cells[1, 1],
      FGrid.Cells[2, 1], FGrid.Cells[3, 1]]));
    L.Add(Format('%-10s  %-10s %-10s %-10s', [FGrid.Cells[0, 2], FGrid.Cells[1, 2],
      FGrid.Cells[2, 2], FGrid.Cells[3, 2]]));
    L.Add(Format('%-10s  %-10s %-10s %-10s', [FGrid.Cells[0, 3], FGrid.Cells[1, 3],
      FGrid.Cells[2, 3], FGrid.Cells[3, 3]]));
    L.Add('--- log ---');
    L.AddStrings(FLog.Lines);
    L.SaveToFile(RunLogPath, TEncoding.UTF8);
  finally
    L.Free;
  end;
  if FShotPath.IsEmpty then
    Snapshot(ChangeFileExt(ParamStr(0), '') + '_screen.png');
end;

procedure TFormMatrix.FormClose(Sender: TObject; var Action: TCloseAction);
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
