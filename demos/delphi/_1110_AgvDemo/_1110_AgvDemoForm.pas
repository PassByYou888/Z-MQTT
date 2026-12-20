unit _1110_AgvDemoForm;

{ Demo 1110 - warehouse AGV dispatch bench (VCL, .dfm based).

  Why this scenario exists
  ------------------------
  A warehouse control system (WMS) drives dozens of AGVs over WiFi. Three things
  go wrong in the field and all three are transport problems, not robot
  problems:
    * the WMS cannot subscribe to every cart individually, it needs one filter;
    * a cart loses WiFi behind a rack, and nobody notices, so its task is stuck
      forever;
    * a "move pallet" command is delivered twice by a retry and the cart moves
      the same pallet twice.

  MQTT answers them with a single wildcard subscription (agv/+/state), a last
  will message so a dead cart announces itself, and QoS2 for commands, which the
  broker delivers exactly once per publish; the business order id then makes the
  handler idempotent across duplicates from the upper layer.

  The bench proves it against a real embedded broker and real clients:
    step 1  each cart publishes state, WMS sees the whole fleet on one filter
    step 2  a cart drops its socket without DISCONNECT, the will carries
            "offline" (retained) to the WMS within one poll
    step 3  the same pick command is published twice, the cart executes it once
    step 4  during a 1.5 s WMS outage QoS0 state is lost while the QoS1 job
            completion is replayed after reconnect

  Everything is English inside the program (log, self-test file); the form
  captions stay Chinese because the window is for a human operator. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Winapi.Windows, Winapi.Messages,
  System.SysUtils, System.Classes, System.StrUtils, System.DateUtils, System.IOUtils,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls,
  Vcl.ExtCtrls, Vcl.Grids, Vcl.Imaging.pngimage,
  Z.MQTT.Types, Z.MQTT.Client, Z.MQTT.Broker;

type
  { The cart has to de-duplicate by business order id, so the sink forwards the
    payload text; counting deliveries alone cannot tell a retry from a new job. }
  TTextNotify = procedure(const Text: string) of object;

  { Collects callbacks from one client so the scenario can wait on flags
    instead of sleeping for a guessed amount of time. }
  TSink = class
  public
    Connected: Boolean;
    Received: Integer;
    LastText: string;
    LastRetain: Boolean;
    LastError: string;
    OnText: TTextNotify;
    procedure Conn(Sender: TObject);
    procedure Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
    procedure Err(Sender: TObject; const Text: string);
    procedure Reset;
  end;

  TFormAgv = class(TForm)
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
    procedure FormCreate(Sender: TObject);
    destructor Destroy; override;
    procedure FormShow(Sender: TObject);
    procedure DoResize(Sender: TObject);
    procedure BtnRunClick(Sender: TObject);
    procedure BtnResetClick(Sender: TObject);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure GridDrawCell(Sender: TObject; ACol, ARow: Integer; Rect: TRect;
      State: TGridDrawState);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
  private
    FBroker: TMqttBroker;
    FPort: Word;
    FRunning: Boolean;
    FClosing: Boolean;
    FTimer: TTimer;
    FShotPath: string;
    FSelfPath: string;
    FShotDone: Boolean;
    FAutoRan: Boolean;
    FBusy: Boolean;
    /// -click:<file> presses run, reset, stop and start, so the wiring is proven
    /// on the same path a visitor takes instead of the internals behind it.
    FClickPath: string;
    FClickDone: Boolean;
    FShotW: Integer;
    FShotH: Integer;
    FStartTick: TDateTime;
    FNodeCount: Integer;
    FReceived: Integer;
    FReplayed: Integer;
    FDropped: Integer;
    FAlerts: Integer;
    FExecuted: Integer;
    FOrders: TStringList;
    FSessionKept: Boolean;
    procedure RunClickPass(const FileName: string);
    procedure StartBroker;
    procedure StopBroker;
    procedure Log(const Text: string);
    procedure Stat(Index: Integer; const Value: string);
    procedure UpdateState;
    procedure Step(Row: Integer; const Verdict, Detail: string);
    procedure ClearSteps;
    procedure DoRun;
    procedure OnCmd(const Text: string);
    function Proto: TMqttVersion;
    function ParamInt(Fallback: Integer): Integer;
    function NewClient(const AID: string; Clean: Boolean; Sink: TSink): TMqttClient;
    function ConnectWait(C: TMqttClient; Sink: TSink; TimeoutMs: Integer): Boolean;
    procedure Pump(Ms: Integer);
    function WaitFor(var Flag: Boolean; TimeoutMs: Integer): Boolean;
    function WaitCount(S: TSink; Want, TimeoutMs: Integer): Boolean;
    procedure TimerTick(Sender: TObject);
    procedure Snapshot(const FileName: string);
    procedure SaveArtifacts;
    procedure ParseParams;
    procedure RunSelfTest(const FileName: string);
  end;

var
  FormAgv: TFormAgv;

implementation

{$R *.dfm}

const
  CMaxLog = 400;
  { One filter for the whole fleet, one command topic per cart. Keeping the cart
    id as a topic level is what lets the WMS scale without re-subscribing. }
  CStateTopic = 'agv/%s/state';
  CCmdTopic = 'agv/%s/cmd';
  CJobDoneTopic = 'agv/%s/job';

{ TSink }

procedure TSink.Conn(Sender: TObject);
begin
  Connected := True;
end;

procedure TSink.Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
  const QoS: TMqttQoS; const Retain: Boolean);
