unit _1108_ColdChainDemoForm;

{ Demo 1108 - cold chain monitoring bench, Lazarus/FPC edition.

  Why this scenario exists
  ------------------------
  Pharma cold chain and fresh-food logistics run hundreds of fridges that push a
  temperature sample every few seconds over a flaky cellular link. A single lost
  sample is a quality incident with a paper trail, so the transport has to
  survive a dropped link without losing readings. MQTT gives exactly that with
  QoS1 plus a persistent session (CleanSession/CleanStart = false), while a plain
  QoS0 firehose silently loses whatever was in flight.

  The bench proves it against a real embedded broker and real clients:
    step 1  all fridges online, gateway receives every sample
    step 2  gateway link drops, readings queue on the broker, reconnect drains
    step 3  an over-limit alarm is published retained, a late monitor sees it
            immediately without waiting for the next sample
    step 4  the same outage with QoS0 loses the samples - the control group

  Port decisions worth knowing:
  * Everything is streamed from _1108_ColdChainDemoForm.lfm. The original built
    its TTimer in code; here it is a designer object like every other control.
  * The cards are *positioned*, not aligned, and DoResize recomputes their
    geometry; that logic ports unchanged and is what makes the window work from
    the designer floor upwards.
  * The trace file (<exe>_trace.log) is appended through a TFileStream: FPC has
    no System.IOUtils.TFile. It only exists while -shot or -selftest is active,
    so a normal run leaves one log, not two.
  * Broker session queries take TMqttText, built with Utf8ToMqttText.
  * Text stays at 12 pt or above; the designer's 10.5 pt log font was raised.

  Everything the program prints is English (log, self-test); the form captions
  stay Chinese because the window is for a human operator. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, StrUtils, DateUtils, Math, Types,
  Forms, Controls, Graphics, StdCtrls, ExtCtrls, Grids,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker,
  _1100_Common;

type
  { Collects callbacks from one client so the scenario can wait on flags instead
    of sleeping for a guessed amount of time. }
  TSink = class
  public
    Connected: Boolean;
    Received: Integer;
    LastText: string;
    LastRetain: Boolean;
    LastError: string;
    procedure Conn(Sender: TObject);
    procedure Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
    procedure Err(Sender: TObject; const Text: string);
    procedure Reset;
  end;

  TFormCold = class(TForm)
    { Published: streamed from _1108_ColdChainDemoForm.lfm. }
    pnlHead: TPanel;
    lblTitle: TLabel;
    lblSub: TLabel;
    lblProto: TLabel;
    cbProto: TComboBox;
    pnlStats: TPanel;
    pnlS1: TPanel;
    lblC1: TLabel;
    lblV1: TLabel;
    pnlS2: TPanel;
    lblC2: TLabel;
    lblV2: TLabel;
    pnlS3: TPanel;
    lblC3: TLabel;
    lblV3: TLabel;
    pnlS4: TPanel;
    lblC4: TLabel;
    lblV4: TLabel;
    pnlBottom: TPanel;
    btnRun: TButton;
    btnReset: TButton;
    btnStart: TButton;
    btnStop: TButton;
    shpLight: TShape;
    lblState: TLabel;
    pnlBody: TPanel;
    pnlLeft: TPanel;
    lblScene: TLabel;
    lblParam: TLabel;
    lblHint: TLabel;
    mmoScene: TMemo;
    edParam: TEdit;
    chkPersist: TCheckBox;
    pnlRight: TPanel;
    pnlGrid: TPanel;
    lblGrid: TLabel;
    grid: TStringGrid;
    pnlLog: TPanel;
    lblLog: TLabel;
    mmoLog: TMemo;
    FTimer: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure DoResize(Sender: TObject);
    procedure BtnRunClick(Sender: TObject);
    procedure BtnResetClick(Sender: TObject);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure GridDrawCell(Sender: TObject; ACol, ARow: Integer; Rect: TRect;
      State: TGridDrawState);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure TimerTick(Sender: TObject);
  public
    destructor Destroy; override;
  private
    FBroker: TMqttBroker;
    FPort: Word;
    FRunning: Boolean;
    FClosing: Boolean;
    FShotPath: string;
    FSelfPath: string;
    FShotDone: Boolean;
    FAutoRan: Boolean;
    FBusy: Boolean;
    { -click:<file> presses run, reset, stop and start, so the wiring is proven on
      the same path a visitor takes instead of the internals behind it. }
    FClickPath: string;
    FClickDone: Boolean;
    FShotW: Integer;
    FShotH: Integer;
    FStartTick: TDateTime;
    FNodeCount: Integer;
    FReceived: Integer;
    FReplayed: Integer;
    FDropped: Integer;
    FSessionKept: Boolean;
    procedure RunClickPass(const FileName: string);
    procedure StartBroker;
    procedure StopBroker;
    procedure Log(const Text_: string);
    procedure Stat(Index: Integer; const Value: string);
    procedure UpdateState;
    procedure Step(Row: Integer; const Verdict, Detail: string);
    procedure ClearSteps;
    procedure DoRun;
    function Proto: TMqttVersion;
    function ParamInt(Fallback: Integer): Integer;
    function NewClient(const AID: string; Clean: Boolean; Sink: TSink): TMqttClient;
    function ConnectWait(C: TMqttClient; Sink: TSink; TimeoutMs: Integer): Boolean;
    procedure Pump(Ms: Integer);
    function WaitFor(var Flag: Boolean; TimeoutMs: Integer): Boolean;
    function WaitCount(S: TSink; Want, TimeoutMs: Integer): Boolean;
    procedure Snapshot(const FileName: string);
    procedure SaveArtifacts;
    procedure ParseParams;
    procedure RunSelfTest(const FileName: string);
    { The trace mirror is only written while an unattended switch is active. }
    procedure TraceAppend(const Text_: string);
  end;

var
  FormCold: TFormCold;

implementation

{ Links the streamed form: without this include the resource is never bound and
  the window comes up empty and zero sized. }
{$R *.lfm}

const
  CMaxLog = 400;
  CTempTopic = 'cold/%s/temp';
  CAlarmTopic = 'cold/%s/alarm';

{ TSink }

procedure TSink.Conn(Sender: TObject);
begin
  Connected := True;
end;

procedure TSink.Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
  const QoS: TMqttQoS; const Retain: Boolean);
