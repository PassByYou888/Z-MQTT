unit _1112_BuildingDemoForm;

{ Demo 1112 - multi-tenant building energy bench (VCL, .dfm based).

  Why this scenario exists
  ------------------------
  A campus or a shopping mall rents floors to different tenants and runs one
  energy platform for all of them. Three pain points come with that model:

    * the metering data is commercially sensitive: tenant A must never see
      tenant B's consumption, so the topic tree itself has to carry the boundary
      (bldg/<tenant>/...) instead of leaving filtering to the client;
    * the billing tier must scale out: two or more collectors have to share the
      meter stream without billing the same kWh twice, which is exactly what a
      shared subscription gives;
    * the monthly summary is read far more often than it is produced: a manager
      that opens the dashboard at noon must see today's total without waiting
      for the next meter frame, so the summary is retained.

  The bench proves all three against a real embedded broker and real clients:
    step 1  property manager on bldg/# sees every tenant, tenant 1 on bldg/1/#
            sees only its own meters - no cross-tenant leak
    step 2  two collectors share one subscription, every meter frame is billed
            once and the work is split between them
    step 3  the monthly summary is published retained, a manager who joins later
            reads it immediately
    step 4  during an outage QoS0 load frames are lost while QoS1 settlement
            frames are queued and replayed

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
  { Collects callbacks from one client so the scenario can wait on flags
    instead of sleeping for a guessed amount of time. }
  TSink = class
  public
    Connected: Boolean;
    SubAcked: Integer;
    Received: Integer;
    LastText: string;
    LastRetain: Boolean;
    LastError: string;
    procedure Conn(Sender: TObject);
    procedure Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
    procedure SubAck(Sender: TObject; const PacketID: Word; const Codes: TBytes);
    procedure Err(Sender: TObject; const Text: string);
    procedure Reset;
  end;

  TFormBldg = class(TForm)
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
    FBrokerLogOn: Boolean;
    FAutoRan: Boolean;
    FBusy: Boolean;
    /// -click:<file> presses run, reset, stop and start, so the wiring is proven
    /// on the same path a visitor takes instead of the internals behind it.
    FClickPath: string;
    FClickDone: Boolean;
    FShotW: Integer;
    FShotH: Integer;
    FOnlyVer: Integer;
    FStartTick: TDateTime;
    FNodeCount: Integer;
    FReceived: Integer;
    FTenant: Integer;
    FShared: Integer;
    FReplayed: Integer;
    FDropped: Integer;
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
    function Proto: TMqttVersion;
    function ParamInt(Fallback: Integer): Integer;
    function NewClient(const AID: string; Clean: Boolean; Sink: TSink): TMqttClient;
    function ConnectWait(C: TMqttClient; Sink: TSink; TimeoutMs: Integer): Boolean;
    procedure Pump(Ms: Integer);
    function WaitFor(var Flag: Boolean; TimeoutMs: Integer): Boolean;
    function WaitCount(S: TSink; Want, TimeoutMs: Integer): Boolean;
    function WaitSub(S: TSink; TimeoutMs: Integer): Boolean;
    procedure BrokerLog(const Level: TMqttLogLevel; const Text: string);
    procedure TimerTick(Sender: TObject);
    procedure Snapshot(const FileName: string);
    procedure SaveArtifacts;
    procedure ParseParams;
    procedure RunSelfTest(const FileName: string);
  end;

var
  FormBldg: TFormBldg;

implementation

{$R *.dfm}

const
  CMaxLog = 400;
  CMeterTopic = 'bldg/%s/meter';
  CSummaryTopic = 'bldg/%s/summary';
  // Wildcards are the tenancy boundary: the platform sees the campus, a
  // tenant only its own subtree, and the billing pool shares one filter.
  CAllFilter = 'bldg/#';
  CTenantFilter = 'bldg/1/#';
  CSharedFilter = '$share/bill/bldg/+/meter';
  // One meter frame bills this much energy; the platform sums frames into kWh.
  CFrameKwh = 0.25;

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
end;

procedure TSink.SubAck(Sender: TObject; const PacketID: Word; const Codes: TBytes);
begin
  Inc(SubAcked);
end;

procedure TSink.Err(Sender: TObject; const Text: string);
begin
  LastError := Text;
end;

procedure TSink.Reset;
begin
  Connected := False;
  SubAcked := 0;
  Received := 0;
  LastText := '';
  LastRetain := False;
  LastError := '';
end;

{ TFormBldg }

procedure TFormBldg.ParseParams;
var
  P: string;
  i, Sep: Integer;
begin
  FOnlyVer := -1;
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
    else if SameText(P, '-brokerlog') then
      FBrokerLogOn := True
    else if StartsText('-ver:', P) then
      FOnlyVer := StrToIntDef(Copy(P, Length('-ver:') + 1, MaxInt), -1)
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

procedure TFormBldg.FormCreate(Sender: TObject);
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
  grid.Cells[0, 1] := '1 租户隔离';
  grid.Cells[0, 2] := '2 共享计费池';
  grid.Cells[0, 3] := '3 保留汇总';
  grid.Cells[0, 4] := '4 QoS0 与 QoS1';
  ClearSteps;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 250;
  FTimer.OnTimer := TimerTick;
  FStartTick := Now;
  StartBroker;
  if FBroker <> nil then
  begin
    // Diagnostic tap, off by default: it once proved that the shared
    // subscription filter string was wrong. Pass -brokerlog on the command line
    // to get <exe>_broker.log without recompiling.
    if FBrokerLogOn then
    begin
      FBroker.OnLog := BrokerLog;
      FBroker.LogLevel := mllDebug;
      Log('broker log tap enabled: ' + ChangeFileExt(ParamStr(0), '') + '_broker.log');
    end;
  end;
  DoResize(nil);
end;

destructor TFormBldg.Destroy;
begin
  FClosing := True;
  StopBroker;
  inherited Destroy;
end;

procedure TFormBldg.FormShow(Sender: TObject);
begin
  if not FSelfPath.IsEmpty then
  begin
    RunSelfTest(FSelfPath);
    Exit;
  end;
  Log('demo ready: broker port ' + IntToStr(FPort));
end;

procedure TFormBldg.DoResize(Sender: TObject);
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

procedure TFormBldg.BtnRunClick(Sender: TObject);
begin
  DoRun;
end;

procedure TFormBldg.BtnResetClick(Sender: TObject);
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

procedure TFormBldg.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TFormBldg.BtnStopClick(Sender: TObject);
begin
  StopBroker;
end;

procedure TFormBldg.StartBroker;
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

procedure TFormBldg.StopBroker;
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

procedure TFormBldg.UpdateState;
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

procedure TFormBldg.Log(const Text: string);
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

procedure TFormBldg.Stat(Index: Integer; const Value: string);
begin
  case Index of
    0: lblV1.Caption := Value;
    1: lblV2.Caption := Value;
    2: lblV3.Caption := Value;
    3: lblV4.Caption := Value;
  end;
end;

procedure TFormBldg.Step(Row: Integer; const Verdict, Detail: string);
begin
  grid.Cells[1, Row] := Verdict;
  grid.Cells[2, Row] := Detail;
  if Verdict = 'PASS' then
    Log(Format('step %d: PASS - %s', [Row, Detail]))
  else
    Log(Format('step %d: %s - %s', [Row, Verdict, Detail]));
end;

procedure TFormBldg.ClearSteps;
var
  i: Integer;
begin
  for i := 1 to grid.RowCount - 1 do
  begin
    grid.Cells[1, i] := '-';
    grid.Cells[2, i] := '';
  end;
end;

function TFormBldg.Proto: TMqttVersion;
begin
  case cbProto.ItemIndex of
    0: Result := mvMqtt31;
    1: Result := mvMqtt311;
  else
    Result := mvMqtt5;
  end;
end;

function TFormBldg.ParamInt(Fallback: Integer): Integer;
begin
  Result := StrToIntDef(Trim(edParam.Text), Fallback);
end;

function TFormBldg.NewClient(const AID: string; Clean: Boolean;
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
    Result.OnSubAck := Sink.SubAck;
    Result.OnError := Sink.Err;
  end;
end;

function TFormBldg.ConnectWait(C: TMqttClient; Sink: TSink;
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

procedure TFormBldg.Pump(Ms: Integer);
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

function TFormBldg.WaitFor(var Flag: Boolean; TimeoutMs: Integer): Boolean;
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

function TFormBldg.WaitCount(S: TSink; Want, TimeoutMs: Integer): Boolean;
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

function TFormBldg.WaitSub(S: TSink; TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  // QoS1 delivery is only guaranteed for frames published after the broker has
  // installed the filter, so the scenario waits for SUBACK instead of sleeping.
  t0 := GetTickCount64;
  while (S.SubAcked = 0) and (GetTickCount64 - t0 < UInt64(TimeoutMs)) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
  Result := S.SubAcked > 0;
end;

procedure TFormBldg.DoRun;
var
  ops: TMqttClient;
  opsSink, tenantSink, meterSink, aSink, bSink, mgrSink: TSink;
  tenant, meter, billA, billB, mgr: TMqttClient;
  i, r, N, Sent, BaseDropped, DeltaDropped, Replayed: Integer;
  OpsID: string;
  Ok: Boolean;
begin
  if not FRunning then
  begin
    Log('scenario skipped: broker not running');
    Exit;
  end;
  N := ParamInt(2);
  if N < 1 then
    N := 1;
  if N > 8 then
    N := 8;
  FNodeCount := N;
  ClearSteps;
  FReceived := 0;
  FTenant := 0;
  FShared := 0;
  FReplayed := 0;
  FDropped := 0;
  Stat(0, '0');
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '0');
  Log(Format('scenario start: tenants=%d version=%s persistent=%s',
    [N, cbProto.Text, BoolToStr(chkPersist.Checked, True)]));

  opsSink := TSink.Create;
  tenantSink := TSink.Create;
  meterSink := TSink.Create;
  aSink := TSink.Create;
  bSink := TSink.Create;
  mgrSink := TSink.Create;
  ops := nil;
  tenant := nil;
  meter := nil;
  billA := nil;
  billB := nil;
  try
    // ---- step 1: the topic tree is the tenancy boundary ----------------
    OpsID := 'bldg-ops';
    ops := NewClient(OpsID, False, opsSink);
    Ok := ConnectWait(ops, opsSink, 3000);
    if Ok then
    begin
      ops.Subscribe(CAllFilter, mqAtLeastOnce);
      Ok := WaitSub(opsSink, 2000);
      if not Ok then
        Log('subscribe not acked for ' + CAllFilter);
    end;
    tenant := NewClient('tenant-1-dash', True, tenantSink);
    Ok := Ok and ConnectWait(tenant, tenantSink, 3000);
    if Ok then
    begin
      tenant.Subscribe(CTenantFilter, mqAtLeastOnce);
      Ok := Ok and WaitSub(tenantSink, 2000);
      if not Ok then
        Log('subscribe not acked for ' + CTenantFilter);
    end;
    meter := NewClient('bldg-meter-bus', True, meterSink);
    Ok := Ok and ConnectWait(meter, meterSink, 3000);
    if not Ok then
    begin
      Step(1, 'FAIL', 'client connect or subscribe failed');
      Exit;
    end;

    Sent := 0;
    for r := 1 to 5 do
      for i := 1 to N do
      begin
        // One frame per tenant per round: bldg/1/meter belongs to tenant 1 and
        // must never reach the tenant-2 dashboard, however the filter is set.
        meter.PublishText(Format(CMeterTopic, [IntToStr(i)]),
          Format('kwh=%.2f;floor=%d', [CFrameKwh, r]), mqAtLeastOnce, False);
        Inc(Sent);
      end;
    WaitCount(opsSink, Sent, 5000);
    WaitCount(tenantSink, 5, 3000);
    FReceived := opsSink.Received;
    FTenant := tenantSink.Received;
    Stat(0, IntToStr(FReceived));
    Stat(1, IntToStr(FTenant));
    if (FReceived = Sent) and (FTenant = 5) then
      Step(1, 'PASS', Format('%d frames campus-wide, tenant 1 saw %d, no leak',
        [FReceived, FTenant]))
    else
      Step(1, 'FAIL', Format('campus=%d/%d tenant=%d/5',
        [FReceived, Sent, FTenant]));

    // ---- step 2: one shared filter, two billing workers ---------------
    billA := NewClient('bill-worker-a', True, aSink);
    Ok := ConnectWait(billA, aSink, 3000);
    if Ok then
    begin
      billA.Subscribe(CSharedFilter, mqAtLeastOnce);
      Ok := WaitSub(aSink, 2000);
    end;
    billB := NewClient('bill-worker-b', True, bSink);
    Ok := Ok and ConnectWait(billB, bSink, 3000);
    if Ok then
    begin
      billB.Subscribe(CSharedFilter, mqAtLeastOnce);
      Ok := Ok and WaitSub(bSink, 2000);
    end;
    if not Ok then
      Step(2, 'FAIL', 'billing workers could not join the shared group')
    else
    begin
      Log(Format('shared group joined: a=%d b=%d errA=%s errB=%s',
        [aSink.SubAcked, bSink.SubAcked, aSink.LastError, bSink.LastError]));
      Pump(150);
      Sent := 0;
      for r := 1 to 10 do
      begin
        meter.PublishText(Format(CMeterTopic, ['1']),
          Format('kwh=%.2f;seq=%d', [CFrameKwh, r]), mqAtLeastOnce, False);
        Inc(Sent);
      end;
      Pump(600);
      FShared := aSink.Received + bSink.Received;
      Stat(2, IntToStr(FShared));
      // Sum equals what was sent: no frame billed twice. Both workers own a
      // share: the group actually load-balances instead of pinning one worker.
      if (FShared = Sent) and (aSink.Received > 0) and (bSink.Received > 0) then
        Step(2, 'PASS', Format('%d frames billed once, split %d/%d',
          [FShared, aSink.Received, bSink.Received]))
      else
        Step(2, 'FAIL', Format('billed %d of %d, split %d/%d',
          [FShared, Sent, aSink.Received, bSink.Received]));
    end;

    // ---- step 3: retained monthly summary for a late manager ----------
    meter.PublishText(Format(CSummaryTopic, ['1']),
      Format('total=%.2f;kwh;day=2026-12-02', [CFrameKwh * (5 + 10)]),
      mqAtLeastOnce, True);
    Pump(250);
    mgrSink.Reset;
    mgr := NewClient('bldg-manager-late', True, mgrSink);
    try
      Ok := ConnectWait(mgr, mgrSink, 3000);
      if Ok then
      begin
        mgr.Subscribe(Format(CSummaryTopic, ['1']), mqAtLeastOnce);
        Ok := WaitSub(mgrSink, 2000) and WaitCount(mgrSink, 1, 3000);
      end;
      if Ok and (Pos('total=', mgrSink.LastText) = 1) and mgrSink.LastRetain then
        Step(3, 'PASS', Format('late manager read retained summary %s',
          [mgrSink.LastText]))
      else
        Step(3, 'FAIL', Format('summary=%s retain=%s',
          [mgrSink.LastText, BoolToStr(mgrSink.LastRetain, True)]));
    finally
      mgr.Disconnect;
      mgr.Free;
    end;

    // The broker outlives the round, and the retained summary matches both the
    // campus filter and the tenant filter; clearing it keeps the next protocol
    // pass from inheriting a frame that was never published in that pass.
    meter.PublishText(Format(CSummaryTopic, ['1']), '', mqAtLeastOnce, True);
    Pump(160);

    // ---- step 4: QoS0 load is lost, QoS1 settlement is kept ------------
    FSessionKept := False;
    ops.Disconnect;
    FreeAndNil(ops);
    Pump(250);
    Log(Format('after disconnect: clients=%d has=%s',
      [FBroker.ClientCount, BoolToStr(FBroker.HasSession(OpsID), True)]));
    if FBroker.HasSession(OpsID) then
    begin
      FSessionKept := True;
      Log('session kept for ' + OpsID);
    end
    else
      Log('session NOT kept for ' + OpsID);

    BaseDropped := FBroker.MessagesDropped;
    Sent := 0;
    for r := 1 to 3 do
      for i := 1 to 2 do
      begin
        // Instantaneous load drives a dashboard gauge: losing a sample is a
        // stale needle, so QoS0 is good enough and must not queue.
        meter.PublishText(Format(CMeterTopic, [IntToStr(i)]),
          Format('load=%d;kW', [10 + r]), mqAtMostOnce, False);
        Inc(Sent);
      end;
    Pump(350);
    DeltaDropped := FBroker.MessagesDropped - BaseDropped;
    FDropped := DeltaDropped;
    Stat(3, IntToStr(FDropped));

    // Settlement frames are money: QoS1 plus the kept session queues them and
    // the reconnect drains the queue, which is what closes the month.
    for r := 1 to 2 do
      meter.PublishText(Format(CMeterTopic, ['1']),
        Format('settle=%.2f;kwh;period=2026-11', [CFrameKwh * 4]),
        mqAtLeastOnce, False);
    Pump(400);
    Log(Format('offline queue: broker pending=%d in=%d out=%d dropped=%d',
      [FBroker.SessionPending(OpsID), FBroker.MessagesIn, FBroker.MessagesOut,
       FBroker.MessagesDropped]));

    opsSink.Reset;
    ops := NewClient(OpsID, False, opsSink);
    Ok := ConnectWait(ops, opsSink, 3000);
    if Ok then
      Ok := WaitCount(opsSink, 2, 4000);
    Replayed := opsSink.Received;
    FReplayed := Replayed;
    if Ok and (FDropped = Sent) and (Replayed = 2) then
      Step(4, 'PASS', Format('%d/%d qos0 load frames dropped, %d qos1 settlements kept',
        [FDropped, Sent, Replayed]))
    else
      Step(4, 'FAIL', Format('dropped %d/%d, settlements %d/2',
        [FDropped, Sent, Replayed]));
  finally
    if ops <> nil then
    begin
      ops.Disconnect;
      ops.Free;
    end;
    if tenant <> nil then
    begin
      tenant.Disconnect;
      tenant.Free;
    end;
    if meter <> nil then
    begin
      meter.Disconnect;
      meter.Free;
    end;
    if billA <> nil then
    begin
      billA.Disconnect;
      billA.Free;
    end;
    if billB <> nil then
    begin
      billB.Disconnect;
      billB.Free;
    end;
    opsSink.Free;
    tenantSink.Free;
    meterSink.Free;
    aSink.Free;
    bSink.Free;
    mgrSink.Free;
  end;
  Log(Format('done: campus=%d tenant=%d shared=%d replayed=%d dropped=%d',
    [FReceived, FTenant, FShared, FReplayed, FDropped]));
end;
procedure TFormBldg.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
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

procedure TFormBldg.BrokerLog(const Level: TMqttLogLevel; const Text: string);
begin
  // Diagnostic tap: broker log lines are raised on worker threads, so they are
  // appended to a file instead of touching the memo. Only active while an
  // unattended run is in progress, and it stays next to the exe.
  if not(FSelfPath.IsEmpty and FShotPath.IsEmpty) then
  try
    TFile.AppendAllText(ChangeFileExt(ParamStr(0), '') + '_broker.log',
      FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text + sLineBreak, TEncoding.UTF8);
  except
  end;
end;

{ Clicks run (5.0 then 3.1.1), reset, stop and start, and records the verdicts
  the grid shows. Nothing here calls the scenario code directly. }
procedure TFormBldg.RunClickPass(const FileName: string);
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

procedure TFormBldg.TimerTick(Sender: TObject);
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
procedure TFormBldg.SaveArtifacts;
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
    SL.Add(Format('counters   : tenants=%d tenant_frames=%d shared=%d replayed=%d dropped=%d session=%s',
      [FNodeCount, FReceived, FShared, FReplayed, FDropped,
       BoolToStr(FSessionKept, True)]));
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

procedure TFormBldg.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  if FClosing then
    Exit;
  SaveArtifacts;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
end;

procedure TFormBldg.Snapshot(const FileName: string);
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

procedure TFormBldg.RunSelfTest(const FileName: string);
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
      // -ver:N narrows a run to one protocol version, which is how a failure
      // can be attributed to that version instead of to state left behind by
      // the previous block on the same broker.
      if (FOnlyVer >= 0) and (v <> FOnlyVer) then
          Continue;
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