begin
  Inc(Received);
  LastText := TEncoding.UTF8.GetString(Payload);
  LastRetain := Retain;
  if Assigned(OnText) then
    OnText(LastText);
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

{ TFormAgv }

procedure TFormAgv.ParseParams;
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
      FShotPath := ChangeFileExt(ParamStr(0), '') + '_screen.png'
    else if StartsText('-selftest:', P) then
      FSelfPath := Copy(P, Length('-selftest:') + 1, MaxInt)
    else if SameText(P, '-selftest') then
      FSelfPath := ChangeFileExt(ParamStr(0), '') + '_selftest.txt'
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := ChangeFileExt(ParamStr(0), '') + '_click.txt'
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

procedure TFormAgv.FormCreate(Sender: TObject);
begin
  ParseParams;
  cbProto.Items.Clear;
  cbProto.Items.Add('MQTT 3.1');
  cbProto.Items.Add('MQTT 3.1.1');
  cbProto.Items.Add('MQTT 5.0');
  cbProto.ItemIndex := 2;
  if (FShotW > 200) and (FShotH > 150) then
  begin
    // The designer floor is the smallest window this layout is built for. The
    // stat strip and the operator card carry fixed geometry, so a smaller -size
    // request is clamped instead of silently clipping them.
    if FShotW < ClientWidth then
      FShotW := ClientWidth;
    if FShotH < ClientHeight then
      FShotH := ClientHeight;
    ClientWidth := FShotW;
    ClientHeight := FShotH;
  end;
  grid.Cells[0, 0] := '步骤';
  grid.Cells[1, 0] := '结果';
  grid.Cells[2, 0] := '依据';
  grid.Cells[0, 1] := '1 单过滤器调度车队';
  grid.Cells[0, 2] := '2 遗嘱消息';
  grid.Cells[0, 3] := '3 QoS2 指令恰一次';
  grid.Cells[0, 4] := '4 QoS0 与 QoS1 工单';
  FOrders := TStringList.Create;
  ClearSteps;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 250;
  FTimer.OnTimer := TimerTick;
  FStartTick := Now;
  StartBroker;
  DoResize(nil);
end;

destructor TFormAgv.Destroy;
begin
  FClosing := True;
  StopBroker;
  FreeAndNil(FOrders);
  inherited Destroy;
end;

procedure TFormAgv.FormShow(Sender: TObject);
begin
  if not FSelfPath.IsEmpty then
  begin
    RunSelfTest(FSelfPath);
    Exit;
  end;
  Log('demo ready: broker port ' + IntToStr(FPort));
end;