begin
  Inc(Received);
  LastText := Utf8TextOf(Payload);
  LastRetain := Retain;
end;

procedure TSink.Err(Sender: TObject; const Text: string);
begin
  LastError := Text;
end;

procedure TSink.Reset;
begin
  Connected := False;
  Received := 0;
  LastText := '';
  LastRetain := False;
  LastError := '';
end;

{ TFormCold }

procedure TFormCold.ParseParams;
var
  P: string;
  i, Sep: Integer;
begin
  for i := 1 to ParamCount do
  begin
    P := ParamStr(i);
    if StartsText('-shot:', P) then
      FShotPath := Copy(P, Length('-shot:') + 1, MaxInt)
    else if SameText(P, '-shot') then
      FShotPath := ExeSideFile('_screen.png')
    else if StartsText('-selftest:', P) then
      FSelfPath := Copy(P, Length('-selftest:') + 1, MaxInt)
    else if SameText(P, '-selftest') then
      FSelfPath := ExeSideFile('_selftest.txt')
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := ExeSideFile('_click.txt')
    else if StartsText('-size:', P) then
    begin
      P := Copy(P, Length('-size:') + 1, MaxInt);
      Sep := Pos('x', LowerCase(P));
      if Sep > 0 then
      begin
        FShotW := StrToIntDef(Copy(P, 1, Sep - 1), 0);
        FShotH := StrToIntDef(Copy(P, Sep + 1, MaxInt), 0);
      end;
    end;
  end;
