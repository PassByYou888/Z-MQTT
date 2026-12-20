unit _1101_MqttBrokerDemoForm;

{ Demo 1101 - embedded MQTT broker, interactive VCL edition.

  What a human does here:
    1. press "Start broker"      -> an embedded broker listens on loopback
    2. press "Add subscriber"    -> a client subscribes to demo/1101/#
    3. type a payload and press "Publish" -> subscribers receive it live

  Design notes:
  - Standard VCL only. The form is built in code through CreateNew, so there is
    no .dfm and the layout survives Delphi upgrades.
  - Library callbacks run on library threads; every callback marshals to the UI
    thread with TThread.Queue and only touches UI state through TFormBroker.
  - The timer polls broker counters instead of having callbacks push statistics:
    one place reads shared state, the rest of the UI stays passive.
  - Optional unattended mode: -shot:<path> renders the window to PNG after the
    demo has produced traffic, then exits. Used to refresh the screenshot
    evidence without a human in front of the screen. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Winapi.Windows, Winapi.Messages,
  System.SysUtils, System.Classes, System.DateUtils, System.StrUtils, System.Math,
  System.Types, System.UITypes,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Grids,
  Vcl.Imaging.pngimage,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker;

type
  TFormBroker = class;

  /// One client's event sink. The library exposes "of object" callbacks, so each
  /// client needs its own instance to know which client id fired.
  TClientHook = class
  private
    FOwner: TFormBroker;
    FClientID: string;
    FFilter: string;
  public
    constructor Create(AOwner: TFormBroker; const AClientID, AFilter: string);
    procedure HandleLog(const Level: TMqttLogLevel; const Text: string);
    procedure HandleConnected(Sender: TObject);
    procedure HandleMessage(Sender: TObject; const Topic: string;
      const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
    /// SUBACK carries the QoS the broker actually granted, which may be lower
    /// than the one requested; the table must show the granted value.
    procedure HandleSubAck(Sender: TObject; const PacketID: Word;
      const Codes: TBytes);
    procedure HandleError(Sender: TObject; const Text: string);
  end;

  /// UI row for one demo client.
  TClientRow = class
  public
    Client: TMqttClient;
    Hook: TClientHook;
    ClientID: string;
    Filter: string;
    /// Protocol version the client was created with. Kept per row because the
    /// demo lets each new client pick its own version: the broker has to serve
    /// 3.1, 3.1.1 and 5.0 peers at the same time.
    Version: TMqttVersion;
    /// QoS actually granted by SUBACK, not the request: a broker may downgrade.
    GrantedQoS: TMqttQoS;
    Received: Integer;
    Subscribed: Boolean;
    /// True when this row was created as a subscriber; the actual SUBSCRIBE is
    /// sent from the CONNACK callback, not from the connect call.
    WantSubscribe: Boolean;
  end;

  TFormBroker = class(TForm)
    { Published on purpose: the .dfm streams these by name, so the designer owns
      the layout and this unit only reads the values back. }
    FHead: TPanel;
    FTitle: TLabel;
    FSubtitle: TLabel;
    FParams: TPanel;
    FStats: TGridPanel;
    FLeft: TPanel;
    FRight: TPanel;
    FLogPanel: TPanel;
    FLogCaption: TLabel;
    FLog: TMemo;
    FGrid: TStringGrid;
    FStatusLight: TShape;
    FStatusText: TLabel;
    FEdHost: TEdit;
    FEdPort: TEdit;
    FEdWorkers: TEdit;
    /// Protocol version handed to every client the demo creates from now on.
    FCbProto: TComboBox;
    FBtnStart: TButton;
    FBtnStop: TButton;
    FBtnAddSub: TButton;
    FBtnAddPub: TButton;
    FBtnDropAll: TButton;
    FEdTopic: TEdit;
    FEdPayload: TEdit;
    FCbQoS: TComboBox;
    FCbRetain: TCheckBox;
    FCbAuto: TCheckBox;
    FBtnPublish: TButton;
    FHint: TMemo;
    FHintBox: TScrollBox;
    FGridHint: TLabel;
    FBtnRow: TPanel;
    FRuleRow0: TPanel;
    FRuleRow1: TPanel;
    FRuleRow2: TPanel;
    FRuleRow3: TPanel;
    FLabelHost: TLabel;
    FLabelPort: TLabel;
    FLabelWorkers: TLabel;
    FLabelProto: TLabel;
    FLabelTopic: TLabel;
    FLabelPayload: TLabel;
    FLabelQoS: TLabel;
    FBody: TPanel;
    FGridHintBar: TPanel;
    FStatCell0: TPanel;
    FStatCell1: TPanel;
    FStatCell2: TPanel;
    FStatCell3: TPanel;
    FStatCell4: TPanel;
    FStatCell5: TPanel;
    FStatCaption0: TLabel;
    FStatCaption1: TLabel;
    FStatCaption2: TLabel;
    FStatCaption3: TLabel;
    FStatCaption4: TLabel;
    FStatCaption5: TLabel;
    FStatValue0: TLabel;
    FStatValue1: TLabel;
    FStatValue2: TLabel;
    FStatValue3: TLabel;
    FStatValue4: TLabel;
    FStatValue5: TLabel;
    FTimer: TTimer;
    { Event handlers referenced from the .dfm; a form designer can only bind
      published methods, so they sit next to the components, not in private. }
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure TimerTick(Sender: TObject);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure BtnAddSubClick(Sender: TObject);
    procedure BtnAddPubClick(Sender: TObject);
    procedure BtnDropAllClick(Sender: TObject);
    procedure BtnPublishClick(Sender: TObject);
  private
    FBroker: TMqttBroker;
    FRows: TList;
    /// Client IDs the broker accepted that this demo did not create itself
    /// (1102, mosquitto_sub, whatever points at the port). Kept so the counter
    /// and the table can be explained instead of disagreeing silently.
    FExtIDs: TStringList;
    /// Six value labels streamed from the .dfm, addressed by index so the counter
    /// update stays a loop instead of six copy/pasted lines.
    FStatValue: array[0..5] of TLabel;
    FRuleRow: array[0..3] of TPanel;
    FRunning: Boolean;
    FClosing: Boolean;
    FPublishCount: Integer;
    FReceiveCount: Integer;
    FLastTick: TDateTime;
    FLastGridRefresh: TDateTime;
    FShotPath: string;
    FShotDone: Boolean;
    FStartTick: TDateTime;
    /// -click:<file> drives the real buttons instead of calling the internals,
    /// so an unattended run still proves the wiring a mouse would use.
    FClickPath: string;
    FClickDone: Boolean;
    /// Bounded message pump: lets the async broker deliver while the click pass
    /// waits, without blocking the window the pass is clicking on.
    procedure Pump(const Ms: Integer);
    procedure RunClickPass(const FileName: string);
    function DefaultClickPath: string;
    procedure RefreshGrid;
    procedure UpdateStatus;
    procedure StartBroker;
    procedure StopBroker;
    procedure DropAllClients;
    function AddClient(const AClientID, AFilter: string; const Subscribe: Boolean): TClientRow;
    function Publish(const ATopic, APayload: string; const AQoS: TMqttQoS;
      const ARetain: Boolean): Boolean;
    /// Reads the version combo. Falls back to 3.1.1 when the UI is not built
    /// yet, so a headless construction path cannot dereference nil.
    function VersionFromCombo: TMqttVersion;
    procedure UiLog(const Text: string);
    procedure Snapshot(const FileName: string);
    /// Reads -shot / -shot:<file> / -size:<W>x<H>. Kept in one place so every
    /// demo of this suite reacts to the same switches.
    procedure ParseCommandLine;
    /// "<exe name>" without folder or extension; every artifact is written as
    /// <exe name>_<what>.<ext> next to the executable, so a copy of the exe in
    /// any folder produces its own self-describing files.
    function ExeBaseName: string;
    function DefaultShotPath: string;
    function RunLogPath: string;
    /// Writes <exe>_run.log and, when the -shot timer did not already do it,
    /// <exe>_screen.png. Called from OnClose while the window still exists.
    procedure SaveArtifacts;
    /// Column captions live here because the grid is streamed empty.
    procedure SetupGrid;
    /// Called by a hook, always on the UI thread.
    procedure OnHookConnected(const ClientID: string);
    procedure OnHookMessage(const ClientID, Topic, Payload: string; const QoS: TMqttQoS);
    procedure OnHookState(const ClientID, Text: string);
    procedure OnHookSubAck(const ClientID: string; const Codes: TBytes);
    /// Broker-level events. They fire on a reactor thread, so each one hops to
    /// the UI thread and only then touches FExtIDs / the log. Without these the
    /// grid used to show 2 rows while the counter said 3 as soon as an outside
    /// client (the 1102 demo) connected, which reads as a bug.
    procedure BrokerClientConnected(Sender: TObject; const ClientID: string);
    procedure BrokerClientDisconnected(Sender: TObject; const ClientID: string);
    /// Logs publishes that came from outside clients only: a demo row already
    /// reports its own traffic through its client hook, and logging both would
    /// show every message twice.
    procedure BrokerMessage(Sender: TObject; const ClientID, Topic: string;
      const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
    procedure ExtClientPublished(const ClientID, Topic, Payload: string;
      const QoS: TMqttQoS; const Retain: Boolean);
    function RowExists(const ClientID: string): Boolean;
    procedure ExtClientArrived(const ClientID: string);
    procedure ExtClientLeft(const ClientID: string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  FormBroker: TFormBroker;

implementation

{$R *.dfm}

const
  CDefaultTopic = 'demo/1101/hello';
  CMaxLogLines = 500;
  CShotDelayMs = 4500;
  /// Long enough for the window to be fully shown, short enough that an
  /// unattended button pass still finishes quickly.
  CClickDelayMs = 1500;

/// Short label used in the client table and the log. The wire names are the
/// ones a protocol engineer looks for, not the marketing names.
function VersionTagOf(const V: TMqttVersion): string;
begin
  case V of
    mvMqtt31: Result := '3.1';
    mvMqtt311: Result := '3.1.1';
  else
    Result := '5.0';
  end;
end;

function LevelTag(const L: TMqttLogLevel): string;begin
  case L of
    mllDebug: Result := 'DBG';
    mllInfo: Result := 'INF';
    mllWarning: Result := 'WRN';
  else
    Result := 'ERR';
  end;
end;

{ TClientHook }

constructor TClientHook.Create(AOwner: TFormBroker; const AClientID, AFilter: string);
begin
  inherited Create;
  FOwner := AOwner;
  FClientID := AClientID;
  FFilter := AFilter;
end;

procedure TClientHook.HandleLog(const Level: TMqttLogLevel; const Text: string);
begin
  if Level < mllInfo then
    Exit;
  FOwner.OnHookState(FClientID, '[' + LevelTag(Level) + '] ' + Text);
end;

procedure TClientHook.HandleConnected(Sender: TObject);
var
  ID: string;
begin
  ID := FClientID;
  TThread.Queue(nil,
    procedure
    begin
      FOwner.OnHookConnected(ID);
    end);
end;

procedure TClientHook.HandleMessage(Sender: TObject; const Topic: string;
  const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
var
  ID, TP, Body: string;
  Q: TMqttQoS;
begin
  ID := FClientID;
  TP := Topic;
  Q := QoS;
  Body := TEncoding.UTF8.GetString(Payload);
  TThread.Queue(nil,
    procedure
    begin
      FOwner.OnHookMessage(ID, TP, Body, Q);
    end);
end;

procedure TClientHook.HandleSubAck(Sender: TObject; const PacketID: Word;
  const Codes: TBytes);
var
  ID: string;
  Copy: TBytes;
begin
  ID := FClientID;
  Copy := Codes;
  TThread.Queue(nil,
    procedure
    begin
      FOwner.OnHookSubAck(ID, Copy);
    end);
end;

procedure TClientHook.HandleError(Sender: TObject; const Text: string);
var
  ID: string;
begin
  ID := FClientID;
  TThread.Queue(nil,
    procedure
    begin
      FOwner.OnHookState(ID, 'ERROR ' + Text);
    end);
end;

{ TFormBroker - construction }

constructor TFormBroker.Create(AOwner: TComponent);
begin
  // The layout is streamed from _1101_MqttBrokerDemoForm.dfm; the constructor
  // only prepares state and reads the optional command line switches.
  inherited Create(AOwner);

  ParseCommandLine;

  // The four card rows are streamed as four separate panels; the layout helpers
  // address them through one array.
  FRuleRow[0] := FRuleRow0;
  FRuleRow[1] := FRuleRow1;
  FRuleRow[2] := FRuleRow2;
  FRuleRow[3] := FRuleRow3;

  FStatValue[0] := FStatValue0;
  FStatValue[1] := FStatValue1;
  FStatValue[2] := FStatValue2;
  FStatValue[3] := FStatValue3;
  FStatValue[4] := FStatValue4;
  FStatValue[5] := FStatValue5;

  if FStartTick = 0 then
    FStartTick := Now;

  FRows := TList.Create;
  FExtIDs := TStringList.Create;
  FExtIDs.CaseSensitive := False;

  SetupGrid;

  // Start immediately: a demo window that says "not running" makes the person
  // who opened it hunt for the first button. The button stays as stop/start.
  StartBroker;
end;

destructor TFormBroker.Destroy;
begin
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
  FreeAndNil(FRows);
  FreeAndNil(FExtIDs);
  inherited Destroy;
end;

{ TFormBroker - artifacts next to the executable }

function TFormBroker.ExeBaseName: string;
begin
  // ParamStr(0), never a literal path: the exe and its files travel together.
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  if Result = '' then
    Result := 'mqtt1101';
end;

function TFormBroker.DefaultShotPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + ExeBaseName + '_screen.png';
end;

function TFormBroker.RunLogPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + ExeBaseName + '_run.log';
end;

function TFormBroker.DefaultClickPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + ExeBaseName + '_click.txt';
end;

procedure TFormBroker.ParseCommandLine;
var
  i, Sep, W, H: Integer;
  P: string;
begin
  FStartTick := Now;
  for i := 1 to ParamCount do
  begin
    P := ParamStr(i);
    if SameText(P, '-shot') then
      // Bare switch: the evidence file lands next to the exe under its own name.
      FShotPath := DefaultShotPath
    else if StartsText('-shot:', P) then
      FShotPath := Copy(P, Length('-shot:') + 1, MaxInt)
    else if StartsText('-size:', P) then
    begin
      // -size:1024x680 opens at a chosen client size. Anchor work can only be
      // judged at a size other than the design one, and this keeps that check
      // automated (the demo screenshots itself) instead of needing a hand drag.
      P := Copy(P, Length('-size:') + 1, MaxInt);
      Sep := Pos('x', LowerCase(P));
      if Sep > 1 then
      begin
        W := StrToIntDef(Copy(P, 1, Sep - 1), 0);
        H := StrToIntDef(Copy(P, Sep + 1, MaxInt), 0);
        if (W >= 320) and (H >= 240) then
        begin
          ClientWidth := W;
          ClientHeight := H;
        end;
      end;
    end
    else if StartsText('-click:', P) then
      // Evidence file for the button pass, written next to the exe by default.
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := DefaultClickPath;
  end;
end;

procedure TFormBroker.SetupGrid;
begin
  // Headers are the only grid content that is design, everything else is data.
  FGrid.Cells[0, 0] := '客户端 ID';
  FGrid.Cells[1, 0] := '协议';
  FGrid.Cells[2, 0] := '订阅过滤器';
  FGrid.Cells[3, 0] := '收到';
  FGrid.Cells[4, 0] := 'QoS';
  FGrid.Cells[5, 0] := '会话';
  FGrid.Cells[6, 0] := '状态';
  FGrid.Row := 0;
end;

procedure TFormBroker.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  // The window still exists here, which is the only moment PaintTo is safe.
  SaveArtifacts;
end;

procedure TFormBroker.SaveArtifacts;
var
  LogText: TStringList;
begin
  try
    LogText := TStringList.Create;
    try
      LogText.Add('=== ' + ExeBaseName + ' / MQTT 1101 embedded broker ===');
      LogText.Add('exe      : ' + ParamStr(0));
      LogText.Add('started  : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
      LogText.Add('stopped  : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      if FBroker <> nil then
        LogText.Add(Format('broker   : port=%d workers=%d', [FBroker.Port, FBroker.WorkerCount]))
      else
        LogText.Add('broker   : not running at exit');
      LogText.Add(Format('counters : published=%d received=%d', [FPublishCount, FReceiveCount]));
      LogText.Add('--- window log ---');
      LogText.AddStrings(FLog.Lines);
      LogText.SaveToFile(RunLogPath, TEncoding.UTF8);
    finally
      LogText.Free;
    end;
  except
    // A read only folder must not block shutting the demo down.
  end;

  // The -shot timer already captured the window; do not overwrite it blindly.
  if not FShotDone then
  begin
    FShotDone := True;
    Snapshot(DefaultShotPath);
  end;
end;

{ TFormBroker - unattended button pass }

procedure TFormBroker.Pump(const Ms: Integer);
var
  T0: TDateTime;
begin
  // The broker delivers on its own threads and hands the result over through
  // TThread.Queue; without pumping, the grid would still be empty when the pass
  // looks at it and the run would report a false failure.
  T0 := Now;
  while MilliSecondsBetween(T0, Now) < Ms do
  begin
    Sleep(20);
    Application.ProcessMessages;
  end;
end;

procedure TFormBroker.RunClickPass(const FileName: string);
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

  function RxOf(const ClientID: string): Integer;
  var
    r: Integer;
  begin
    // -1 means the row is gone, which is different from "received nothing".
    Result := -1;
    for r := 1 to FGrid.RowCount - 1 do
      if SameText(FGrid.Cells[0, r], ClientID) then
        Exit(StrToIntDef(FGrid.Cells[3, r], -1));
  end;

  function DataRows: Integer;
  begin
    Result := FGrid.RowCount - 1;
  end;

  procedure DumpRows(const Tag: string);
  var
    r: Integer;
  begin
    SL.Add('-- ' + Tag + ' --');
    for r := 1 to FGrid.RowCount - 1 do
      SL.Add(Format('  %s | %s | %s | rx=%s | qos=%s | %s | %s',
        [FGrid.Cells[0, r], FGrid.Cells[1, r], FGrid.Cells[2, r],
         FGrid.Cells[3, r], FGrid.Cells[4, r], FGrid.Cells[5, r],
         FGrid.Cells[6, r]]));
  end;

var
  Before, After, RowsBefore: Integer;
begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('=== ' + ExeBaseName + ' / button pass ===');
    SL.Add(Format('wiring: start=%s stop=%s addSub=%s addPub=%s publish=%s',
      [BoolToStr(FBtnStart.Enabled, True), BoolToStr(FBtnStop.Enabled, True),
       BoolToStr(FBtnAddSub.Enabled, True), BoolToStr(FBtnAddPub.Enabled, True),
       BoolToStr(FBtnPublish.Enabled, True)]));

    // The auto publish checkbox would add traffic the pass cannot account for,
    // so it is cleared first, the same way a tester would before counting.
    FCbAuto.Checked := False;
    Pump(600);
    RefreshGrid;

    RowsBefore := DataRows;
    FBtnAddSub.Click;
    Pump(900);
    RefreshGrid;
    Check('add subscriber button',
      Format('rows %d -> %d', [RowsBefore, DataRows]),
      DataRows = RowsBefore + 1);

    Before := RxOf('demo-sub-a');
    FBtnPublish.Click;
    Pump(1500);
    RefreshGrid;
    After := RxOf('demo-sub-a');
    Check('publish button reaches the subscriber',
      Format('demo-sub-a rx %d -> %d', [Before, After]),
      (Before >= 0) and (After > Before));
    DumpRows('after clicking publish');

    FBtnStop.Click;
    Pump(700);
    Check('stop button stops the broker',
      Format('running=%s startEnabled=%s', [BoolToStr(FRunning, True),
        BoolToStr(FBtnStart.Enabled, True)]),
      (not FRunning) and FBtnStart.Enabled);

    FBtnStart.Click;
    Pump(1400);
    RefreshGrid;
    Check('start button brings the broker back',
      Format('running=%s rows=%d port=%s', [BoolToStr(FRunning, True),
        DataRows, FEdPort.Text]),
      FRunning and (DataRows >= 2));
    DumpRows('after clicking stop then start');

    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SL.SaveToFile(FileName, TEncoding.UTF8);
    UiLog(Format('click pass done: pass=%d fail=%d', [Pass, Fail]));
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormBroker.StartBroker;
var
  Err, Host: string;
  PortNo: Word;
  PortInt, Workers: Integer;
begin
  if FRunning then
    Exit;

  Host := Trim(FEdHost.Text);
  if Host = '' then
    Host := '127.0.0.1';

  if not TryStrToInt(Trim(FEdPort.Text), PortInt) then
    PortInt := 0;
  if PortInt < 0 then
    PortInt := 0;
  PortNo := Word(PortInt and $FFFF);

  Workers := StrToIntDef(Trim(FEdWorkers.Text), 4);
  if Workers < 1 then
    Workers := 1;
  if Workers > 64 then
    Workers := 64;

  FBroker := TMqttBroker.Create;
  try
    FBroker.WorkerCount := Workers;
    if not FBroker.Start(Host, PortNo, Err) then
    begin
      // 1883 is what the client demo (1102, external mode) defaults to, so the
      // broker starts there. If something else already holds the number, fall
      // back to an OS-assigned port instead of failing the whole run.
      if PortNo = 0 then
      begin
        UiLog('FATAL: broker start failed: ' + Err);
        FreeAndNil(FBroker);
        FStatusText.Caption := '启动失败';
        FStatusLight.Brush.Color := $002828C8;
        Exit;
      end;
      UiLog(Format('port %d unavailable (%s), retrying on an ephemeral port', [PortNo, Err]));
      FreeAndNil(FBroker);
      FBroker := TMqttBroker.Create;
      FBroker.WorkerCount := Workers;
      if not FBroker.Start(Host, 0, Err) then
      begin
        UiLog('FATAL: broker start failed: ' + Err);
        FreeAndNil(FBroker);
        FStatusText.Caption := '启动失败';
        FStatusLight.Brush.Color := $002828C8;
        Exit;
      end;
    end;
  except
    on E: Exception do
    begin
      UiLog('FATAL: broker raised ' + E.ClassName + ': ' + E.Message);
      FreeAndNil(FBroker);
      Exit;
    end;
  end;

  FRunning := True;
  // Subscribe to the broker's own view of the world *after* Start succeeded.
  // Demo clients get their own hooks, but an outside client (1102 in external
  // mode, a mosquitto_sub, anything) only shows up here.
  FBroker.OnClientConnected := BrokerClientConnected;
  FBroker.OnClientDisconnected := BrokerClientDisconnected;
  FBroker.OnMessage := BrokerMessage;
  if FExtIDs <> nil then
      FExtIDs.Clear;
  FEdPort.Text := IntToStr(FBroker.Port);
  FEdPort.Enabled := False;
  FEdHost.Enabled := False;
  FEdWorkers.Enabled := False;
  FBtnStart.Enabled := False;
  FBtnStop.Enabled := True;
  FBtnAddSub.Enabled := True;
  FBtnAddPub.Enabled := True;
  FBtnPublish.Enabled := True;

  FStatusLight.Brush.Color := $0040A040;
  FStatusText.Font.Color := $0040A040;
  FStatusText.Caption := Format('监听 %s:%d', [Host, FBroker.Port]);

  UiLog(Format('broker listening on %s:%d  backend=%s  workers=%d',
    [Host, FBroker.Port, FBroker.TransportBackend, FBroker.WorkerCount]));
  UiLog('next: press "Add subscriber" then "Publish".');

  // A subscriber and a publisher right away, so the window is never empty: a
  // demo that starts blank looks broken to the person who just opened it.
  AddClient('demo-sub-a', 'demo/1101/#', True);
  AddClient('demo-pub', '', False);
  FLastTick := Now;

  if not FShotPath.IsEmpty then
  begin
    // Evidence run: make sure the screenshot shows traffic, not an empty grid.
    Publish(CDefaultTopic, 'retained sample payload', mqAtLeastOnce, True);
    Publish(CDefaultTopic, 'first live message', mqAtLeastOnce, False);
    Publish('demo/1101/only-a', 'topic filter sample', mqAtMostOnce, False);
    FCbAuto.Checked := True;
  end;
end;

procedure TFormBroker.StopBroker;
begin
  DropAllClients;
  if FBroker <> nil then
  begin
    // Detach first: Stop() tears down the reactors, and a queued notification
    // arriving afterwards would look at a broker that no longer exists.
    FBroker.OnClientConnected := nil;
    FBroker.OnClientDisconnected := nil;
    FBroker.OnMessage := nil;
    FBroker.Stop;
    FreeAndNil(FBroker);
  end;
  if FExtIDs <> nil then
      FExtIDs.Clear;
  FRunning := False;
  if not FClosing then
  begin
    FEdHost.Enabled := True;
    FEdWorkers.Enabled := True;
    FEdPort.Enabled := True;
    FBtnStart.Enabled := True;
    FBtnStop.Enabled := False;
    FBtnAddSub.Enabled := False;
    FBtnAddPub.Enabled := False;
    FBtnPublish.Enabled := False;
    FStatusLight.Brush.Color := $00BDBDBD;
    FStatusText.Font.Color := $00606060;
    FStatusText.Caption := '已停止';
  end;
end;

function TFormBroker.VersionFromCombo: TMqttVersion;
begin
  if FCbProto = nil then
      Exit(mvMqtt311);
  case FCbProto.ItemIndex of
    0: Result := mvMqtt31;
    1: Result := mvMqtt311;
  else
    Result := mvMqtt5;
  end;
end;

function TFormBroker.AddClient(const AClientID, AFilter: string;
  const Subscribe: Boolean): TClientRow;
var
  Row: TClientRow;
begin
  Result := nil;
  if (FBroker = nil) or (not FRunning) then
  begin
    UiLog('add client skipped: broker is not running');
    Exit;
  end;

  Row := TClientRow.Create;
  Row.ClientID := AClientID;
  Row.Filter := AFilter;
  Row.WantSubscribe := Subscribe and (AFilter <> '');
  Row.Version := VersionFromCombo;
  Row.GrantedQoS := mqAtLeastOnce;

  Row.Client := TMqttClient.Create;
  Row.Client.Options.ClientID := AClientID;
  // Per-client version: the broker serves all three at once, so one demo can
  // hold a 3.1 peer and a 5.0 peer on the same socket pool.
  Row.Client.Options.Version := Row.Version;
  Row.Client.Options.CleanStart := True;
  Row.Client.Options.KeepAlive := 60;
  Row.Client.LogLevel := mllWarning;
  Row.Client.AutoReconnect := False;

  Row.Hook := TClientHook.Create(Self, AClientID, AFilter);
  Row.Client.OnLog := Row.Hook.HandleLog;
  Row.Client.OnConnected := Row.Hook.HandleConnected;
  Row.Client.OnMessage := Row.Hook.HandleMessage;
  Row.Client.OnSubAck := Row.Hook.HandleSubAck;
  Row.Client.OnError := Row.Hook.HandleError;

  FRows.Add(Row);

  if not Row.Client.Connect(Trim(FEdHost.Text), FBroker.Port) then
  begin
    UiLog(Format('[%s] connect failed: %s', [AClientID, Row.Client.LastError]));
    Row.Subscribed := False;
  end
  else
  begin
    UiLog(Format('[%s] connected with MQTT %s', [AClientID, VersionTagOf(Row.Version)]));
    // Do not subscribe here. Connect() returns as soon as TCP is up, the client
    // reaches "connected" only on CONNACK, and Subscribe() refuses in between
    // ("subscribe while not connected"). The subscription is issued from
    // OnHookConnected instead, which is exactly the CONNACK callback.
    Row.Subscribed := False;
  end;

  RefreshGrid;
  Result := Row;
end;

procedure TFormBroker.DropAllClients;
var
  i: Integer;
  Row: TClientRow;
begin
  if FRows = nil then
    Exit;
  for i := FRows.Count - 1 downto 0 do
  begin
    Row := TClientRow(FRows[i]);
    try
      if Row.Client <> nil then
      begin
        Row.Client.Disconnect;
        Row.Client.OnLog := nil;
        Row.Client.OnConnected := nil;
        Row.Client.OnMessage := nil;
        Row.Client.OnSubAck := nil;
        Row.Client.OnError := nil;
        FreeAndNil(Row.Client);
      end;
    except
      on E: Exception do
        UiLog('drop failed: ' + E.Message);
    end;
    FreeAndNil(Row.Hook);
    Row.Free; // not FreeAndNil: Row is typed
    FRows.Delete(i);
  end;
  RefreshGrid;
end;

function TFormBroker.Publish(const ATopic, APayload: string;
  const AQoS: TMqttQoS; const ARetain: Boolean): Boolean;
var
  i, Sender: Integer;
  Row: TClientRow;
  PID: Word;
  Done: Boolean;
begin
  Result := False;
  if (not FRunning) or (FRows = nil) then
    Exit;

  // Publish through the first non-subscribed client, i.e. the "publisher".
  // Falling back to any client keeps the button useful after a manual drop.
  Sender := -1;
  for i := 0 to FRows.Count - 1 do
  begin
    Row := TClientRow(FRows[i]);
    if (not Row.Subscribed) and Row.Client.Connected then
    begin
      Sender := i;
      Break;
    end;
  end;
  Done := Sender >= 0;
  if not Done then
    for i := 0 to FRows.Count - 1 do
    begin
      Row := TClientRow(FRows[i]);
      if Row.Client.Connected then
      begin
        Sender := i;
        Done := True;
        Break;
      end;
    end;
  if not Done then
  begin
    UiLog('publish skipped: no connected client (add one first)');
    Exit;
  end;

  Row := TClientRow(FRows[Sender]);
  PID := Row.Client.PublishText(ATopic, APayload, AQoS, ARetain);
  Inc(FPublishCount);
  UiLog(Format('[%s] PUBLISH %s QoS%d retain=%s id=%d : %s',
    [Row.ClientID, ATopic, Ord(AQoS), BoolToStr(ARetain, True), PID, APayload]));
  Result := PID <> 0;
end;

{ TFormBroker - events }

procedure TFormBroker.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TFormBroker.BtnStopClick(Sender: TObject);
begin
  UiLog('stopping broker on request');
  StopBroker;
end;

procedure TFormBroker.BtnAddSubClick(Sender: TObject);
begin
  if not FRunning then
    Exit;
  AddClient(Format('demo-sub-%d', [FRows.Count + 1]), 'demo/1101/#', True);
end;

procedure TFormBroker.BtnAddPubClick(Sender: TObject);
begin
  if not FRunning then
    Exit;
  AddClient(Format('demo-cli-%d', [FRows.Count + 1]), '', False);
end;

procedure TFormBroker.BtnDropAllClick(Sender: TObject);
begin
  DropAllClients;
  UiLog('all demo clients disconnected');
end;

procedure TFormBroker.BtnPublishClick(Sender: TObject);
var
  Q: TMqttQoS;
begin
  Q := mqAtLeastOnce;
  case FCbQoS.ItemIndex of
    0: Q := mqAtMostOnce;
    2: Q := mqExactlyOnce;
  end;
  Publish(Trim(FEdTopic.Text), FEdPayload.Text, Q, FCbRetain.Checked);
end;

procedure TFormBroker.OnHookConnected(const ClientID: string);
var
  i: Integer;
  Row: TClientRow;
begin
  if FClosing then
    Exit;
  UiLog(Format('[%s] CONNACK ok', [ClientID]));
  for i := 0 to FRows.Count - 1 do
  begin
    Row := TClientRow(FRows[i]);
    if Row.ClientID = ClientID then
    begin
      if Row.WantSubscribe and (not Row.Subscribed) then
      begin
        // Subscribe returns the packet id, 0 when the client refused; only a
        // real id means a SUBSCRIBE is on the wire, so only then is the row
        // marked subscribed and the retry suppressed.
        Row.Subscribed := Row.Client.Subscribe(Row.Filter, mqAtLeastOnce) <> 0;
        if Row.Subscribed then
            UiLog(Format('[%s] subscribe %s QoS1', [ClientID, Row.Filter]))
        else
            UiLog(Format('[%s] subscribe failed: %s', [ClientID, Row.Client.LastError]));
      end;
      Break;
    end;
  end;
  RefreshGrid;
end;

procedure TFormBroker.OnHookMessage(const ClientID, Topic, Payload: string;
  const QoS: TMqttQoS);
var
  i: Integer;
  Row: TClientRow;
begin
  if FClosing then
    Exit;
  Inc(FReceiveCount);
  UiLog(Format('[%s] <- %s QoS%d : %s', [ClientID, Topic, Ord(QoS), Payload]));
  for i := 0 to FRows.Count - 1 do
  begin
    Row := TClientRow(FRows[i]);
    if Row.ClientID = ClientID then
    begin
      Inc(Row.Received);
      Break;
    end;
  end;
end;

procedure TFormBroker.OnHookState(const ClientID, Text: string);
begin
  if FClosing then
    Exit;
  UiLog('[' + ClientID + '] ' + Text);
end;

procedure TFormBroker.OnHookSubAck(const ClientID: string; const Codes: TBytes);
var
  i: Integer;
  Row: TClientRow;
  Code: Byte;
begin
  if FClosing or (FRows = nil) then
    Exit;
  if Length(Codes) = 0 then
    Exit;
  Code := Codes[0];
  for i := 0 to FRows.Count - 1 do
  begin
    Row := TClientRow(FRows[i]);
    if Row.ClientID <> ClientID then
      Continue;
    if Code >= $80 then
    begin
      // 3.1.1 reports failure as 0x80 and 5.0 as a named reason code; either
      // way it is not a granted QoS and must not be shown as one.
      Row.Subscribed := False;
      UiLog(Format('[%s] subscribe refused, code 0x%.2x', [ClientID, Code]));
    end
    else
    begin
      Row.GrantedQoS := TMqttQoS(Code and 3);
      UiLog(Format('[%s] SUBACK granted QoS%d', [ClientID, Ord(Row.GrantedQoS)]));
    end;
    Break;
  end;
  RefreshGrid;
end;

procedure TFormBroker.ExtClientArrived(const ClientID: string);
begin
  if FClosing or (FExtIDs = nil) then
    Exit;
  if RowExists(ClientID) then
    Exit;
  if FExtIDs.IndexOf(ClientID) < 0 then
      FExtIDs.Add(ClientID);
  UiLog(Format('[broker] outside client "%s" connected (not created by this table)', [ClientID]));
  RefreshGrid;
end;

procedure TFormBroker.ExtClientLeft(const ClientID: string);
var
  At: Integer;
begin
  if FClosing or (FExtIDs = nil) then
    Exit;
  At := FExtIDs.IndexOf(ClientID);
  if At < 0 then
    Exit;
  FExtIDs.Delete(At);
  UiLog(Format('[broker] outside client "%s" disconnected', [ClientID]));
  RefreshGrid;
end;

function TFormBroker.RowExists(const ClientID: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  if FRows = nil then
    Exit;
  for i := 0 to FRows.Count - 1 do
    if TClientRow(FRows[i]).ClientID = ClientID then
        Exit(True);
end;

procedure TFormBroker.BrokerClientConnected(Sender: TObject; const ClientID: string);
var
  ID: string;
begin
  // Reactor thread: copy the string and hop, never touch the UI here.
  ID := ClientID;
  TThread.Queue(nil,
    procedure
    begin
      ExtClientArrived(ID);
    end);
end;

procedure TFormBroker.ExtClientPublished(const ClientID, Topic, Payload: string;
  const QoS: TMqttQoS; const Retain: Boolean);
begin
  if FClosing then
    Exit;
  UiLog(Format('[broker] outside client "%s" -> %s QoS%d retain=%s : %s',
    [ClientID, Topic, Ord(QoS), BoolToStr(Retain, True), Payload]));
end;

procedure TFormBroker.BrokerMessage(Sender: TObject; const ClientID, Topic: string;
  const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
var
  ID, TP, Body: string;
  Q: TMqttQoS;
  R: Boolean;
begin
  if RowExists(ClientID) then
      Exit;   // own rows are already logged by their client hooks
  ID := ClientID;
  TP := Topic;
  Body := TEncoding.UTF8.GetString(Payload);
  Q := QoS;
  R := Retain;
  TThread.Queue(nil,
    procedure
    begin
      ExtClientPublished(ID, TP, Body, Q, R);
    end);
end;

procedure TFormBroker.BrokerClientDisconnected(Sender: TObject; const ClientID: string);
var
  ID: string;
begin
  ID := ClientID;
  TThread.Queue(nil,
    procedure
    begin
      ExtClientLeft(ID);
    end);
end;

procedure TFormBroker.TimerTick(Sender: TObject);
var
  Q: TMqttQoS;
begin
  if FClosing then
    Exit;

  if FRunning and FCbAuto.Checked and
     (MilliSecondsBetween(FLastTick, Now) >= 1000) then
  begin
    FLastTick := Now;
    Q := mqAtLeastOnce;
    case FCbQoS.ItemIndex of
      0: Q := mqAtMostOnce;
      2: Q := mqExactlyOnce;
    end;
    Publish(Trim(FEdTopic.Text),
      Format('%s #%d', [FEdPayload.Text, FPublishCount + 1]), Q, FCbRetain.Checked);
  end;

  UpdateStatus;

  if MilliSecondsBetween(FLastGridRefresh, Now) >= 1000 then
  begin
    FLastGridRefresh := Now;
    RefreshGrid;
  end;

  if (not FClickDone) and (not FClickPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= CClickDelayMs) then
  begin
    // Set first: the pump inside the pass lets this timer tick again.
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

  if (not FShotDone) and (not FShotPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= CShotDelayMs) then
  begin
    FShotDone := True;
    Snapshot(FShotPath);
    Close;
  end;
end;

procedure TFormBroker.UpdateStatus;
begin
  if FBroker = nil then
  begin
    FStatValue[0].Caption := '0';
    FStatValue[1].Caption := '0';
    FStatValue[2].Caption := '0';
    FStatValue[3].Caption := '0';
    FStatValue[4].Caption := '0';
    FStatValue[5].Caption := '0';
    Exit;
  end;
  try
    FStatValue[0].Caption := IntToStr(FBroker.ClientCount);
    FStatValue[1].Caption := IntToStr(FBroker.SessionCount);
    FStatValue[2].Caption := IntToStr(FBroker.MessagesIn);
    FStatValue[3].Caption := IntToStr(FBroker.MessagesOut);
    FStatValue[4].Caption := IntToStr(FBroker.MessagesDropped);
    FStatValue[5].Caption := IntToStr(FBroker.RetainedCount);
  except
    // Counters are read without the state lock; a torn value must never take
    // the UI down during shutdown.
  end;
end;

procedure TFormBroker.RefreshGrid;
var
  i: Integer;
  Row: TClientRow;
  StateText: string;
begin
  if (FGrid = nil) or (FRows = nil) then
    Exit;
  if FExtIDs = nil then
      FGrid.RowCount := FRows.Count + 1
  else
      FGrid.RowCount := FRows.Count + 1 + FExtIDs.Count;
  for i := 0 to FRows.Count - 1 do
  begin
    Row := TClientRow(FRows[i]);
    if Row.Client = nil then
      StateText := 'freed'
    else if Row.Client.Connected then
      StateText := '已连接'
    else
      StateText := '断开';
    FGrid.Cells[0, i + 1] := Row.ClientID;
    FGrid.Cells[1, i + 1] := VersionTagOf(Row.Version);
    FGrid.Cells[2, i + 1] := Row.Filter;
    FGrid.Cells[3, i + 1] := IntToStr(Row.Received);
    if Row.Subscribed then
        FGrid.Cells[4, i + 1] := IntToStr(Ord(Row.GrantedQoS))
    else
        FGrid.Cells[4, i + 1] := '-';
    // Session state is the interesting half of the broker: a disconnected
    // client can still own a session with queued traffic. Pending count makes
    // that visible instead of having to read the log.
    if (FBroker <> nil) and FBroker.HasSession(Row.ClientID) then
    begin
      if FBroker.SessionPending(Row.ClientID) > 0 then
        FGrid.Cells[5, i + 1] := Format('保留 %d',
          [FBroker.SessionPending(Row.ClientID)])
      else
        FGrid.Cells[5, i + 1] := '保留';
    end
    else
      FGrid.Cells[5, i + 1] := '无';
    FGrid.Cells[6, i + 1] := StateText;
  end;

  // Outside clients last, so the counter above and the table below always agree.
  // The broker event only carries the client id, which is why version and
  // filter stay unknown here instead of being guessed.
  if FExtIDs <> nil then
    for i := 0 to FExtIDs.Count - 1 do
    begin
      FGrid.Cells[0, FRows.Count + 1 + i] := FExtIDs[i];
      FGrid.Cells[1, FRows.Count + 1 + i] := '?';
      FGrid.Cells[2, FRows.Count + 1 + i] := '外部';
      FGrid.Cells[3, FRows.Count + 1 + i] := '-';
      FGrid.Cells[4, FRows.Count + 1 + i] := '-';
      FGrid.Cells[5, FRows.Count + 1 + i] := '?';
      FGrid.Cells[6, FRows.Count + 1 + i] := '已连接';
    end;

  // "Drop all" was created disabled and never re-enabled, so the button stayed
  // dead for the whole session. Tie it to the row list instead.
  if FBtnDropAll <> nil then
    FBtnDropAll.Enabled := FRows.Count > 0;
end;

procedure TFormBroker.UiLog(const Text: string);
begin
  if (FLog = nil) or FClosing then
    Exit;
  FLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text);
  while FLog.Lines.Count > CMaxLogLines do
    FLog.Lines.Delete(0);
end;

procedure TFormBroker.Snapshot(const FileName: string);
var
  Bmp: TBitmap;
  Png: TPngImage;
begin
  Bmp := TBitmap.Create;
  Png := TPngImage.Create;
  try
    Bmp.PixelFormat := pf24bit;
    Bmp.Width := ClientWidth;
    Bmp.Height := ClientHeight;
    // PaintTo draws the live window into the bitmap, so the PNG is the real
    // screen content (fonts, clipping, overlaps) and not a reconstruction.
    PaintTo(Bmp.Canvas, 0, 0);
    Png.Assign(Bmp);
    ForceDirectories(ExtractFileDir(FileName));
    Png.SaveToFile(FileName);
  finally
    Png.Free;
    Bmp.Free;
  end;
end;

end.
