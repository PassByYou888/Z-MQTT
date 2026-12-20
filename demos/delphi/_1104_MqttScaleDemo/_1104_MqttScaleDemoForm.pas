unit _1104_MqttScaleDemoForm;

{ Demo 1104 - connection scale bench, interactive VCL edition.

  Pick a target connection count, press "Start", and watch the loaded curve
  climb while the broker accepts. Then press "Broadcast" and watch one publish
  fan out to every subscriber, with the delivered copy count rising to match.

  Load side design (same as the t05/t10 tests): ONE reactor drives all load
  sockets. A thousand TMqttClient objects each with its own thread would measure
  the harness, not the broker.

  The load worker runs in its own thread; the UI only reads plain integer
  counters and repaints a curve from a sample array. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Winapi.Windows, Winapi.Messages,
  System.SysUtils, System.Classes, System.DateUtils, System.StrUtils, System.Math,
  System.SyncObjs,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Imaging.pngimage,
  Z.MQTT.Types, Z.MQTT.Buffer, Z.MQTT.Packet, Z.MQTT.Net, Z.MQTT.Broker;

type
  TLoadConn = class
  public
    Conn: TMqttNetConn;
    Index: Integer;
    SubAcked: Boolean;
  end;

  /// One reactor, N sockets, all subscribed to bench/#.
  TScaleWorker = class(TThread)
  private
    FPort: Word;
    FTarget: Integer;
    /// Wire format every synthetic connection speaks; all clients of one run
    /// share it so the numbers stay comparable between runs.
    FVersion: TMqttVersion;
    FLock: TCriticalSection;
    FWantBroadcast: Boolean;
    FTopic: string;
    FPayload: string;
    procedure HandleConnected(Sender: TObject; Conn: TMqttNetConn);
    procedure HandleDisconnected(Sender: TObject; Conn: TMqttNetConn);
    procedure HandleData(Sender: TObject; Conn: TMqttNetConn);
    procedure SendConnect(const C: TLoadConn);
    procedure SendSubscribe(const C: TLoadConn);
    procedure DoBroadcast;
    procedure ParseConn(const C: TLoadConn);
  public
    Reactor: TMqttReactor;
    Conns: array of TLoadConn;
    SubAcked: Integer;
    RecvCount: Integer;
    ParseErrors: Integer;
    SetupFailed: Integer;
    Connected: Integer;
    LastError: string;
    constructor Create(const APort: Word; const ATarget: Integer;
      const AVersion: TMqttVersion);
    destructor Destroy; override;
    procedure Execute; override;
    /// Thread-safe request; the worker performs the send on its own thread.
    procedure RequestBroadcast(const ATopic, APayload: string);
  end;

  TFormScale = class(TForm)
    { Published: streamed from _1104_MqttScaleDemoForm.dfm. }
    FHead: TPanel;
    FTitle: TLabel;
    FSubtitle: TLabel;
    FVersionCap: TLabel;
    FCbVersion: TComboBox;
    FParams: TPanel;
    FCapTarget: TLabel;
    FCapWorkers: TLabel;
    FCapPort: TLabel;
    FEdTarget: TEdit;
    FEdWorkers: TEdit;
    FEdPort: TEdit;
    FBtnStart: TButton;
    FBtnStop: TButton;
    FBtnBroadcast: TButton;
    FLight: TShape;
    FState: TLabel;
    FStats: TGridPanel;
    FStatCell0: TPanel;
    FStatCell1: TPanel;
    FStatCell2: TPanel;
    FStatCell3: TPanel;
    FStatCell4: TPanel;
    FStatCell5: TPanel;
    FStatCap0: TLabel;
    FStatCap1: TLabel;
    FStatCap2: TLabel;
    FStatCap3: TLabel;
    FStatCap4: TLabel;
    FStatCap5: TLabel;
    FStatVal0: TLabel;
    FStatVal1: TLabel;
    FStatVal2: TLabel;
    FStatVal3: TLabel;
    FStatVal4: TLabel;
    FStatVal5: TLabel;
    FChartPanel: TPanel;
    FChartCap: TLabel;
    FChart: TPaintBox;
    FLogPanel: TPanel;
    FLogCaption: TLabel;
    FLog: TMemo;
    FTimer: TTimer;
    { Event handlers bound from the .dfm; only published methods can be bound. }
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure BtnStartClick(Sender: TObject);
    procedure BtnStopClick(Sender: TObject);
    procedure BtnBroadcastClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure ChartPaint(Sender: TObject);
  private
    FStatCell: array[0..5] of TPanel;
    FStatCap: array[0..5] of TLabel;
    FStatVal: array[0..5] of TLabel;
    FBroker: TMqttBroker;
    FWorker: TScaleWorker;
    FPort: Word;
    FSamples: array of Integer;
    FTargetNow: Integer;
    FRunning: Boolean;
    FClosing: Boolean;
    FStartTick: TDateTime;
    FReachedTick: TDateTime;
    FLastProgress: TDateTime;
    FShotPath: string;
    FShotDone: Boolean;
    /// -click:<file> presses start, broadcast and stop instead of calling the
    /// internals, so the button wiring can be proven without a tester present.
    FClickPath: string;
    FClickDone: Boolean;
    procedure Pump(const Ms: Integer);
    procedure RunClickPass(const FileName: string);
    function DefaultClickPath: string;
    procedure PushSample(const V: Integer);
    procedure UpdateStats;
    procedure UiLog(const Text: string);
    procedure Snapshot(const FileName: string);
    procedure StartBroker;
    procedure StartLoad(const Target: Integer);
    procedure StopLoad;
    /// Reads the protocol combo; 3.1.1 when the combo is not available yet.
    function VersionFromCombo: TMqttVersion;
    { Artifact / command line plumbing, same contract as the other demos:
      -shot / -shot:<file>, -size:<W>x<H>, <exe>_run.log next to the .exe. }
    procedure ParseCommandLine;
    function ExeBaseName: string;
    function DefaultShotPath: string;
    function RunLogPath: string;
    procedure SaveArtifacts;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  FormScale: TFormScale;

implementation

{$R *.dfm}

const
  CMaxSamples = 260;
  CTopic = 'bench/x';
  CMaxLog = 300;

{ TLoadConn helpers }

function VersionTagOf(const V: TMqttVersion): string;
begin
  case V of
    mvMqtt31: Result := '3.1';
    mvMqtt311: Result := '3.1.1';
  else
    Result := '5.0';
  end;
end;

procedure SendRaw(const R: TMqttReactor; const Conn: TMqttNetConn; const Data: TBytes);
begin
  if Length(Data) > 0 then
    R.Send(Conn, @Data[0], Length(Data));
end;

{ TScaleWorker }

constructor TScaleWorker.Create(const APort: Word; const ATarget: Integer;
  const AVersion: TMqttVersion);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FPort := APort;
  FTarget := ATarget;
  FVersion := AVersion;
  FLock := TCriticalSection.Create;
  Reactor := TMqttReactor.Create;
  Reactor.MaxConnections := Max(1024, ATarget + 1024);
  Reactor.TimerInterval := 1000;
  Reactor.OnConnected := HandleConnected;
  Reactor.OnDisconnected := HandleDisconnected;
  Reactor.OnData := HandleData;
end;

destructor TScaleWorker.Destroy;
var
  i: Integer;
begin
  for i := 0 to High(Conns) do
    Conns[i].Free;
  Conns := nil;
  Reactor.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TScaleWorker.RequestBroadcast(const ATopic, APayload: string);
begin
  FLock.Enter;
  try
    FTopic := ATopic;
    FPayload := APayload;
    FWantBroadcast := True;
  finally
    FLock.Leave;
  end;
end;

procedure TScaleWorker.SendConnect(const C: TLoadConn);
var
  Pkt: TMqttPacket;
  Data: TBytes;
begin
  Pkt := TMqttPacket.Create(mptConnect);
  try
    Pkt.ProtocolName := MqttVersionProtocolName(FVersion);
    Pkt.ProtocolLevel := MqttVersionLevel(FVersion);
    Pkt.CleanStart := True;
    Pkt.KeepAlive := 0;
    Pkt.ClientID := 'load-' + IntToStr(C.Index);
    Data := Pkt.Encode(FVersion);
    SendRaw(Reactor, C.Conn, Data);
  finally
    Pkt.Free;
  end;
end;

procedure TScaleWorker.SendSubscribe(const C: TLoadConn);
var
  Pkt: TMqttPacket;
  Sub: TMqttSubscription;
  Data: TBytes;
begin
  Pkt := TMqttPacket.Create(mptSubscribe);
  try
    Pkt.PacketID := 1;
    Sub.Filter := 'bench/#';
    Sub.QoS := mqAtMostOnce;
    Sub.NoLocal := False;
    Sub.RetainAsPublished := False;
    Sub.RetainHandling := rhSendAtSubscribe;
    Sub.SubscriptionID := 0;
    SetLength(Pkt.Subscriptions, 1);
    Pkt.Subscriptions[0] := Sub;
    Data := Pkt.Encode(FVersion);
    SendRaw(Reactor, C.Conn, Data);
  finally
    Pkt.Free;
  end;
end;

procedure TScaleWorker.DoBroadcast;
var
  Pkt: TMqttPacket;
  Data: TBytes;
  U: UTF8String;
  Topic, Payload: string;
begin
  if Length(Conns) = 0 then
    Exit;
  FLock.Enter;
  try
    Topic := FTopic;
    Payload := FPayload;
    FWantBroadcast := False;
  finally
    FLock.Leave;
  end;
  if Topic = '' then
    Topic := CTopic;

  Pkt := TMqttPacket.Create(mptPublish);
  try
    Pkt.Topic := Topic;
    Pkt.QoS := mqAtMostOnce;
    U := UTF8String(Payload);
    SetLength(Pkt.Payload, Length(U));
    if Length(U) > 0 then
      Move(U[1], Pkt.Payload[0], Length(U));
    Data := Pkt.Encode(FVersion);
    SendRaw(Reactor, Conns[0].Conn, Data);
  finally
    Pkt.Free;
  end;
end;

procedure TScaleWorker.HandleConnected(Sender: TObject; Conn: TMqttNetConn);
var
  C: TLoadConn;
begin
  if Conn.IsListener then
    Exit;
  C := TLoadConn.Create;
  C.Conn := Conn;
  C.Index := Length(Conns);
  SetLength(Conns, Length(Conns) + 1);
  Conns[High(Conns)] := C;
  Conn.UserData := C;
  AtomicIncrement(Connected);
  // The TCP connect already succeeded; CONNECT goes out immediately so the
  // broker can start its handshake while later sockets are still dialling.
  SendConnect(C);
end;

procedure TScaleWorker.HandleDisconnected(Sender: TObject; Conn: TMqttNetConn);
begin
  // Nothing to clean here: the reactor drops the socket, the context object is
  // released when the worker is freed.
end;

procedure TScaleWorker.HandleData(Sender: TObject; Conn: TMqttNetConn);
var
  C: TLoadConn;
begin
  C := TLoadConn(Conn.UserData);
  if C <> nil then
    ParseConn(C);
end;

procedure TScaleWorker.ParseConn(const C: TLoadConn);
var
  Avail, Total, Got, Take, N: Integer;
  Malformed: Boolean;
  P: PByte;
  Data: TBytes;
  Pkt: TMqttPacket;
begin
  while not Terminated do
  begin
    Avail := C.Conn.ReadQ.Count;
    if Avail <= 0 then
      Exit;
    P := C.Conn.ReadQ.Peek(N);
    if not MqttPeekFrame(P, N, 0, Total, Malformed) then
    begin
      if Malformed then
        AtomicIncrement(ParseErrors);
      Exit;
    end;
    SetLength(Data, Total);
    Got := 0;
    while Got < Total do
    begin
      P := C.Conn.ReadQ.Peek(N);
      if N <= 0 then
        Break;
      Take := Total - Got;
      if Take > N then
        Take := N;
      Move(P^, Data[Got], Take);
      C.Conn.ReadQ.Skip(Take);
      Inc(Got, Take);
    end;
    if Got < Total then
      Exit;
    try
      // Decode with the protocol this run speaks. Hard-coding 3.1.1 made every
      // 5.0 CONNACK (it carries a property-length byte) fail to parse, so the
      // 5.0 run reported errors=target and never subscribed.
      Pkt := MqttDecodePacket(@Data[0], Total, FVersion, 0);
    except
      on E: Exception do
      begin
        AtomicIncrement(ParseErrors);
        Exit;
      end;
    end;
    try
      case Pkt.PacketType of
        mptConnAck:
          if Pkt.ReasonCode = 0 then
            SendSubscribe(C)
          else
            AtomicIncrement(ParseErrors);
        mptSubAck:
          if not C.SubAcked then
          begin
            C.SubAcked := True;
            AtomicIncrement(SubAcked);
          end;
        mptPublish:
          AtomicIncrement(RecvCount);
      end;
    finally
      Pkt.Free;
    end;
  end;
end;

procedure TScaleWorker.Execute;
var
  i: Integer;
  Conn: TMqttNetConn;
  Err: string;
begin
  try
    Reactor.Start;
    i := 0;
    while (not Terminated) and (i < FTarget) do
    begin
      if not Reactor.Connect('127.0.0.1', FPort, Conn, Err) then
      begin
        AtomicIncrement(SetupFailed);
        LastError := Err;
        // Keep going: a single refused socket must not abort the whole run.
        if SetupFailed > 32 then
          Break;
      end;
      Inc(i);
      if (i mod 200) = 0 then
        Sleep(1); // let the UI thread breathe while dialling
    end;

    // Steady state: answer broadcast requests until asked to stop.
    while not Terminated do
    begin
      Sleep(20);
      FLock.Enter;
      try
        if FWantBroadcast then
          DoBroadcast;
      finally
        FLock.Leave;
      end;

    end;
  except
    on E: Exception do
      LastError := E.ClassName + ': ' + E.Message;
  end;
end;

{ TFormScale }

constructor TFormScale.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // The .dfm streams six stat cells as separate fields; rebind them to arrays
  // so UpdateStats can loop.
  FStatCell[0] := FStatCell0;
  FStatCell[1] := FStatCell1;
  FStatCell[2] := FStatCell2;
  FStatCell[3] := FStatCell3;
  FStatCell[4] := FStatCell4;
  FStatCell[5] := FStatCell5;
  FStatCap[0] := FStatCap0;
  FStatCap[1] := FStatCap1;
  FStatCap[2] := FStatCap2;
  FStatCap[3] := FStatCap3;
  FStatCap[4] := FStatCap4;
  FStatCap[5] := FStatCap5;
  FStatVal[0] := FStatVal0;
  FStatVal[1] := FStatVal1;
  FStatVal[2] := FStatVal2;
  FStatVal[3] := FStatVal3;
  FStatVal[4] := FStatVal4;
  FStatVal[5] := FStatVal5;

  ParseCommandLine;
  StartBroker;

  if not FShotPath.IsEmpty then
  begin
    // Give the unattended screenshot a curve with shape and a fan-out count.
    FEdTarget.Text := '1500';
    StartLoad(1500);
    Sleep(1200);
    BtnBroadcastClick(nil);
  end;
end;

destructor TFormScale.Destroy;
begin
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  StopLoad;
  if FBroker <> nil then
  begin
    FBroker.Stop;
    FreeAndNil(FBroker);
  end;
  inherited Destroy;
end;

function TFormScale.VersionFromCombo: TMqttVersion;
begin
  if FCbVersion = nil then
    Exit(mvMqtt311);
  case FCbVersion.ItemIndex of
    0: Result := mvMqtt31;
    2: Result := mvMqtt5;
  else
    Result := mvMqtt311;
  end;
end;

procedure TFormScale.StartBroker;
var
  Err: string;
  Workers: Integer;
begin
  Workers := StrToIntDef(Trim(FEdWorkers.Text), 8);
  if Workers < 1 then
    Workers := 1;
  if Workers > 64 then
    Workers := 64;
  FBroker := TMqttBroker.Create;
  FBroker.WorkerCount := Workers;
  FBroker.MaxConnections := 80000;
  if not FBroker.Start('127.0.0.1', 0, Err) then
  begin
    UiLog('FATAL: broker start failed: ' + Err);
    FreeAndNil(FBroker);
    Exit;
  end;
  FPort := FBroker.Port;
  FEdPort.Text := IntToStr(FPort);
  UiLog(Format('broker listening 127.0.0.1:%d backend=%s workers=%d',
    [FPort, FBroker.TransportBackend, FBroker.WorkerCount]));
end;

procedure TFormScale.StartLoad(const Target: Integer);
begin
  if (FBroker = nil) or (FPort = 0) then
  begin
    UiLog('start skipped: broker is not running');
    Exit;
  end;
  if FRunning then
    Exit;

  FTargetNow := Target;
  FWorker := TScaleWorker.Create(FPort, Target, VersionFromCombo);
  FRunning := True;
  // The stopwatch used to be set only on the -shot path, so a run started by
  // hand showed a "耗时" of ~127 years (epoch 0 minus now).
  FStartTick := Now;
  FReachedTick := 0;
  FBtnStart.Enabled := False;
  FBtnStop.Enabled := True;
  FBtnBroadcast.Enabled := True;
  SetLength(FSamples, 0);
  FLight.Brush.Color := $00D08000;
  FState.Caption := Format('压测中 目标 %d', [Target]);
  FState.Font.Color := $00D08000;
  UiLog(Format('start: target=%d reactor=%s version=%s', [Target, FWorker.Reactor.BackendName,
    VersionTagOf(VersionFromCombo)]));
  FWorker.Start;
end;

procedure TFormScale.StopLoad;
begin
  if FWorker <> nil then
  begin
    FWorker.Terminate;
    FWorker.WaitFor;
    UiLog(Format('stopped: connected=%d subscribed=%d copies=%d',
      [FWorker.Connected, FWorker.SubAcked, FWorker.RecvCount]));
    FreeAndNil(FWorker);
  end;
  FRunning := False;
  FBtnStart.Enabled := True;
  FBtnStop.Enabled := False;
  FBtnBroadcast.Enabled := False;
  FLight.Brush.Color := $00BDBDBD;
  FState.Caption := '空闲';
  FState.Font.Color := $00606060;
  // Keep the last counters and the stopwatch reading: wiping them to 0 makes a
  // finished run look like it never happened.
  FChart.Invalidate;
end;

procedure TFormScale.BtnStartClick(Sender: TObject);
var
  N: Integer;
begin
  N := StrToIntDef(Trim(FEdTarget.Text), 2000);
  if N < 10 then
    N := 10;
  if N > 50000 then
    N := 50000;
  if FBroker = nil then
    StartBroker; // rebind only when a previous stop actually tore it down
  StartLoad(N);
end;

procedure TFormScale.BtnStopClick(Sender: TObject);
begin
  StopLoad;
end;

procedure TFormScale.BtnBroadcastClick(Sender: TObject);
begin
  if FWorker = nil then
    Exit;
  FWorker.RequestBroadcast(CTopic, 'fanout-' + FormatDateTime('hh:nn:ss', Now));
  UiLog('broadcast requested on ' + CTopic);
end;

procedure TFormScale.PushSample(const V: Integer);
var
  n: Integer;
begin
  n := Length(FSamples);
  if n >= CMaxSamples then
  begin
    Move(FSamples[1], FSamples[0], (CMaxSamples - 1) * SizeOf(Integer));
    Dec(n);
  end;
  SetLength(FSamples, n + 1);
  FSamples[n] := V;
end;

procedure TFormScale.TimerTick(Sender: TObject);
begin
  if FClosing then
    Exit;

  if (not FClickDone) and (not FClickPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 1200) then
  begin
    // Set first: the pump inside the pass lets this timer tick again.
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

  if FRunning and (FWorker <> nil) then
  begin
    PushSample(FWorker.SubAcked);
    UpdateStats;
    FChart.Invalidate;
    // A line per second in the log doubles as the progress readout a person
    // can follow, and as the only machine-readable trace of the run.
    if MilliSecondsBetween(FLastProgress, Now) >= 1000 then
    begin
      FLastProgress := Now;
      UiLog(Format('progress: tcp=%d subscribed=%d/%d copies=%d errors=%d',
        [FWorker.Connected, FWorker.SubAcked, FTargetNow, FWorker.RecvCount,
         FWorker.ParseErrors]));
    end;
  end;

  if (not FShotDone) and (not FShotPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 5000) then
  begin
    FShotDone := True;
    Snapshot(FShotPath);
    Close;
  end;
end;

procedure TFormScale.UpdateStats;
var
  Elapsed: Double;
  Ref: TDateTime;
begin
  if FWorker = nil then
    Exit;
  FStatVal[0].Caption := IntToStr(FWorker.Connected);
  FStatVal[1].Caption := IntToStr(FWorker.SubAcked);
  FStatVal[2].Caption := IntToStr(FWorker.RecvCount);
  FStatVal[3].Caption := IntToStr(FWorker.ParseErrors);
  if FBroker <> nil then
    FStatVal[4].Caption := IntToStr(FBroker.ClientCount);
  if (FState.Caption <> '') and (FWorker.SubAcked >= FTargetNow) and (FTargetNow > 0) then
  begin
    // Freeze the stopwatch at the moment the last subscriber got its SUBACK:
    // "耗时" is time-to-target, not window uptime.
    if FReachedTick = 0 then
      FReachedTick := Now;
    FLight.Brush.Color := $0040A040;
    FState.Caption := Format('已达目标 %d', [FTargetNow]);
    FState.Font.Color := $0040A040;
  end;
  Ref := Now;
  if FReachedTick <> 0 then
    Ref := FReachedTick;
  Elapsed := MilliSecondsBetween(FStartTick, Ref) / 1000;
  if Elapsed < 0.1 then
    Elapsed := 0.1;
  FStatVal[5].Caption := Format('%.1f s', [Elapsed]);
end;

procedure TFormScale.ChartPaint(Sender: TObject);
var
  C: TCanvas;
  W, H, i, n, MaxV, x, y, y0: Integer;
begin
  C := FChart.Canvas;
  W := FChart.Width;
  H := FChart.Height;
  C.Brush.Color := clWhite;
  C.FillRect(Rect(0, 0, W, H));
  if (W < 40) or (H < 40) then
    Exit;

  // y axis grid
  C.Pen.Color := $00E6E6E6;
  for i := 1 to 4 do
  begin
    y := H * i div 5;
    C.MoveTo(0, y);
    C.LineTo(W, y);
  end;
  C.Pen.Color := $00CFCFCF;
  C.MoveTo(0, H - 1);
  C.LineTo(W, H - 1);

  n := Length(FSamples);
  MaxV := Max(FTargetNow, 10);
  for i := 0 to n - 1 do
    if FSamples[i] > MaxV then
    begin
      MaxV := FSamples[i];
    end;

  // target line
  if FTargetNow > 0 then
  begin
    y0 := H - 1 - (H - 2) * FTargetNow div MaxV;
    C.Pen.Color := $00B0B0B0;
    C.Pen.Style := psDot;
    C.MoveTo(0, y0);
    C.LineTo(W, y0);
    C.Pen.Style := psSolid;
    C.Font.Color := $00909090;
    C.TextOut(4, Max(0, y0 - 16), 'target ' + IntToStr(FTargetNow));
  end;

  if n >= 2 then
  begin
    C.Pen.Color := $00C06000;
    C.Pen.Width := 2;
    for i := 0 to n - 1 do
    begin
      x := (W - 1) * i div (n - 1);
      y := H - 1 - (H - 2) * FSamples[i] div MaxV;
      if i = 0 then
        C.MoveTo(x, y)
      else
        C.LineTo(x, y);
    end;
    C.Pen.Width := 1;
  end;

  C.Font.Color := $00303030;
  if n > 0 then
    C.TextOut(4, 4, Format('now %d / max %d', [FSamples[n - 1], MaxV]))
  else
    C.TextOut(4, 4, 'no samples yet - press Start');
end;

procedure TFormScale.UiLog(const Text: string);
begin
  if (FLog = nil) or FClosing then
    Exit;
  FLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text);
  while FLog.Lines.Count > CMaxLog do
    FLog.Lines.Delete(0);