end;

procedure TFormCold.FormCreate(Sender: TObject);
begin
  ParseParams;
  cbProto.Items.Clear;
  cbProto.Items.Add('MQTT 3.1');
  cbProto.Items.Add('MQTT 3.1.1');
  cbProto.Items.Add('MQTT 5.0');
  cbProto.ItemIndex := 2;
  grid.Cells[0, 0] := '步骤';
  grid.Cells[1, 0] := '结果';
  grid.Cells[2, 0] := '依据';
  grid.Cells[0, 1] := '1 在线温控采样';
  grid.Cells[0, 2] := '2 断链补传';
  grid.Cells[0, 3] := '3 保留越限告警';
  grid.Cells[0, 4] := '4 QoS0 对照';
  ClearSteps;
  FStartTick := Now;
  StartBroker;
  DoResize(nil);
end;

destructor TFormCold.Destroy;
begin
  FClosing := True;
  StopBroker;
  inherited Destroy;
end;

procedure TFormCold.FormShow(Sender: TObject);
begin
  { -size is applied here, not in the constructor: assigning ClientWidth before
    the handle exists makes LCL open the window at desktop size. The designer
    floor still wins, because the stat strip and the operator card carry fixed
    geometry and a smaller request would clip them. }
  if (FShotW > 200) and (FShotH > 150) then
  begin
    if FShotW < Constraints.MinWidth then
      FShotW := Constraints.MinWidth;
    if FShotH < Constraints.MinHeight then
      FShotH := Constraints.MinHeight;
    ClientWidth := FShotW;
    ClientHeight := FShotH;
    DoResize(nil);
  end;
  if FSelfPath <> '' then
  begin
    RunSelfTest(FSelfPath);
    Exit;
  end;
  Log('demo ready: broker port ' + IntToStr(FPort));
end;

procedure TFormCold.DoResize(Sender: TObject);
var
  Avail, CellW: Integer;
begin
  if (pnlLeft = nil) or (pnlBody = nil) then
    Exit;
  { The four counter cells start out at fixed designer X positions, which leaves a
    dead gap on the right of a wide window. Spread them over the full strip and
    keep the remainder in the last cell so the right edge stays flush. }
  Avail := pnlStats.ClientWidth - 36;
  CellW := Avail div 4;
  pnlS1.Left := 18;
  pnlS1.Width := CellW;
  pnlS2.Left := 18 + CellW;
  pnlS2.Width := CellW;
  pnlS3.Left := 18 + CellW * 2;
  pnlS3.Width := CellW;
  pnlS4.Left := 18 + CellW * 3;
  pnlS4.Width := Avail - CellW * 3;
  { The left card and the right stack both follow the body height; anchors alone
    cannot do it because the cards are positioned, not aligned. }
  pnlLeft.Height := pnlBody.ClientHeight - 16;
  pnlRight.Height := pnlBody.ClientHeight - 16;
  pnlRight.Width := pnlBody.ClientWidth - pnlLeft.Width - 38;
  { The table takes the upper part, the log the rest. Fixed pixel heights starved
    the log to two visible lines on a 1024x680 window. }
  pnlGrid.Height := pnlRight.ClientHeight * 50 div 100;
  pnlGrid.Width := pnlRight.ClientWidth;
  pnlLog.Width := pnlRight.ClientWidth;
  { pnlLog is anchored, not aligned, so its Top has to follow the table card. The
    designer value (310) only lines up while the table card happens to be 300 px
    tall; at any other size the two cards either overlapped or left a grey band. }
  pnlLog.Top := pnlGrid.Top + pnlGrid.Height + 10;
  pnlLog.Height := pnlRight.ClientHeight - pnlLog.Top;
  if pnlLog.Height < 120 then
    pnlLog.Height := 120;
  grid.Width := pnlGrid.ClientWidth - 28;
  grid.Height := pnlGrid.ClientHeight - 52;
  { Proportional columns: a 120 px default clipped "1 online sampling". }
  grid.ColWidths[0] := Round((grid.Width - 8) * 0.40);
  grid.ColWidths[1] := Round((grid.Width - 8) * 0.16);
  grid.ColWidths[2] := grid.Width - 8 - grid.ColWidths[0] - grid.ColWidths[1];
  { Row height follows the card so all five rows stay visible at the floor size;
    a fixed 44 px row pushed the last step below the viewport. }
  grid.DefaultRowHeight := (grid.Height - 10) div grid.RowCount;
  if grid.DefaultRowHeight > 46 then
    grid.DefaultRowHeight := 46;
  if grid.DefaultRowHeight < 32 then
    grid.DefaultRowHeight := 32;
  mmoLog.Width := pnlLog.ClientWidth - 28;
  mmoLog.Height := pnlLog.ClientHeight - 46;
  { Left card: the hint, the count box and its caption stay glued to the bottom
    and the scene memo takes whatever is left, so the whole brief is readable
    instead of scrolling on a taller window. }
  lblHint.Height := 58;
  lblHint.Top := pnlLeft.ClientHeight - lblHint.Height - 12;
  edParam.Top := lblHint.Top - 6 - edParam.Height;
  chkPersist.Top := edParam.Top + (edParam.Height - chkPersist.Height) div 2;
  lblParam.Top := edParam.Top - lblParam.Height - 2;
  mmoScene.Height := lblParam.Top - 8 - mmoScene.Top;
  if mmoScene.Height < 120 then
    mmoScene.Height := 120;
