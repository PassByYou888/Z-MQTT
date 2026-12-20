unit _1102_MqttClientDemoForm;

{ Demo 1102 - MQTT client feature bench, interactive LCL edition.

  The window carries its own broker on a random loopback port, so the client
  panel has something real to talk to. A human can connect, disconnect,
  subscribe, unsubscribe, publish at QoS 0/1/2 and watch the message table.

  The layout is declared in _1102_MqttClientDemoForm.lfm, not built in code.
  Command line switches (all optional):
    -shot            write <exe>_screen.png and exit
    -shot:<file>     write that file and exit
    -size:<W>x<H>    open with that client size (for screenshot checks)
    -selftest:<file> press every button for all three protocol versions,
                     write PASS/FAIL and exit
    -click / -click:<file> the same button pass under the name the rest of the
                     suite uses (evidence file <exe>_click.txt by default)
  Closing the window writes <exe>_run.log next to the .exe.

  Port notes (LCL + FPC 3.2.2):
  - TGridPanel (Delphi VCL) does not exist in LCL: the five stat cells are plain
    panels aligned alLeft and FormResize divides the width.
  - The library callbacks arrive on library threads. FPC 3.2.2 has no anonymous
    methods, so instead of TThread.Queue(nil, procedure ...) each callback builds
    a TUiEvent and posts it with Z.Core's MainThreadPost; Application.OnIdle and
    the timer drain that queue on the UI thread.
  - TPngImage -> TPortableNetworkGraphic, TEncoding.UTF8.GetString -> Utf8TextOf. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, DateUtils, StrUtils, Math, Types,
  Controls, Forms, Graphics, StdCtrls, ExtCtrls, Grids, Dialogs,
  Z.Core, Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker,
  _1100_Common;

type
  TFormClient = class;

  /// One library event travelling to the UI thread.
  TUiKind = (ukConnected, ukDisconnected, ukMessage, ukSubAck, ukText);

  TUiEvent = class
  public
    Kind: TUiKind;
    Text: string;
    Topic: string;
    Body: string;
    QoS: TMqttQoS;
    Retain: Boolean;
  end;
  /// Event sink for the single client this demo owns.
  TClientSink = class
  private
    FOwner: TFormClient;
    /// Post a carrier with no payload; shared by the two simple callbacks.
    procedure Post(Kind: TUiKind);
  public
    constructor Create(AOwner: TFormClient);
    procedure HandleLog(const Level: TMqttLogLevel; const Text: string);
    procedure HandleConnected(Sender: TObject);
    procedure HandleDisconnected(Sender: TObject);
    procedure HandleMessage(Sender: TObject; const Topic: string;
      const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
    procedure HandleSubAck(Sender: TObject; const PacketID: Word; const Codes: TBytes);
    procedure HandleError(Sender: TObject; const Text: string);
  end;


  TFormClient = class(TForm)
    { Published: streamed from _1102_MqttClientDemoForm.lfm, so a designer can
      edit the layout and this unit only reads the values back. }
    FHead: TPanel;
    FTitle: TLabel;
    FSubtitle: TLabel;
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
    FC1: TPanel;
    FC2: TPanel;
    FC3: TPanel;
    FCardConn: TPanel;
    FCardNote: TPanel;
    FCardPub: TPanel;
    FCardSub: TPanel;
    FCardMsg: TPanel;
    FLogPanel: TPanel;
    FLog: TMemo;
    FLight: TShape;
    FStateText: TLabel;
    FEdHost: TEdit;
    /// External-broker switch: when checked the demo does not start its own
    /// broker and the host/port fields become editable.
    FChkExternal: TCheckBox;
    FEdPort: TEdit;
    FEdClientID: TEdit;
    FEdKeepAlive: TEdit;
    /// Protocol version for the demo client. The embedded broker accepts all
    /// three, so switching this and reconnecting is a one-click comparison.
    FCbProto: TComboBox;
    FProtoCap: TLabel;
    /// Read-only memo instead of a tall label: it word-wraps and scrolls, so the
    /// long explanation stays readable in a narrow window.
    FNoteText: TMemo;
    FCbClean: TCheckBox;
    FCbAutoReconnect: TCheckBox;
    FBtnConnect: TButton;
    FBtnDisconnect: TButton;
    FEdPubTopic: TEdit;
    FEdPubPayload: TEdit;
    FCbPubQoS: TComboBox;
    FCbRetain: TCheckBox;
    FCbAutoPub: TCheckBox;
    FBtnPublish: TButton;
    FEdSubFilter: TEdit;
    FCbSubQoS: TComboBox;
    FBtnSubscribe: TButton;
    FBtnUnsubscribe: TButton;
    FLbSubs: TListBox;
    FGrid: TStringGrid;
    FTimer: TTimer;
    { Event handlers bound from the .lfm; only published methods can be bound. }
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure BtnConnectClick(Sender: TObject);
    procedure BtnDisconnectClick(Sender: TObject);
    procedure BtnSubscribeClick(Sender: TObject);
    procedure BtnUnsubscribeClick(Sender: TObject);
    procedure BtnPublishClick(Sender: TObject);
    procedure ExternalChanged(Sender: TObject);
    /// UI-thread end of the posted library events.
    procedure HandleUiEvent(Data: Pointer);
  private
    FStatCell: array[0..4] of TPanel;
    FStatCap: array[0..4] of TLabel;
    FStatVal: array[0..4] of TLabel;
    /// -shot seeding: one retained sample plus two live messages, sent from
    /// OnConnected so the screenshot never shows a publish racing the CONNACK.
    FSeedShot: Boolean;
    /// Filter to subscribe once the CONNACK arrives (see ConnectClient).
    FAutoFilter: string;
    FBroker: TMqttBroker;
    FClient: TMqttClient;
    FSink: TClientSink;
    FMsgCount: Integer;
    FLastAuto: TDateTime;
    FPort: Word;
    FClosing: Boolean;
    FShotPath: string;
    FShotDone: Boolean;
    /// -size:<W>x<H> is applied in FormShow: resizing a form without a handle
    /// made LCL open at desktop size (1840x1038 on this machine, measured).
    FWantW: Integer;
    FWantH: Integer;
    /// -selftest:<file> presses the real buttons for all three protocol versions
    /// and writes a PASS/FAIL list, so the wiring can be proven without a human.
    FSelfTestPath: string;
    FSelfTestDone: Boolean;
    FStartTick: TDateTime;
    /// Widest measured text per fixed column (time, topic, QoS, retain), so no
    /// timestamp or flag is cut while the payload column keeps what is left.
    FColNeed: array[0..3] of Integer;
    /// Widest payload text seen so far. The payload column takes the remaining
    /// width, but never less than this, so a message is shown whole and the grid
    /// grows a horizontal scrollbar instead of silently dropping characters.
    FPayloadNeed: Integer;
    procedure AddMsgRow(const Topic, Payload: string; const QoS: TMqttQoS;
      const Retain: Boolean);
    procedure UpdateState;
    procedure UiLog(const AMsg: string);
    procedure Snapshot(const FileName: string);
    procedure LayoutStats;
    procedure MeasureFixedColumns;
    procedure ApplyColumns;
    procedure StartBroker;
    procedure ConnectClient;
    /// Host/port the next connect uses, plus a human readable reason when none.
    function TargetOf(out Host: string; out Port: Word; out Reason: string): Boolean;
    procedure RunSelfTest(const LogPath: string);
    procedure DisconnectClient;
    procedure Subscribe(const AFilter: string; const AQoS: TMqttQoS);
    procedure Publish(const ATopic, APayload: string; const AQoS: TMqttQoS;
      const ARetain: Boolean);
    /// Reads the protocol combo; falls back to 3.1.1 if the UI is not built.
    function VersionFromCombo: TMqttVersion;
    { Artifact / command line plumbing (same contract as every demo here):
      -shot / -shot:<file>, -size:<W>x<H>, <exe>_run.log next to the .exe. }
    procedure ParseCommandLine;
    procedure SetupGrid;
    procedure SaveArtifacts;
    /// Marshalled entry points used by the sink (always on the UI thread).
    procedure OnConnected;
    procedure OnDisconnected;
    procedure OnMessage(const Topic, Payload: string; const QoS: TMqttQoS;
      const Retain: Boolean);
    procedure OnSubAck(const Codes: string);
    procedure OnText(const AMsg: string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AppIdle(Sender: TObject; var Done: Boolean);
  end;

var
  FormClient: TFormClient;

implementation

{$R *.lfm}

const
  CPubTopic = 'demo/1102/echo';
  CSubFilter = 'demo/1102/#';
  CMaxLog = 400;

function LevelTag(const L: TMqttLogLevel): string;
begin
  case L of
    mllDebug: Result := 'DBG';
    mllInfo: Result := 'INF';
    mllWarning: Result := 'WRN';
  else
    Result := 'ERR';
  end;
end;

/// Short label used in logs, the state line and the self test.
function VersionTagOf(const V: TMqttVersion): string;
begin
  case V of
    mvMqtt31: Result := '3.1';
    mvMqtt311: Result := '3.1.1';
  else
    Result := '5.0';
  end;
end;

procedure TClientSink.Post(Kind: TUiKind);
var
  E: TUiEvent;
begin
  E := TUiEvent.Create;
  E.Kind := Kind;
  MainThreadPost.PostM2(E, @FOwner.HandleUiEvent);
end;

constructor TClientSink.Create(AOwner: TFormClient);
begin
  inherited Create;
  FOwner := AOwner;
end;

procedure TClientSink.HandleLog(const Level: TMqttLogLevel; const Text: string);
var
  E: TUiEvent;
begin
  if Level < mllInfo then
    Exit;
  E := TUiEvent.Create;
  E.Kind := ukText;
  E.Text := '[' + LevelTag(Level) + '] ' + Text;
  MainThreadPost.PostM2(E, @FOwner.HandleUiEvent);
end;

procedure TClientSink.HandleConnected(Sender: TObject);
begin
  Post(ukConnected);
end;

procedure TClientSink.HandleDisconnected(Sender: TObject);
begin
  Post(ukDisconnected);
end;

procedure TClientSink.HandleMessage(Sender: TObject; const Topic: string;
  const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
var
  E: TUiEvent;
begin
  E := TUiEvent.Create;
  E.Kind := ukMessage;
  E.Topic := Topic;
  E.Body := Utf8TextOf(Payload);
  E.QoS := QoS;
  E.Retain := Retain;
  MainThreadPost.PostM2(E, @FOwner.HandleUiEvent);
end;

procedure TClientSink.HandleSubAck(Sender: TObject; const PacketID: Word;
  const Codes: TBytes);
var
  E: TUiEvent;
  S: string;
  i: Integer;
begin
  S := '';
  for i := 0 to High(Codes) do
    S := S + IntToStr(Codes[i]);
  E := TUiEvent.Create;
  E.Kind := ukSubAck;
  E.Text := Format('SUBACK id=%d codes=%s', [PacketID, S]);
  MainThreadPost.PostM2(E, @FOwner.HandleUiEvent);
end;

procedure TClientSink.HandleError(Sender: TObject; const Text: string);
var
  E: TUiEvent;
begin
  E := TUiEvent.Create;
  E.Kind := ukText;
  E.Text := 'ERROR ' + Text;
  MainThreadPost.PostM2(E, @FOwner.HandleUiEvent);
end;

{ TFormClient - construction }

constructor TFormClient.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  TraceInit(ParamStr(1));
  Trace('ctor: lfm streamed');
  // The .lfm streams the five stat cells as separate fields; rebind them to
  // arrays so UpdateState can loop instead of repeating five assignments.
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

  ParseCommandLine;
  LayoutStats;
  StartBroker;
  ConnectClient;

  Application.OnIdle := @AppIdle;

  if not FShotPath.IsEmpty then
    // Publishing from the constructor would race the CONNACK and log
    // "not connected"; the seed messages are sent from OnConnected instead.
    FSeedShot := True;
  Trace('ctor: done');
end;

procedure TFormClient.AppIdle(Sender: TObject; var Done: Boolean);
begin
  MainThreadProgress.Progress;
  Done := False;
end;

destructor TFormClient.Destroy;
begin
  FClosing := True;
  Application.OnIdle := nil;
  if FTimer <> nil then
    FTimer.Enabled := False;
  DisconnectClient;
  if FClient <> nil then
  begin
    FClient.OnLog := nil;
    FClient.OnMessage := nil;
    FClient.OnConnected := nil;
    FClient.OnDisconnected := nil;
    FClient.OnSubAck := nil;
    FClient.OnError := nil;
    FreeAndNil(FClient);
  end;
  if FBroker <> nil then
  begin
    FBroker.Stop;
    FreeAndNil(FBroker);
  end;
  FreeAndNil(FSink);
  MainThreadProgress.Progress;
  inherited Destroy;
end;

procedure TFormClient.LayoutStats;
var
  i, Total, Used: Integer;
begin
  if (FStats = nil) or (FStatCell[0] = nil) then
    Exit;
  Total := FStats.ClientWidth;
  Used := 0;
  for i := 0 to 4 do
  begin
    if i = 4 then
      FStatCell[i].Width := Total - Used
    else
    begin
      FStatCell[i].Width := Total div 5;
      Inc(Used, Total div 5);
    end;
  end;
end;

{ Command line, artifacts and window lifecycle }

procedure TFormClient.ParseCommandLine;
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
      // "-shot" grabs the default name next to the exe, "-shot:<file>" the
      // explicit one. Both are relative by default, so copying the folder works.
      if (Length(P) > 5) and (P[6] = ':') then
        FShotPath := Copy(P, 7, MaxInt)
      else
        FShotPath := ExeSideFile('_screen.png');
      FStartTick := Now;
    end
    else if StartsText('-selftest:', P) then
    begin
      FSelfTestPath := Copy(P, Length('-selftest:') + 1, MaxInt);
      FStartTick := Now;
    end
    else if SameText(P, '-selftest') then
    begin
      // Plain switch, same evidence name as the rest of the suite so a sweep can
      // collect every bench with one rule.
      FSelfTestPath := ExeSideFile('_selftest.txt');
      FStartTick := Now;
    end
    else if StartsText('-click:', P) then
    begin
      // Same button pass as -selftest, kept under the name the rest of the suite
      // uses so one sweep can collect the evidence of all 27 demos.
      FSelfTestPath := Copy(P, Length('-click:') + 1, MaxInt);
      FStartTick := Now;
    end
    else if SameText(P, '-click') then
    begin
      FSelfTestPath := ExeSideFile('_click.txt');
      FStartTick := Now;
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
            // Remembered only; FormShow applies it once the window handle
            // exists. Resizing here made LCL open at desktop size instead.
            FWantW := W;
            FWantH := H;
          end;
        except
          // A malformed -size is ignored on purpose: the .lfm size still wins.
        end;
    end;
  end;
end;

/// Table headers are design content, message rows are runtime content.
procedure TFormClient.SetupGrid;
begin
  FGrid.Cells[0, 0] := 'time';
  FGrid.Cells[1, 0] := 'topic';
  FGrid.Cells[2, 0] := 'QoS';
  FGrid.Cells[3, 0] := 'retain';
  FGrid.Cells[4, 0] := 'payload';
  if FGrid.RowCount < 2 then
    FGrid.RowCount := 2;
end;

/// Writes "<exe>_run.log" (state + full protocol log) and, unless the caller
/// already asked for a screenshot, "<exe>_screen.png". Everything lands next to
/// the .exe and nowhere else.
procedure TFormClient.SaveArtifacts;
var
  L: TStringList;
  Host: string;
  Port: Word;
  Reason: string;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ParamStr(0));
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    L.Add('protocol   : ' + FCbProto.Text);
    if TargetOf(Host, Port, Reason) then
      L.Add('target     : ' + Host + ':' + IntToStr(Port))
    else
      L.Add('target     : <none> ' + Reason);
    if FClient <> nil then
    begin
      L.Add('connected  : ' + BoolToStr(FClient.Connected, True));
      L.Add('packets    : in=' + IntToStr(FClient.PacketsIn) + ' out=' +
        IntToStr(FClient.PacketsOut));
    end;
    L.Add('messages   : ' + IntToStr(FMsgCount));
    L.Add('subs       : ' + IntToStr(FLbSubs.Items.Count));
    L.Add('--- protocol log ---');
    L.AddStrings(FLog.Lines);
    SaveTextFile(L, ExeSideFile('_run.log'));
  finally
    L.Free;
  end;

  // Self-test mode leaves the grid in its last checked state and has its own
  // _selftest.txt evidence; only the plain and -shot runs deserve a picture.
  if FShotPath.IsEmpty and FSelfTestPath.IsEmpty then
    Snapshot(ExeSideFile('_screen.png'));
end;

procedure TFormClient.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FClosing then
    Exit;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  SaveArtifacts;
end;

procedure TFormClient.FormShow(Sender: TObject);
begin
  // -size is applied here, where the handle exists; the lower bounds only ever
  // move down so a smaller check window really is smaller.
  if FWantW > 0 then
  begin
    if FWantW < Constraints.MinWidth then
      Constraints.MinWidth := FWantW;
    if FWantH < Constraints.MinHeight then
      Constraints.MinHeight := FWantH;
    ClientWidth := FWantW;
    ClientHeight := FWantH;
  end;
  SetupGrid;
  LayoutStats;
  if (FSelfTestPath <> '') and (not FSelfTestDone) then
  begin
    FSelfTestDone := True;
    RunSelfTest(FSelfTestPath);
    Close;
  end;
end;

procedure TFormClient.MeasureFixedColumns;
const
  // Ceilings so one long topic cannot push the payload column off the card.
  CCap: array[0..3] of Integer = (110, 320, 60, 90);
  // Upper bound for the payload floor; longer messages are still cut, but the
  // column stays usable instead of growing to the full log line.
  CPayloadCap = 640;
  // Cell padding plus the grid line on both sides.
  CCellPad = 10;
var
  i, r, w: Integer;
begin
  FGrid.Canvas.Font.Assign(FGrid.Font);
  for i := 0 to 3 do
    FColNeed[i] := FGrid.Canvas.TextWidth(FGrid.Cells[i, 0]) + CCellPad;
  for r := 0 to FGrid.RowCount - 1 do
    for i := 0 to 3 do
    begin
      w := FGrid.Canvas.TextWidth(FGrid.Cells[i, r]) + CCellPad;
      if w > FColNeed[i] then
        FColNeed[i] := w;
    end;
  for i := 0 to 3 do
    if FColNeed[i] > CCap[i] then
      FColNeed[i] := CCap[i];
  // Payload: keep the widest text so nothing is cut; ApplyColumns uses it as a
  // floor and lets the grid scroll when the window is too narrow.
  FPayloadNeed := FGrid.Canvas.TextWidth(FGrid.Cells[4, 0]) + CCellPad;
  for r := 1 to FGrid.RowCount - 1 do
  begin
    w := FGrid.Canvas.TextWidth(FGrid.Cells[4, r]) + CCellPad;
    if w > FPayloadNeed then
      FPayloadNeed := w;
  end;
  if FPayloadNeed > CPayloadCap then
    FPayloadNeed := CPayloadCap;
end;

procedure TFormClient.ApplyColumns;
const
  CMinPayload = 120;
var
  i, Fixed, w: Integer;
begin
  Fixed := 0;
  for i := 0 to 3 do
  begin
    FGrid.ColWidths[i] := FColNeed[i];
    Inc(Fixed, FColNeed[i]);
  end;
  // ClientWidth already excludes the vertical scrollbar when the grid shows one,
  // so reserving another 22 px only stole room from the payload.
  w := FGrid.ClientWidth - Fixed;
  if w < CMinPayload then
    w := CMinPayload;
  // Never narrower than the widest payload: the grid scrolls instead of cutting
  // the text mid-word, which looked like a data loss to anyone reading it.
  if w < FPayloadNeed then
    w := FPayloadNeed;
  FGrid.ColWidths[4] := w;
end;

procedure TFormClient.FormResize(Sender: TObject);
begin
  LayoutStats;
  // Keep the three cards proportional, but bias the split towards the message
  // card: at the old 0.266/0.336 split the live topic and payload columns were
  // cut to "demo/1102/only-h" and "second topi" even in a 1280 px window,
  // which makes the demo look broken although the data is right. The connection
  // card keeps its 320 px floor, otherwise the "external broker" check box and
  // the green status word get clipped at the panel edge.
  FC1.Width := Max(320, Round(ClientWidth * 0.250));
  FC2.Width := Max(380, Round(ClientWidth * 0.300));
  if FGrid = nil then
    Exit;
  MeasureFixedColumns;
  ApplyColumns;
end;

{ Unattended interaction check. Every step goes through the same OnClick handler
  a person would use, so broken wiring shows up as a FAIL line instead of a
  clean-looking screenshot. Run with -selftest:somefile.txt. }

procedure TFormClient.RunSelfTest(const LogPath: string);
var
  L: TStringList;
  Passed, Failed: Integer;
  v: TMqttVersion;
  RowsBefore: Integer;

  procedure Pump(const Ms: Integer);
  begin
    // Library callbacks land on the UI thread through MainThreadPost; pumping
    // the message loop is the only way they get delivered without a user.
    PumpMessages(Ms);
  end;

  procedure Check(const Cond: Boolean; const Name: string);
  begin
    if Cond then
    begin
      Inc(Passed);
      L.Add('PASS  ' + Name);
    end
    else
    begin
      Inc(Failed);
      L.Add('FAIL  ' + Name);
    end;
  end;

  function Tag: string;
  begin
    Result := VersionTagOf(v);
  end;

begin
  L := TStringList.Create;
  try
    Passed := 0;
    Failed := 0;
    L.Add('1102 self test, embedded broker port ' + IntToStr(FPort));
    for v := Low(TMqttVersion) to High(TMqttVersion) do
    begin
      FCbProto.ItemIndex := Ord(v);
      FBtnDisconnect.Click;
      Pump(300);
      FBtnConnect.Click;
      Pump(1200);
      Check((FClient <> nil) and FClient.Connected,
        Tag + ' connected via the Connect button');
      Check((FClient <> nil) and (FClient.Options.Version = v),
        Tag + ' connect options took the combo version');

      FEdSubFilter.Text := 'demo/1102/selftest/#';
      FBtnSubscribe.Click;
      Pump(400);
      Check(FLbSubs.Items.Count > 0,
        Tag + ' subscription listed after the Subscribe button');

      RowsBefore := FGrid.RowCount;
      FEdPubTopic.Text := 'demo/1102/selftest/x';
      FEdPubPayload.Text := 'from-' + Tag;
      FCbPubQoS.ItemIndex := 1;
      FBtnPublish.Click;
      Pump(900);
      Check(FGrid.RowCount > RowsBefore,
        Tag + ' loopback message arrived after the Publish button');
      if FGrid.RowCount > RowsBefore then
        // AddMsgRow pushes older rows down, so the newest message is row 1.
        Check(FGrid.Cells[4, 1] = 'from-' + Tag,
          Tag + ' payload shown in the message grid');

      FBtnDisconnect.Click;
      Pump(200);
      Check((FClient = nil) or (not FClient.Connected),
        Tag + ' disconnected via the Disconnect button');
    end;
    L.Add(Format('passed=%d failed=%d', [Passed, Failed]));
    try
      SaveTextFile(L, LogPath);
    except
      // The verdict stays in memory even when the file cannot be written.
    end;
  finally
    L.Free;
  end;
end;

{ broker + client }

procedure TFormClient.StartBroker;
var
  Err: string;
begin
  // External mode: the user points this demo at another broker (for example the
  // 1101 broker demo), so nothing is started here and the port field belongs to
  // the user.
  if (FChkExternal <> nil) and FChkExternal.Checked then
  begin
    UiLog('external broker mode: embedded server not started');
    Exit;
  end;
  FBroker := TMqttBroker.Create;
  FBroker.WorkerCount := 2;
  if not FBroker.Start('127.0.0.1', 0, Err) then
  begin
    UiLog('FATAL: embedded broker failed: ' + Err);
    FreeAndNil(FBroker);
    Exit;
  end;
  FPort := FBroker.Port;
  FEdPort.Text := IntToStr(FPort);
  UiLog(Format('embedded broker on 127.0.0.1:%d (%s)', [FPort, FBroker.TransportBackend]));
end;

{ Target of the next connect: the typed address in external mode, otherwise the
  embedded broker. Returns False when neither is usable, so the caller can log a
  readable reason instead of dialling port 0. }
function TFormClient.TargetOf(out Host: string; out Port: Word;
  out Reason: string): Boolean;
begin
  Result := False;
  Host := '127.0.0.1';
  Port := 0;
  Reason := '';
  if (FChkExternal <> nil) and FChkExternal.Checked then
  begin
    Host := Trim(FEdHost.Text);
    if Host = '' then
      Host := '127.0.0.1';
    Port := Word(StrToIntDef(Trim(FEdPort.Text), 0));
    if Port = 0 then
    begin
      Reason := 'external mode needs a port (for example 1883)';
      Exit;
    end;
    Exit(True);
  end;
  if (FBroker = nil) or (FPort = 0) then
  begin
    Reason := 'embedded broker is not running';
    Exit;
  end;
  Port := FPort;
  Result := True;
end;

{ Keeps the address fields in step with the switch: editable only when the demo
  is going to talk to somebody else's broker. }
procedure TFormClient.ExternalChanged(Sender: TObject);
begin
  FEdHost.Enabled := FChkExternal.Checked;
  FEdPort.Enabled := FChkExternal.Checked;
  if FChkExternal.Checked then
  begin
    if (Trim(FEdPort.Text) = '') or (Trim(FEdPort.Text) = '0') then
      FEdPort.Text := '1883';
    FLight.Brush.Color := TColor($00BDBDBD);
    FStateText.Caption := '外部模式';
    FStateText.Font.Color := TColor($00606060);
    // A broker started earlier would keep holding the port, so it is released
    // as soon as the mode changes; "Connect" re-establishes everything.
    if FClient <> nil then
      DisconnectClient;
    if FBroker <> nil then
    begin
      FBroker.Stop;
      FreeAndNil(FBroker);
      FPort := 0;
      UiLog('embedded broker stopped (external mode)');
    end;
  end
  else
  begin
    if Trim(FEdPort.Text) = '1883' then
      FEdPort.Text := '0';
    FStateText.Caption := '未连接';
    if FBroker = nil then
    begin
      StartBroker;
      if FBroker <> nil then
        ConnectClient;
    end;
  end;
end;

function TFormClient.VersionFromCombo: TMqttVersion;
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

procedure TFormClient.ConnectClient;
var
  Host: string;
  PortNo: Word;
  Why: string;
  ID: string;
begin
  if (FClient <> nil) and FClient.Connected then
  begin
    UiLog('already connected');
    Exit;
  end;
  if not TargetOf(Host, PortNo, Why) then
  begin
    UiLog('connect skipped: ' + Why);
    Exit;
  end;

  if FClient = nil then
  begin
    FClient := TMqttClient.Create;
    FClient.LogLevel := mllInfo;
    FSink := TClientSink.Create(Self);
    FClient.OnLog := @FSink.HandleLog;
    FClient.OnConnected := @FSink.HandleConnected;
    FClient.OnDisconnected := @FSink.HandleDisconnected;
    FClient.OnMessage := @FSink.HandleMessage;
    FClient.OnSubAck := @FSink.HandleSubAck;
    FClient.OnError := @FSink.HandleError;
  end;

  // Assign through a local string: comparing a TMqttText with '' would rely on
  // an operator this unit does not need to see.
  ID := Trim(FEdClientID.Text);
  if ID = '' then
    ID := 'demo-1102-client';
  FClient.Options.ClientID := ID;
  FClient.Options.CleanStart := FCbClean.Checked;
  FClient.Options.KeepAlive := StrToIntDef(Trim(FEdKeepAlive.Text), 60);
  // Version is a connect-time parameter: 3.1 sends "MQIsdp"/level 3, 5.0 adds
  // the property block, so the choice is visible in the log line below.
  FClient.Options.Version := VersionFromCombo;
  UiLog(Format('connecting to %s:%d as MQTT %s', [Host, PortNo,
    VersionTagOf(FClient.Options.Version)]));
  FClient.AutoReconnect := FCbAutoReconnect.Checked;
  FClient.ReconnectDelay := 2000;

  if not FClient.Connect(Host, PortNo) then
    UiLog('connect failed: ' + FClient.LastError)
  else if FLbSubs.Items.Count = 0 then
  begin
    // Land on a usable state without racing the handshake: Connect() returns on
    // TCP connect, Subscribe() only works after CONNACK, so the request is
    // remembered here and issued from OnConnected.
    FAutoFilter := CSubFilter;
    UiLog('auto subscribe queued: ' + FAutoFilter);
  end;
  UpdateState;
end;

procedure TFormClient.DisconnectClient;
begin
  if FClient = nil then
    Exit;
  try
    FClient.Disconnect;
  except
    on E: Exception do
      UiLog('disconnect raised: ' + E.Message);
  end;
  UpdateState;
end;

procedure TFormClient.Subscribe(const AFilter: string; const AQoS: TMqttQoS);
var
  PID: Word;
  i: Integer;
  Exists: Boolean;
begin
  if (FClient = nil) or (not FClient.Connected) then
  begin
    UiLog('subscribe skipped: not connected');
    Exit;
  end;
  PID := FClient.Subscribe(AFilter, AQoS);
  if PID = 0 then
  begin
    UiLog('subscribe failed: ' + FClient.LastError);
    Exit;
  end;
  UiLog(Format('SUBSCRIBE %s QoS%d id=%d', [AFilter, Ord(AQoS), PID]));
  Exists := False;
  for i := 0 to FLbSubs.Items.Count - 1 do
    if StartsText(AFilter + ' ', FLbSubs.Items[i]) then
      Exists := True;
  if not Exists then
    FLbSubs.Items.Add(Format('%s  (QoS%d)', [AFilter, Ord(AQoS)]));
  UpdateState;
end;

procedure TFormClient.Publish(const ATopic, APayload: string; const AQoS: TMqttQoS;
  const ARetain: Boolean);
var
  PID: Word;
begin
  if (FClient = nil) or (not FClient.Connected) then
  begin
    UiLog('publish skipped: not connected');
    Exit;
  end;
  PID := FClient.PublishText(ATopic, APayload, AQoS, ARetain);
  // QoS 0 has no packet identifier, so 0 is the normal return value there; only
  // a real error string means the publish did not leave the client.
  if (PID = 0) and (FClient.LastError <> '') then
    UiLog('publish failed: ' + FClient.LastError)
  else
    UiLog(Format('PUBLISH %s QoS%d retain=%s id=%d', [ATopic, Ord(AQoS),
      BoolToStr(ARetain, True), PID]));
end;

{ UI events }

procedure TFormClient.BtnConnectClick(Sender: TObject);
begin
  ConnectClient;
end;

procedure TFormClient.BtnDisconnectClick(Sender: TObject);
begin
  DisconnectClient;
end;

procedure TFormClient.BtnSubscribeClick(Sender: TObject);
var
  Q: TMqttQoS;
begin
  Q := mqAtLeastOnce;
  case FCbSubQoS.ItemIndex of
    0: Q := mqAtMostOnce;
    2: Q := mqExactlyOnce;
  end;
  Subscribe(Trim(FEdSubFilter.Text), Q);
end;

procedure TFormClient.BtnUnsubscribeClick(Sender: TObject);
var
  S, Filter: string;
  P: Integer;
  PID: Word;
begin
  if (FClient = nil) or (not FClient.Connected) then
    Exit;
  if FLbSubs.ItemIndex < 0 then
  begin
    UiLog('unsubscribe: select a filter in the list first');
    Exit;
  end;
  S := FLbSubs.Items[FLbSubs.ItemIndex];
  P := Pos('  (QoS', S);
  if P > 0 then
    Filter := Copy(S, 1, P - 1)
  else
    Filter := S;
  PID := FClient.Unsubscribe(Filter);
  if PID = 0 then
    UiLog('unsubscribe failed: ' + FClient.LastError)
  else
  begin
    UiLog(Format('UNSUBSCRIBE %s id=%d', [Filter, PID]));
    FLbSubs.Items.Delete(FLbSubs.ItemIndex);
    UpdateState;
  end;
end;

procedure TFormClient.BtnPublishClick(Sender: TObject);
var
  Q: TMqttQoS;
begin
  Q := mqAtLeastOnce;
  case FCbPubQoS.ItemIndex of
    0: Q := mqAtMostOnce;
    2: Q := mqExactlyOnce;
  end;
  Publish(Trim(FEdPubTopic.Text), FEdPubPayload.Text, Q, FCbRetain.Checked);
end;

procedure TFormClient.TimerTick(Sender: TObject);
var
  Q: TMqttQoS;
begin
  if FClosing then
    Exit;
  // Deliver whatever the library posted since the last tick.
  MainThreadProgress.Progress;

  if FCbAutoPub.Checked and (FClient <> nil) and FClient.Connected and
     (MilliSecondsBetween(FLastAuto, Now) >= 1000) then
  begin
    FLastAuto := Now;
    Q := mqAtLeastOnce;
    case FCbPubQoS.ItemIndex of
      0: Q := mqAtMostOnce;
      2: Q := mqExactlyOnce;
    end;
    Publish(Trim(FEdPubTopic.Text),
      Format('%s #%d', [FEdPubPayload.Text, FMsgCount + 1]), Q, FCbRetain.Checked);
  end;
  UpdateState;

  if (not FShotDone) and (not FShotPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 4500) then
  begin
    FShotDone := True;
    Snapshot(FShotPath);
    Close;
  end;
end;

procedure TFormClient.HandleUiEvent(Data: Pointer);
var
  E: TUiEvent;
begin
  E := TUiEvent(Data);
  if E = nil then
    Exit;
  try
    if FClosing then
      Exit;
    case E.Kind of
      ukConnected: OnConnected;
      ukDisconnected: OnDisconnected;
      ukMessage: OnMessage(E.Topic, E.Body, E.QoS, E.Retain);
      ukSubAck: OnSubAck(E.Text);
      ukText: OnText(E.Text);
    end;
  finally
    E.Free;
  end;
end;

procedure TFormClient.UpdateState;
begin
  if FClient = nil then
  begin
    FStatVal[0].Caption := '未连接';
    FStatVal[1].Caption := '0';
    FStatVal[2].Caption := '0';
    FStatVal[3].Caption := '0';
    FStatVal[4].Caption := IntToStr(FLbSubs.Items.Count);
    Exit;
  end;
  try
    if FClient.Connected then
    begin
      FStatVal[0].Caption := '已连接';
      FLight.Brush.Color := TColor($0040A040);
      // Only the word fits next to the buttons; the port is already in the
      // "端口" field and the full target is in the log.
      FStateText.Caption := '已连接';
      FStateText.Font.Color := TColor($0040A040);
    end
    else
    begin
      FStatVal[0].Caption := '断开';
      FLight.Brush.Color := TColor($00BDBDBD);
      FStateText.Caption := '未连接';
      FStateText.Font.Color := TColor($00606060);
    end;
    FStatVal[1].Caption := IntToStr(FClient.PacketsIn);
    FStatVal[2].Caption := IntToStr(FClient.PacketsOut);
    FStatVal[3].Caption := IntToStr(FMsgCount);
    FStatVal[4].Caption := IntToStr(FLbSubs.Items.Count);
  except
  end;
end;

procedure TFormClient.AddMsgRow(const Topic, Payload: string; const QoS: TMqttQoS;
  const Retain: Boolean);
var
  i: Integer;
begin
  Inc(FMsgCount);
  if FGrid.RowCount < 2 then
    FGrid.RowCount := 2;
  // Push everything one row down so the newest message stays on top.
  FGrid.RowCount := FGrid.RowCount + 1;
  for i := FGrid.RowCount - 1 downto 2 do
    FGrid.Rows[i].Assign(FGrid.Rows[i - 1]);
  FGrid.Cells[0, 1] := FormatDateTime('hh:nn:ss', Now);
  FGrid.Cells[1, 1] := Topic;
  FGrid.Cells[2, 1] := IntToStr(Ord(QoS));
  FGrid.Cells[3, 1] := BoolToStr(Retain, True);
  FGrid.Cells[4, 1] := Payload;
  while FGrid.RowCount > 202 do
    FGrid.RowCount := FGrid.RowCount - 1;
  // A new topic or a longer payload can widen a fixed column, which shrinks the
  // payload column - re-derive it here so the row that just arrived is readable
  // without waiting for a resize.
  MeasureFixedColumns;
  ApplyColumns;
end;

procedure TFormClient.OnConnected;
var
  Pending: string;
begin
  if FClosing then
    Exit;
  UiLog('connected (CONNACK)');
  // The queued auto subscription is sent here, where the client really is
  // "connected" and SUBSCRIBE cannot be refused.
  Pending := FAutoFilter;
  if Pending <> '' then
  begin
    FAutoFilter := '';
    Subscribe(Pending, mqAtLeastOnce);
  end;
  if FSeedShot then
  begin
    FSeedShot := False;
    // The auto subscription above may already be the same filter; asking twice
    // would only produce a second SUBACK for one and the same filter.
    if Pending <> CSubFilter then
      Subscribe(CSubFilter, mqAtLeastOnce);
    // Sample payloads stay short on purpose: the payload column is the one that
    // absorbs the leftover width, and a 33-character sentence was clipped at the
    // 1280 px design size even though the grid itself was wide enough.
    Publish(CPubTopic, 'retained sample', mqAtLeastOnce, True);
    Publish(CPubTopic, 'first live msg', mqAtLeastOnce, False);
    Publish('demo/1102/only-here', 'second topic', mqAtMostOnce, False);
  end;
  UpdateState;
end;

procedure TFormClient.OnDisconnected;
begin
  if FClosing then
    Exit;
  UiLog('disconnected');
  UpdateState;
end;

procedure TFormClient.OnMessage(const Topic, Payload: string;
  const QoS: TMqttQoS; const Retain: Boolean);
begin
  if FClosing then
    Exit;
  AddMsgRow(Topic, Payload, QoS, Retain);
  UiLog(Format('<- %s QoS%d retain=%s : %s', [Topic, Ord(QoS),
    BoolToStr(Retain, True), Payload]));
end;

procedure TFormClient.OnSubAck(const Codes: string);
begin
  if FClosing then
    Exit;
  UiLog(Codes);
end;

procedure TFormClient.OnText(const AMsg: string);
begin
  if FClosing then
    Exit;
  UiLog(AMsg);
end;

procedure TFormClient.UiLog(const AMsg: string);
begin
  if (FLog = nil) or FClosing then
    Exit;
  FLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + AMsg);
  while FLog.Lines.Count > CMaxLog do
    FLog.Lines.Delete(0);
end;

procedure TFormClient.Snapshot(const FileName: string);
begin
  SnapshotForm(Self, FileName);
end;

end.