end;

procedure TFormScale.Snapshot(const FileName: string);
var
  Bmp: TBitmap;
  Png: TPngImage;
begin
  Bmp := TBitmap.Create;
  Png := TPngImage.Create;
  try
    // Paint the live window, then store PNG: a raw BMP of this size is ~3 MB.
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

{ Command line and artifacts }

/// Base name of the running executable, e.g. "_1104_MqttScaleDemo".
procedure TFormScale.Pump(const Ms: Integer);
var
  T0: TDateTime;
begin
  T0 := Now;
  while MilliSecondsBetween(T0, Now) < Ms do
  begin
    Sleep(20);
    Application.ProcessMessages;
  end;
end;

{ Presses start, broadcast and stop in that order and records what the counters
  and the state light did, which is what a person would judge the demo by. }
procedure TFormScale.RunClickPass(const FileName: string);
const
  CTarget = 1200;
var
  SL: TStringList;
  Pass, Fail: Integer;
  T0: TDateTime;
  Reached: Boolean;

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

  function StatsLine: string;
  var
    k: Integer;
  begin
    Result := '';
    for k := 0 to 5 do
    begin
      if k > 0 then
        Result := Result + ' | ';
      Result := Result + FStatCap[k].Caption + '=' + FStatVal[k].Caption;
    end;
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

begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('=== ' + ExeBaseName + ' / button pass ===');
    SL.Add(Format('wiring before: start=%s stop=%s broadcast=%s',
      [BoolToStr(FBtnStart.Enabled, True), BoolToStr(FBtnStop.Enabled, True),
       BoolToStr(FBtnBroadcast.Enabled, True)]));
    Check('broadcast is disabled while idle', 'broadcast=' +
      BoolToStr(FBtnBroadcast.Enabled, True), not FBtnBroadcast.Enabled);

    // A target is typed in exactly the way a person would before pressing start.
    FEdTarget.Text := IntToStr(CTarget);
    FBtnStart.Click;
    Pump(400);
    Check('start button starts the load', Format('state="%s" stop=%s broadcast=%s',
      [FState.Caption, BoolToStr(FBtnStop.Enabled, True),
       BoolToStr(FBtnBroadcast.Enabled, True)]),
      FRunning and FBtnStop.Enabled and FBtnBroadcast.Enabled);

    // Wait for the subscribers to be acknowledged instead of assuming a speed.
    T0 := Now;
    Reached := False;
    while MilliSecondsBetween(T0, Now) < 60000 do
    begin
      Pump(250);
      if Pos('已达目标', FState.Caption) > 0 then
      begin
        Reached := True;
        Break;
      end;
    end;
    SL.Add('  counters: ' + StatsLine);
    Check('subscribers reach the target', Format('%d/%d in %s',
      [StrToIntDef(FStatVal[1].Caption, 0), CTarget, FStatVal[5].Caption]),
      Reached and (StrToIntDef(FStatVal[1].Caption, 0) >= CTarget));

    FBtnBroadcast.Click;
    Pump(1500);
    Check('broadcast button is accepted', Format('log="%s"',
      [FLog.Lines[FLog.Lines.Count - 1]]), LogHas('broadcast requested'));
    SL.Add('  counters after broadcast: ' + StatsLine);

    FBtnStop.Click;
    Pump(800);
    Check('stop button returns to idle', Format('state="%s" start=%s stop=%s',
      [FState.Caption, BoolToStr(FBtnStart.Enabled, True),
       BoolToStr(FBtnStop.Enabled, True)]),
      (not FRunning) and FBtnStart.Enabled and (not FBtnStop.Enabled));
    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SL.SaveToFile(FileName, TEncoding.UTF8);
  finally
    SL.Free;
  end;
  Close;