end;

procedure TFormCold.BtnRunClick(Sender: TObject);
begin
  DoRun;
end;

procedure TFormCold.BtnResetClick(Sender: TObject);
begin
  ClearSteps;
  FReceived := 0;
  FReplayed := 0;
  FDropped := 0;
  FSessionKept := False;
  Stat(0, '0');
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '-');
  Log('reset: counters cleared');
end;

procedure TFormCold.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TFormCold.BtnStopClick(Sender: TObject);
begin
  StopBroker;
end;

procedure TFormCold.StartBroker;
var
  Err: string;
begin
  if FRunning then
    Exit;
  FBroker := TMqttBroker.Create;
  if not FBroker.Start('127.0.0.1', 1883, Err) then
  begin
    { 1883 may be occupied; the broker then picks an ephemeral port, which is
      fine for a self-contained demo. }
    Log('port 1883 unavailable (' + Err + '), using an ephemeral port');
    FBroker.Free;
    FBroker := TMqttBroker.Create;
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
  btnStart.Enabled := False;
  btnStop.Enabled := True;
  shpLight.Brush.Color := $0000A000;
  Log(Format('broker listening on 127.0.0.1:%d backend=%s',
    [FPort, FBroker.TransportBackend]));
  UpdateState;
end;

procedure TFormCold.StopBroker;
begin
  if not FRunning then
    Exit;
  FBroker.Stop;
  FreeAndNil(FBroker);
  FRunning := False;
  btnStart.Enabled := True;
  btnStop.Enabled := False;
  shpLight.Brush.Color := $00BDBDBD;
  Log('broker stopped');
  UpdateState;
end;

procedure TFormCold.UpdateState;
begin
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

{ Appends one line to <exe>_trace.log. Only used while an unattended switch is
  active, so a normal run leaves a single log file. }
procedure TFormCold.TraceAppend(const Text_: string);
var
  FS: TFileStream;
  Buf: UTF8String;
  Target: string;
begin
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
    { A trace that cannot be written must never take the demo down. }
  end;
end;

procedure TFormCold.Log(const Text_: string);
begin
  if (mmoLog = nil) or FClosing then
    Exit;
  mmoLog.Lines.Add(FormatDateTime('hh:nn:ss', Now) + '  ' + Text_);
  while mmoLog.Lines.Count > CMaxLog do
    mmoLog.Lines.Delete(0);
  { Unattended runs must leave a trace even if the process is later killed. }
  if not (FSelfPath.IsEmpty and FShotPath.IsEmpty) then
    TraceAppend(Text_);