procedure TFormAgv.DoResize(Sender: TObject);
begin
  if (pnlLeft = nil) or (pnlBody = nil) then
    Exit;
  // The left card and the right stack both follow the body height; anchors
  // alone cannot do it because the cards are positioned, not aligned.
  pnlLeft.Height := pnlBody.ClientHeight - 16;
  pnlRight.Height := pnlBody.ClientHeight - 16;
  pnlRight.Width := pnlBody.ClientWidth - pnlLeft.Width - 38;
  // The table takes the upper part, the log the rest. Fixed pixel heights
  // starved the log to two visible lines on a 1024x680 window.
  pnlGrid.Height := pnlRight.ClientHeight * 50 div 100;
  pnlGrid.Width := pnlRight.ClientWidth;
  pnlLog.Width := pnlRight.ClientWidth;
  pnlLog.Height := pnlRight.ClientHeight - pnlGrid.Height - 10;
  grid.Width := pnlGrid.ClientWidth - 28;
  grid.Height := pnlGrid.ClientHeight - 52;
  // Proportional columns: a 120 px default clipped "1 online sampling".
  grid.ColWidths[0] := Round((grid.Width - 8) * 0.40);
  grid.ColWidths[1] := Round((grid.Width - 8) * 0.16);
  grid.ColWidths[2] := grid.Width - 8 - grid.ColWidths[0] - grid.ColWidths[1];
  // Row height follows the card so all five rows stay visible at 1024x680;
  // a fixed 44 px row pushed the last step below the viewport.
  grid.DefaultRowHeight := (grid.Height - 10) div grid.RowCount;
  if grid.DefaultRowHeight > 46 then
    grid.DefaultRowHeight := 46;
  if grid.DefaultRowHeight < 32 then
    grid.DefaultRowHeight := 32;
  mmoLog.Width := pnlLog.ClientWidth - 28;
  mmoLog.Height := pnlLog.ClientHeight - 46;
  // Left card: the hint, the count box and its caption stay glued to the bottom
  // and the scene memo takes whatever is left, so the whole brief is readable
  // instead of scrolling on a taller window.
  lblHint.Height := 66;
  lblHint.Top := pnlLeft.ClientHeight - lblHint.Height - 12;
  edParam.Top := lblHint.Top - 6 - edParam.Height;
  chkPersist.Top := edParam.Top + (edParam.Height - chkPersist.Height) div 2;
  lblParam.Top := edParam.Top - lblParam.Height - 2;
  mmoScene.Height := lblParam.Top - 8 - mmoScene.Top;
  if mmoScene.Height < 120 then
    mmoScene.Height := 120;
end;

procedure TFormAgv.BtnRunClick(Sender: TObject);
begin
  DoRun;
end;

procedure TFormAgv.BtnResetClick(Sender: TObject);
begin
  ClearSteps;
  FReceived := 0;
  FReplayed := 0;
  FDropped := 0;
  FAlerts := 0;
  FExecuted := 0;
  FOrders.Clear;
  FSessionKept := False;
  Stat(0, '0');
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '-');
  Log('reset: counters cleared');
end;

procedure TFormAgv.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TFormAgv.BtnStopClick(Sender: TObject);
begin
  StopBroker;
end;

procedure TFormAgv.StartBroker;
var
  Err: string;
begin
  if FRunning then
    Exit;
  FBroker := TMqttBroker.Create;
  if not FBroker.Start('127.0.0.1', 1883, Err) then
  begin
    // 1883 may be occupied; the broker then picks an ephemeral port, which is
    // fine for a self-contained demo.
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

procedure TFormAgv.StopBroker;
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

procedure TFormAgv.UpdateState;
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

procedure TFormAgv.Log(const Text: string);
begin
  if (mmoLog = nil) or FClosing then
    Exit;
  mmoLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text);
  while mmoLog.Lines.Count > CMaxLog do
    mmoLog.Lines.Delete(0);
  // Unattended runs must leave a trace even if the process is later killed, so
  // every line is flushed to <exe>_trace.log while -selftest or -shot is active.
  // The name stays next to the exe and carries the exe prefix, so a copy of the
  // pair runs anywhere.
  if not(FSelfPath.IsEmpty and FShotPath.IsEmpty) then
  try
    TFile.AppendAllText(ChangeFileExt(ParamStr(0), '') + '_trace.log',
      FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text + sLineBreak, TEncoding.UTF8);
  except
  end;
