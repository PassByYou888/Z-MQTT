unit _1106_MqttMatrixDemoForm;

{ Demo 1106 - MQTT interop matrix bench, Lazarus/FPC edition.

  Ported from demos/delphi/_1106_MqttMatrixDemo. One embedded broker and nine
  client pairs: 3.1 / 3.1.1 / 5.0 as publisher rows and the same three as
  subscriber columns. Every cell is a real connect + subscribe + publish +
  receive round trip, so the table answers one question directly: can a 3.1
  publisher talk to a 5.0 subscriber (and the other combinations) through the
  same broker?

  The window also carries a single-shot panel (pick both versions by hand) and a
  protocol cheat sheet, because the version switch is the feature people come
  here to look at.

  Port decisions worth knowing:
  * The whole layout is streamed from _1106_MqttMatrixDemoForm.lfm. Not one
    control is created in code, so the designer and the running window cannot
    drift apart.
  * The original used a TGridPanel for the five statistic cells. LCL has one,
    but its column weights do not survive the .lfm conversion reliably, so the
    cells are plain TPanel children laid out by LayoutStats on every resize.
  * The original snapshot went through PrintWindow. Here SnapshotForm paints the
    window into a bitmap, which is what every other demo in this suite uses.
  * The matrix is synchronous on purpose: each cell is a blocking round trip
    with the message pump running inside Pump/WaitFlag, so the grid is already
    filled when the click handler returns. That keeps -click able to assert on
    the grid instead of on a clock.
  * All file access is relative to the .exe and named after it. -size is stored
    and applied in FormShow, because assigning ClientWidth in the constructor
    makes LCL open the window at desktop size.

  Switches: -shot / -shot:<file> (run the matrix, save PNG, exit),
  -selftest:<txt> (run and dump the 3x3 result), -size:<W>x<H>,
  -click / -click:<file> (press run, single shot, clear, stop, start). Closing
  the window writes <exe>_run.log next to the .exe. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, StrUtils, DateUtils, Math,
  Forms, Controls, Graphics, StdCtrls, ExtCtrls, Grids,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker,
  _1100_Common;

type
  TFormMatrix = class;

  { Event sink for one matrix cell. The subscriber of a cell owns one of these;
    connect/ack/message flags are enough to drive the run. }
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
    { Published: streamed from _1106_MqttMatrixDemoForm.lfm. A published field
      is how the .lfm binds an object to this class, so the names must match. }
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
    { Event handlers, also bound by the .lfm. Only published methods can be. }
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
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
    { -click:<file> presses run, single shot and clear, so the buttons a visitor
      uses are the ones under test, not the internals behind them. }
    FClickPath: string;
    FClickDone: Boolean;
    { Window size asked for on the command line; applied in OnShow. }
    FWantW: Integer;
    FWantH: Integer;
    procedure RunClickPass(const FileName: string);
    function DefaultClickPath: string;
    procedure StartBroker;
    procedure StopBroker;
    procedure UiLog(const Text_: string);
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
    { Layout: the three body cards and the five statistic cells follow the
      window, the matrix columns follow the grid. }
    procedure LayoutStats;
    procedure LayoutBody;
    procedure FitGridColumns;
    procedure LayoutAll;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  FormMatrix: TFormMatrix;

implementation

const
  CTopic = 'matrix/demo';
  CPayload = 'payload from 1106';
  CTag: array[0..2] of string = ('3.1', '3.1.1', '5.0');
  CVer: array[0..2] of TMqttVersion = (mvMqtt31, mvMqtt311, mvMqtt5);
  CMaxLogLines = 500;

{$R *.lfm}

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
  { The original called TEncoding.UTF8.GetString. Utf8TextOf is the same thing
    without pulling System.NetEncoding into an FPC build. }
  MsgText := Utf8TextOf(Payload);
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
  LayoutStats;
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
      FStartTick := Now;
    end
    else if StartsText('-selftest', P) then
    begin
      { Plain -selftest keeps its report next to the .exe like every other
        artifact; the colon form is only for a deliberate override. }
      if (Length(P) > 9) and (P[10] = ':') then
        FSelfTestPath := Copy(P, 11, MaxInt)
      else
        FSelfTestPath := ExeSideFile('_matrix.txt');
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
            { Stored, not applied: see the unit header. }
            FWantW := W;
            FWantH := H;
          end;
        except
          { A malformed -size is ignored on purpose: the .lfm geometry wins. }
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
  Result := ExeSideFile('_screen.png');
end;

function TFormMatrix.RunLogPath: string;
begin
  Result := ExeSideFile('_run.log');
end;

function TFormMatrix.DefaultClickPath: string;
begin
  Result := ExeSideFile('_click.txt');
end;

{ Layout }

procedure TFormMatrix.LayoutStats;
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

{ The body is alLeft card + alClient card + alRight card. The side cards are
  proportional so a wide window gives the matrix more room, with floors that
  keep the single-shot form readable: its edits are 294 px wide by design. }
procedure TFormMatrix.LayoutBody;
var
  W, Shot, Log: Integer;
begin
  if (FBody = nil) or (FCardShot = nil) or (FCardLog = nil) then
    Exit;
  W := FBody.ClientWidth;
  if W < 200 then
    Exit;
  Shot := Max(314, Round(W * 0.24));
  Log := Max(250, Round(W * 0.36));
  { The matrix needs roughly 430 px for four readable columns. Take the space
    back from the log first and never from the single-shot form: its edits are
    294 px wide by design and squeezing them would break that form. }
  if Shot + Log > W - 442 then
    Log := Max(200, W - 442 - Shot);
  if Shot + Log > W - 300 then
    Shot := Max(300, W - 300 - Log);
  FCardShot.Width := Shot;
  FCardLog.Width := Log;
end;

{ Keep the matrix readable at any width: the version column shrinks last and
  the three data columns share whatever is left. Kept from the original. }
procedure TFormMatrix.FitGridColumns;
var
  i, W0, Rest: Integer;
begin
  if (FGrid = nil) or (FGrid.ColCount < 2) or (FGrid.ClientWidth <= 0) then
    Exit;
  W0 := Round(FGrid.ClientWidth * 0.24);
  if W0 < 92 then
    W0 := 92;
  if W0 > FGrid.ClientWidth - 70 * (FGrid.ColCount - 1) then
    W0 := Max(64, FGrid.ClientWidth div FGrid.ColCount);
  FGrid.ColWidths[0] := W0;
  Rest := FGrid.ClientWidth - W0 - 2;
  for i := 1 to FGrid.ColCount - 1 do
    FGrid.ColWidths[i] := Max(84, Rest div (FGrid.ColCount - 1));
end;

procedure TFormMatrix.LayoutAll;
begin
  LayoutStats;
  LayoutBody;
  FitGridColumns;
end;

procedure TFormMatrix.FormResize(Sender: TObject);
begin
  LayoutAll;
end;

procedure TFormMatrix.FormShow(Sender: TObject);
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
  LayoutAll;
  StartBroker;
  if FShotPath <> '' then
    UiLog('shot mode: the matrix runs once the window is on screen')
  else if FSelfTestPath <> '' then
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
  { 1883 first so an external client could join in, but never fail on it: the
    demo must run on a machine where something else already owns the port. }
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

{ Runs the message loop for a while. The matrix is synchronous, so this is what
  keeps the window alive and the client callbacks flowing between cells. }
procedure TFormMatrix.Pump(Ms: Integer);
begin
  PumpMessages(Ms);
end;

function TFormMatrix.WaitFlag(var Flag: Boolean; TimeoutMs: Integer): Boolean;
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

function TFormMatrix.RunCell(PubV, SubV: TMqttVersion; const Topic, Payload: string;
  const Q: TMqttQoS; out Ms: Integer; out Why: string): Boolean;
var
  Sub, Pub: TMqttClient;
  SubSink, PubSink: TCellSink;
  T0: UInt64;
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
    Sub.OnConnected := @SubSink.Conn;
    Sub.OnSubAck := @SubSink.Ack;
    Sub.OnMessage := @SubSink.Msg;
    Sub.OnError := @SubSink.Err;
    Sub.Options.ClientID := Utf8ToMqttText('mx-sub-' + CTag[VerIndex(SubV)]);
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
    Pub.OnConnected := @PubSink.Conn;
    Pub.OnError := @PubSink.Err;
    Pub.Options.ClientID := Utf8ToMqttText('mx-pub-' + CTag[VerIndex(PubV)]);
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

    T0 := GetTickCount64;
    { QoS 0 publishes carry no packet id, so a 0 result is normal there; only a
      non-zero return plus a real LastError means failure. }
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
    Ms := Integer(GetTickCount64 - T0);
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
  { Every cell publishes on its own filter mx/<publisher>/<subscriber>, which is
    what makes the round trip per-cell rather than a broadcast. The topic is
    logged once here instead of on all nine lines: at 12 pt a line carrying both
    the verdict and the topic wraps in a narrow window. }
  UiLog(Format('topics: mx/<pub>/<sub>, e.g. %s',
    [Format('mx/%s/%s', [CTag[0], CTag[2]])]));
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
        UiLog(Format('%s -> %s  PASS  %d ms', [CTag[p], CTag[s], Ms]));
      end
      else
      begin
        Inc(Fail);
        FGrid.Cells[s + 1, p + 1] := 'FAIL';
        UiLog(Format('%s -> %s  FAIL  %s  (%s)', [CTag[p], CTag[s], Why, Topic]));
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
  { Shortcut: point both single-shot combos at the same version. }
  if FCbPubVer <> nil then
    FCbPubVer.ItemIndex := FCbProto.ItemIndex;
  if FCbSubVer <> nil then
    FCbSubVer.ItemIndex := FCbProto.ItemIndex;
end;

{ Presses run, single shot, clear, stop and start. The matrix run is synchronous
  inside the click, so the grid is already filled when the click returns. }
procedure TFormMatrix.RunClickPass(const FileName: string);
var
  SL: TStringList;
  Pass, Fail: Integer;
  LastLine: string;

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
    LastLine := '';
    SL.Add('=== ' + ExeBaseName + ' / button pass ===');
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
    if FLog.Lines.Count > 0 then
      LastLine := FLog.Lines[FLog.Lines.Count - 1];
    Check('single shot button produces a verdict', 'last log="' + LastLine + '"',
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
    SaveTextFile(SL, FileName);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormMatrix.TimerTick(Sender: TObject);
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
  if (FShotPath = '') and (FSelfTestPath = '') then
    Exit;
  if FShotDone then
    Exit;

  { Two-stage auto mode. Stage 0 runs the matrix; stage 1 (one timer tick later,
    i.e. after the window has actually painted) captures the result and closes.
    Snapshotting before the first paint produces an empty image, because
    windowed controls only draw once they are on screen. }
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
      if FSelfTestPath <> '' then
        WriteSelfTest(FSelfTestPath);
      if FShotPath <> '' then
        Snapshot(FShotPath);
      Close;
    end;
  finally
    FBusy := False;
  end;
end;

{ Cells are painted here so the verdict reads at a glance: fixed headers grey,
  PASS green, FAIL blue, pending grey text on white. The original clipped with
  GDI and stepped the font down in narrow columns; LCL's TextRect with
  EndEllipsis does both without a clip region, and the font stays at the grid's
  own size so the demo keeps readable text at every window width. }
procedure TFormMatrix.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
  Rect: TRect; State: TGridDrawState);
var
  Txt: string;
  TS: TTextStyle;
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

  TS := FGrid.Canvas.TextStyle;
  TS.Alignment := taCenter;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.EndEllipsis := True;
  TS.Clipping := True;
  TS.WordBreak := False;
  FGrid.Canvas.TextRect(Rect, Rect.Left, Rect.Top, Txt, TS);
end;

procedure TFormMatrix.UiLog(const Text_: string);
begin
  if (FLog = nil) or FClosing then
    Exit;
  FLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + Text_);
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
begin
  SnapshotForm(Self, FileName);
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
    SaveTextFile(SL, FileName);
    UiLog(Format('selftest written: %d pass / %d fail', [Pass, Fail]));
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
    L.Add('exe        : ' + ExeBaseName);
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    { Panel bounds in the log: this is how the unattended pass proves that the
      three body cards really fill the client area and that nothing overlaps. }
    L.Add(Format('layout     : head %d..%d  stats %d..%d  body %d..%d (%dx%d)  bottom %d..%d',
      [FHead.Top, FHead.Top + FHead.Height,
       FStats.Top, FStats.Top + FStats.Height,
       FBody.Top, FBody.Top + FBody.Height, FBody.Width, FBody.Height,
       FBottom.Top, FBottom.Top + FBottom.Height]));
    if FRunning then
      L.Add(Format('broker     : 127.0.0.1:%d', [FPort]))
    else
      L.Add('broker     : stopped');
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

procedure TFormMatrix.FormClose(Sender: TObject; var CloseAction: TCloseAction);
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