end;

procedure TFormCold.Stat(Index: Integer; const Value: string);
begin
  case Index of
    0: lblV1.Caption := Value;
    1: lblV2.Caption := Value;
    2: lblV3.Caption := Value;
    3: lblV4.Caption := Value;
  end;
end;

procedure TFormCold.Step(Row: Integer; const Verdict, Detail: string);
begin
  grid.Cells[1, Row] := Verdict;
  grid.Cells[2, Row] := Detail;
  if Verdict = 'PASS' then
    Log(Format('step %d: PASS - %s', [Row, Detail]))
  else
    Log(Format('step %d: %s - %s', [Row, Verdict, Detail]));
end;

procedure TFormCold.ClearSteps;
var
  i: Integer;
begin
  for i := 1 to grid.RowCount - 1 do
  begin
    grid.Cells[1, i] := '-';
    grid.Cells[2, i] := '';
  end;
end;

function TFormCold.Proto: TMqttVersion;
begin
  case cbProto.ItemIndex of
    0: Result := mvMqtt31;
    1: Result := mvMqtt311;
  else
    Result := mvMqtt5;
  end;
end;

function TFormCold.ParamInt(Fallback: Integer): Integer;
begin
  Result := StrToIntDef(Trim(edParam.Text), Fallback);
end;

function TFormCold.NewClient(const AID: string; Clean: Boolean;
  Sink: TSink): TMqttClient;
begin
  Result := TMqttClient.Create;
  Result.Options.ClientID := Utf8ToMqttText(AID);
  Result.Options.Version := Proto;
  Result.Options.CleanStart := Clean;
  Result.Options.KeepAlive := 30;
  { 5.0 keeps a session only when the expiry interval is non-zero; 3.1.x has no
    such property and relies on CleanSession alone. }
  if (not Clean) and (Proto = mvMqtt5) then
    Result.Options.SessionExpiryInterval := 3600;
  if Sink <> nil then
  begin
    Result.OnConnected := @Sink.Conn;
    Result.OnMessage := @Sink.Msg;
    Result.OnError := @Sink.Err;
  end;
end;

function TFormCold.ConnectWait(C: TMqttClient; Sink: TSink;
  TimeoutMs: Integer): Boolean;
begin
  if Sink <> nil then
    Sink.Connected := False;
  Result := C.Connect('127.0.0.1', FPort);
  if Result and (Sink <> nil) then
    Result := WaitFor(Sink.Connected, TimeoutMs);
  if not Result then
    Log('connect failed: ' + C.LastError);
end;

procedure TFormCold.Pump(Ms: Integer);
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

function TFormCold.WaitFor(var Flag: Boolean; TimeoutMs: Integer): Boolean;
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