end;

procedure TFormAgv.Stat(Index: Integer; const Value: string);
begin
  case Index of
    0: lblV1.Caption := Value;
    1: lblV2.Caption := Value;
    2: lblV3.Caption := Value;
    3: lblV4.Caption := Value;
  end;
end;

procedure TFormAgv.Step(Row: Integer; const Verdict, Detail: string);
begin
  grid.Cells[1, Row] := Verdict;
  grid.Cells[2, Row] := Detail;
  if Verdict = 'PASS' then
    Log(Format('step %d: PASS - %s', [Row, Detail]))
  else
    Log(Format('step %d: %s - %s', [Row, Verdict, Detail]));
end;

procedure TFormAgv.ClearSteps;
var
  i: Integer;
begin
  for i := 1 to grid.RowCount - 1 do
  begin
    grid.Cells[1, i] := '-';
    grid.Cells[2, i] := '';
  end;
end;

function TFormAgv.Proto: TMqttVersion;
begin
  case cbProto.ItemIndex of
    0: Result := mvMqtt31;
    1: Result := mvMqtt311;
  else
    Result := mvMqtt5;
  end;
end;

function TFormAgv.ParamInt(Fallback: Integer): Integer;
begin
  Result := StrToIntDef(Trim(edParam.Text), Fallback);
end;

function TFormAgv.NewClient(const AID: string; Clean: Boolean;
  Sink: TSink): TMqttClient;
begin
  Result := TMqttClient.Create;
  Result.Options.ClientID := AID;
  Result.Options.Version := Proto;
  Result.Options.CleanStart := Clean;
  Result.Options.KeepAlive := 30;
  // 5.0 keeps a session only when the expiry interval is non-zero; 3.1.x has
  // no such property and relies on CleanSession alone.
  if (not Clean) and (Proto = mvMqtt5) then
    Result.Options.SessionExpiryInterval := 3600;
  if Sink <> nil then
  begin
    Result.OnConnected := Sink.Conn;
    Result.OnMessage := Sink.Msg;
    Result.OnError := Sink.Err;
  end;
end;