end;

function TFormScale.ExeBaseName: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
end;

function TFormScale.DefaultShotPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_screen.png';
end;

function TFormScale.RunLogPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_run.log';
end;

function TFormScale.DefaultClickPath: string;
begin
  Result := ChangeFileExt(ParamStr(0), '') + '_click.txt';
end;

procedure TFormScale.ParseCommandLine;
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
      if (Length(P) > 5) and (P[6] = ':') then
        FShotPath := Copy(P, 7, MaxInt)
      else
        FShotPath := DefaultShotPath;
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
            if W < Constraints.MinWidth then
              Constraints.MinWidth := W;
            if H < Constraints.MinHeight then
              Constraints.MinHeight := H;
            ClientWidth := W;
            ClientHeight := H;
          end;
        except
          // A malformed -size is ignored on purpose: the .dfm size still wins.
        end;
    end
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := DefaultClickPath;
  end;
end;

/// Writes "<exe>_run.log": run parameters, final counters, the sample curve and
/// the whole load log. Everything lands next to the .exe only.
procedure TFormScale.SaveArtifacts;
var
  L: TStringList;
  i: Integer;
  Peak: Integer;
  S: string;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ParamStr(0));
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    L.Add('protocol   : ' + FCbVersion.Text);
    L.Add('target     : ' + FEdTarget.Text + ' workers=' + FEdWorkers.Text +
      ' port=' + FEdPort.Text);
    L.Add('state      : ' + FState.Caption);
    if FWorker <> nil then
    begin
      L.Add('connected  : ' + IntToStr(FWorker.Connected));
      L.Add('subscribed : ' + IntToStr(FWorker.SubAcked));
      L.Add('copies     : ' + IntToStr(FWorker.RecvCount));
      L.Add('errors     : ' + IntToStr(FWorker.ParseErrors));
      if FWorker.LastError <> '' then
        L.Add('last error : ' + FWorker.LastError);
    end;
    if FBroker <> nil then
      L.Add('broker     : clients=' + IntToStr(FBroker.ClientCount) +
        ' backend=' + FBroker.TransportBackend);
    Peak := 0;
    for i := 0 to High(FSamples) do
      if FSamples[i] > Peak then
        Peak := FSamples[i];
    L.Add('samples    : ' + IntToStr(Length(FSamples)) + ' peak=' + IntToStr(Peak));
    S := '';
    for i := 0 to High(FSamples) do
    begin
      if i > 0 then
        S := S + ',';
      S := S + IntToStr(FSamples[i]);
    end;
    L.Add('curve      : ' + S);
    L.Add('--- load log ---');
    L.AddStrings(FLog.Lines);
    L.SaveToFile(RunLogPath, TEncoding.UTF8);
  finally
    L.Free;
  end;

  if FShotPath.IsEmpty then
    Snapshot(ChangeFileExt(ParamStr(0), '') + '_screen.png');
end;

procedure TFormScale.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  if FClosing then
    Exit;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  // Counters are still live here; Destroy would have torn the worker down.
  SaveArtifacts;
end;

end.