function TFormCold.WaitCount(S: TSink; Want, TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  t0 := GetTickCount64;
  while (S.Received < Want) and (GetTickCount64 - t0 < UInt64(TimeoutMs)) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
  Result := S.Received >= Want;
end;

procedure TFormCold.DoRun;
var
  gw: TMqttClient;
  gwSink, monSink: TSink;
  pub: TMqttClient;
  pubSink: TSink;
  mon: TMqttClient;
  i, r, N, RoundSent, WantAll, BaseDropped, DeltaDropped: Integer;
  GwID: string;
  Ok: Boolean;
begin
  if not FRunning then
  begin
    Log('scenario skipped: broker not running');
    Exit;
  end;
  N := ParamInt(4);
  if N < 1 then
    N := 1;
  if N > 8 then
    N := 8;
  FNodeCount := N;
  ClearSteps;
  FReceived := 0;
  FReplayed := 0;
  FDropped := 0;
  Stat(0, '0');
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '-');
  Log(Format('scenario start: nodes=%d version=%s qos1=%s',
    [N, cbProto.Text, BoolToStr(chkPersist.Checked, True)]));

  gwSink := TSink.Create;
  pubSink := TSink.Create;
  monSink := TSink.Create;
  gw := nil;
  pub := nil;
  try
    { ---- step 1: everything online ---------------------------------- }
    GwID := 'cold-gw-1';
    gw := NewClient(GwID, False, gwSink);
    Ok := ConnectWait(gw, gwSink, 3000);
    if Ok then
    begin
      gw.Subscribe('cold/+/temp', mqAtLeastOnce);
      Pump(120);
    end;
    pub := NewClient('cold-node-bus', True, pubSink);
    Ok := Ok and ConnectWait(pub, pubSink, 3000);
    if not Ok then
    begin
      Step(1, 'FAIL', 'client connect failed');
      Exit;
    end;

    RoundSent := 0;
    for r := 1 to 10 do
      for i := 1 to N do
      begin
        pub.PublishText(Format(CTempTopic, [Format('F%d', [i])]),
          Format('-20.%d', [r]), mqAtLeastOnce, False);
        Inc(RoundSent);
      end;
    WantAll := RoundSent;
    WaitCount(gwSink, WantAll, 5000);
    FReceived := gwSink.Received;
    Stat(0, IntToStr(FReceived));
    if gwSink.Received = WantAll then
      Step(1, 'PASS', Format('%d/%d samples in %.1f s',
        [gwSink.Received, WantAll, MilliSecondsBetween(FStartTick, Now) / 1000]))
    else
      Step(1, 'FAIL', Format('%d/%d samples', [gwSink.Received, WantAll]));

    { ---- step 2: gateway link drops, broker queues, reconnect drains - }
    FSessionKept := False;
    gw.Disconnect;
    FreeAndNil(gw);
    Pump(250);
    if FBroker.HasSession(Utf8ToMqttText(GwID)) then
    begin
      FSessionKept := True;
      Log('session kept for ' + GwID);
    end
    else
      Log('session NOT kept for ' + GwID);

    RoundSent := 0;
    for r := 1 to 5 do
      for i := 1 to N do
      begin
        pub.PublishText(Format(CTempTopic, [Format('F%d', [i])]),
          Format('-19.%d', [r]), mqAtLeastOnce, False);
        Inc(RoundSent);
      end;
    Pump(400);
    Log(Format('offline queue: broker pending=%d in=%d out=%d dropped=%d',
      [FBroker.SessionPending(Utf8ToMqttText(GwID)), FBroker.MessagesIn,
       FBroker.MessagesOut, FBroker.MessagesDropped]));

    gwSink.Reset;
    gw := NewClient(GwID, False, gwSink);
    Ok := ConnectWait(gw, gwSink, 3000);
    if Ok then
      Ok := WaitCount(gwSink, RoundSent, 4000);
    FReplayed := gwSink.Received;
    Stat(1, IntToStr(FReplayed));
    if FSessionKept then
      Stat(3, '是')
    else
      Stat(3, '否');
    if Ok and (gwSink.Received = RoundSent) then
      Step(2, 'PASS', Format('replayed %d/%d after reconnect',
        [gwSink.Received, RoundSent]))
    else
      Step(2, 'FAIL', Format('replayed %d/%d', [gwSink.Received, RoundSent]));

    { ---- step 3: retained alarm seen by a late monitor ---------------- }
    pubSink.Reset;
    pub.PublishText(Format(CAlarmTopic, ['F1']), 'ALARM HIGH -15.2C',
      mqAtLeastOnce, True);
    Pump(250);
    monSink.Reset;
    mon := NewClient('cold-monitor-late', True, monSink);
    try
      Ok := ConnectWait(mon, monSink, 3000);
      if Ok then
      begin
        mon.Subscribe(Format(CAlarmTopic, ['F1']), mqAtLeastOnce);
        Ok := WaitCount(monSink, 1, 3000);
      end;
      if Ok and SameText(monSink.LastText, 'ALARM HIGH -15.2C') and monSink.LastRetain then
        Step(3, 'PASS', 'retained alarm delivered on first subscribe')
      else
        Step(3, 'FAIL', Format('alarm=%s retain=%s',
          [monSink.LastText, BoolToStr(monSink.LastRetain, True)]));
    finally
      mon.Disconnect;
      mon.Free;
    end;

    { ---- step 4: the same outage over QoS0 loses samples -------------- }
    gw.Disconnect;
    FreeAndNil(gw);
    Pump(250);
    BaseDropped := FBroker.MessagesDropped;
    RoundSent := 0;
    for r := 1 to 5 do
      for i := 1 to N do
      begin
        pub.PublishText(Format(CTempTopic, [Format('F%d', [i])]),
          Format('-18.%d', [r]), mqAtMostOnce, False);
        Inc(RoundSent);
      end;
    Pump(500);
    DeltaDropped := Integer(FBroker.MessagesDropped) - BaseDropped;
    FDropped := DeltaDropped;
    Stat(2, IntToStr(FDropped));
    if DeltaDropped = RoundSent then
      Step(4, 'PASS', Format('%d/%d qos0 samples dropped while offline',
        [DeltaDropped, RoundSent]))
    else
      Step(4, 'FAIL', Format('dropped %d of %d', [DeltaDropped, RoundSent]));
  finally
    if gw <> nil then
    begin
      gw.Disconnect;
      gw.Free;
    end;
    if pub <> nil then
    begin
      pub.Disconnect;
      pub.Free;
    end;
    gwSink.Free;
    pubSink.Free;
    monSink.Free;
  end;
  Log(Format('scenario done: received=%d replayed=%d dropped=%d session=%s',
    [FReceived, FReplayed, FDropped, BoolToStr(FSessionKept, True)]));