function TFormAgv.ConnectWait(C: TMqttClient; Sink: TSink;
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

procedure TFormAgv.Pump(Ms: Integer);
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

function TFormAgv.WaitFor(var Flag: Boolean; TimeoutMs: Integer): Boolean;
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

function TFormAgv.WaitCount(S: TSink; Want, TimeoutMs: Integer): Boolean;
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

procedure TFormAgv.OnCmd(const Text: string);
begin
  // Exactly-once is a transport promise per publish. The upper layer may still
  // publish the same order twice, so the handler keys on the business id.
  if FOrders.IndexOf(Text) >= 0 then
    Exit;
  FOrders.Add(Text);
  Inc(FExecuted);
end;

procedure TFormAgv.DoRun;
var
  wms, cart1, cart2, fleet, late: TMqttClient;
  wmsSink, c1Sink, c2Sink, fleetSink, lateSink: TSink;
  LiveAlert, RetainedAlert: Boolean;
  i, N, DeltaDropped, BaseDropped: Integer;
  Ok: Boolean;
  CmdPayload: string;
begin
  if not FRunning then
  begin
    Log('scenario skipped: broker not running');
    Exit;
  end;
  N := ParamInt(3);
  if N < 2 then
    N := 2;
  if N > 6 then
    N := 6;
  FNodeCount := N;
  ClearSteps;
  FOrders.Clear;
  FReceived := 0;
  FReplayed := 0;
  FDropped := 0;
  FAlerts := 0;
  FExecuted := 0;
  Stat(0, '0');
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '-');
  Log(Format('scenario start: carts=%d version=%s', [N, cbProto.Text]));

  wmsSink := TSink.Create;
  c1Sink := TSink.Create;
  c2Sink := TSink.Create;
  fleetSink := TSink.Create;
  lateSink := TSink.Create;
  late := nil;
  wms := nil;
  cart1 := nil;
  cart2 := nil;
  fleet := nil;
  try
    // ---- step 1: one wildcard filter for the whole fleet ---------------
    wms := NewClient('agv-wms', False, wmsSink);
    Ok := ConnectWait(wms, wmsSink, 3000);
    if Ok then
    begin
      wms.Subscribe('agv/+/state', mqAtLeastOnce);
      wms.Subscribe('agv/+/job', mqAtLeastOnce);
      Pump(150);
    end;
    fleet := NewClient('agv-fleet-bus', True, fleetSink);
    Ok := Ok and ConnectWait(fleet, fleetSink, 3000);
    if not Ok then
    begin
      Step(1, 'FAIL', 'client connect failed');
      Exit;
    end;
    for i := 1 to N do
      fleet.PublishText(Format(CStateTopic, [Format('AGV-%d', [i])]), 'online',
        mqAtLeastOnce, False);
    WaitCount(wmsSink, N, 5000);
    FReceived := wmsSink.Received;
    Stat(0, IntToStr(FReceived));
    if wmsSink.Received = N then
      Step(1, 'PASS', Format('%d/%d carts on one filter', [FReceived, N]))
    else
      Step(1, 'FAIL', Format('%d/%d carts', [FReceived, N]));

    // ---- step 2: a cart dies on the floor, the will announces it -------
    cart2 := NewClient('AGV-2', True, c2Sink);
    // The will travels inside CONNECT, so it must be set before connecting.
    cart2.Options.Will.Topic := Format(CStateTopic, ['AGV-2']);
    cart2.Options.Will.Payload := TEncoding.UTF8.GetBytes('offline');
    cart2.Options.Will.QoS := mqAtLeastOnce;
    cart2.Options.Will.Retain := chkPersist.Checked;
    if not ConnectWait(cart2, c2Sink, 3000) then
      Step(2, 'FAIL', 'cart AGV-2 connect failed')
    else
    begin
      cart2.PublishText(Format(CStateTopic, ['AGV-2']), 'online', mqAtLeastOnce, False);
      Pump(200);
      wmsSink.Reset;
      // No DISCONNECT on purpose: a dead radio, not a clean shutdown.
      cart2.AbortConnection;
      FreeAndNil(cart2);
      WaitCount(wmsSink, 1, 4000);
      Log(Format('after will: retained=%d in=%d out=%d',
        [FBroker.RetainedCount, FBroker.MessagesIn, FBroker.MessagesOut]));
      LiveAlert := (wmsSink.Received >= 1) and SameText(wmsSink.LastText, 'offline');
      // A subscriber that was already listening gets the will with retain=false,
      // exactly like any other publish; the retained copy is what a subscriber
      // arriving later sees, and only that one carries retain=true. Both halves
      // are checked, otherwise the test would pass on the live copy alone.
      lateSink.Reset;
      late := NewClient('agv-shift-lead', True, lateSink);
      RetainedAlert := False;
      Ok := ConnectWait(late, lateSink, 3000);
      Log(Format('late monitor connect=%s err=%s', [BoolToStr(Ok, True), late.LastError]));
      if Ok then
      begin
        late.Subscribe(Format(CStateTopic, ['AGV-2']), mqAtLeastOnce);
        Ok := WaitCount(lateSink, 1, 3000);
        // Ok is part of the evidence: a timeout here would explain a FAIL that
        // came from a slow broker rather than from a missing retained copy.
        Log(Format('late monitor wait=%s received=%d last=%s retain=%s',
          [BoolToStr(Ok, True), lateSink.Received, lateSink.LastText,
           BoolToStr(lateSink.LastRetain, True)]));
        RetainedAlert := (lateSink.Received >= 1) and
          SameText(lateSink.LastText, 'offline') and
          (lateSink.LastRetain = chkPersist.Checked);
        late.Disconnect;
      end;
      FreeAndNil(late);
      // The retained slot lives as long as the broker, and the self-test runs
      // the same broker twice; an empty retained publish clears it so the next
      // round starts with an empty retained store instead of inheriting an
      // "offline" alarm and inflating the fleet counter.
      wms.PublishText(Format(CStateTopic, ['AGV-2']), '', mqAtLeastOnce, True);
      Pump(160);
      Log(Format('retained cleared: retained=%d', [FBroker.RetainedCount]));
      if LiveAlert and RetainedAlert then
      begin
        Inc(FAlerts);
        Step(2, 'PASS', 'live offline plus retained copy for late joiners');
      end
      else
        Step(2, 'FAIL', Format('live=%s retained=%s last=%s',
          [BoolToStr(LiveAlert, True), BoolToStr(RetainedAlert, True),
           lateSink.LastText]));
    end;
    Stat(1, IntToStr(FAlerts));

    // ---- step 3: QoS2 command plus a business order id -----------------
    cart1 := NewClient('AGV-1', True, c1Sink);
    c1Sink.OnText := OnCmd;
    Ok := ConnectWait(cart1, c1Sink, 3000);
    if Ok then
    begin
      cart1.Subscribe(Format(CCmdTopic, ['AGV-1']), mqExactlyOnce);
      Pump(150);
      CmdPayload := 'order=PK-9001;from=A1;to=C7';
      // The upper layer retries, so the same order is published twice.
      wms.PublishText(Format(CCmdTopic, ['AGV-1']), CmdPayload, mqExactlyOnce, False);
      Pump(220);
      wms.PublishText(Format(CCmdTopic, ['AGV-1']), CmdPayload, mqExactlyOnce, False);
      WaitCount(c1Sink, 2, 4000);
      Pump(200);
      if (c1Sink.Received = 2) and (FExecuted = 1) then
        Step(3, 'PASS', Format('%d deliveries, %d execution',
          [c1Sink.Received, FExecuted]))
      else
        Step(3, 'FAIL', Format('%d deliveries, %d executions',
          [c1Sink.Received, FExecuted]));
    end
    else
      Step(3, 'FAIL', 'cart AGV-1 connect failed');
    Stat(2, IntToStr(FExecuted));

    // ---- step 4: WMS outage, QoS0 state lost, QoS1 job replayed --------
    wms.Disconnect;
    FreeAndNil(wms);
    Pump(250);
    BaseDropped := FBroker.MessagesDropped;
    for i := 1 to 5 do
      cart1.PublishText(Format(CStateTopic, ['AGV-1']), Format('x=%d;y=0', [i]),
        mqAtMostOnce, False);
    cart1.PublishText(Format(CJobDoneTopic, ['AGV-1']), 'job PK-9001 done',
      mqAtLeastOnce, False);
    Pump(500);
    DeltaDropped := FBroker.MessagesDropped - BaseDropped;
    FDropped := DeltaDropped;
    wmsSink.Reset;
    wms := NewClient('agv-wms', False, wmsSink);
    Ok := ConnectWait(wms, wmsSink, 3000);
    if Ok then
      Ok := WaitCount(wmsSink, 1, 4000);
    if Ok and (DeltaDropped = 5) and SameText(wmsSink.LastText, 'job PK-9001 done') then
      Step(4, 'PASS', Format('qos0 dropped %d, qos1 job replayed', [DeltaDropped]))
    else
      Step(4, 'FAIL', Format('dropped %d, replayed %d',
        [DeltaDropped, wmsSink.Received]));
    Stat(3, IntToStr(wmsSink.Received));
  finally
    if wms <> nil then begin wms.Disconnect; wms.Free; end;
    if cart1 <> nil then begin cart1.Disconnect; cart1.Free; end;
    if cart2 <> nil then begin cart2.Disconnect; cart2.Free; end;
    if fleet <> nil then begin fleet.Disconnect; fleet.Free; end;
    if late <> nil then begin late.Disconnect; late.Free; end;
    wmsSink.Free;
    c1Sink.Free;
    c2Sink.Free;
    fleetSink.Free;
    lateSink.Free;
  end;
  Log(Format('scenario done: fleet=%d alerts=%d executed=%d dropped=%d',
    [FReceived, FAlerts, FExecuted, FDropped]));
