unit MqttDemoKit;

{ Shared bench for the MQTT industry demos (1113-1127), Lazarus/FPC edition.

  Why a kit instead of 15 copies of the same 860 lines
  ----------------------------------------------------
  Every bench needs the same scaffolding: an embedded broker with port fallback,
  a four step result table, four live counters, a log pane, the four operator
  buttons, the protocol combo, and the unattended modes (-selftest / -shot /
  -size / -click). Only the scenario differs. Keeping the scaffolding here means
  a fix (a layout bug, a timing bug, a new evidence rule) lands in all benches at
  once, and each demo unit stays readable.

  What a demo unit must provide
  -----------------------------
    function Code: string;            '1113'
    function Title: string;           window title and headline
    function Subtitle: string;        industry + the pain this bench proves
    function PurposeText: string;     what the bench is for (operator card)
    function ClickPath: string;       exact click path for a human tester
    function StepName(Index): string; four step captions (1..4)
    function StatName(Index): string; four counter captions (0..3)
    procedure ResetScenario;          clear scenario state
    procedure RunScenario(Ctx);       run the four steps, call Ctx.Step

  Port decisions relative to the VCL original
  -------------------------------------------
  * Every string that goes on the wire is built with Utf8ToMqttText: the FPC
    TMqttText .Text setter reads the input as system ANSI, so Chinese client ids
    would be mangled otherwise (documented library defect, see _PORT_STATUS.md).
  * Payload text is decoded with Utf8TextOf instead of TEncoding.UTF8.GetString.
  * WrapHeight and the grid cell painter use LCLIntf.DrawText and TTextStyle;
    the Winapi GDI calls of the original do not exist here.
  * The window size from -size is applied in FormShown, not in the constructor:
    assigning ClientWidth before the handle exists makes LCL open the window at
    desktop size.
  * The trace mirror is written with a TFileStream helper instead of
    TFile.AppendAllText, so the unit needs no IOUtils and the write is shared.
  * The timer is created in code because it is part of the shared scaffolding and
    is not a visual control; every visual widget still comes from the .lfm.

  Everything here is English (code, log, self-test file) except captions the
  operator reads, which stay Chinese like the earlier benches. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, StrUtils, DateUtils, Types, Math, Graphics, Controls,
  Forms, ExtCtrls, StdCtrls, Grids,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker,
  _1100_Common;

type
  { Collects client callbacks so a scenario waits on flags instead of sleeping
    for a guessed amount of time. One sink per client role. }
  TKitSink = class
  public
    Connected: Boolean;
    Received: Integer;
    { Publishes the broker acknowledged. A retained write is only readable once
      the PUBACK is in, so scenarios wait on this instead of sleeping. }
    PubAcked: Integer;
    LastTopic: string;
    LastText: string;
    LastQoS: TMqttQoS;
    LastRetain: Boolean;
    LastError: string;
    PayloadBytes: Int64;
    { Every payload in arrival order: benches that reassemble a fragmented
      transfer need the whole stream, not only the last frame. }
    All: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure Conn(Sender: TObject);
    procedure Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
    procedure Err(Sender: TObject; const Text_: string);
    procedure PubAck(Sender: TObject; const PacketID: Word);
    procedure Reset;
  end;

  TKitForm = class;

  { What a scenario gets to work with. Owned by the form, never by the demo. }
  TDemoCtx = class
  private
    FOwner: TKitForm;
    FRunTag: Integer;
  public
    constructor Create(AOwner: TKitForm);
    function Broker: TMqttBroker;
    function Port: Word;
    function Version: TMqttVersion;
    function VersionText: string;
    function RunTag: Integer;
    procedure SetRunTag(const Value: Integer);
    procedure Log(const Text_: string);
    procedure Stat(const Index: Integer; const Value: string);
    procedure Step(const Row: Integer; const Verdict, Detail: string);
    procedure ClearSteps;
    function ParamInt(const Fallback: Integer): Integer;
    function ParamText(const Fallback: string): string;
    procedure Pump(const Ms: Integer);
    function WaitFor(var Flag: Boolean; const TimeoutMs: Integer): Boolean;
    function WaitCount(Sink: TKitSink; const Want, TimeoutMs: Integer): Boolean;
    function WaitPubAck(Sink: TKitSink; const Want, TimeoutMs: Integer): Boolean;
    function NewClient(const ID: string; const Clean: Boolean;
      Sink: TKitSink): TMqttClient;
    function NewClientAs(const ID: string; const Clean: Boolean;
      Sink: TKitSink; const Ver: TMqttVersion): TMqttClient;
    function ConnectWait(C: TMqttClient; Sink: TKitSink;
      const TimeoutMs: Integer): Boolean;
    function UniqueID(const Prefix: string): string;
  end;

  TKitForm = class(TForm)
  { The widget set is declared here as published fields and every bench loads
    its own .lfm: the layout belongs to the form designer, not to code. A demo
    unit only supplies the captions and the scenario. }
  published
    lblTitle: TLabel;
    lblSub: TLabel;
    lblC1: TLabel;
    lblC2: TLabel;
    lblC3: TLabel;
    lblC4: TLabel;
    lblV1: TLabel;
    lblV2: TLabel;
    lblV3: TLabel;
    lblV4: TLabel;
    pnlHead: TPanel;
    pnlBody: TPanel;
    pnlLeft: TPanel;
    mmoPurpose: TMemo;
    mmoPath: TMemo;
    lblParam: TLabel;
    edParam: TEdit;
    pnlRight: TPanel;
    grid: TStringGrid;
    mmoLog: TMemo;
    btnRun: TButton;
    btnReset: TButton;
    btnStart: TButton;
    btnStop: TButton;
    shpLight: TShape;
    lblState: TLabel;
    cbProto: TComboBox;
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormShown(Sender: TObject);
    procedure DoResize(Sender: TObject);
    procedure BtnRunClick(Sender: TObject);
    procedure BtnResetClick(Sender: TObject);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure GridDrawCell(Sender: TObject; ACol, ARow: Integer; Rect: TRect;
      State: TGridDrawState);
  private
    FBroker: TMqttBroker;
    FPort: Word;
    FRunning: Boolean;
    FClosing: Boolean;
    FCtx: TDemoCtx;
    FTimer: TTimer;
    FShotPath: string;
    FSelfPath: string;
    FClickPath: string;
    FShotDone: Boolean;
    FAutoRan: Boolean;
    FBusy: Boolean;
    FShotW: Integer;
    FShotH: Integer;
    FStartTick: TDateTime;
    procedure ParseParams;
    function WrapHeight(ALabel: TLabel; const S: string; const W: Integer): Integer;
    procedure LayoutBody;
    procedure ApplyCaptions;
    procedure SaveArtifacts;
    procedure ApplySizeRequest;
  protected
    procedure StartBroker;
    procedure StopBroker;
    procedure UpdateState;
    procedure ClearSteps;
    procedure Log(const Text_: string);
    procedure Stat(const Index: Integer; const Value: string);
    procedure Step(const Row: Integer; const Verdict, Detail: string);
    procedure Pump(const Ms: Integer);
    function WaitFor(var Flag: Boolean; const TimeoutMs: Integer): Boolean;
    function WaitCount(Sink: TKitSink; const Want, TimeoutMs: Integer): Boolean;
    function WaitPubAck(Sink: TKitSink; const Want, TimeoutMs: Integer): Boolean;
    function ParamInt(const Fallback: Integer): Integer;
    function ParamText(const Fallback: string): string;
    function Proto: TMqttVersion;
    function NewClient(const ID: string; const Clean: Boolean;
      Sink: TKitSink): TMqttClient;
    function NewClientAs(const ID: string; const Clean: Boolean;
      Sink: TKitSink; const Ver: TMqttVersion): TMqttClient;
    function ConnectWait(C: TMqttClient; Sink: TKitSink;
      const TimeoutMs: Integer): Boolean;
    function UniqueID(const Prefix: string): string;
    procedure Snapshot(const FileName: string);
    procedure RunClickPass(const FileName: string);
    procedure RunSelfTest(const FileName: string);
    procedure DoRun;
    { Scenario contract ------------------------------------------------- }
    function Code: string; virtual;
    function Title: string; virtual;
    function Subtitle: string; virtual;
    function PurposeText: string; virtual;
    function ClickPath: string; virtual;
    function StepName(const Index: Integer): string; virtual;
    function StatName(const Index: Integer): string; virtual;
    procedure ResetScenario; virtual;
    procedure RunScenario(Ctx: TDemoCtx); virtual;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function GetRunTag: Integer;
    property Broker: TMqttBroker read FBroker;
    property Port: Word read FPort;
    property Version: TMqttVersion read Proto;
    property RunTag: Integer read GetRunTag;
  end;

const
  CMaxLog = 400;
  CFontBody = 12;
  CFontSmall = 11;
  CFontHead = 18;

implementation

uses
  LCLType, LCLIntf;

{ TKitSink }

constructor TKitSink.Create;
begin
  inherited Create;
  All := TStringList.Create;
end;

destructor TKitSink.Destroy;
begin
  All.Free;
  inherited Destroy;
end;

procedure TKitSink.Conn(Sender: TObject);
begin
  Connected := True;
end;

procedure TKitSink.Msg(Sender: TObject; const Topic: string;
  const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
begin
  Inc(Received);
  LastTopic := Topic;
  LastText := Utf8TextOf(Payload);
  LastQoS := QoS;
  LastRetain := Retain;
  Inc(PayloadBytes, Length(Payload));
  All.Add(LastText);
end;

procedure TKitSink.Err(Sender: TObject; const Text_: string);
begin
  LastError := Text_;
end;

procedure TKitSink.PubAck(Sender: TObject; const PacketID: Word);
begin
  Inc(PubAcked);
end;

procedure TKitSink.Reset;
begin
  Connected := False;
  Received := 0;
  PubAcked := 0;
  LastTopic := '';
  LastText := '';
  LastQoS := mqAtMostOnce;
  LastRetain := False;
  LastError := '';
  PayloadBytes := 0;
  All.Clear;
end;

{ TDemoCtx }

constructor TDemoCtx.Create(AOwner: TKitForm);
begin
  inherited Create;
  FOwner := AOwner;
  FRunTag := 0;
end;

function TDemoCtx.Broker: TMqttBroker;
begin
  Result := FOwner.Broker;
end;

function TDemoCtx.Port: Word;
begin
  Result := FOwner.Port;
end;

function TDemoCtx.Version: TMqttVersion;
begin
  Result := FOwner.Version;
end;

function TDemoCtx.VersionText: string;
begin
  case FOwner.Version of
    mvMqtt31: Result := 'MQTT 3.1';
    mvMqtt311: Result := 'MQTT 3.1.1';
  else
    Result := 'MQTT 5.0';
  end;
end;

function TDemoCtx.RunTag: Integer;
begin
  Result := FRunTag;
end;

procedure TDemoCtx.SetRunTag(const Value: Integer);
begin
  FRunTag := Value;
end;

procedure TDemoCtx.Log(const Text_: string);
begin
  FOwner.Log(Text_);
end;

procedure TDemoCtx.Stat(const Index: Integer; const Value: string);
begin
  FOwner.Stat(Index, Value);
end;

procedure TDemoCtx.Step(const Row: Integer; const Verdict, Detail: string);
begin
  FOwner.Step(Row, Verdict, Detail);
end;

procedure TDemoCtx.ClearSteps;
begin
  FOwner.ClearSteps;
end;

function TDemoCtx.ParamInt(const Fallback: Integer): Integer;
begin
  Result := FOwner.ParamInt(Fallback);
end;

function TDemoCtx.ParamText(const Fallback: string): string;
begin
  Result := FOwner.ParamText(Fallback);
end;

procedure TDemoCtx.Pump(const Ms: Integer);
begin
  FOwner.Pump(Ms);
end;

function TDemoCtx.WaitFor(var Flag: Boolean; const TimeoutMs: Integer): Boolean;
begin
  Result := FOwner.WaitFor(Flag, TimeoutMs);
end;

function TDemoCtx.WaitCount(Sink: TKitSink; const Want, TimeoutMs: Integer): Boolean;
begin
  Result := FOwner.WaitCount(Sink, Want, TimeoutMs);
end;

function TDemoCtx.WaitPubAck(Sink: TKitSink; const Want,
  TimeoutMs: Integer): Boolean;
begin
  Result := FOwner.WaitPubAck(Sink, Want, TimeoutMs);
end;

function TDemoCtx.NewClient(const ID: string; const Clean: Boolean;
  Sink: TKitSink): TMqttClient;
begin
  Result := FOwner.NewClient(ID, Clean, Sink);
end;

function TDemoCtx.NewClientAs(const ID: string; const Clean: Boolean;
  Sink: TKitSink; const Ver: TMqttVersion): TMqttClient;
begin
  Result := FOwner.NewClientAs(ID, Clean, Sink, Ver);
end;

function TDemoCtx.ConnectWait(C: TMqttClient; Sink: TKitSink;
  const TimeoutMs: Integer): Boolean;
begin
  Result := FOwner.ConnectWait(C, Sink, TimeoutMs);
end;

function TDemoCtx.UniqueID(const Prefix: string): string;
begin
  Result := FOwner.UniqueID(Prefix);
end;

{ TKitForm }

constructor TKitForm.Create(AOwner: TComponent);
begin
  { Create (not CreateNew) so the .lfm of the concrete bench is streamed in;
    LCL streams the resource inside the inherited constructor, so every widget
    already exists by the time this body runs. }
  inherited Create(AOwner);
  FClosing := False;
  FCtx := TDemoCtx.Create(Self);
  BorderStyle := bsSizeable;
  Position := poScreenCenter;
  ParseParams;
  ApplyCaptions;
  OnShow := @FormShown;
  OnResize := @DoResize;
  { The timer is scaffolding, not layout: it has no place on the form surface,
    so it is created here and every bench gets it without a designer object. }
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 250;
  FTimer.OnTimer := @TimerTick;
  FStartTick := Now;
  StartBroker;
end;

destructor TKitForm.Destroy;
begin
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
  FreeAndNil(FCtx);
  inherited Destroy;
end;

function TKitForm.Code: string;
begin
  Result := '0000';
end;

function TKitForm.Title: string;
begin
  Result := 'MQTT demo';
end;

function TKitForm.Subtitle: string;
begin
  Result := '';
end;

function TKitForm.PurposeText: string;
begin
  Result := '';
end;

function TKitForm.ClickPath: string;
begin
  Result := '';
end;

function TKitForm.StepName(const Index: Integer): string;
begin
  Result := 'step ' + IntToStr(Index);
end;

function TKitForm.StatName(const Index: Integer): string;
begin
  Result := 'stat ' + IntToStr(Index);
end;

procedure TKitForm.ResetScenario;
begin
end;

procedure TKitForm.RunScenario(Ctx: TDemoCtx);
begin
  Ctx.Step(1, 'FAIL', 'scenario not implemented');
end;

procedure TKitForm.ParseParams;
var
  P: string;
  i, Sep: Integer;
begin
  { Every artefact path is derived from the executable, never from a constant:
    the folder can be copied anywhere and the demo still writes beside itself. }
  for i := 1 to ParamCount do
  begin
    P := ParamStr(i);
    if Copy(P, 1, 6) = '-shot:' then
      FShotPath := Copy(P, 7, MaxInt)
    else if SameText(P, '-shot') then
      FShotPath := ExeSideFile('_screen.png')
    else if Copy(P, 1, 10) = '-selftest:' then
      FSelfPath := Copy(P, 11, MaxInt)
    else if SameText(P, '-selftest') then
      FSelfPath := ExeSideFile('_selftest.txt')
    else if Copy(P, 1, 7) = '-click:' then
      FClickPath := Copy(P, 8, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := ExeSideFile('_click.txt')
    else if Copy(P, 1, 6) = '-size:' then
    begin
      P := Copy(P, 7, MaxInt);
      Sep := Pos('x', LowerCase(P));
      if Sep > 0 then
      begin
        FShotW := StrToIntDef(Copy(P, 1, Sep - 1), 0);
        FShotH := StrToIntDef(Copy(P, Sep + 1, MaxInt), 0);
      end;
    end;
  end;
end;

{ Measures how tall a wrapped one-line caption becomes at the given width, so the
  header can grow instead of clipping a long industry subtitle. }
function TKitForm.WrapHeight(ALabel: TLabel; const S: string; const W: Integer): Integer;
var
  Bmp: TBitmap;
  R: TRect;
begin
  if (ALabel = nil) or (S = '') then
    Exit(ALabel.Height);
  Bmp := TBitmap.Create;
  try
    Bmp.Canvas.Font.Assign(ALabel.Font);
    R := Rect(0, 0, W, 0);
    DrawText(Bmp.Canvas.Handle, PChar(S), Length(S), R,
      DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX);
    Result := R.Bottom - R.Top + 4;
  finally
    Bmp.Free;
  end;
end;

procedure TKitForm.LayoutBody;
begin
  { Anchors in the .lfm own every size and position; only the grid columns have
    to be re-derived, because a proportional split cannot be expressed as a
    designer property. Nothing here creates a control. }
  if grid = nil then
    Exit;
  if grid.ClientWidth < 240 then
    Exit;
  { Proportional columns, weighted towards the evidence column: an even split
    pushed every verdict into an end ellipsis at 1180 px. }
  grid.ColWidths[0] := Round((grid.ClientWidth - 4) * 0.28);
  grid.ColWidths[1] := Round((grid.ClientWidth - 4) * 0.14);
  grid.ColWidths[2] := grid.ClientWidth - 4 - grid.ColWidths[0] - grid.ColWidths[1];
  grid.DefaultRowHeight := (grid.ClientHeight - 8) div grid.RowCount;
  if grid.DefaultRowHeight > 46 then
    grid.DefaultRowHeight := 46;
  if grid.DefaultRowHeight < 30 then
    grid.DefaultRowHeight := 30;
end;

procedure TKitForm.DoResize(Sender: TObject);
begin
  { The operator card scrolls inside its own memos and the panels are anchored
    in the .lfm, so only the grid columns need re-deriving on a resize. }
  LayoutBody;
end;

{ -size is applied here, not in the constructor: assigning ClientWidth before the
  handle exists makes LCL open the window at desktop size. The designer floor
  wins, because the stat strip and the operator card carry fixed geometry. }
procedure TKitForm.ApplySizeRequest;
begin
  if (FShotW <= 200) or (FShotH <= 150) then
    Exit;
  if FShotW < Constraints.MinWidth then
    FShotW := Constraints.MinWidth;
  if FShotH < Constraints.MinHeight then
    FShotH := Constraints.MinHeight;
  ClientWidth := FShotW;
  ClientHeight := FShotH;
  LayoutBody;
end;

procedure TKitForm.FormShown(Sender: TObject);
begin
  ApplySizeRequest;
  if FSelfPath <> '' then
  begin
    RunSelfTest(FSelfPath);
    Exit;
  end;
  if FClickPath <> '' then
  begin
    RunClickPass(FClickPath);
    Exit;
  end;
  Log('demo ready: broker port ' + IntToStr(FPort) + ' version ' + FCtx.VersionText);
end;

{ Fills every caption the .lfm leaves blank. The layout comes from the form
  designer; only the texts that depend on the scenario are set here. }
procedure TKitForm.ApplyCaptions;
var
  PathText: string;
  H, i: Integer;
begin
  Caption := Code + '  ' + Title;
  if lblTitle <> nil then
    lblTitle.Caption := Code + '  ' + Title;
  if lblSub <> nil then
  begin
    lblSub.Caption := Subtitle;
    { A long industry subtitle is allowed to take a second line: the header grows
      and everything below it is anchored, so nothing overlaps. }
    H := WrapHeight(lblSub, Subtitle, lblSub.Width);
    if (H > lblSub.Height) and (pnlHead <> nil) then
    begin
      pnlHead.Height := pnlHead.Height + (H - lblSub.Height);
      lblSub.Height := H;
    end;
  end;
  if mmoPurpose <> nil then
    mmoPurpose.Lines.Text := PurposeText;
  if mmoPath <> nil then
  begin
    { The demo units keep the literal prefix for human readers; the caption
      above the text already says 点击路径. Drop it by LINE, not by character
      count: FPC strings are byte strings, so Copy(S, 1, 4) cuts a multi-byte
      character in half and the prefix test would silently never match. }
    PathText := ClickPath;
    if Pos('点击路径', PathText) = 1 then
    begin
      i := Pos(sLineBreak, PathText);
      if i > 0 then
        PathText := Copy(PathText, i + Length(sLineBreak), MaxInt)
      else
        PathText := '';
    end;
    mmoPath.Lines.Text := PathText;
  end;
  if lblC1 <> nil then
  begin
    lblC1.Caption := StatName(0);
    lblC2.Caption := StatName(1);
    lblC3.Caption := StatName(2);
    lblC4.Caption := StatName(3);
  end;
  if grid <> nil then
  begin
    { The designer cannot store cell text, so the fixed column is filled here. }
    grid.Cells[0, 0] := '步骤';
    grid.Cells[1, 0] := '结果';
    grid.Cells[2, 0] := '依据';
    for i := 1 to 4 do
    begin
      grid.Cells[0, i] := StepName(i);
      grid.Cells[1, i] := '-';
      grid.Cells[2, i] := '';
    end;
  end;
  if cbProto <> nil then
  begin
    { The protocol list is fixed for every bench, so the kit fills it and the
      .lfm stays free of duplicated item strings. }
    cbProto.Items.Clear;
    cbProto.Items.Add('MQTT 3.1');
    cbProto.Items.Add('MQTT 3.1.1');
    cbProto.Items.Add('MQTT 5.0');
    cbProto.ItemIndex := 2;
  end;
  LayoutBody;
end;

procedure TKitForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FClosing then
    Exit;
  SaveArtifacts;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
end;

{ Writes <exe>_run.log: counters, the four steps and the log pane. }
procedure TKitForm.SaveArtifacts;
var
  SL: TStringList;
  r: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add('bench      : ' + Code + '  ' + Title);
    SL.Add('exe        : ' + ExeBaseName);
    SL.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    SL.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    SL.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    SL.Add('version    : ' + FCtx.VersionText);
    if FRunning then
      SL.Add(Format('broker     : 127.0.0.1:%d', [FPort]))
    else
      SL.Add('broker     : stopped');
    { Geometry evidence: the two right-hand cards must tile the column and the
      operator memos must stay inside the left card at every window size. }
    if (pnlBody <> nil) and (pnlLeft <> nil) and (pnlRight <> nil) then
      SL.Add(Format('layout     : head %d..%d  body %d..%d  left %dx%d  right %dx%d',
        [pnlHead.Top, pnlHead.Top + pnlHead.Height,
         pnlBody.Top, pnlBody.Top + pnlBody.Height,
         pnlLeft.Width, pnlLeft.Height, pnlRight.Width, pnlRight.Height]));
    if (mmoLog <> nil) and (mmoPath <> nil) then
      SL.Add(Format('memos      : purpose %dx%d  path %dx%d  log %dx%d',
        [mmoPurpose.Width, mmoPurpose.Height,
         mmoPath.Width, mmoPath.Height,
         mmoLog.Width, mmoLog.Height]));
    { Grid geometry is evidence too: the columns must stay proportional and all
      five rows must fit inside the table at the current window size. }
    if grid <> nil then
      SL.Add(Format('grid       : %dx%d row=%d cols=%d/%d/%d',
        [grid.Width, grid.Height, grid.DefaultRowHeight,
         grid.ColWidths[0], grid.ColWidths[1], grid.ColWidths[2]]));
    SL.Add('--- four steps ---');
    { Row 0 is the caption row, so only the four verdict rows are dumped. }
    for r := 1 to grid.RowCount - 1 do
      SL.Add(Format('  [%s] %s  %s', [grid.Cells[0, r], grid.Cells[1, r],
        grid.Cells[2, r]]));
    SL.Add('--- log ---');
    SL.AddStrings(mmoLog.Lines);
    SaveTextFile(SL, ExeSideFile('_run.log'));
  finally
    SL.Free;
  end;
end;

procedure TKitForm.BtnRunClick(Sender: TObject);
begin
  DoRun;
end;

{ Drives the real buttons through the click path and records the grid, so an
  unattended run still proves the controls are wired and enabled. }
procedure TKitForm.RunClickPass(const FileName: string);
var
  SL: TStringList;
  i, r, Pass, Fail: Integer;

  procedure Dump(const Tag: string);
  var
    k: Integer;
  begin
    SL.Add('-- ' + Tag + ' --');
    for k := 1 to 4 do
      SL.Add(Format('  [%s] %s  %s',
        [grid.Cells[0, k], grid.Cells[1, k], grid.Cells[2, k]]));
  end;

begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('button wiring: run=' + BoolToStr(btnRun.Enabled, True) +
      ' reset=' + BoolToStr(btnReset.Enabled, True) +
      ' start=' + BoolToStr(btnStart.Enabled, True) +
      ' stop=' + BoolToStr(btnStop.Enabled, True));
    for i := 1 to 2 do
    begin
      cbProto.ItemIndex := i;
      SL.Add('protocol ' + cbProto.Text);
      btnReset.Click;
      btnRun.Click;
      Dump('after clicking the run button');
      for r := 1 to 4 do
        if grid.Cells[1, r] = 'PASS' then
          Inc(Pass)
        else
          Inc(Fail);
    end;
    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
    Log(Format('click pass done: pass=%d fail=%d', [Pass, Fail]));
  finally
    SL.Free;
  end;
  Close;
end;

procedure TKitForm.BtnResetClick(Sender: TObject);
begin
  ClearSteps;
  ResetScenario;
  Stat(0, '0');
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '-');
  Log('reset: counters cleared');
end;

procedure TKitForm.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TKitForm.BtnStopClick(Sender: TObject);
begin
  StopBroker;
end;

procedure TKitForm.StartBroker;
var
  Err: string;
begin
  if FRunning then
    Exit;
  FBroker := TMqttBroker.Create;
  FBroker.WorkerCount := 2;
  FBroker.LogLevel := mllWarning;
  if not FBroker.Start('127.0.0.1', 1883, Err) then
  begin
    { 1883 may be taken by another bench; an ephemeral port keeps every demo
      self-contained and lets several of them run side by side. }
    Log('port 1883 unavailable (' + Err + '), using an ephemeral port');
    FBroker.Free;
    FBroker := TMqttBroker.Create;
    FBroker.WorkerCount := 2;
    FBroker.LogLevel := mllWarning;
    if not FBroker.Start('127.0.0.1', 0, Err) then
    begin
      FBroker.Free;
      FBroker := nil;
      Log('broker start failed: ' + Err);
      UpdateState;
      Exit;
    end;
  end;
  FPort := FBroker.Port;
  FRunning := True;
  if btnStart <> nil then
  begin
    btnStart.Enabled := False;
    btnStop.Enabled := True;
    shpLight.Brush.Color := $0000A000;
  end;
  Log(Format('broker listening on 127.0.0.1:%d backend=%s',
    [FPort, FBroker.TransportBackend]));
  UpdateState;
end;

procedure TKitForm.StopBroker;
begin
  if not FRunning then
    Exit;
  FBroker.Stop;
  FreeAndNil(FBroker);
  FRunning := False;
  if btnStart <> nil then
  begin
    btnStart.Enabled := True;
    btnStop.Enabled := False;
    shpLight.Brush.Color := $00BDBDBD;
  end;
  Log('broker stopped');
  UpdateState;
end;

procedure TKitForm.UpdateState;
begin
  if lblState = nil then
    Exit;
  if FRunning then
  begin
    lblState.Caption := Format('监听 127.0.0.1:%d', [FPort]);
    lblState.Font.Color := $00008000;
  end
  else
  begin
    lblState.Caption := '未启动';
    lblState.Font.Color := $00606060;
  end;
end;

procedure TKitForm.Log(const Text_: string);
var
  FS: TFileStream;
  Buf: UTF8String;
  Target: string;
begin
  if (mmoLog = nil) or FClosing then
    Exit;
  mmoLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text_);
  while mmoLog.Lines.Count > CMaxLog do
    mmoLog.Lines.Delete(0);
  { Diagnostics only in the unattended modes: <exe>_trace.log beside the exe. }
  if FSelfPath.IsEmpty and FShotPath.IsEmpty then
    Exit;
  Target := ExeSideFile('_trace.log');
  Buf := UTF8String(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text_ + sLineBreak);
  try
    if FileExists(Target) then
      FS := TFileStream.Create(Target, fmOpenWrite or fmShareDenyNone)
    else
      FS := TFileStream.Create(Target, fmCreate);
    try
      FS.Seek(0, soEnd);
      if Length(Buf) > 0 then
        FS.WriteBuffer(Buf[1], Length(Buf));
    finally
      FS.Free;
    end;
  except
    { A read-only folder must not kill the demo over a diagnostic line. }
  end;
end;

procedure TKitForm.Stat(const Index: Integer; const Value: string);
begin
  { One field per counter: a published array is not streamable from a .lfm. }
  case Index of
    0: if lblV1 <> nil then lblV1.Caption := Value;
    1: if lblV2 <> nil then lblV2.Caption := Value;
    2: if lblV3 <> nil then lblV3.Caption := Value;
    3: if lblV4 <> nil then lblV4.Caption := Value;
  end;
end;

procedure TKitForm.Step(const Row: Integer; const Verdict, Detail: string);
begin
  if (Row < 1) or (Row > 4) then
    Exit;
  grid.Cells[1, Row] := Verdict;
  grid.Cells[2, Row] := Detail;
  if Verdict = 'PASS' then
    Log(Format('step %d: PASS - %s', [Row, Detail]))
  else
    Log(Format('step %d: %s - %s', [Row, Verdict, Detail]));
end;

procedure TKitForm.ClearSteps;
var
  i: Integer;
begin
  for i := 1 to 4 do
  begin
    grid.Cells[1, i] := '-';
    grid.Cells[2, i] := '';
  end;
end;

function TKitForm.Proto: TMqttVersion;
begin
  case cbProto.ItemIndex of
    0: Result := mvMqtt31;
    1: Result := mvMqtt311;
  else
    Result := mvMqtt5;
  end;
end;

function TKitForm.ParamInt(const Fallback: Integer): Integer;
begin
  { Benches whose operator card has no input box simply have no edParam. }
  if edParam = nil then
    Exit(Fallback);
  Result := StrToIntDef(Trim(edParam.Text), Fallback);
end;

function TKitForm.ParamText(const Fallback: string): string;
begin
  if edParam = nil then
    Exit(Fallback);
  Result := Trim(edParam.Text);
  if Result = '' then
    Result := Fallback;
end;

function TKitForm.NewClient(const ID: string; const Clean: Boolean;
  Sink: TKitSink): TMqttClient;
begin
  Result := NewClientAs(ID, Clean, Sink, Proto);
end;

function TKitForm.NewClientAs(const ID: string; const Clean: Boolean;
  Sink: TKitSink; const Ver: TMqttVersion): TMqttClient;
begin
  Result := TMqttClient.Create;
  { Utf8ToMqttText, not a plain assignment: the FPC .Text setter would read the
    UTF-8 id as system ANSI and mangle any non-ASCII client id. }
  Result.Options.ClientID := Utf8ToMqttText(ID);
  Result.Options.Version := Ver;
  Result.Options.CleanStart := Clean;
  Result.Options.KeepAlive := 30;
  { 5.0 keeps a session only with a non-zero expiry; 3.1.x relies on the
    clean-session flag alone. }
  if (not Clean) and (Ver = mvMqtt5) then
    Result.Options.SessionExpiryInterval := 3600;
  if Sink <> nil then
  begin
    Result.OnConnected := @Sink.Conn;
    Result.OnMessage := @Sink.Msg;
    Result.OnPubAck := @Sink.PubAck;
    Result.OnError := @Sink.Err;
  end;
end;

function TKitForm.ConnectWait(C: TMqttClient; Sink: TKitSink;
  const TimeoutMs: Integer): Boolean;
begin
  if Sink <> nil then
    Sink.Connected := False;
  Result := C.Connect('127.0.0.1', FPort);
  if Result and (Sink <> nil) then
    Result := WaitFor(Sink.Connected, TimeoutMs);
  if not Result then
    Log('connect failed: ' + C.LastError);
end;

function TKitForm.UniqueID(const Prefix: string): string;
begin
  Result := Format('%s-%d-%d', [Prefix, FCtx.RunTag, Random(9000) + 1000]);
end;

function TKitForm.GetRunTag: Integer;
begin
  Result := FCtx.RunTag;
end;

procedure TKitForm.Pump(const Ms: Integer);
var
  t0: UInt64;
begin
  t0 := GetTickCount64;
  while GetTickCount64 - t0 < UInt64(Ms) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
end;

function TKitForm.WaitFor(var Flag: Boolean; const TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  t0 := GetTickCount64;
  while (not Flag) and (GetTickCount64 - t0 < UInt64(TimeoutMs)) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
  Result := Flag;
end;

function TKitForm.WaitCount(Sink: TKitSink; const Want,
  TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  t0 := GetTickCount64;
  while (Sink.Received < Want) and (GetTickCount64 - t0 < UInt64(TimeoutMs)) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
  Result := Sink.Received >= Want;
end;

{ Waits for the broker to acknowledge a publish. A retained write only becomes
  readable at the broker once the PUBACK has been emitted, so a scenario that
  publishes retained and then connects a late subscriber must wait here. }
function TKitForm.WaitPubAck(Sink: TKitSink; const Want,
  TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  t0 := GetTickCount64;
  while (Sink.PubAcked < Want) and (GetTickCount64 - t0 < UInt64(TimeoutMs)) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
  Result := Sink.PubAcked >= Want;
end;

procedure TKitForm.DoRun;
begin
  if not FRunning then
  begin
    Log('scenario skipped: broker not running');
    Exit;
  end;
  ClearSteps;
  ResetScenario;
  Inc(FCtx.FRunTag);
  Stat(0, '0');
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '-');
  Log(Format('scenario start: code=%s version=%s run=%d',
    [Code, FCtx.VersionText, FCtx.RunTag]));
  try
    RunScenario(FCtx);
  except
    on E: Exception do
    begin
      Log('scenario exception: ' + E.ClassName + ': ' + E.Message);
      Step(4, 'FAIL', 'exception: ' + E.Message);
    end;
  end;
  Log(Format('scenario done: in=%d out=%d dropped=%d clients=%d',
    [FBroker.MessagesIn, FBroker.MessagesOut, FBroker.MessagesDropped,
     FBroker.ClientCount]));
end;

{ The verdict column reads as a badge (centred), the other two as left aligned
  text. Everything is clipped with an end ellipsis so a long evidence string can
  never bleed into the neighbouring column. }
procedure TKitForm.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
  Rect: TRect; State: TGridDrawState);
var
  Txt: string;
  R: TRect;
  TS: TTextStyle;
begin
  Txt := grid.Cells[ACol, ARow];
  if (ARow = 0) or (ACol = 1) then
  begin
    grid.Canvas.Brush.Color := $00EDEDED;
    grid.Canvas.FillRect(Rect);
    grid.Canvas.Font.Style := [fsBold];
    grid.Canvas.Font.Color := $00404040;
  end
  else if Txt = 'PASS' then
  begin
    grid.Canvas.Brush.Color := $00E8F6E8;
    grid.Canvas.FillRect(Rect);
    grid.Canvas.Font.Style := [fsBold];
    grid.Canvas.Font.Color := $00308030;
  end
  else if Txt = 'FAIL' then
  begin
    grid.Canvas.Brush.Color := $00EEEEFF;
    grid.Canvas.FillRect(Rect);
    grid.Canvas.Font.Style := [fsBold];
    grid.Canvas.Font.Color := $002020C0;
  end
  else
  begin
    grid.Canvas.Brush.Color := clWhite;
    grid.Canvas.FillRect(Rect);
    grid.Canvas.Font.Style := [];
    grid.Canvas.Font.Color := $00606060;
  end;
  if Txt = '' then
    Exit;

  R := Rect;
  InflateRect(R, -8, 0);
  TS := grid.Canvas.TextStyle;
  if ACol = 1 then
    TS.Alignment := taCenter
  else
    TS.Alignment := taLeftJustify;
  TS.Layout := tlCenter;
  TS.SingleLine := True;
  TS.EndEllipsis := True;
  TS.Clipping := True;
  TS.WordBreak := False;
  grid.Canvas.TextRect(R, R.Left, R.Top, Txt, TS);
end;

procedure TKitForm.TimerTick(Sender: TObject);
begin
  { Two-stage shot: the first tick runs the scenario (the window is already on
    screen, so the controls exist), the next tick paints, saves and closes. }
  if FBusy or (FShotPath = '') then
    Exit;
  FBusy := True;
  try
    if MilliSecondsBetween(FStartTick, Now) < 900 then
      Exit;
    if not FAutoRan then
    begin
      FAutoRan := True;
      Log('shot mode: running the scenario, picture follows next tick');
      DoRun;
      Exit;
    end;
    if FShotDone then
      Exit;
    FShotDone := True;
    Snapshot(FShotPath);
    Close;
  finally
    FBusy := False;
  end;
end;

procedure TKitForm.Snapshot(const FileName: string);
begin
  SnapshotForm(Self, FileName);
end;

procedure TKitForm.RunSelfTest(const FileName: string);
var
  SL: TStringList;
  v, r, Pass, Fail: Integer;
begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    { Two protocol rounds: 3.1.1 then 5.0. The broker is restarted between them
      so retained messages and sessions from round one cannot make round two pass
      for the wrong reason. }
    for v := 1 to 2 do
    begin
      cbProto.ItemIndex := v;
      StopBroker;
      StartBroker;
      if not FRunning then
      begin
        Inc(Fail, 4);
        SL.Add(Format('== %s == broker failed to start', [cbProto.Text]));
        Continue;
      end;
      try
        DoRun;
      except
        on E: Exception do
        begin
          Inc(Fail);
          SL.Add(Format('EXCEPTION in %s: %s: %s',
            [cbProto.Text, E.ClassName, E.Message]));
          Log('selftest exception: ' + E.Message);
        end;
      end;
      SL.Add(Format('== %s ==', [cbProto.Text]));
      for r := 1 to 4 do
      begin
        SL.Add(Format('[%s] %s  %s',
          [grid.Cells[0, r], grid.Cells[1, r], grid.Cells[2, r]]));
        if grid.Cells[1, r] = 'PASS' then
          Inc(Pass)
        else
          Inc(Fail);
      end;
      SL.Add('');
      { Progressive evidence: each version's block is flushed as soon as it is
        known, so a hang in the next version still leaves the first on disk. }
      SaveTextFile(SL, FileName);
    end;
    SL.Add(Format('passed=%d failed=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
  finally
    SL.Free;
  end;
  Close;
end;

end.
