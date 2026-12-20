unit _1104_MqttScaleDemoForm;

{ Demo 1104 - connection scale bench, Lazarus/FPC edition.

  Ported from demos/delphi/_1104_MqttScaleDemo. The experiment is unchanged:
  this window starts a broker in-process, dials N load sockets through ONE
  reactor, every socket subscribes to bench/#, and one publish fans out to all
  of them. The curve shows the subscriber count over time.

  Port decisions worth knowing:
  * The window itself is streamed from _1104_MqttScaleDemoForm.lfm - no control
    is created in code, so the form can be edited in the IDE.
  * The load worker stays a plain TThread: it owns a reactor and blocks inside
    Connect for the whole dial phase, which does not fit a shared compute pool.
    The reactor inside the library is already a Z.Core TCompute task.
  * Worker counters are plain integers written by the reactor thread and read by
    the 250 ms UI timer. No UI call happens on a worker thread, so no
    MainThreadPost hop is needed here.
  * Text that goes on the wire is assigned through TMqttText.Bytes (see
    Utf8ToMqttText in _1100_Common), because the .Text setter mangles UTF-8 on
    FPC. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, SyncObjs, Types, Math, DateUtils, StrUtils,
  Forms, Controls, Graphics, StdCtrls, ExtCtrls,
  Z.MQTT.Types, Z.MQTT.Buffer, Z.MQTT.Packet, Z.MQTT.Net, Z.MQTT.Broker,
  _1100_Common;

type
  { One synthetic connection: the socket plus the little state the parser needs. }
  TLoadConn = class
  public
    Conn: TMqttNetConn;
    Index: Integer;
    SubAcked: Boolean;
  end;

  { One reactor, N sockets, all subscribed to bench/#.

    Everything here runs on the worker thread or on the reactor thread the
    library spawns; the object never touches a control. }
  TScaleWorker = class(TThread)
  private
    FPort: Word;
    FTarget: Integer;
    { Wire format every synthetic connection speaks; all clients of one run
      share it so numbers stay comparable between runs. }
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
    { Thread safe request; the worker performs the send on its own thread. }
    procedure RequestBroadcast(const ATopic, APayload: string);
  end;

  TFormScale = class(TForm)
    { Published: streamed from _1104_MqttScaleDemoForm.lfm. }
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
    FStats: TPanel;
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
    { Event handlers bound from the .lfm; only published methods can be bound. }
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure FormResize(Sender: TObject);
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
    { Window size asked for on the command line; applied in OnShow because LCL
      ignores ClientWidth set before the handle exists. }
    FWantW: Integer;
    FWantH: Integer;
    { -click:<file> presses start, broadcast and stop instead of calling the
      internals, so the button wiring can be proven without a tester present. }
    FClickPath: string;
    FClickDone: Boolean;
    procedure RunClickPass(const FileName: string);
    procedure PushSample(const V: Integer);
    procedure LayoutStats;
    procedure UpdateStats;
    procedure UiLog(const Text_: string);
    procedure Snapshot(const FileName: string);
    procedure StartBroker;
    procedure StartLoad(const Target: Integer);
    procedure StopLoad;
    { Reads the protocol combo; 3.1.1 when the combo is not available yet. }
    function VersionFromCombo: TMqttVersion;
    { Artifact / command line plumbing, same contract as the other demos:
      -shot / -shot:<file>, -size:<W>x<H>, -click / -click:<file>. }
    procedure ParseCommandLine;
    function DefaultShotPath: string;
    function RunLogPath: string;
    function DefaultClickPath: string;
    procedure SaveArtifacts;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  FormScale: TFormScale;

implementation

{ FPC's Graphics unit has no RGB() helper (that one lives in the Delphi RTL), so
  colours are composed here once and used by the chart painter. }
function Col(R, G, B: Byte): TColor;
begin
  Result := TColor(R or (G shl 8) or (B shl 16));
end;

{$R *.lfm}

const
  CMaxSamples = 260;
  CTopic = 'bench/x';
  CMaxLog = 300;

{ ---------------------------------------------------------------------------
  Small helpers
  --------------------------------------------------------------------------- }

{ FPC spells the atomic add InterLockedIncrement; keep one wrapper so the call
  sites read like the Delphi original. }
function AtomicInc(var V: Integer): Integer;
begin
  Result := InterLockedIncrement(V);
end;

function VersionTagOf(const V: TMqttVersion): string;
begin
  case V of
    mvMqtt31: Result := '3.1';
    mvMqtt311: Result := '3.1.1';
  else
    Result := '5.0';
  end;
end;

procedure SendRaw(const R: TMqttReactor; const Conn: TMqttNetConn;
  const Data: TBytes);
begin
  if Length(Data) > 0 then
    R.Send(Conn, @Data[0], Length(Data));
end;

{ ---------------------------------------------------------------------------
  TScaleWorker
  --------------------------------------------------------------------------- }

constructor TScaleWorker.Create(const APort: Word; const ATarget: Integer;
  const AVersion: TMqttVersion);
begin
  inherited Create(True); // start suspended; the UI calls Start
  FreeOnTerminate := False;
  FPort := APort;
  FTarget := ATarget;
  FVersion := AVersion;
  FLock := TCriticalSection.Create;
  Reactor := TMqttReactor.Create;
  Reactor.MaxConnections := Max(1024, ATarget + 1024);
  Reactor.TimerInterval := 1000;
  // objfpc needs the address operator for method event values.
  Reactor.OnConnected := @HandleConnected;
  Reactor.OnDisconnected := @HandleDisconnected;
  Reactor.OnData := @HandleData;
end;

destructor TScaleWorker.Destroy;
var
  i: Integer;
begin
  for i := 0 to High(Conns) do
    Conns[i].Free;
  Conns := nil;
  // TMqttReactor.Destroy calls Stop and joins its tasks, so no extra Stop here.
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
    Pkt.ProtocolName := Utf8ToMqttText(MqttVersionProtocolName(FVersion));
    Pkt.ProtocolLevel := MqttVersionLevel(FVersion);
    Pkt.CleanStart := True;
    Pkt.KeepAlive := 0;
    Pkt.ClientID := Utf8ToMqttText('load-' + IntToStr(C.Index));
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
    Sub.Filter := Utf8ToMqttText('bench/#');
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
    Pkt.Topic := Utf8ToMqttText(Topic);
    Pkt.QoS := mqAtMostOnce;
    Pkt.Payload := Utf8BytesOf(Payload);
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
  AtomicInc(Connected);
  { The TCP connect already succeeded; CONNECT goes out immediately so the
    broker can start its handshake while later sockets are still dialling. }
  SendConnect(C);
end;

procedure TScaleWorker.HandleDisconnected(Sender: TObject; Conn: TMqttNetConn);
begin
  { Nothing to clean here: the reactor drops the socket and the context object
    is released when the worker is freed. }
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
        AtomicInc(ParseErrors);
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
      { Decode with the protocol this run speaks. Hard-coding 3.1.1 made every
        5.0 CONNACK (it carries a property length byte) fail to parse, so the
        5.0 run reported errors=target and never subscribed. }
      Pkt := MqttDecodePacket(@Data[0], Total, FVersion, 0);
    except
      on E: Exception do
      begin
        AtomicInc(ParseErrors);
        Exit;
      end;
    end;
    try
      case Pkt.PacketType of
        mptConnAck:
          if Pkt.ReasonCode = 0 then
            SendSubscribe(C)
          else
            AtomicInc(ParseErrors);
        mptSubAck:
          if not C.SubAcked then
          begin
            C.SubAcked := True;
            AtomicInc(SubAcked);
          end;
        mptPublish:
          AtomicInc(RecvCount);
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
        AtomicInc(SetupFailed);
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

{ ---------------------------------------------------------------------------
  TFormScale
  --------------------------------------------------------------------------- }

constructor TFormScale.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  { The .lfm streams six stat cells as separate fields; rebind them to arrays
    so UpdateStats can loop. }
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

  FStartTick := Now;
  FLastProgress := Now;
  ParseCommandLine;
  StartBroker;

  if FShotPath <> '' then
  begin
    { Give the unattended screenshot a curve with shape and a fan out count. }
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

procedure TFormScale.FormShow(Sender: TObject);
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
  LayoutStats;
end;

procedure TFormScale.FormResize(Sender: TObject);
begin
  LayoutStats;
  if FChart <> nil then
    FChart.Invalidate;
end;

{ Six equal stat cells across the stats strip. The .lfm keeps the design
  positions; this only redistributes them when the window is a different width. }
procedure TFormScale.LayoutStats;
var
  i, W, Base, Extra, x: Integer;
begin
  if (FStats = nil) or (FStatCell[0] = nil) then
    Exit;
  W := FStats.ClientWidth;
  if W < 120 then
    Exit;
  Base := W div 6;
  Extra := W - Base * 6;
  x := 0;
  for i := 0 to 5 do
  begin
    FStatCell[i].Left := x;
    FStatCell[i].Top := 0;
    FStatCell[i].Width := Base + Ord(i = 5) * Extra;
    FStatCell[i].Height := FStats.ClientHeight;
    Inc(x, FStatCell[i].Width);
  end;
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
  { The stopwatch used to be set only on the -shot path, so a run started by
    hand showed a "耗时" of ~127 years (epoch 0 minus now). }
  FStartTick := Now;
  FReachedTick := 0;
  FLastProgress := Now;
  FBtnStart.Enabled := False;
  FBtnStop.Enabled := True;
  FBtnBroadcast.Enabled := True;
  SetLength(FSamples, 0);
  FLight.Brush.Color := $00D08000;
  FState.Caption := Format('压测中 目标 %d', [Target]);
  FState.Font.Color := $00D08000;
  UiLog(Format('start: target=%d reactor=%s version=%s',
    [Target, FWorker.Reactor.BackendName, VersionTagOf(VersionFromCombo)]));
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
  { Keep the last counters and the stopwatch reading: wiping them to 0 makes a
    finished run look like it never happened. }
  if FChart <> nil then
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

  if (not FClickDone) and (FClickPath <> '') and
     (MilliSecondsBetween(FStartTick, Now) >= 1200) then
  begin
    { Set first: the pump inside the pass lets this timer tick again. }
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;

  if FRunning and (FWorker <> nil) then
  begin
    PushSample(FWorker.SubAcked);
    UpdateStats;
    FChart.Invalidate;
    { A line per second in the log doubles as the progress readout a person can
      follow, and as the only machine readable trace of the run. }
    if MilliSecondsBetween(FLastProgress, Now) >= 1000 then
    begin
      FLastProgress := Now;
      UiLog(Format('progress: tcp=%d subscribed=%d/%d copies=%d errors=%d',
        [FWorker.Connected, FWorker.SubAcked, FTargetNow, FWorker.RecvCount,
         FWorker.ParseErrors]));
    end;
  end;

  if (not FShotDone) and (FShotPath <> '') and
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
  if (FState.Caption <> '') and (FWorker.SubAcked >= FTargetNow) and
     (FTargetNow > 0) then
  begin
    { Freeze the stopwatch at the moment the last subscriber got its SUBACK:
      "耗时" is time to target, not window uptime. }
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
  Pts, Data: array of TPoint;
begin
  C := FChart.Canvas;
  W := FChart.Width;
  H := FChart.Height;
  C.Brush.Color := clWhite;
  C.Brush.Style := bsSolid;
  C.FillRect(Rect(0, 0, W, H));
  if (W < 40) or (H < 40) then
    Exit;

  n := Length(FSamples);
  { A hard target line on the very top edge hides the curve and the grid, so the
    scale gets 15% headroom above the peak - the plot then shows the run sitting
    just under the target instead of a solid block. }
  MaxV := Max(FTargetNow, 10);
  for i := 0 to n - 1 do
    if FSamples[i] > MaxV then
      MaxV := FSamples[i];
  MaxV := Max(10, (MaxV * 115) div 100);

  if n >= 1 then
  begin
    { Two arrays: the fill closes down to the x axis, the outline only follows
      the samples. Drawing the closing edges with the accent pen drew a frame
      around the plot and made a saturated run look like a solid box. }
    SetLength(Data, n);
    for i := 0 to n - 1 do
    begin
      if n > 1 then
        x := (W - 1) * i div (n - 1)
      else
        x := W - 1; // a single sample is drawn as a full width bar
      y := H - 1 - (H - 2) * FSamples[i] div MaxV;
      Data[i] := Point(x, y);
    end;
    SetLength(Pts, n + 2);
    Pts[0] := Point(0, H - 1);
    for i := 0 to n - 1 do
      Pts[i + 1] := Data[i];
    Pts[n + 1] := Point(Data[n - 1].X, H - 1);
    C.Brush.Color := Col(232, 242, 252); // pale blue wash under the curve
    C.Pen.Color := Col(232, 242, 252);   // no dark seam around the fill
    C.Pen.Width := 1;
    C.Polygon(Pts);
  end;

  // y axis grid on top of the wash so the readings stay readable
  C.Pen.Color := Col(210, 214, 220);
  for i := 1 to 4 do
  begin
    y := H * i div 5;
    C.MoveTo(0, y);
    C.LineTo(W, y);
  end;
  C.Pen.Color := Col(180, 185, 192);
  C.MoveTo(0, H - 1);
  C.LineTo(W, H - 1);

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
    C.TextOut(Max(4, W - 110), Min(H - 20, y0 + 3), 'target ' + IntToStr(FTargetNow));
  end;

  if n >= 1 then
  begin
    C.Brush.Style := bsClear;
    C.Pen.Color := Col(30, 110, 200);
    C.Pen.Width := 2;
    if n > 1 then
      C.Polyline(Data)
    else
      C.Ellipse(Data[0].X - 3, Data[0].Y - 3, Data[0].X + 3, Data[0].Y + 3);
    C.Pen.Width := 1;
    C.Brush.Style := bsSolid;
  end;

  { Scale labels on the right edge: without them the wash shows a shape but no
    numbers, so a reader cannot tell 1500 from 15. }
  C.Font.Color := Col(110, 115, 122);
  C.Brush.Style := bsClear;
  C.TextOut(Max(4, W - 60), 4, IntToStr(MaxV));
  C.TextOut(Max(4, W - 24), H - 22, '0');
  C.Brush.Style := bsSolid;

  C.Font.Color := $00303030;
  if n > 0 then
    C.TextOut(4, 4, Format('now %d / max %d', [FSamples[n - 1], MaxV]))
  else
    C.TextOut(4, 4, 'no samples yet - press Start');
end;

procedure TFormScale.UiLog(const Text_: string);
begin
  if (FLog = nil) or FClosing then
    Exit;
  FLog.Lines.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text_);
  while FLog.Lines.Count > CMaxLog do
    FLog.Lines.Delete(0);