end;
procedure TFormAgv.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
  Rect: TRect; State: TGridDrawState);
var
  Txt: string;
  R: TRect;
  Flags: Cardinal;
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
  if Txt <> '' then
  begin
    // Clip to the cell: a single-line draw of a long evidence string used to
    // bleed into the neighbouring column when the window was narrow.
    IntersectClipRect(grid.Canvas.Handle,
      Rect.Left, Rect.Top, Rect.Right, Rect.Bottom);
    try
      R := Rect;
      InflateRect(R, -8, 0);
      // The verdict column reads as a badge, the other two as text.
      if ACol = 1 then
        Flags := DT_CENTER
      else
        Flags := DT_LEFT;
      DrawText(grid.Canvas.Handle, PChar(Txt), Length(Txt), R,
        Flags or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS);
    finally
      SelectClipRgn(grid.Canvas.Handle, 0);
    end;
  end;
end;

{ Clicks run (5.0 then 3.1.1), reset, stop and start, and records the verdicts
  the grid shows. Nothing here calls the scenario code directly. }
procedure TFormAgv.RunClickPass(const FileName: string);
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
    SL.Add('=== ' + ChangeFileExt(ExtractFileName(ParamStr(0)), '') +
      ' / button pass ===');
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
    SL.SaveToFile(FileName, TEncoding.UTF8);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormAgv.TimerTick(Sender: TObject);