end;

{ The verdict column reads as a badge (centred), the other two as left aligned
  text. Everything is clipped with an end ellipsis so a long evidence string can
  never bleed into the neighbouring column. }
procedure TFormCold.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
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

{ Clicks run (5.0 then 3.1.1), reset, stop and start, and records the verdicts
  the grid shows. Nothing here calls the scenario code directly. }
procedure TFormCold.RunClickPass(const FileName: string);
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

  function StepsPass: Boolean;
  var
    rr: Integer;
  begin
    Result := True;
    for rr := 1 to grid.RowCount - 1 do
      if grid.Cells[1, rr] <> 'PASS' then
        Exit(False);
  end;

  function StepsCleared: Boolean;
  var
    rr: Integer;
  begin
    Result := True;
    for rr := 1 to grid.RowCount - 1 do
      if grid.Cells[1, rr] <> '-' then
        Exit(False);
  end;

  function Verdicts: string;
  var
    rr: Integer;
  begin
    Result := '';
    for rr := 1 to grid.RowCount - 1 do
      Result := Result + grid.Cells[1, rr] + ' ';
    Result := Trim(Result);
  end;

begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('=== ' + ExeBaseName + ' / button pass ===');
    SL.Add(Format('wiring: run=%s reset=%s start=%s stop=%s',
      [BoolToStr(btnRun.Enabled, True), BoolToStr(btnReset.Enabled, True),
       BoolToStr(btnStart.Enabled, True), BoolToStr(btnStop.Enabled, True)]));

    btnRun.Click;
    Pump(200);
    Check('run button passes the four steps on MQTT 5.0', Verdicts, StepsPass);

    cbProto.ItemIndex := 1;
    btnRun.Click;
    Pump(200);
    Check('run button passes the four steps on MQTT 3.1.1', Verdicts, StepsPass);
    cbProto.ItemIndex := 2;

    btnReset.Click;
    Pump(150);
    Check('reset button clears the verdicts', Verdicts, StepsCleared);

    btnStop.Click;
    Pump(250);
    Check('stop button stops the broker',
      Format('state="%s" start=%s', [lblState.Caption,
        BoolToStr(btnStart.Enabled, True)]),
      (not FRunning) and btnStart.Enabled);

    btnStart.Click;
    Pump(500);
    Check('start button restarts the broker',
      Format('state="%s" stop=%s', [lblState.Caption,
        BoolToStr(btnStop.Enabled, True)]),
      FRunning and btnStop.Enabled);

    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormCold.TimerTick(Sender: TObject);