end;

procedure TFormScale.Snapshot(const FileName: string);
begin
  SnapshotForm(Self, FileName);
end;

{ Presses start, broadcast and stop in that order and records what the counters
  and the state light did, which is what a person would judge the demo by. }
procedure TFormScale.RunClickPass(const FileName: string);
const
  { 800 keeps the unattended pass inside a minute on a busy machine; the button
    wiring is what this proves, not the peak rate. }
  CTarget = 800;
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
    PumpMessages(400);
    Check('start button starts the load',
      Format('state="%s" stop=%s broadcast=%s',
        [FState.Caption, BoolToStr(FBtnStop.Enabled, True),
         BoolToStr(FBtnBroadcast.Enabled, True)]),
      FRunning and FBtnStop.Enabled and FBtnBroadcast.Enabled);

    // Wait for the subscribers to be acknowledged instead of assuming a speed.
    T0 := Now;
    Reached := False;
    while MilliSecondsBetween(T0, Now) < 60000 do
    begin
      PumpMessages(250);
      if Pos('已达目标', FState.Caption) > 0 then
      begin
        Reached := True;
        Break;
      end;
    end;
    SL.Add('  counters: ' + StatsLine);
    Check('subscribers reach the target',
      Format('%d/%d in %s',
        [StrToIntDef(FStatVal[1].Caption, 0), CTarget, FStatVal[5].Caption]),
      Reached and (StrToIntDef(FStatVal[1].Caption, 0) >= CTarget));

    FBtnBroadcast.Click;
    PumpMessages(1500);
    Check('broadcast button is accepted',
      Format('log="%s"', [FLog.Lines[FLog.Lines.Count - 1]]),
      LogHas('broadcast requested'));
    SL.Add('  counters after broadcast: ' + StatsLine);

    FBtnStop.Click;
    PumpMessages(800);
    Check('stop button returns to idle',
      Format('state="%s" start=%s stop=%s',
        [FState.Caption, BoolToStr(FBtnStart.Enabled, True),
         BoolToStr(FBtnStop.Enabled, True)]),
      (not FRunning) and FBtnStart.Enabled and (not FBtnStop.Enabled));
    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
  finally
    SL.Free;
  end;
  Close;