begin
  if FClosing then
    Exit;

  if (not FClickDone) and (not FClickPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 900) then
  begin
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

  // Two-stage shot: the first tick runs the scenario (the window is already on
  // screen, so the controls exist), the next tick paints, saves and closes.
  if FBusy or FShotPath.IsEmpty then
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

/// Writes <exe>_run.log: counters, the four steps and the log pane.
procedure TFormAgv.SaveArtifacts;
var
  SL: TStringList;
  r: Integer;
begin
  SL := TStringList.Create;
  try
    SL.Add('exe        : ' + ParamStr(0));
    SL.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    SL.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    SL.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    SL.Add('broker     : ' + IfThen(FRunning, Format('127.0.0.1:%d', [FPort]),
      'stopped'));
    SL.Add(Format('counters   : alerts=%d executed=%d received=%d dropped=%d session=%s',
      [FAlerts, FExecuted, FReceived, FDropped, BoolToStr(FSessionKept, True)]));
    SL.Add('--- four steps ---');
    for r := 0 to grid.RowCount - 1 do
      SL.Add(Format('  [%s] %s  %s', [grid.Cells[0, r], grid.Cells[1, r],
        grid.Cells[2, r]]));
    SL.Add('--- log ---');
    SL.AddStrings(mmoLog.Lines);
    SL.SaveToFile(ChangeFileExt(ParamStr(0), '') + '_run.log', TEncoding.UTF8);
  finally
    SL.Free;
  end;
end;

procedure TFormAgv.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  if FClosing then
    Exit;
  SaveArtifacts;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
end;

procedure TFormAgv.Snapshot(const FileName: string);
var
  Bmp: TBitmap;
  Png: TPngImage;
begin
  // PaintTo walks the real control tree and needs no window stacking, unlike a
  // screen grab. It only draws once the window has been on screen, which the
  // shot path guarantees by waiting before it captures.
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

procedure TFormAgv.RunSelfTest(const FileName: string);
var
  SL: TStringList;
  r, v, Pass, Fail: Integer;
begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    // Progressive evidence: each version's block is flushed as soon as it is
    // known, so a hang in the next version still leaves the first one on disk.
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
      try
        SL.SaveToFile(FileName, TEncoding.UTF8);
      except
        on E: Exception do
          Log('selftest write failed: ' + E.Message);
      end;
    end;
    SL.Add(Format('passed=%d failed=%d', [Pass, Fail]));
    try
      SL.SaveToFile(FileName, TEncoding.UTF8);
    except
      on E: Exception do
        Log('selftest write failed: ' + E.Message);
    end;
  finally
    SL.Free;
  end;
  Close;
end;

end.