begin
  if FClosing then
    Exit;

  if (not FClickDone) and (FClickPath <> '') and
     (MilliSecondsBetween(FStartTick, Now) >= 900) then
  begin
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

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
      Log('shot mode: running the scenario, the picture follows on the next tick');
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

procedure TFormCold.Snapshot(const FileName: string);
begin
  SnapshotForm(Self, FileName);
end;

{ Writes <exe>_run.log: counters, the four steps and the log pane. }
procedure TFormCold.SaveArtifacts;
var
  SL: TStringList;
  r: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add('exe        : ' + ExeBaseName);
    SL.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    SL.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    SL.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    { Panel bounds: the unattended pass proves the bands tile the client area. }
    SL.Add(Format('layout     : head %d..%d  stats %d..%d  body %d..%d  bottom %d..%d',
      [pnlHead.Top, pnlHead.Top + pnlHead.Height,
       pnlStats.Top, pnlStats.Top + pnlStats.Height,
       pnlBody.Top, pnlBody.Top + pnlBody.Height,
       pnlBottom.Top, pnlBottom.Top + pnlBottom.Height]));
    { Card geometry: the unattended pass proves the two right-hand cards tile the
      column without overlapping and that the four rows stay inside the table. }
    SL.Add(Format('cards      : left %dx%d memo %dx%d  grid %dx%d row=%d cols=%d/%d/%d',
      [pnlLeft.Width, pnlLeft.Height, mmoScene.Width, mmoScene.Height,
       grid.Width, grid.Height, grid.DefaultRowHeight,
       grid.ColWidths[0], grid.ColWidths[1], grid.ColWidths[2]]));
    SL.Add(Format('logcard    : top=%d height=%d  memo %dx%d',
      [pnlLog.Top, pnlLog.Height, mmoLog.Width, mmoLog.Height]));
    if FRunning then
      SL.Add(Format('broker     : 127.0.0.1:%d', [FPort]))
    else
      SL.Add('broker     : stopped');
    SL.Add(Format('counters   : nodes=%d received=%d replayed=%d dropped=%d session=%s',
      [FNodeCount, FReceived, FReplayed, FDropped, BoolToStr(FSessionKept, True)]));
    SL.Add('--- four steps ---');
    for r := 0 to grid.RowCount - 1 do
      SL.Add(Format('  [%s] %s  %s', [grid.Cells[0, r], grid.Cells[1, r],
        grid.Cells[2, r]]));
    SL.Add('--- log ---');
    SL.AddStrings(mmoLog.Lines);
    SaveTextFile(SL, ExeSideFile('_run.log'));
  finally
    SL.Free;
  end;
end;

procedure TFormCold.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FClosing then
    Exit;
  SaveArtifacts;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
end;

procedure TFormCold.RunSelfTest(const FileName: string);
var
  SL: TStringList;
  r, v, Pass, Fail: Integer;
begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    { Progressive evidence: each version's block is flushed as soon as it is
      known, so a hang in the next version still leaves the first one on disk. }
    for v := 2 downto 1 do
    begin
      cbProto.ItemIndex := v;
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
      for r := 1 to grid.RowCount - 1 do
      begin
        SL.Add(Format('[%s] %s  %s',
          [grid.Cells[0, r], grid.Cells[1, r], grid.Cells[2, r]]));
        if grid.Cells[1, r] = 'PASS' then
          Inc(Pass)
        else if grid.Cells[1, r] = 'FAIL' then
          Inc(Fail);
      end;
      SL.Add('');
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
