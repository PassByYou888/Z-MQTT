unit _1111_ChargeDemoForm;

{ Demo 1111 - EV charging billing bench (VCL, .dfm based).

  Why this scenario exists
  ------------------------
  A charging network bills by the kWh, and every kWh comes from a meter frame
  pushed over a 4G module that is mounted inside a metal cabinet in a parking
  garage. Three operational pain points follow from that:

    * one frame equals money: a lost meter reading is an unbillable kWh and a
      customer dispute, so the metering path must never drop a frame during a
      cellular outage;
    * kWh is a running total: the cloud sums deltas per charger, so duplicated
      or reordered frames corrupt the invoice, while a plain QoS0 telemetry
      firehose (dashboards, SoC bars) can safely lose frames;
    * tariffs change on a schedule: every charger, including one that joins the
      network after the change, must charge at the current price, which is a
      retained-message distribution problem, not a broadcast problem.

  The bench proves all three against a real embedded broker and real clients:
    step 1  chargers online, cloud receives every meter frame and sums kWh
    step 2  cloud link drops, frames queue on the broker, reconnect drains them
            so the billing period stays complete
    step 3  a new tariff is published retained, a charger that joins later
            reads the current price on its first subscribe
    step 4  the same outage with QoS0 telemetry loses frames - the control
            group that shows why billing is not allowed on QoS0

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
    PubAcked: Integer;
    Drops: Integer;
    Received: Integer;
    LastText: string;
    LastRetain: Boolean;
    LastError: string;
    procedure Conn(Sender: TObject);
    procedure Msg(Sender: TObject; const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
    procedure Disc(Sender: TObject);
    procedure PubAck(Sender: TObject; const PacketID: Word);
    procedure SubAck(Sender: TObject; const PacketID: Word; const Codes: TBytes);
    procedure Err(Sender: TObject; const Text: string);
    procedure Reset;
  end;

  TFormCharge = class(TForm)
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
    FOnlyVer: Integer;
    FStartTick: TDateTime;
    FNodeCount: Integer;
    FReceived: Integer;
    FReplayed: Integer;
    FDropped: Integer;
    // Billed energy carried by the accepted meter frames, in kWh.
    FEnergy: Double;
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
    function WaitPub(S: TSink; Want, TimeoutMs: Integer): Boolean;
    function WaitSub(S: TSink; TimeoutMs: Integer): Boolean;
    procedure TimerTick(Sender: TObject);
    procedure Snapshot(const FileName: string);
    procedure SaveArtifacts;
    procedure ParseParams;
    procedure RunSelfTest(const FileName: string);
  end;

var
  FormCharge: TFormCharge;

implementation

{$R *.dfm}

const
  CMaxLog = 400;
  CMeterTopic = 'ev/%s/meter';
  CBillTopic = 'ev/%s/bill';
  CTariffTopic = 'ev/tariff';
  // One meter frame bills this much energy; the cloud sums frames into kWh.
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

procedure TSink.Disc(Sender: TObject);
begin
  Inc(Drops);
end;

procedure TSink.PubAck(Sender: TObject; const PacketID: Word);
begin
  Inc(PubAcked);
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
  PubAcked := 0;
  Drops := 0;
  Received := 0;
  LastText := '';
  LastRetain := False;
  LastError := '';
end;

{ TFormCharge }

procedure TFormCharge.ParseParams;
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

procedure TFormCharge.FormCreate(Sender: TObject);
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
  grid.Cells[0, 1] := '1 电表帧计费';
  grid.Cells[0, 2] := '2 断网补计费';
  grid.Cells[0, 3] := '3 保留电价';
  grid.Cells[0, 4] := '4 QoS0 遥测丢失';
  ClearSteps;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 250;
  FTimer.OnTimer := TimerTick;
  FStartTick := Now;
  StartBroker;
  DoResize(nil);
end;

destructor TFormCharge.Destroy;
begin
  FClosing := True;
  StopBroker;
  inherited Destroy;
end;

procedure TFormCharge.FormShow(Sender: TObject);
begin
  if not FSelfPath.IsEmpty then
  begin
    RunSelfTest(FSelfPath);
    Exit;
  end;
  Log('demo ready: broker port ' + IntToStr(FPort));
end;

procedure TFormCharge.DoResize(Sender: TObject);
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

procedure TFormCharge.BtnRunClick(Sender: TObject);
begin
  DoRun;
end;

procedure TFormCharge.BtnResetClick(Sender: TObject);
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

procedure TFormCharge.BtnStartClick(Sender: TObject);
begin
  StartBroker;
end;

procedure TFormCharge.BtnStopClick(Sender: TObject);
begin
  StopBroker;
end;

procedure TFormCharge.StartBroker;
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

procedure TFormCharge.StopBroker;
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

procedure TFormCharge.UpdateState;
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

procedure TFormCharge.Log(const Text: string);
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

procedure TFormCharge.Stat(Index: Integer; const Value: string);
begin
  case Index of
    0: lblV1.Caption := Value;
    1: lblV2.Caption := Value;
    2: lblV3.Caption := Value;
    3: lblV4.Caption := Value;
  end;
end;

procedure TFormCharge.Step(Row: Integer; const Verdict, Detail: string);
begin
  grid.Cells[1, Row] := Verdict;
  grid.Cells[2, Row] := Detail;
  if Verdict = 'PASS' then
    Log(Format('step %d: PASS - %s', [Row, Detail]))
  else
    Log(Format('step %d: %s - %s', [Row, Verdict, Detail]));
end;

procedure TFormCharge.ClearSteps;
var
  i: Integer;
begin
  for i := 1 to grid.RowCount - 1 do
  begin
    grid.Cells[1, i] := '-';
    grid.Cells[2, i] := '';
  end;
end;

function TFormCharge.Proto: TMqttVersion;
begin
  case cbProto.ItemIndex of
    0: Result := mvMqtt31;
    1: Result := mvMqtt311;
  else
    Result := mvMqtt5;
  end;
end;

function TFormCharge.ParamInt(Fallback: Integer): Integer;
begin
  Result := StrToIntDef(Trim(edParam.Text), Fallback);
end;

function TFormCharge.NewClient(const AID: string; Clean: Boolean;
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
    Result.OnPubAck := Sink.PubAck;
    Result.OnDisconnected := Sink.Disc;
    Result.OnError := Sink.Err;
  end;
end;

function TFormCharge.ConnectWait(C: TMqttClient; Sink: TSink;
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

procedure TFormCharge.Pump(Ms: Integer);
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

function TFormCharge.WaitFor(var Flag: Boolean; TimeoutMs: Integer): Boolean;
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

function TFormCharge.WaitCount(S: TSink; Want, TimeoutMs: Integer): Boolean;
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

function TFormCharge.WaitPub(S: TSink; Want, TimeoutMs: Integer): Boolean;
var
  t0: UInt64;
begin
  // Wait for the broker to acknowledge a published frame. The retained copy is
  // written before the PUBACK is emitted, so an ack proves the store is ready.
  t0 := GetTickCount64;
  while (S.PubAcked < Want) and (GetTickCount64 - t0 < UInt64(TimeoutMs)) do
  begin
    Application.ProcessMessages;
    Sleep(2);
  end;
  Result := S.PubAcked >= Want;
end;

function TFormCharge.WaitSub(S: TSink; TimeoutMs: Integer): Boolean;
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

procedure TFormCharge.DoRun;
var
  cloud: TMqttClient;
  cloudSink, busSink, cpSink: TSink;
  bus: TMqttClient;
  cp: TMqttClient;
  i, r, N, RoundSent, BaseDropped, DeltaDropped, Bad: Integer;
  CloudID: string;
  Ok: Boolean;
begin
  if not FRunning then
  begin
    Log('scenario skipped: broker not running');
    Exit;
  end;
  N := ParamInt(3);
  if N < 1 then
    N := 1;
  if N > 8 then
    N := 8;
  FNodeCount := N;
  ClearSteps;
  FReceived := 0;
  FReplayed := 0;
  FDropped := 0;
  FEnergy := 0;
  Stat(0, IntToStr(N));
  Stat(1, '0');
  Stat(2, '0');
  Stat(3, '0');
  Log(Format('scenario start: chargers=%d version=%s persistent=%s',
    [N, cbProto.Text, BoolToStr(chkPersist.Checked, True)]));

  cloudSink := TSink.Create;
  busSink := TSink.Create;
  cpSink := TSink.Create;
  cloud := nil;
  bus := nil;
  cp := nil;
  try
    // ---- step 1: meter frames arrive and become billed energy ----------
    CloudID := 'ev-cloud-billing';
    cloud := NewClient(CloudID, False, cloudSink);
    Ok := ConnectWait(cloud, cloudSink, 3000);
    if Ok then
    begin
      cloud.Subscribe('ev/+/meter', mqAtLeastOnce);
      if not WaitSub(cloudSink, 2000) then
        Log('subscribe not acked for ev/+/meter');
      Pump(60);
    end;
    bus := NewClient('ev-charger-bus', True, busSink);
    Ok := Ok and ConnectWait(bus, busSink, 3000);
    if not Ok then
    begin
      Step(1, 'FAIL', 'client connect failed');
      Exit;
    end;

    Bad := 0;
    RoundSent := 0;
    for r := 1 to 10 do
      for i := 1 to N do
      begin
        // The frame carries the delta the meter counted, not a temperature:
        // the invoice is the sum of these deltas, so none may be lost.
        if bus.PublishText(Format(CMeterTopic, [Format('CP-%d', [i])]),
          Format('kwh=%.2f;total=%.2f', [CFrameKwh, CFrameKwh * r]),
          mqAtLeastOnce, False) = 0 then
            Inc(Bad);
        Inc(RoundSent);
      end;
    WaitCount(cloudSink, RoundSent, 5000);
    FReceived := cloudSink.Received;
    FEnergy := FReceived * CFrameKwh;
    Stat(1, IntToStr(FReceived));
    // A rejected publish is not the same failure as a dropped delivery, so the
    // publish error count is part of the verdict instead of being swallowed.
    if (cloudSink.Received = RoundSent) and (Bad = 0) then
      Step(1, 'PASS', Format('%d/%d frames, %.2f kWh billed',
        [cloudSink.Received, RoundSent, FEnergy]))
    else
      Step(1, 'FAIL', Format('%d/%d frames, %d publish errors',
        [cloudSink.Received, RoundSent, Bad]));

    // ---- step 2: cloud link drops, broker queues, reconnect drains -----
    FSessionKept := False;
    cloud.Disconnect;
    FreeAndNil(cloud);
    Pump(250);
    Log(Format('after disconnect: clients=%d has=%s',
      [FBroker.ClientCount, BoolToStr(FBroker.HasSession(CloudID), True)]));
    if FBroker.HasSession(CloudID) then
    begin
      FSessionKept := True;
      Log('session kept for ' + CloudID);
    end
    else
      Log('session NOT kept for ' + CloudID);

    RoundSent := 0;
    for r := 1 to 5 do
      for i := 1 to N do
      begin
        bus.PublishText(Format(CMeterTopic, [Format('CP-%d', [i])]),
          Format('kwh=%.2f;total=%.2f', [CFrameKwh, CFrameKwh * (10 + r)]),
          mqAtLeastOnce, False);
        Inc(RoundSent);
      end;
    Pump(400);
    Log(Format('offline queue: broker pending=%d in=%d out=%d dropped=%d',
      [FBroker.SessionPending(CloudID), FBroker.MessagesIn, FBroker.MessagesOut,
       FBroker.MessagesDropped]));

    cloudSink.Reset;
    cloud := NewClient(CloudID, False, cloudSink);
    Ok := ConnectWait(cloud, cloudSink, 3000);
    if Ok then
      Ok := WaitCount(cloudSink, RoundSent, 4000);
    FReplayed := cloudSink.Received;
    Stat(2, IntToStr(FReplayed));
    if Ok and (cloudSink.Received = RoundSent) then
      Step(2, 'PASS', Format('replayed %d/%d frames, %.2f kWh recovered',
        [cloudSink.Received, RoundSent, RoundSent * CFrameKwh]))
    else
      Step(2, 'FAIL', Format('replayed %d/%d', [cloudSink.Received, RoundSent]));

    // ---- step 3: retained tariff read by a charger that joins later ----
    busSink.Reset;
    // The retained copy only exists once the broker has processed the PUBLISH.
    // Connecting the late charger before that PUBACK yields an empty read, so
    // the scenario waits for the acknowledgement instead of a fixed sleep.
    bus.PublishText(CTariffTopic, 'price=0.68;currency=CNY;effective=2026-12-02',
      mqAtLeastOnce, True);
    Ok := WaitPub(busSink, 1, 2000);
    if not Ok then
      Log('retained tariff publish was not acknowledged');
    cpSink.Reset;
    cp := NewClient('CP-9', True, cpSink);
    try
      Ok := ConnectWait(cp, cpSink, 3000);
      if Ok then
      begin
        cp.Subscribe(CTariffTopic, mqAtLeastOnce);
        Ok := WaitCount(cpSink, 1, 3000);
      end;
      if Ok and SameText(cpSink.LastText,
        'price=0.68;currency=CNY;effective=2026-12-02') and cpSink.LastRetain then
        Step(3, 'PASS', 'late charger read the retained tariff on first subscribe')
      else
        Step(3, 'FAIL', Format('tariff=%s retain=%s',
          [cpSink.LastText, BoolToStr(cpSink.LastRetain, True)]));
    finally
      // The charger stays connected until the run ends: releasing a live client
      // mid-scenario has no business value here and only widens the teardown
      // window this demo is trying to keep small.
      cp.Disconnect;
    end;

    // ---- step 4: QoS0 telemetry lost during the same outage ------------
    cloud.Disconnect;
    FreeAndNil(cloud);
    Pump(250);
    BaseDropped := FBroker.MessagesDropped;
    RoundSent := 0;
    for r := 1 to 5 do
      for i := 1 to N do
      begin
        // State-of-charge bars are a dashboard nicety: losing one is a blank
        // pixel, not an unbilled kWh, so the charger sends them as QoS0.
        bus.PublishText(Format(CMeterTopic, [Format('CP-%d', [i])]),
          Format('soc=%d', [50 + r]), mqAtMostOnce, False);
        Inc(RoundSent);
      end;
    Pump(500);
    DeltaDropped := FBroker.MessagesDropped - BaseDropped;
    FDropped := DeltaDropped;
    Stat(3, IntToStr(FDropped));
    if DeltaDropped = RoundSent then
      Step(4, 'PASS', Format('%d/%d qos0 telemetry frames dropped while offline',
        [DeltaDropped, RoundSent]))
    else
      Step(4, 'FAIL', Format('dropped %d of %d', [DeltaDropped, RoundSent]));
  finally
    Log('t: cloud');
    if cloud <> nil then
    begin
      cloud.Disconnect;
      cloud.Free;
    end;
    Log('t: cloud done');
    Log('t: bus');
    if bus <> nil then
    begin
      bus.Disconnect;
      bus.Free;
    end;
    Log('t: bus done');
    // The late charger must be released before its sink: a live client keeps a
    // pointer to the sink and would call into freed memory on close.
    if cp <> nil then
    begin
      cp.Disconnect;
      cp.Free;
    end;
    Log('t: sinks');
    cloudSink.Free;
    busSink.Free;
    cpSink.Free;
    Log('t: done');
  end;
  Log(Format('done: frames=%d replayed=%d dropped=%d kwh=%.2f session=%s',
    [FReceived, FReplayed, FDropped, (FReceived + FReplayed) * CFrameKwh,
     BoolToStr(FSessionKept, True)]));
end;

procedure TFormCharge.GridDrawCell(Sender: TObject; ACol, ARow: Integer;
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
procedure TFormCharge.RunClickPass(const FileName: string);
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

procedure TFormCharge.TimerTick(Sender: TObject);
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
procedure TFormCharge.SaveArtifacts;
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
    SL.Add(Format('counters   : meters=%d received=%d replayed=%d dropped=%d energy=%.2f session=%s',
      [FNodeCount, FReceived, FReplayed, FDropped, FEnergy,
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

procedure TFormCharge.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  if FClosing then
    Exit;
  SaveArtifacts;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopBroker;
end;

procedure TFormCharge.Snapshot(const FileName: string);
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

procedure TFormCharge.RunSelfTest(const FileName: string);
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