end;

function TFormScale.DefaultShotPath: string;
begin
  Result := ExeSideFile('_screen.png');
end;

function TFormScale.RunLogPath: string;
begin
  Result := ExeSideFile('_run.log');
end;

function TFormScale.DefaultClickPath: string;
begin
  Result := ExeSideFile('_click.txt');
end;

procedure TFormScale.ParseCommandLine;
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
            FWantW := W;
            FWantH := H;
          end;
        except
          { A malformed -size is ignored on purpose: the .lfm size still wins. }
        end;
    end
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := DefaultClickPath;
  end;
end;

{ Writes "<exe>_run.log": run parameters, final counters, the sample curve and
  the whole load log. Everything lands next to the .exe only. }
procedure TFormScale.SaveArtifacts;
var
  L: TStringList;
  i: Integer;
  Peak: Integer;
  S: string;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ExeBaseName);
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
    L.Add('samples    : ' + IntToStr(Length(FSamples)) + ' peak=' +
      IntToStr(Peak));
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
    SaveTextFile(L, RunLogPath);
  finally
    L.Free;
  end;

  { The click pass clears the panes before it closes, so a close-time picture
    would show an empty window. Only a plain run or -shot owns this file. }
  if (FShotPath = '') and (FClickPath = '') then
    Snapshot(DefaultShotPath);
end;

procedure TFormScale.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FClosing then
    Exit;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  { Counters are still live here; Destroy would have torn the worker down. }
  SaveArtifacts;
end;

end.
