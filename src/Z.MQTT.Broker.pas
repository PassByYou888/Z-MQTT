{
  Z.MQTT.Broker - MQTT 3.1.1 / 5.0 broker engine on top of Z.MQTT.Net.

  Responsibilities:
    * accept CONNECT (3.1.1 and 5.0), keepalive supervision, wills;
    * session store keyed by client id with clean start / session expiry;
    * subscription trie with + and # wildcards, no local, retain as
      published, retained message delivery and shared subscriptions;
    * full QoS 0/1/2 flows in both directions with packet id bookkeeping;
    * offline queueing for persistent sessions.

  All protocol handling runs on the reactor thread, therefore the client and
  session maps are single threaded by construction. Start/Stop are the only
  entry points intended for other threads.
}

unit Z.MQTT.Broker;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

// Text that travels on the wire (topic, filter, client id, user name, password)
// is held in TMqttText, which is UTF8String on both compilers. The caller's own
// string type is untouched: FPC keeps AnsiString, Delphi keeps UnicodeString,
// and the library converts once where the two meet. See Z.MQTT.Types.

interface

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  SysUtils, Z.Core,
  Z.MQTT.Types, Z.MQTT.Buffer, Z.MQTT.Collections, Z.MQTT.Packet,
  Z.MQTT.Topic, Z.MQTT.Session, Z.MQTT.Net;

const
  MQTT_BROKER_DEFAULT_PORT = 1883;
  MQTT_BROKER_MAX_PACKET = 256 * 1024 * 1024;
  MQTT_BROKER_DEFAULT_MAX_CONNECTIONS = 20000;

type
  TMqttBrokerPhase = (mbpWaitConnect, mbpReady, mbpClosed);

  TMqttBrokerClient = class(TCore_Object_Intermediate)
  public
    Conn: TMqttNetConn;
    Reactor: TMqttReactor;   // the loop that owns Conn; only it may touch Conn
    Session: TMqttSession;
    Seq: UInt64;             // unique per context; survives nothing, identifies it
    /// Position inside the owning worker's client list. Kept so that removing a
    /// connection costs O(1) instead of a linear search: with 100k sockets a
    /// disconnect storm otherwise costs hundreds of millions of pointer compares.
    Slot: Integer;
    Phase: TMqttBrokerPhase;
    Version: TMqttVersion; // known before Session exists: rejections need it
    KeepAlive: Word;
    LastPacket: UInt64;
    ConnectedAt: UInt64;
    CleanDisconnect: Boolean;
    SuppressWill: Boolean;
    UserName: TMqttText;
    Addr: string;
    constructor Create;
    destructor Destroy; override;
    /// Number of contexts alive in this process. A broker that has been stopped
    /// must leave zero behind; the value is exposed so that a leak shows up in
    /// a test instead of only in a heap dump. Thread safe: contexts are created
    /// and freed on worker threads.
    class function LiveCount: Integer;
  end;

  TMqttBrokerDeliverTarget = record
    Sess: TMqttSession;
    QoS: Byte;
    RAP: Boolean;
    SubID: UInt32;
  end;
  TMqttBrokerDeliverTargets = array of TMqttBrokerDeliverTarget;

  /// One delivery, snapshotted under the state lock and executed after it is
  /// released. Holds only plain values, so no reference counted data is shared
  /// between the thread that published and the thread that writes the socket.
  TMqttBrokerSend = record
    Conn: TMqttNetConn;
    Version: TMqttVersion;
    QoS: Byte;
    Retain: Boolean;
    PacketID: Word;
    Limit: Integer;          // effective maximum packet size for this client
  end;
  TMqttBrokerSends = array of TMqttBrokerSend;

  /// One encoded packet that is ready to be written. Packets are encoded while
  /// the state lock is held, but the write itself happens after the lock is
  /// released: the lock order is reactor -> state, never the other way round,
  /// because a reactor takes its own lock around every callback it fires.
  TMqttBrokerOutPacket = class(TCore_Object_Intermediate)
  public
    Reactor: TMqttReactor;   // owner of Conn, the only thread allowed to send
    Conn: TMqttNetConn;
    Data: TBytes;
  end;

  /// Nesting-safe lock used for the shared protocol state. A handler may call
  /// back into the broker (publish from OnMessage, for example) on the same
  /// thread, which must not deadlock, so re-entry by the owning thread is
  /// allowed. Recursion is tracked here instead of relying on the platform
  /// critical section being recursive.
  TMqttNestedLock = class(TCore_Object_Intermediate)
  private
    FGate: TCritical;
    // NativeUInt, not TThreadID: FPC 3.2.3 on FreeBSD 15.1 declares TThreadID as a
    // distinct 8-byte type with no comparison or assignment from 0, so the
    // owner check below would not compile there. The stored value is the same.
    FOwner: NativeUInt;
    FDepth: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Enter;
    procedure Leave;
  end;

  TMqttBrokerClientEvent = procedure(Sender: TCore_Object; const ClientID: string) of object;  TMqttBrokerMessageEvent = procedure(Sender: TCore_Object; const ClientID, Topic: string;
    const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean) of object;
  /// Return False to reject the connection (bad credentials).
  TMqttBrokerAuthEvent = function(Sender: TCore_Object; const ClientID, UserName, Password: string): Boolean of object;

  TMqttBrokerBatchJob = class;

  TMqttBroker = class(TCore_Object_Intermediate)
  private
    FLock: TCritical;      // lifecycle only: Start / Stop / worker list
    FState: TMqttNestedLock;      // protocol state shared by all workers
    FErrLock: TCritical;   // leaf lock for FLastError only
    FWorkers: array of TMqttReactor;
    FWorkerClients: array of TCore_List; // per worker TMqttBrokerClient list, owner thread only
    FWorkerCount: Integer;
    FNextWorker: Integer;
    // Both maps are Z.Core TBig_Hash_Pair_Pool hash tables, not sorted string
    // lists: a disconnect storm removes 100k entries while every worker holds
    // FState, and list-style deletion shifts the whole pointer array on each
    // removal (O(n)), which turned a 100k teardown into 90 seconds
    FClients: TMqttStrMap;   // ClientID -> TMqttBrokerClient (all workers, under FState)
    FSessions: TMqttStrMap;  // ClientID -> TMqttSession, owns sessions
    FTree: TMqttTopicTree;
    /// Shared subscription alternation state: (group#1filter) -> last served
    /// index + 1, so 0 never appears and nil means "not seen yet". Keyed by
    /// TMqttText: a TStringList would hand the key back as a native string,
    /// which on FPC converts UTF-8 to the system code page.
    FSharedCursor: TMqttStrMap;
    FPort: Word;
    FRunning: Boolean;
    FGlobalClients: Integer;      // live contexts across all workers (under FState)
    FNextSeq: Int64;              // context identity, atomic
    FNextSessionID: Int64;        // session identity, atomic
    FBySessionID: TMqttPtrMap;    // session id -> TMqttSession, under FState
    FMaxConnections: Integer;
    FMaxPacketSize: Integer;
    FAllowAnonymous: Boolean;
    FOnClientConnected: TMqttBrokerClientEvent;
    FOnClientDisconnected: TMqttBrokerClientEvent;
    FOnMessage: TMqttBrokerMessageEvent;
    FOnAuthenticate: TMqttBrokerAuthEvent;
    FOnLog: TMqttLogEvent;
    FLogLevel: TMqttLogLevel;
    FMsgIn: Int64;
    FMsgOut: Int64;
    FMsgDropped: Int64;
    // Diagnostic pair: PUBLISH frames handed to the transport and the payload
    // bytes they carried. Comparing these with the subscriber side separates a
    // wire loss from a parser loss without guessing.
    FPubDelivered: Int64;
    FPubBytesDelivered: Int64;
    FLastError: string;
    FForcePoll: Boolean;
    function GetTransportBackend: string;
    function GetTransportDetail: string;
    function GetTransportError: string;
    procedure SetForcePoll(const Value: Boolean);
    function GetClientCount: Integer;
    function GetSessionCount: Integer;
    function GetRetainedCount: Integer;
    function GetWorkerCount: Integer;
    procedure SetWorkerCount(const Value: Integer);
    function WorkerIndexOf(const R: TMqttReactor): Integer;
    function PickWorker(Sender: TCore_Object): TMqttReactor;
    procedure Log(const Level: TMqttLogLevel; const Text: string);
    procedure ReactorConnected(Sender: TCore_Object; Conn: TMqttNetConn);
    procedure ReactorDisconnected(Sender: TCore_Object; Conn: TMqttNetConn);
    procedure ReactorData(Sender: TCore_Object; Conn: TMqttNetConn);
    procedure ReactorTimer(Sender: TCore_Object; NowTick: UInt64);
    procedure HandleFrame(const Ctx: TMqttBrokerClient; const Data: PByte; const Len: Integer);
    procedure HandleConnect(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandlePublish(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandleSubscribe(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandleUnsubscribe(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandlePubAck(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandlePubRec(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandlePubRel(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandlePubComp(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure HandleDisconnect(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);

    function FindClientBySession(const S: TMqttSession): TMqttBrokerClient;
    function FindClientByID(const ClientID: TMqttText): TMqttBrokerClient;
    function SessionOf(const ClientID: TMqttText): TMqttSession;
    function NewSession(const ClientID: TMqttText; const Version: TMqttVersion): TMqttSession;
    procedure DropSession(const S: TMqttSession);
    /// Drop from the lookup tables without freeing; the owning context frees.
    procedure DetachSession(const S: TMqttSession);

    procedure SendPacket(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
    procedure SendConnAck(const Ctx: TMqttBrokerClient; const Present: Boolean; const Code: Byte);
    procedure SendSimpleAck(const Ctx: TMqttBrokerClient; const PType: TMqttPacketType;
      const PacketID: Word; const Code: Byte);
    procedure CloseWithError(const Ctx: TMqttBrokerClient; const Code: Byte; const Text: string);

    // Outbox: encoded packets are attached while the state lock is held and
    // flushed after it is released, see TMqttBrokerOutPacket.
    procedure BoxAdd(const Box: TCore_List; const R: TMqttReactor;
      const Conn: TMqttNetConn; var Data: TBytes);
    procedure FlushBox(const Box: TCore_List);
    procedure FreeBox(const Box: TCore_List);

    procedure PublishInternal(const Topic: TMqttText; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean; const Publisher: TMqttSession;
      const ClientID: TMqttText);
    procedure DeliverShared(const SharedEntries: TCore_List; const Publisher: TMqttSession;
      var Targets: TMqttBrokerDeliverTargets; var TargetCount: Integer);
    procedure DeliverRetained(const Ctx: TMqttBrokerClient; const Sub: TMqttSubscription;
      const IsNew: Boolean; const Box: TCore_List);
    procedure PublishWill(const Ctx: TMqttBrokerClient);
    /// Store or clear the retained message for a topic. Both the PUBLISH path
    /// and the will path need it; MQTT requires a retained will to be kept for
    /// late subscribers exactly like a retained PUBLISH.
    procedure StoreRetained(const Topic: TMqttText; const Payload: TBytes;
      const QoS: TMqttQoS);
    procedure DrainPending(const Ctx: TMqttBrokerClient);
    /// Job body: deliver one worker's share of a fanout on the owning thread.
    procedure DeliverBatch(const Job: TMqttBrokerBatchJob);
    /// Attach topic/payload to every queued batch and post them.
    procedure PostBatches(const Jobs: TCore_List; const Topic: TMqttText;
      const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
    /// Queue into the session (QoS > 0) or count as dropped. Caller holds FState.
    function QueueOffline(const Sess: TMqttSession; const Topic: TMqttText;
      const Payload: TBytes; const dqos: TMqttQoS; const Retain: Boolean): Boolean;
    /// Find or create the batch that owns deliveries for one worker.
    function FindOrCreateBatch(const Jobs: TCore_List; const R: TMqttReactor): TMqttBrokerBatchJob;
    function EncodeFor(const S: TMqttSession; const Pkt: TMqttPacket; out Data: TBytes): Boolean;
    /// Post work to the worker that owns a connection. Never call a reactor
    /// method directly from a thread that does not own the socket.
    procedure PostToWorker(const R: TMqttReactor; const Job: TMqttReactorJob);
    procedure SetLastError(const Text: string);
    /// Counters are read from any thread; plain Inc would tear on 32 bit.
    function BumpCounter(var Counter: Int64): Int64;
    /// Called on the owning worker: closes the connection of ClientID if that
    /// client is still on reactor R.
    procedure CloseClientHere(const Seq: UInt64; const ClientID: TMqttText;
      const R: TMqttReactor);
    procedure FireConnected(const ClientID: TMqttText);
    procedure FireDisconnected(const ClientID: TMqttText);
    procedure FireMessage(const ClientID, Topic: TMqttText; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean);
  public
    constructor Create;
    destructor Destroy; override;

    function Start(const Host: string; const Port: Word; out ErrorText: string): Boolean;
    procedure Stop;

    property Running: Boolean read FRunning;
    property Port: Word read FPort;
    /// Worker threads serving this broker. 1 means one reactor thread. Each
    /// worker runs its own event loop and owns its own connections.
    property WorkerCount: Integer read GetWorkerCount write SetWorkerCount;
    property MaxConnections: Integer read FMaxConnections write FMaxConnections;
    property MaxPacketSize: Integer read FMaxPacketSize write FMaxPacketSize;
    property AllowAnonymous: Boolean read FAllowAnonymous write FAllowAnonymous;
    property ClientCount: Integer read GetClientCount;
    property SessionCount: Integer read GetSessionCount;
    property RetainedCount: Integer read GetRetainedCount;
    function SessionPending(const ClientID: TMqttText): Integer;
    function HasSession(const ClientID: TMqttText): Boolean;
    property MessagesIn: Int64 read FMsgIn;
    property MessagesOut: Int64 read FMsgOut;
  property PublishesDelivered: Int64 read FPubDelivered;
  property PublishBytesDelivered: Int64 read FPubBytesDelivered;
    property MessagesDropped: Int64 read FMsgDropped;
    property LastError: string read FLastError;
    property LogLevel: TMqttLogLevel read FLogLevel write FLogLevel;
    /// Escape hatch: run the reactor on poll instead of epoll/WSAPoll. Also
    /// used by the capacity tests for A/B measurement.
    property ForcePoll: Boolean read FForcePoll write SetForcePoll;
    /// Diagnostics: transport backend the reactor actually runs on.
    property TransportBackend: string read GetTransportBackend;
    /// Backend detail (epoll payload offset, poll fd count).
    property TransportDetail: string read GetTransportDetail;
    /// Last transport level error reported by the reactor (epoll setup, accept).
    property TransportError: string read GetTransportError;

    property OnClientConnected: TMqttBrokerClientEvent read FOnClientConnected write FOnClientConnected;
    property OnClientDisconnected: TMqttBrokerClientEvent read FOnClientDisconnected write FOnClientDisconnected;
    property OnMessage: TMqttBrokerMessageEvent read FOnMessage write FOnMessage;
    property OnAuthenticate: TMqttBrokerAuthEvent read FOnAuthenticate write FOnAuthenticate;
    property OnLog: TMqttLogEvent read FOnLog write FOnLog;

  end;

  /// Take over: the new connection of a client id was accepted on another
  /// worker, so the old socket has to be closed from the thread that owns it.
  TMqttBrokerCloseJob = class(TMqttReactorJob)
  public
    Broker: TMqttBroker;
    Owner: TMqttReactor;
    Seq: UInt64;
    TargetID: TMqttText;
    procedure Run; override;
  end;

  /// One worker's share of a fanout. A publish that reaches 100k subscribers
  /// spread over 16 workers posts 16 of these instead of 100k single-message
  /// jobs, and the targets are carried as session ids (plain integers) so no
  /// reference counted value is ever shared between threads.
  TMqttBrokerBatchJob = class(TMqttReactorJob)
  public
    Broker: TMqttBroker;
    Owner: TMqttReactor;
    Topic: TMqttText;
    Payload: TBytes;
    PubQoS: TMqttQoS;
    Retain: Boolean;
    SIDs: array of UInt64;
    SubQoS: array of Byte;
    RAP: array of Boolean;
    Count: Integer;
    procedure Add(const SID: UInt64; const QoS: Byte; const RAPFlag: Boolean);
    procedure Run; override;
  end;

/// Library version string reported by demos and tests.
function MqttLibraryVersion: string;

implementation

{ Client context accounting ----------------------------------------------- }

var
  /// Contexts alive in this process. Every context is created on accept and
  /// freed either by ReactorDisconnected or by TMqttBroker.Stop; a non zero
  /// value after Stop means a path forgot one.
  GMqttBrokerClientLive: Int64 = 0;

{$IFDEF FPC}
  {$IFNDEF CPU64}
  /// Spin gate for the 64 bit counters on 32 bit targets. FPC's system unit
  /// only provides InterLockedIncrement64/Decrement64 where the CPU has a
  /// native 64 bit interlocked add (x86_64, aarch64); i386 does not, and the
  /// unit then fails to compile with "Identifier not found". These counters
  /// are diagnostics, so a one word spin lock is enough and costs nothing on
  /// the paths that matter (it is only taken on context create/destroy).
  GMqttCounterGate: LongInt = 0;
  {$ENDIF}
{$ENDIF}

/// Add Delta (+1/-1) to a 64 bit counter. Returns the new value.
function MqttAtomicAdd64(var V: Int64; const Delta: Integer): Int64;
{$IFDEF FPC}
  {$IFDEF CPU64}
begin
  if Delta >= 0 then
      Result := InterLockedIncrement64(V)
  else
      Result := InterLockedDecrement64(V);
end;
  {$ELSE}
begin
  while InterLockedExchange(GMqttCounterGate, 1) <> 0 do
      ; // spin until the gate is ours
  try
    V := V + Delta;
    Result := V;
  finally
    InterLockedExchange(GMqttCounterGate, 0);
  end;
end;
  {$ENDIF}
{$ELSE}
begin
  if Delta >= 0 then
      Result := AtomicIncrement(V)
  else
      Result := AtomicDecrement(V);
end;
{$ENDIF}

constructor TMqttBrokerClient.Create;
begin
{$IFDEF FPC}
  MqttAtomicAdd64(GMqttBrokerClientLive, 1);
{$ELSE}
  AtomicIncrement(GMqttBrokerClientLive);
{$ENDIF}
end;

destructor TMqttBrokerClient.Destroy;
begin
{$IFDEF FPC}
  MqttAtomicAdd64(GMqttBrokerClientLive, -1);
{$ELSE}
  AtomicDecrement(GMqttBrokerClientLive);
{$ENDIF}
  inherited Destroy;
end;

class function TMqttBrokerClient.LiveCount: Integer;
begin
  Result := GMqttBrokerClientLive;
end;

/// Thread id of the caller, as a plain unsigned integer (see FOwner). Delphi
/// exposes it on the TThread object, FPC on the platform call; both are cheap
/// enough to use on every lock acquisition.
function MqttThreadIdentity: NativeUInt;
begin
{$IFDEF FPC}
  Result := NativeUInt(GetCurrentThreadId);
{$ELSE}
  Result := NativeUInt(TCore_Thread.CurrentThread.ThreadID);
{$ENDIF}
end;

/// Private copy of a wire string. The Z string type keeps its characters in a
/// dynamic array inside the record, so a plain assignment gives the job its own
/// buffer once the array reference is shared; the payload is never mutated, and
/// the reference count itself is atomic on both compilers.
function MqttUniqueString(const S: TMqttText): TMqttText;
begin
  Result := S;
end;

function MqttLibraryVersion: string;
begin
  Result := 'Z.MQTT 1.0';
end;

procedure TMqttBrokerCloseJob.Run;
begin
  Broker.CloseClientHere(Seq, TargetID, Owner);
end;

procedure TMqttBrokerBatchJob.Add(const SID: UInt64; const QoS: Byte; const RAPFlag: Boolean);
var
  cap: Integer;
begin
  if Count >= Length(SIDs) then
  begin
    if Length(SIDs) = 0 then
        cap := 16
    else
        cap := Length(SIDs) * 2;
    SetLength(SIDs, cap);
    SetLength(SubQoS, cap);
    SetLength(RAP, cap);
  end;
  SIDs[Count] := SID;
  SubQoS[Count] := QoS;
  RAP[Count] := RAPFlag;
  Inc(Count);
end;

procedure TMqttBrokerBatchJob.Run;
begin
  Broker.DeliverBatch(Self);
end;

{ TMqttNestedLock -------------------------------------------------------- }

constructor TMqttNestedLock.Create;
begin
  inherited Create;
  FGate := TCritical.Create;
  FOwner := 0;
  FDepth := 0;
end;

destructor TMqttNestedLock.Destroy;
begin
  FGate.Free;
  inherited Destroy;
end;

procedure TMqttNestedLock.Enter;
begin
  // Reading FDepth/FOwner without the gate is safe: they only ever describe
  // an owner that is currently inside Enter, which can only be this thread.
  if (FDepth > 0) and (FOwner = MqttThreadIdentity) then
  begin
    Inc(FDepth);
    Exit;
  end;
  FGate.Enter;
  FOwner := MqttThreadIdentity;
  FDepth := 1;
end;

procedure TMqttNestedLock.Leave;
begin
  Dec(FDepth);
  if FDepth = 0 then
  begin
    FOwner := 0;
    FGate.Leave;
  end;
end;

function TMqttBroker.GetWorkerCount: Integer;
begin
  Result := FWorkerCount;
  if Result < 1 then
      Result := 1;
end;

procedure TMqttBroker.SetWorkerCount(const Value: Integer);
begin
  FLock.Enter;
  try
    if FRunning then
        Exit;      // reshaping threads under live connections is not supported
    if Value < 1 then
        FWorkerCount := 1
    else if Value > 64 then
        FWorkerCount := 64
    else
        FWorkerCount := Value;
  finally
      FLock.Leave;
  end;
end;

function TMqttBroker.WorkerIndexOf(const R: TMqttReactor): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to FWorkerCount - 1 do
      if FWorkers[i] = R then
          Exit(i);
end;

function TMqttBroker.PickWorker(Sender: TCore_Object): TMqttReactor;
begin
  // Round robin over the workers, called by the accepting loop for every
  // socket. A plain counter is enough: the socket lands where the counter says
  // and never moves again, so there is no balancing to get wrong later.
  FLock.Enter;
  try
    FNextWorker := (FNextWorker + 1) mod FWorkerCount;
    Result := FWorkers[FNextWorker];
  finally
      FLock.Leave;
  end;
end;

function TMqttBroker.GetTransportBackend: string;
begin
  if (FWorkerCount > 0) and (FWorkers[0] <> nil) then
      Result := FWorkers[0].BackendName
  else
      Result := '';
end;

function TMqttBroker.GetTransportDetail: string;
begin
  if (FWorkerCount > 0) and (FWorkers[0] <> nil) then
      Result := FWorkers[0].BackendDetail + ', ' + IntToStr(FWorkerCount) + ' workers'
  else
      Result := 'not started';
end;

function TMqttBroker.GetTransportError: string;
var
  i: Integer;
begin
  if (FWorkerCount > 0) and (FWorkers[0] <> nil) then
  begin
    Result := FWorkers[0].ErrorText;
    if Result <> '' then
        Exit;
    for i := 1 to FWorkerCount - 1 do
        if (FWorkers[i] <> nil) and (FWorkers[i].ErrorText <> '') then
            Exit(FWorkers[i].ErrorText);
  end
  else
      Result := FLastError;
end;

procedure TMqttBroker.SetForcePoll(const Value: Boolean);
var
  i: Integer;
begin
  FForcePoll := Value;
  for i := 0 to FWorkerCount - 1 do
      if FWorkers[i] <> nil then
          FWorkers[i].UsePoll := Value;
end;

{ TMqttBroker ------------------------------------------------------------ }

constructor TMqttBroker.Create;
begin
  inherited Create;
  FLock := TCritical.Create;
  FState := TMqttNestedLock.Create;
  FErrLock := TCritical.Create;
  FClients := TMqttStrMap.Create(1024);
  FSessions := TMqttStrMap.Create(1024);
  FTree := TMqttTopicTree.Create;
  FSharedCursor := TMqttStrMap.Create;
  FBySessionID := TMqttPtrMap.Create(1024);
  // One worker per core is the default: the broker is CPU bound on the protocol
  // path and each worker is one thread, one event loop.
  FWorkerCount := CPUCount;
  if FWorkerCount < 1 then
      FWorkerCount := 1;
  if FWorkerCount > 32 then
      FWorkerCount := 32;
  FNextWorker := 0;
  FGlobalClients := 0;
  FMaxConnections := MQTT_BROKER_DEFAULT_MAX_CONNECTIONS;
  FMaxPacketSize := MQTT_BROKER_MAX_PACKET;
  FAllowAnonymous := True;
  FLogLevel := mllInfo;
  FPort := 0;
  FRunning := False;
end;

destructor TMqttBroker.Destroy;
var
  i: Integer;
  k: TMqttText;
  v: Pointer;
begin
  Stop;
  for i := 0 to FSessions.Capacity - 1 do
      if FSessions.GetAt(i, k, v) then
          TMqttSession(v).Free;
  FSessions.Free;
  FClients.Free;
  FTree.Free;
  FSharedCursor.Free;
  FBySessionID.Free;
  for i := 0 to FWorkerCount - 1 do
  begin
    if FWorkers[i] <> nil then
        FWorkers[i].Free;
    if FWorkerClients[i] <> nil then
        FWorkerClients[i].Free;
  end;
  FState.Free;
  FErrLock.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TMqttBroker.Log(const Level: TMqttLogLevel; const Text: string);
var
  Handler: TMqttLogEvent;
begin
  Handler := FOnLog;
  if (not Assigned(Handler)) or (Level < FLogLevel) then
      Exit;
  try
    Handler(Level, Text);
  except
    // A broken log sink must never break the broker.
  end;
end;

function TMqttBroker.Start(const Host: string; const Port: Word; out ErrorText: string): Boolean;
var
  L: TMqttNetConn;
  i: Integer;
  w: TMqttReactor;
begin
  Result := False;
  ErrorText := '';
  FLock.Enter;
  try
    if FRunning then
    begin
      ErrorText := 'broker already running';
      Exit;
    end;
    // A TThread cannot be restarted once it terminated, so Stop frees the
    // reactors and Start builds fresh ones. Restarting a broker is legal.
    if FWorkerCount < 1 then
        FWorkerCount := 1;
    SetLength(FWorkers, FWorkerCount);
    SetLength(FWorkerClients, FWorkerCount);
    for i := 0 to FWorkerCount - 1 do
    begin
      if FWorkers[i] = nil then
      begin
        w := TMqttReactor.Create;
        w.OnConnected := ReactorConnected;
        w.OnDisconnected := ReactorDisconnected;
        w.OnData := ReactorData;
        w.OnTimer := ReactorTimer;
        FWorkers[i] := w;
      end;
      if FWorkerClients[i] = nil then
          FWorkerClients[i] := TCore_List.Create;
      FWorkers[i].TimerInterval := 100;
    end;
    // 0 or negative would mean "refuse every client" by accident; treat it as
    // "use the documented default" instead of silently accepting nothing.
    if FMaxConnections <= 0 then
        FMaxConnections := MQTT_BROKER_DEFAULT_MAX_CONNECTIONS;
    // Only worker 0 listens. Every accepted socket is handed to a worker by the
    // round robin picker, so one listening socket serves all threads.
    FNextWorker := FWorkerCount - 1; // first accepted socket goes to worker 0
    for i := 0 to FWorkerCount - 1 do
    begin
      FWorkers[i].MaxConnections := FMaxConnections;
      FWorkers[i].UsePoll := FForcePoll;
      if i = 0 then
          FWorkers[i].OnPickAcceptTarget := PickWorker
      else
          FWorkers[i].OnPickAcceptTarget := nil;
      FWorkers[i].Start;
    end;
    if not FWorkers[0].Listen(Host, Port, L, ErrorText) then
    begin
      for i := 0 to FWorkerCount - 1 do
          FWorkers[i].Stop;
      Exit;
    end;
    FPort := L.LocalPort;
    FRunning := True;
    Result := True;
    Log(mllInfo, Format('broker listening on %s:%d with %d worker(s)', [Host, FPort, FWorkerCount]));
  finally
      FLock.Leave;
  end;
end;

procedure TMqttBroker.Stop;
var
  i, j: Integer;
  k: TMqttText;
  v: Pointer;
begin
  FLock.Enter;
  try
    if not FRunning then
        Exit;
    FRunning := False;
    // Reactor.Stop closes every socket with Notify=False, so no OnDisconnected
    // reaches this broker during teardown: the client contexts would survive the
    // stop and leak, together with their user name and address strings. Nothing
    // is running any more at this point, so the leftovers are released here.
    for i := 0 to FWorkerCount - 1 do
        if FWorkers[i] <> nil then
            FWorkers[i].Stop;
    FState.Enter;
    try
      FClients.Clear;
      // Free the contexts before the sessions: a context only borrows Session,
      // but freeing in this order keeps the invariant "no context outlives the
      // session it points at" true even if a destructor ever starts to look.
      for i := 0 to FWorkerCount - 1 do
        if FWorkerClients[i] <> nil then
        begin
          for j := 0 to FWorkerClients[i].Count - 1 do
            if FWorkerClients[i][j] <> nil then
                TMqttBrokerClient(FWorkerClients[i][j]).Free;
          FWorkerClients[i].Clear;
        end;
      for i := 0 to FSessions.Capacity - 1 do
          if FSessions.GetAt(i, k, v) then
              TMqttSession(v).Free;
      FSessions.Clear;
      FTree.Clear;
      FSharedCursor.Clear;
      FGlobalClients := 0;
    finally
        FState.Leave;
    end;
    for i := 0 to FWorkerCount - 1 do
    begin
      if FWorkers[i] <> nil then
          FreeAndNil(FWorkers[i]);
    end;
    Log(mllInfo, 'broker stopped');
  finally
      FLock.Leave;
  end;
end;

function TMqttBroker.GetClientCount: Integer;
begin
  FState.Enter;
  try
    Result := FGlobalClients;
  finally
      FState.Leave;
  end;
end;

function TMqttBroker.GetRetainedCount: Integer;
begin
  FState.Enter;
  try
    Result := FTree.RetainedCount;
  finally
      FState.Leave;
  end;
end;

function TMqttBroker.SessionPending(const ClientID: TMqttText): Integer;
var
  s: TMqttSession;
begin
  FState.Enter;
  try
    s := SessionOf(ClientID);
    if s = nil then
        Result := -1
    else
        Result := s.PendingCount;
  finally
      FState.Leave;
  end;
end;

function TMqttBroker.HasSession(const ClientID: TMqttText): Boolean;
begin
  FState.Enter;
  try
    Result := SessionOf(ClientID) <> nil;
  finally
      FState.Leave;
  end;
end;

function TMqttBroker.GetSessionCount: Integer;
begin
  FState.Enter;
  try
    Result := FSessions.Count;
  finally
      FState.Leave;
  end;
end;

{ Reactor events --------------------------------------------------------- }

procedure TMqttBroker.ReactorConnected(Sender: TCore_Object; Conn: TMqttNetConn);
var
  Ctx: TMqttBrokerClient;
  idx: Integer;
  Refuse: Boolean;
begin
  if Conn.IsListener then
      Exit;
  Refuse := False;
  // Global cap, checked before anything is allocated for the socket.
  FState.Enter;
  try
    if (FMaxConnections > 0) and (FGlobalClients >= FMaxConnections) then
        Refuse := True
    else
        Inc(FGlobalClients);
  finally
      FState.Leave;
  end;
  if Refuse then
  begin
    Log(mllWarning, 'connection refused: MaxConnections reached');
    (TMqttReactor(Sender)).AbortConn(Conn);
    Exit;
  end;
  Ctx := TMqttBrokerClient.Create;
  Ctx.Conn := Conn;
  Ctx.Reactor := TMqttReactor(Sender);
  Ctx.Seq := UInt64(BumpCounter(FNextSeq));
  Ctx.Session := nil;
  Ctx.Phase := mbpWaitConnect;
  Ctx.Version := mvMqtt311;
  Ctx.KeepAlive := 0;
  Ctx.LastPacket := MqttTickMs;
  Ctx.ConnectedAt := Ctx.LastPacket;
  Ctx.CleanDisconnect := False;
  Ctx.SuppressWill := False;
  Ctx.Addr := Conn.PeerAddr + ':' + IntToStr(Conn.PeerPort);
  Conn.UserData := Ctx;
  // Only the owning thread touches this list, so no lock is needed.
  idx := WorkerIndexOf(Ctx.Reactor);
  Ctx.Slot := FWorkerClients[idx].Count;
  FWorkerClients[idx].Add(Ctx);
  Log(mllDebug, 'client socket accepted from ' + Ctx.Addr);
end;

procedure TMqttBroker.ReactorDisconnected(Sender: TCore_Object; Conn: TMqttNetConn);
var
  Ctx: TMqttBrokerClient;
  idx, i, last: Integer;
  List: TCore_List;
  moved: TMqttBrokerClient;
  keep, ours: Boolean;
  CID: TMqttText;
  willTopic: TMqttText;
  willPayload: TBytes;
  willQoS: TMqttQoS;
  willRetain: Boolean;
  haveWill: Boolean;
  sess: TMqttSession;
begin
  Ctx := TMqttBrokerClient(Conn.UserData);
  if Ctx = nil then
      Exit;
  Conn.UserData := nil;

  // Snapshot what the teardown needs while the state lock is held. Nothing
  // outside this block touches Ctx.Session: a takeover on another worker may
  // have replaced or retired it.
  CID.Len := 0;
  haveWill := False;
  willTopic.Len := 0;
  willPayload := nil;
  willQoS := mqAtMostOnce;
  willRetain := False;
  ours := False;
  FState.Enter;
  try
    sess := Ctx.Session;
    if sess <> nil then
    begin
      CID := sess.ClientID;
      ours := (sess.OwnerSeq = Ctx.Seq);
      if ours and (not Ctx.SuppressWill) and (not Ctx.CleanDisconnect) and
        sess.HasWill then
      begin
        haveWill := True;
        willTopic := sess.Will.Topic;
        willPayload := Copy(sess.Will.Payload);
        willQoS := sess.Will.QoS;
        willRetain := sess.Will.Retain;
      end;
    end;
  finally
      FState.Leave;
  end;

  // The will is published outside the state lock: publishing walks the topic
  // tree and sends, which must not happen under it.
  if haveWill then
  begin
    Log(mllInfo, Format('publishing will for %s on %s', [MqttNativeText(CID), MqttNativeText(willTopic)]));
    // A retained will must behave exactly like a retained PUBLISH: live
    // subscribers get it with retain=False, later ones get the stored copy.
    if willRetain then
        StoreRetained(willTopic, willPayload, willQoS);
    PublishInternal(willTopic, willPayload, willQoS, willRetain, Ctx.Session, CID);
    FState.Enter;
    try
      if Ctx.Session <> nil then
          Ctx.Session.ClearWill;
    finally
        FState.Leave;
    end;
  end;

  FState.Enter;
  try
    Ctx.Phase := mbpClosed;
    sess := Ctx.Session;
    if sess <> nil then
    begin
      if not ours then
          Log(mllDebug, Format('session %s already taken over, leaving it alone', [MqttNativeText(CID)]))
      else if sess.Retired then
      begin
        // A newer connection replaced this session and started a fresh one;
        // this context still holds the only reference, so it frees it here.
        if sess.ClientRef = Ctx then
            sess.ClientRef := nil;
        DropSession(sess);      // already detached from the map, just frees
        Ctx.Session := nil;
      end
      else
      begin
        sess.Connected := False;
        sess.OwnerSeq := 0;
        // Only drop the entry when it still points at this context: a takeover
        // may already have replaced it with the newer connection.
        if FClients.Get(CID) = Ctx then
            FClients.Remove(CID);
        // Unbind only our own back reference: a takeover may already have
        // pointed it at the newer connection.
        if sess.ClientRef = Ctx then
            sess.ClientRef := nil;
        keep := (not sess.CleanStart) and (sess.ExpiryInterval > 0);
        if not keep then
        begin
          FTree.RemoveOwner(sess);
          DropSession(sess);
          Ctx.Session := nil;
        end
        else
            Log(mllDebug, Format('session kept for %s (pending=%d)',
              [MqttNativeText(CID), sess.PendingCount]));
      end;
    end;
    if FGlobalClients > 0 then
        Dec(FGlobalClients);
  finally
      FState.Leave;
  end;

  idx := WorkerIndexOf(Ctx.Reactor);
  if (idx >= 0) and (FWorkerClients[idx] <> nil) then
  begin
    // Swap with the last entry and drop the tail: O(1) per disconnect. The
    // movd client's slot is fixed up so its own removal stays O(1) too.
    List := FWorkerClients[idx];
    i := Ctx.Slot;
    if (i < 0) or (i >= List.Count) or (List[i] <> Ctx) then
    begin
      // Slot drift is not expected, but a context left in this list after it is
      // freed would be a dangling pointer and TMqttBroker.Stop would free it a
      // second time. Fall back to a scan so the list always stays consistent.
      i := List.IndexOf(Ctx);
      Log(mllWarning, 'client context out of slot, resynced by scan');
    end;
    if i >= 0 then
    begin
      last := List.Count - 1;
      if i <> last then
      begin
        moved := TMqttBrokerClient(List[last]);
        List[i] := moved;
        moved.Slot := i;
      end;
      List.Delete(last);
    end;
    Ctx.Slot := -1;
  end;

  if CID <> '' then
      Log(mllInfo, Format('client %s disconnected', [MqttNativeText(CID)]));
  Ctx.Free;
  // The event fires after the context is gone so a handler that inspects the
  // broker sees the client already removed.
  if CID <> '' then
      FireDisconnected(CID);
end;

procedure TMqttBroker.ReactorData(Sender: TCore_Object; Conn: TMqttNetConn);
var
  Ctx: TMqttBrokerClient;
  avail, total, got, take, n: Integer;
  malformed: Boolean;
  p: PByte;
  data: TBytes;
begin
  Ctx := TMqttBrokerClient(Conn.UserData);
  if Ctx = nil then
      Exit;
  while (Conn.State <> mcsClosed) do
  begin
    avail := Conn.ReadQ.Count;
    if avail <= 0 then
        Break;
    p := Conn.ReadQ.Peek(n);
    // Same ring-wrap hazard as the client parser: without linearising, a frame
    // split across the wrap point looks truncated and the parse loop stalls
    // with bytes still queued.
    if n < avail then
    begin
      Conn.ReadQ.Compact;
      p := Conn.ReadQ.Peek(n);
    end;
    if not MqttPeekFrame(p, n, FMaxPacketSize, total, malformed) then
    begin
      if malformed then
      begin
        CloseWithError(Ctx, MQTT_RC_MALFORMED_PACKET, 'malformed packet header');
        Exit;
      end;
      Break; // needs more bytes
    end;
    SetLength(data, total);
    got := 0;
    while got < total do
    begin
      p := Conn.ReadQ.Peek(n);
      if n <= 0 then
          Break;
      take := total - got;
      if take > n then
          take := n;
      CopyPtr(p, @data[got], take);
      Conn.ReadQ.Skip(take);
      Inc(got, take);
    end;
    if got < total then
    begin
      CloseWithError(Ctx, MQTT_RC_MALFORMED_PACKET, 'frame truncated');
      Exit;
    end;
    HandleFrame(Ctx, @data[0], total);
    if Ctx.Phase = mbpClosed then
        Exit;
  end;
end;

procedure TMqttBroker.ReactorTimer(Sender: TCore_Object; NowTick: UInt64);
var
  i, idx: Integer;
  Ctx: TMqttBrokerClient;
  R: TMqttReactor;
  List: TCore_List;
  limit: UInt64;
begin
  R := TMqttReactor(Sender);
  idx := WorkerIndexOf(R);
  if (idx < 0) or (FWorkerClients[idx] = nil) then
      Exit;
  // Only this worker's clients: the list belongs to this thread alone.
  List := FWorkerClients[idx];
  i := 0;
  while i < List.Count do
  begin
    Ctx := TMqttBrokerClient(List[i]);
    if (Ctx <> nil) and (Ctx.Phase = mbpReady) and (Ctx.KeepAlive > 0) then
    begin
      limit := UInt64(Ctx.KeepAlive) * 1500; // 1.5 x keepalive in ms
      if (NowTick - Ctx.LastPacket) > limit then
      begin
        if Ctx.Session <> nil then
            Log(mllWarning, Format('keepalive timeout for %s', [MqttNativeText(Ctx.Session.ClientID)]))
        else
            Log(mllWarning, 'keepalive timeout for unnamed client');
        // AbortConn triggers OnDisconnected, which removes the entry from here.
        R.AbortConn(Ctx.Conn);
        if (i < List.Count) and (List[i] = Ctx) then
            Inc(i);   // the removal did not happen, step over it
        Continue;
      end;
    end;
    Inc(i);
  end;
end;

{ Frame dispatch --------------------------------------------------------- }

procedure TMqttBroker.HandleFrame(const Ctx: TMqttBrokerClient; const Data: PByte; const Len: Integer);
var
  Pkt: TMqttPacket;
  level: Byte;
  ver: TMqttVersion;
begin
  ver := mvMqtt311;
  Pkt := nil;
  try
    try
      if Ctx.Session <> nil then
          ver := Ctx.Session.Version
      else if MqttPeekConnectLevel(Data, Len, level) then
      begin
        if level = 5 then
            ver := mvMqtt5
        else if level = 3 then
            ver := mvMqtt31;
      end;

      Pkt := MqttDecodePacket(Data, Len, ver, FMaxPacketSize);
      Ctx.LastPacket := MqttTickMs;
      BumpCounter(FMsgIn);

      if Ctx.Phase = mbpWaitConnect then
      begin
        if Pkt.PacketType <> mptConnect then
        begin
          CloseWithError(Ctx, MQTT_RC_PROTOCOL_ERROR, 'first packet must be CONNECT');
          Exit;
        end;
        HandleConnect(Ctx, Pkt);
        Exit;
      end;

      case Pkt.PacketType of
        mptConnect:
          CloseWithError(Ctx, MQTT_RC_PROTOCOL_ERROR, 'duplicate CONNECT');
        mptPublish: HandlePublish(Ctx, Pkt);
        mptPubAck: HandlePubAck(Ctx, Pkt);
        mptPubRec: HandlePubRec(Ctx, Pkt);
        mptPubRel: HandlePubRel(Ctx, Pkt);
        mptPubComp: HandlePubComp(Ctx, Pkt);
        mptSubscribe: HandleSubscribe(Ctx, Pkt);
        mptUnsubscribe: HandleUnsubscribe(Ctx, Pkt);
        mptPingReq:
          begin
            Pkt.PacketType := mptPingResp;
            SendPacket(Ctx, Pkt);
          end;
        mptDisconnect: HandleDisconnect(Ctx, Pkt);
      else
        CloseWithError(Ctx, MQTT_RC_PROTOCOL_ERROR, 'packet not allowed from client');
      end;
    except
      on E: EMqttException do
      begin
        if Ctx.Phase <> mbpClosed then
        begin
          // The decoder also rejects unknown protocol levels, which happens
          // before CONNECT is parsed. Answer 0x01 in the oldest format so the
          // peer at least learns why it is being dropped.
          if (Ctx.Session = nil) and
            (E.ReasonCode = MQTT_RC_UNSUPPORTED_PROTOCOL_VERSION) then
          begin
            // The peer did not tell us its version (that is the point), so use
            // the v3 CONNACK layout and the v3 code 0x01, not the v5 0x84.
            Ctx.Version := mvMqtt311;
            SendConnAck(Ctx, False, 1);
          end;
          CloseWithError(Ctx, E.ReasonCode, E.Message);
        end;
      end;
      on E: Core_Exception do
      begin
        if Ctx.Phase <> mbpClosed then
            CloseWithError(Ctx, MQTT_RC_PROTOCOL_ERROR, E.Message);
      end;
    end;
  finally
      Pkt.Free;
  end;
end;

procedure TMqttBroker.HandleConnect(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  version: TMqttVersion;
  clientID: TMqttText;
  cleanStart: Boolean;
  sess: TMqttSession;
  present: Boolean;
  oldCtx: TMqttBrokerClient;
  OldReactor: TMqttReactor;
  Job: TMqttBrokerCloseJob;
  expiry: UInt32;
  rmax: Word;
  mps: UInt32;
  will: TMqttWillOptions;
  ok: Boolean;
  OldSeq: UInt64;
  ToAbort: Boolean;
begin
  ToAbort := False;
  OldSeq := 0;
  case Pkt.ProtocolLevel of
    3: version := mvMqtt31;
    4: version := mvMqtt311;
    5: version := mvMqtt5;
  else
    begin
      // Say why before hanging up: a client that never sees 0x01 retries
      // blindly, a client that does see it can report "server too old".
      Ctx.Version := mvMqtt311;
      SendConnAck(Ctx, False, 1);
      CloseWithError(Ctx, MQTT_RC_UNSUPPORTED_PROTOCOL_VERSION,
        'unsupported protocol level');
      Exit;
    end;
  end;
  Ctx.Version := version;

  clientID := Pkt.ClientID;
  cleanStart := Pkt.CleanStart;
  if clientID = '' then
  begin
    if not cleanStart then
    begin
      SendConnAck(Ctx, False, MQTT_RC_CLIENT_IDENTIFIER_NOT_VALID);
      Exit;
    end;
    clientID := MqttNewClientID;
  end;

  if Assigned(FOnAuthenticate) then
  begin
    try
      ok := FOnAuthenticate(Self, clientID, Pkt.UserName, Pkt.Password);
    except
      ok := False;
    end;
    if not ok then
    begin
      SendConnAck(Ctx, False, MQTT_RC_NOT_AUTHORIZED);
      Exit;
    end;
  end
  else if (not FAllowAnonymous) and (Pkt.UserName = '') then
  begin
    SendConnAck(Ctx, False, MQTT_RC_NOT_AUTHORIZED);
    Exit;
  end;

  // Everything that touches the shared maps and the session store runs under
  // the state lock; the CONNACK is sent after it is released.
  OldReactor := nil;
  FState.Enter;
  try
    // Take over an existing connection with the same client id. The socket
    // belongs to another thread, so the close is posted, never done here.
    oldCtx := FindClientByID(clientID);
    if (oldCtx <> nil) and (oldCtx <> Ctx) then
    begin
      oldCtx.SuppressWill := True;
      OldReactor := oldCtx.Reactor;
      OldSeq := oldCtx.Seq;
      ToAbort := (OldReactor = Ctx.Reactor);   // same thread: close it right away
    end;

    sess := SessionOf(clientID);
    present := (sess <> nil) and (not cleanStart);
    if (sess <> nil) and cleanStart then
    begin
      FTree.RemoveOwner(sess);
      // A session that a live socket still points at is not freed here: only
      // its owner thread frees it, on disconnect. Retiring it keeps the
      // pointer valid for that thread and hands the free over to it.
      if sess.OwnerSeq <> 0 then
      begin
        sess.Retired := True;
        DetachSession(sess);
      end
      else
          DropSession(sess);
      sess := nil;
      present := False;
    end;
    if sess = nil then
        sess := NewSession(clientID, version);
    // Ownership moves to the new context; the previous owner (if its socket is
    // still open) sees OwnerSeq <> its own Seq and leaves the session alone.
    sess.OwnerSeq := Ctx.Seq;
    sess.Retired := False;

    sess.Version := version;
    sess.CleanStart := cleanStart;
    sess.KeepAlive := Pkt.KeepAlive;
    sess.Connected := True;
    sess.LastSeen := MqttTickMs;

    expiry := 0;
    rmax := 0;
    mps := 0;
    if version = mvMqtt5 then
    begin
      expiry := MqttGetDWordProperty(Pkt.Props, MQTT_PROP_SESSION_EXPIRY_INTERVAL, 0);
      rmax := MqttGetWordProperty(Pkt.Props, MQTT_PROP_RECEIVE_MAXIMUM, 0);
      mps := MqttGetDWordProperty(Pkt.Props, MQTT_PROP_MAXIMUM_PACKET_SIZE, 0);
    end
    else
      // 3.1 / 3.1.1 carry no expiry property: CleanSession=0 means the session
      // lasts until the client clears it, so it must never be treated as
      // "expires immediately" (that dropped every 3.1.x session on disconnect
      // and with it the offline queue).
      expiry := $FFFFFFFF;
    sess.ExpiryInterval := expiry;
    if rmax > 0 then
        sess.ReceiveMaximum := rmax;
    sess.MaxPacketSize := mps;

    Ctx.Session := sess;
    Ctx.UserName := Pkt.UserName;
    Ctx.KeepAlive := Pkt.KeepAlive;

    if Pkt.ConnectFlags and $04 <> 0 then
    begin
      will := TMqttWillOptions.Create;
      try
        will.Topic := Pkt.WillTopic;
        will.Payload := Pkt.WillPayload;
        will.QoS := Pkt.WillQoS;
        will.Retain := Pkt.WillRetain;
        if version = mvMqtt5 then
            will.DelayInterval := MqttGetDWordProperty(Pkt.WillProps, MQTT_PROP_WILL_DELAY_INTERVAL, 0);
        sess.SetWill(will);
      finally
          will.Free;
      end;
    end
    else
        sess.ClearWill;

    FClients.Put(clientID, Ctx);
    // Direct session -> connection back reference: fanout resolves the socket
    // with one pointer dereference instead of a 100k entry search.
    sess.ClientRef := Ctx;
    Ctx.Phase := mbpReady;
  finally
      FState.Leave;
  end;

  // The old socket is closed only after the new context is registered, so its
  // disconnect sees the takeover and keeps the session alive.
  if ToAbort then
      CloseClientHere(OldSeq, clientID, Ctx.Reactor)
  else if (OldReactor <> nil) and (OldSeq <> 0) then
  begin
    Job := TMqttBrokerCloseJob.Create;
    Job.Broker := Self;
    Job.Owner := OldReactor;
    Job.Seq := OldSeq;
    Job.TargetID := clientID;
    PostToWorker(OldReactor, Job);
  end;

  SendConnAck(Ctx, present, MQTT_RC_SUCCESS);
  Log(mllInfo, Format('client %s connected (v%d, clean=%s, keepalive=%d)',
    [MqttNativeText(clientID), Pkt.ProtocolLevel, BoolToStr(cleanStart, True), Pkt.KeepAlive]));

  FireConnected(clientID);
  DrainPending(Ctx);
end;

procedure TMqttBroker.HandlePublish(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  topic: TMqttText;
  alias: Word;
  msg: TMqttMessage;
  dup: Boolean;
  existing: TMqttInflight;
begin
  topic := Pkt.Topic;

  // MQTT 5 topic aliases: an empty topic reuses the last alias mapping.
  if Ctx.Session.Version = mvMqtt5 then
  begin
    alias := MqttGetWordProperty(Pkt.Props, MQTT_PROP_TOPIC_ALIAS, 0);
    if alias > 0 then
    begin
      if topic <> '' then
          Ctx.Session.SetAliasIn(alias, topic)
      else
      begin
        topic := Ctx.Session.TopicForAlias(alias);
        if topic = '' then
        begin
          CloseWithError(Ctx, MQTT_RC_PROTOCOL_ERROR, 'unknown topic alias');
          Exit;
        end;
      end;
    end;
  end;

  if not MqttValidateTopicName(topic) then
  begin
    CloseWithError(Ctx, MQTT_RC_TOPIC_NAME_INVALID, 'invalid publish topic');
    Exit;
  end;

  dup := Pkt.Dup;

  // Observability hook: fires once per accepted PUBLISH, duplicates from a
  // QoS 2 retransmission included, because the broker may be the only place
  // that sees them. A raising handler must not affect delivery.
  FireMessage(Ctx.Session.ClientID, topic, Pkt.Payload, Pkt.QoS, Pkt.Retain);

  if Pkt.Retain then
    StoreRetained(topic, Pkt.Payload, Pkt.QoS);

  case Pkt.QoS of
    mqAtMostOnce:
      begin
        PublishInternal(topic, Pkt.Payload, mqAtMostOnce, Pkt.Retain, Ctx.Session, Ctx.Session.ClientID);
      end;
    mqAtLeastOnce:
      begin
        PublishInternal(topic, Pkt.Payload, mqAtLeastOnce, Pkt.Retain, Ctx.Session, Ctx.Session.ClientID);
        SendSimpleAck(Ctx, mptPubAck, Pkt.PacketID, MQTT_RC_SUCCESS);
      end;
    mqExactlyOnce:
      begin
        existing := Ctx.Session.FindInbound(Pkt.PacketID);
        if existing = nil then
        begin
          msg := TMqttMessage.Create;
          msg.Topic := topic;
          msg.Payload := Pkt.Payload;
          msg.QoS := mqExactlyOnce;
          msg.Retain := Pkt.Retain;
          Ctx.Session.AddInbound(Pkt.PacketID, msg);
        end
        else if not dup then
        begin
          CloseWithError(Ctx, MQTT_RC_PROTOCOL_ERROR, 'duplicate QoS2 publish without DUP');
          Exit;
        end;
        SendSimpleAck(Ctx, mptPubRec, Pkt.PacketID, MQTT_RC_SUCCESS);
      end;
  end;
end;

procedure TMqttBroker.HandlePubAck(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  f: TMqttInflight;
begin
  f := Ctx.Session.FindOutbound(Pkt.PacketID);
  if (f <> nil) and (f.State = mosPublishSent) then
      Ctx.Session.RemoveOutbound(Pkt.PacketID);
end;

procedure TMqttBroker.HandlePubRec(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  f: TMqttInflight;
begin
  f := Ctx.Session.FindOutbound(Pkt.PacketID);
  if f = nil then
  begin
    // Unknown packet id: answer with PUBREL per spec suggestion.
    if Pkt.ReasonCode <> 0 then
        SendSimpleAck(Ctx, mptPubRel, Pkt.PacketID, MQTT_RC_PACKET_IDENTIFIER_NOT_FOUND)
    else
        SendSimpleAck(Ctx, mptPubRel, Pkt.PacketID, MQTT_RC_SUCCESS);
    Exit;
  end;
  f.State := mosPubrelSent;
  SendSimpleAck(Ctx, mptPubRel, Pkt.PacketID, MQTT_RC_SUCCESS);
end;

procedure TMqttBroker.HandlePubRel(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  f: TMqttInflight;
  topic: TMqttText;
  payload: TBytes;
  qos: TMqttQoS;
  retain: Boolean;
begin
  f := Ctx.Session.FindInbound(Pkt.PacketID);
  if f = nil then
  begin
    if Ctx.Session.Version = mvMqtt5 then
        SendSimpleAck(Ctx, mptPubComp, Pkt.PacketID, MQTT_RC_PACKET_IDENTIFIER_NOT_FOUND)
    else
        SendSimpleAck(Ctx, mptPubComp, Pkt.PacketID, MQTT_RC_SUCCESS);
    Exit;
  end;
  topic := f.Msg.Topic;
  payload := Copy(f.Msg.Payload);
  qos := f.Msg.QoS;
  retain := f.Msg.Retain;
  Ctx.Session.RemoveInbound(Pkt.PacketID);
  // Exactly once: the message is routed when the publisher releases it.
  PublishInternal(topic, payload, qos, retain, Ctx.Session, Ctx.Session.ClientID);
  SendSimpleAck(Ctx, mptPubComp, Pkt.PacketID, MQTT_RC_SUCCESS);
end;

procedure TMqttBroker.HandlePubComp(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
begin
  Ctx.Session.RemoveOutbound(Pkt.PacketID);
end;

procedure TMqttBroker.HandleSubscribe(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  i: Integer;
  sub: TMqttSubscription;
  entry: TMqttTopicEntry;
  codes: TBytes;
  isNew: Boolean;
  granted: Byte;
  sharedGroup, realFilter: TMqttText;
  box: TCore_List;
begin
  if Length(Pkt.Subscriptions) = 0 then
  begin
    CloseWithError(Ctx, MQTT_RC_PROTOCOL_ERROR, 'SUBSCRIBE without filters');
    Exit;
  end;
  SetLength(codes, Length(Pkt.Subscriptions));
  box := TCore_List.Create;
  try
    FState.Enter;
    try
      for i := 0 to High(Pkt.Subscriptions) do
      begin
        sub := Pkt.Subscriptions[i];
        if not MqttValidateTopicFilter(sub.Filter) then
        begin
          codes[i] := MQTT_RC_TOPIC_FILTER_INVALID;
          Break;
        end;
        isNew := Ctx.Session.FindSubscription(sub.Filter) < 0;
        granted := Ctx.Session.AddSubscription(sub);

        entry := TMqttTopicEntry.Create;
        entry.Owner := Ctx.Session;
        entry.Filter := sub.Filter;
        entry.QoS := sub.QoS;
        entry.NoLocal := sub.NoLocal;
        entry.RetainAsPublished := sub.RetainAsPublished;
        entry.SubscriptionID := sub.SubscriptionID;
        if MqttParseSharedFilter(sub.Filter, sharedGroup, realFilter) then
            entry.Group := sharedGroup
        else
            entry.Group.Len := 0;
        FTree.AddSubscription(sub.Filter, entry);

        codes[i] := granted;
        DeliverRetained(Ctx, sub, isNew, box);
      end;
    finally
        FState.Leave;
    end;
    FlushBox(box);
  finally
      FreeBox(box);
      box.Free;
  end;

  // An invalid filter in the list aborts the whole SUBSCRIBE, as the spec
  // requires: the connection is closed with the protocol error.
  for i := 0 to High(codes) do
      if codes[i] = MQTT_RC_TOPIC_FILTER_INVALID then
      begin
        CloseWithError(Ctx, MQTT_RC_TOPIC_FILTER_INVALID, 'invalid subscription filter');
        Exit;
      end;

  Pkt.PacketType := mptSubAck;
  Pkt.ReasonCodes := codes;
  SendPacket(Ctx, Pkt);
end;

procedure TMqttBroker.HandleUnsubscribe(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  i: Integer;
  codes: TBytes;
  existed: Boolean;
begin
  SetLength(codes, Length(Pkt.Subscriptions));
  FState.Enter;
  try
    for i := 0 to High(Pkt.Subscriptions) do
    begin
      existed := Ctx.Session.RemoveSubscription(Pkt.Subscriptions[i].Filter);
      FTree.RemoveSubscription(Pkt.Subscriptions[i].Filter, Ctx.Session);
      if Ctx.Session.Version = mvMqtt5 then
      begin
        if existed then
            codes[i] := MQTT_RC_SUCCESS
        else
            codes[i] := MQTT_RC_NO_SUBSCRIPTION_EXISTED;
      end
      else
          codes[i] := 0;
    end;
  finally
      FState.Leave;
  end;
  Pkt.PacketType := mptUnsubAck;
  Pkt.ReasonCodes := codes;
  SendPacket(Ctx, Pkt);
end;

procedure TMqttBroker.HandleDisconnect(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
begin
  Ctx.CleanDisconnect := True;
  if (Ctx.Session <> nil) and (Pkt.ReasonCode = MQTT_RC_DISCONNECT_WITH_WILL) then
  begin
    Ctx.CleanDisconnect := False;
    PublishWill(Ctx);
    Ctx.SuppressWill := True;
  end;
  if Ctx.Session <> nil then
      Ctx.Session.ClearWill;
  Ctx.Reactor.CloseConn(Ctx.Conn);
end;

{ Delivery --------------------------------------------------------------- }

procedure TMqttBroker.DeliverShared(const SharedEntries: TCore_List; const Publisher: TMqttSession;
  var Targets: TMqttBrokerDeliverTargets; var TargetCount: Integer);
var
  keys: array of TMqttText;
  keyCount: Integer;
  cands: TCore_List;
  i, k, counter: Integer;
  key: TMqttText;
  entry, chosen: TMqttTopicEntry;
  slot: Pointer;
  matched: Boolean;
begin
  if SharedEntries.Count = 0 then
      Exit;
  SetLength(keys, SharedEntries.Count);
  keyCount := 0;
  cands := TCore_List.Create;
  try
    // Distinct (group, filter) pairs, in first seen order. Linear search on a
    // plain array: the number of shared filters on one topic is tiny, and an
    // array of TMqttText keys keeps UTF-8 bytes intact on both compilers.
    for i := 0 to SharedEntries.Count - 1 do
    begin
      entry := TMqttTopicEntry(SharedEntries[i]);
      key := entry.Group + #1 + entry.Filter;
      matched := False;
      for k := 0 to keyCount - 1 do
          if keys[k] = key then
          begin
            matched := True;
            Break;
          end;
      if not matched then
      begin
        keys[keyCount] := key;
        Inc(keyCount);
      end;
    end;

    for k := 0 to keyCount - 1 do
    begin
      key := keys[k];
      cands.Clear;
      for i := 0 to SharedEntries.Count - 1 do
      begin
        entry := TMqttTopicEntry(SharedEntries[i]);
        if (entry.Group + #1 + entry.Filter) = key then
            cands.Add(entry);
      end;
      if cands.Count = 0 then
          Continue;

      slot := FSharedCursor.Get(key);
      if slot = nil then
          counter := 0
      else
          counter := NativeInt(slot) - 1;
      if (counter < 0) or (counter >= cands.Count) then
          counter := 0;
      chosen := TMqttTopicEntry(cands[counter]);
      FSharedCursor.Put(key, Pointer(NativeInt(((counter + 1) mod cands.Count) + 1)));

      if (chosen.NoLocal) and (chosen.Owner = Publisher) then
          Continue;
      if TargetCount >= Length(Targets) then
          SetLength(Targets, TargetCount + 8);
      Targets[TargetCount].Sess := TMqttSession(chosen.Owner);
      Targets[TargetCount].QoS := Ord(chosen.QoS);
      Targets[TargetCount].RAP := chosen.RetainAsPublished;
      Targets[TargetCount].SubID := chosen.SubscriptionID;
      Inc(TargetCount);
    end;
  finally
      cands.Free;
  end;
end;

procedure TMqttBroker.PublishInternal(const Topic: TMqttText; const Payload: TBytes;
  const QoS: TMqttQoS; const Retain: Boolean; const Publisher: TMqttSession;
  const ClientID: TMqttText);
var
  matched, sharedEntries, jobs: TCore_List;
  targets: TMqttBrokerDeliverTargets;
  targetCount: Integer;
  i, j: Integer;
  entry: TMqttTopicEntry;
  seen: TMqttPtrMap;
  slot: Pointer;
  sess: TMqttSession;
  ctx: TMqttBrokerClient;
  PubClient: TMqttBrokerClient;
  dqos: TMqttQoS;
  job: TMqttBrokerBatchJob;
  Src: TMqttReactor;
begin
  matched := TCore_List.Create;
  sharedEntries := TCore_List.Create;
  seen := TMqttPtrMap.Create;
  jobs := TCore_List.Create;
  // The caller always runs on a worker thread; the publisher's session maps
  // back to the reactor of the socket that published.
  Src := nil;
  FState.Enter;
  try
    try
      if Publisher <> nil then
      begin
        PubClient := TMqttBrokerClient(FClients.Get(Publisher.ClientID));
        if PubClient <> nil then
            Src := PubClient.Reactor;
      end;
      FTree.Match(Topic, matched);
      targetCount := 0;
      SetLength(targets, matched.Count);
      for i := 0 to matched.Count - 1 do
      begin
        entry := TMqttTopicEntry(matched[i]);
        if entry.Group <> '' then
        begin
          // Shared subscriptions: collect candidates, choose one later.
          sharedEntries.Add(entry);
          Continue;
        end;
        if (entry.NoLocal) and (entry.Owner = Publisher) then
            Continue;
        sess := TMqttSession(entry.Owner);
        // A session can match through several filters; keep the strongest QoS.
        // The map is what makes fanout to 100k subscribers linear instead of
        // O(n^2): the old scan over targets cost ~10 s per publish at 100k.
        if seen.Get(Pointer(sess), slot) then
        begin
          j := Integer(NativeUInt(slot));
          if Ord(entry.QoS) > Integer(targets[j].QoS) then
              targets[j].QoS := Ord(entry.QoS);
          if entry.RetainAsPublished then
              targets[j].RAP := True;
        end
        else
        begin
          targets[targetCount].Sess := sess;
          targets[targetCount].QoS := Ord(entry.QoS);
          targets[targetCount].RAP := entry.RetainAsPublished;
          targets[targetCount].SubID := entry.SubscriptionID;
          seen.Put(Pointer(sess), Pointer(NativeUInt(targetCount)));
          Inc(targetCount);
        end;
      end;

      // Shared subscriptions: exactly one member per (group, filter), round robin.
      DeliverShared(sharedEntries, Publisher, targets, targetCount);

      // Group the targets by the worker that owns their socket. Only pointer
      // work happens here: the encode and the write are done after the lock is
      // released, once per worker instead of once per message.
      for i := 0 to targetCount - 1 do
      begin
        sess := targets[i].Sess;
        dqos := QoS;
        if Integer(targets[i].QoS) < Ord(dqos) then
            dqos := TMqttQoS(targets[i].QoS);
        ctx := FindClientBySession(sess);
        if (ctx = nil) or (ctx.Phase <> mbpReady) then
        begin
          QueueOffline(sess, Topic, Payload, dqos, Retain);
          Continue;
        end;
        FindOrCreateBatch(jobs, ctx.Reactor).Add(sess.ID, targets[i].QoS,
          targets[i].RAP);
      end;
    finally
        matched.Free;
        sharedEntries.Free;
        seen.Free;
    end;
  finally
      FState.Leave;
  end;
  // Reactor calls happen with the state lock released: the lock order is
  // reactor -> state, and every callback a reactor fires already holds its
  // own lock. Our own share runs inline, the other workers get one job each.
  for i := 0 to jobs.Count - 1 do
  begin
    job := TMqttBrokerBatchJob(jobs[i]);
    job.Topic := MqttUniqueString(Topic);
    job.Payload := Copy(Payload);
    job.PubQoS := QoS;
    job.Retain := Retain;
    if (Src <> nil) and (job.Owner = Src) then
    begin
      DeliverBatch(job);
      job.Free;
    end
    else
        PostToWorker(job.Owner, job);
  end;
  jobs.Free;
end;

function TMqttBroker.QueueOffline(const Sess: TMqttSession; const Topic: TMqttText;
  const Payload: TBytes; const dqos: TMqttQoS; const Retain: Boolean): Boolean;
var
  clone: TMqttMessage;
begin
  // Caller holds FState. A subscriber without a live socket either gets the
  // message queued into its session or counts as a dropped message.
  Result := True;
  if dqos = mqAtMostOnce then
  begin
    BumpCounter(FMsgDropped);
    Exit;
  end;
  clone := TMqttMessage.Create;
  clone.Topic := Topic;
  clone.Payload := Copy(Payload);
  clone.QoS := dqos;
  clone.Retain := Retain;
  if not Sess.QueuePending(clone) then
      BumpCounter(FMsgDropped);
end;

function TMqttBroker.FindOrCreateBatch(const Jobs: TCore_List;
  const R: TMqttReactor): TMqttBrokerBatchJob;
var
  i: Integer;
begin
  // Caller holds FState and passes a fresh list, so the linear scan is over the
  // worker count, not over the subscriber count.
  for i := 0 to Jobs.Count - 1 do
      if TMqttBrokerBatchJob(Jobs[i]).Owner = R then
      begin
        Result := TMqttBrokerBatchJob(Jobs[i]);
        Exit;
      end;
  Result := TMqttBrokerBatchJob.Create;
  Result.Broker := Self;
  Result.Owner := R;
  Jobs.Add(Result);
end;

procedure TMqttBroker.PostBatches(const Jobs: TCore_List; const Topic: TMqttText;
  const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
var
  i: Integer;
  Job: TMqttBrokerBatchJob;
begin
  if Jobs = nil then
      Exit;
  for i := 0 to Jobs.Count - 1 do
  begin
    Job := TMqttBrokerBatchJob(Jobs[i]);
    // One owned copy per worker, so no reference counted value is shared with
    // this thread once the job is queued.
    Job.Topic := MqttUniqueString(Topic);
    Job.Payload := Copy(Payload);
    Job.PubQoS := QoS;
    Job.Retain := Retain;
    PostToWorker(Job.Owner, Job);
  end;
  Jobs.Clear;
end;

procedure TMqttBroker.DeliverBatch(const Job: TMqttBrokerBatchJob);
var
  sends: TMqttBrokerSends;
  sendCount: Integer;
  repost: TCore_List;
  i, k, limit: Integer;
  sess: TMqttSession;
  ctx: TMqttBrokerClient;
  p: Pointer;
  dqos: TMqttQoS;
  retainFlag: Boolean;
  id: Word;
  msg: TMqttMessage;
  data: TBytes;
  cache: array[0..5] of TBytes;
  have: array[0..5] of Boolean;
  Pkt: TMqttPacket;
begin
  if (Job = nil) or (Job.Count = 0) then
      Exit;
  repost := nil;
  SetLength(sends, Job.Count);
  sendCount := 0;
  for i := 0 to 5 do
      have[i] := False;

  // Phase one, under the state lock: resolve which socket each target lives on
  // and reserve the QoS state. Nothing is encoded and nothing is written here,
  // so a 100k fanout no longer serialises 16 workers on this lock.
  FState.Enter;
  try
    for i := 0 to Job.Count - 1 do
    begin
      sess := nil;
      if FBySessionID.Get(Pointer(Job.SIDs[i]), p) and (p <> nil) then
          sess := TMqttSession(p);
      if sess = nil then
      begin
        // The session vanished between fanout planning and delivery. Count it:
        // an uncounted Continue here makes MessagesOut look complete while the
        // subscriber silently receives fewer frames.
        BumpCounter(FMsgDropped);
        Continue;
      end;
      dqos := Job.PubQoS;
      if Integer(Job.SubQoS[i]) < Ord(dqos) then
          dqos := TMqttQoS(Job.SubQoS[i]);
      ctx := FindClientBySession(sess);
      if (ctx = nil) or (ctx.Phase <> mbpReady) then
      begin
        QueueOffline(sess, Job.Topic, Job.Payload, dqos, Job.Retain);
        Continue;
      end;
      if ctx.Reactor <> Job.Owner then
      begin
        // Takeover in flight: the socket now belongs to another worker.
        if repost = nil then
            repost := TCore_List.Create;
        FindOrCreateBatch(repost, ctx.Reactor).Add(sess.ID, Job.SubQoS[i],
          Job.RAP[i]);
        Continue;
      end;
      retainFlag := Job.Retain and Job.RAP[i];
      id := 0;
      if dqos > mqAtMostOnce then
      begin
        id := sess.AllocatePacketID;
        if id = 0 then
        begin
          BumpCounter(FMsgDropped);
          Continue;
        end;
        msg := TMqttMessage.Create;
        msg.Topic := Job.Topic;
        msg.Payload := Copy(Job.Payload);
        msg.QoS := dqos;
        msg.Retain := retainFlag;
        sess.AddOutbound(id, msg);
      end;
      limit := FMaxPacketSize;
      if (sess.MaxPacketSize > 0) and (Integer(sess.MaxPacketSize) < limit) then
          limit := Integer(sess.MaxPacketSize);
      sends[sendCount].Conn := ctx.Conn;
      sends[sendCount].Version := ctx.Version;
      sends[sendCount].QoS := Ord(dqos);
      sends[sendCount].Retain := retainFlag;
      sends[sendCount].PacketID := id;
      sends[sendCount].Limit := limit;
      Inc(sendCount);
    end;
  finally
      FState.Leave;
  end;

  // Phase two, lock free: one encode per wire format for QoS 0, one write per
  // socket. 100k subscribers cost 100k writes, not 100k packets plus 100k
  // objects plus 100k lock round trips.
  for i := 0 to sendCount - 1 do
  begin
    if sends[i].QoS = 0 then
    begin
      k := Ord(sends[i].Version) * 2;
      if sends[i].Retain then
          Inc(k);
      if not have[k] then
      begin
        Pkt := TMqttPacket.Create(mptPublish);
        try
          Pkt.Topic := Job.Topic;
          Pkt.Payload := Job.Payload;
          Pkt.QoS := mqAtMostOnce;
          Pkt.Retain := sends[i].Retain;
          Pkt.Dup := False;
          cache[k] := Pkt.Encode(sends[i].Version);
        finally
            Pkt.Free;
        end;
        have[k] := True;
      end;
      data := cache[k];
    end
    else
    begin
      Pkt := TMqttPacket.Create(mptPublish);
      try
        Pkt.Topic := Job.Topic;
        Pkt.Payload := Job.Payload;
        Pkt.QoS := TMqttQoS(sends[i].QoS);
        Pkt.Retain := sends[i].Retain;
        Pkt.Dup := False;
        Pkt.PacketID := sends[i].PacketID;
        data := Pkt.Encode(sends[i].Version);
      finally
          Pkt.Free;
      end;
    end;
    if Length(data) = 0 then
        Continue;
    if (sends[i].Limit > 0) and (Length(data) > sends[i].Limit) then
    begin
      BumpCounter(FMsgDropped);
      Continue;
    end;
    if Job.Owner.Send(sends[i].Conn, @data[0], Length(data)) then
    begin
      BumpCounter(FMsgOut);
      Inc(FPubDelivered);
      Inc(FPubBytesDelivered, Length(Job.Payload));
    end
    else
        BumpCounter(FMsgDropped);
  end;
  sends := nil;

  // A target that moved to another worker (takeover) ends up in a new batch.
  if repost <> nil then
  begin
    PostBatches(repost, Job.Topic, Job.Payload, Job.PubQoS, Job.Retain);
    repost.Free;
  end;
end;

procedure TMqttBroker.BoxAdd(const Box: TCore_List; const R: TMqttReactor;
  const Conn: TMqttNetConn; var Data: TBytes);
var
  P: TMqttBrokerOutPacket;
begin
  if (Box = nil) or (Conn = nil) or (Length(Data) = 0) then
      Exit;
  P := TMqttBrokerOutPacket.Create;
  P.Reactor := R;
  P.Conn := Conn;
  P.Data := Data;
  Data := nil;             // ownership moved to the outbox, no shared buffer
  Box.Add(P);
end;

procedure TMqttBroker.FlushBox(const Box: TCore_List);
var
  i: Integer;
  P: TMqttBrokerOutPacket;
begin
  if Box = nil then
      Exit;
  for i := 0 to Box.Count - 1 do
  begin
    P := TMqttBrokerOutPacket(Box[i]);
    if (P.Data <> nil) and (Length(P.Data) > 0) and (P.Conn <> nil) and
      (P.Reactor <> nil) then
    begin
      try
        P.Reactor.Send(P.Conn, @P.Data[0], Length(P.Data));
      except
        // A send on a dying socket must not take the broker down; the loop
        // notices the closed socket and fires OnDisconnected.
      end;
    end;
  end;
end;

procedure TMqttBroker.FreeBox(const Box: TCore_List);
var
  i: Integer;
begin
  if Box = nil then
      Exit;
  for i := 0 to Box.Count - 1 do
      TMqttBrokerOutPacket(Box[i]).Free;
  Box.Clear;
end;

procedure TMqttBroker.DeliverRetained(const Ctx: TMqttBrokerClient; const Sub: TMqttSubscription;
  const IsNew: Boolean; const Box: TCore_List);
var
  list: TCore_List;
  i: Integer;
  msg: TMqttMessage;
  dqos: TMqttQoS;
  Pkt: TMqttPacket;
  id: Word;
  data: TBytes;
  deliverIt: Boolean;
  SharedGroup, RealFilter: TMqttText;
begin
  // Shared subscriptions never receive retained messages for the group filter.
  MqttParseSharedFilter(Sub.Filter, SharedGroup, RealFilter);
  if SharedGroup <> '' then
      Exit;
  deliverIt := True;
  if Ctx.Session.Version = mvMqtt5 then
  begin
    case Sub.RetainHandling of
      rhDoNotSend: deliverIt := False;
      rhSendAtSubscribeIfNew: deliverIt := IsNew;
    end;
  end;
  if not deliverIt then
      Exit;

  list := TCore_List.Create;
  try
    FTree.RetainedFor(Sub.Filter, list);
    for i := 0 to list.Count - 1 do
    begin
      msg := TMqttMessage(list[i]);
      dqos := msg.QoS;
      if Ord(Sub.QoS) < Ord(dqos) then
          dqos := Sub.QoS;
      Pkt := TMqttPacket.Create(mptPublish);
      try
        Pkt.Topic := msg.Topic;
        Pkt.Payload := msg.Payload;
        Pkt.QoS := dqos;
        Pkt.Retain := True;
        if dqos > mqAtMostOnce then
        begin
          id := Ctx.Session.AllocatePacketID;
          if id = 0 then
              Break;
          Pkt.PacketID := id;
          Ctx.Session.AddOutbound(id, msg.Clone);
        end;
        if EncodeFor(Ctx.Session, Pkt, data) then
        begin
          BoxAdd(Box, Ctx.Reactor, Ctx.Conn, data);
          BumpCounter(FMsgOut);
        end;
      finally
          Pkt.Free;
      end;
    end;
  finally
      list.Free;
  end;
end;

procedure TMqttBroker.DrainPending(const Ctx: TMqttBrokerClient);
var
  msg: TMqttMessage;
  job: TMqttBrokerBatchJob;
  count: Integer;
begin
  // Pending queue belongs to the session and is only touched under FState:
  // another worker may be queueing into it while this one is connecting.
  count := 0;
  repeat
    msg := nil;
    FState.Enter;
    try
      if Ctx.Session.PendingCount > 0 then
          msg := Ctx.Session.TakePending(0);
    finally
        FState.Leave;
    end;
    if msg = nil then
        Break;
    // Deliver through the normal batch path so the drained messages are
    // encoded and written exactly like live traffic.
    job := TMqttBrokerBatchJob.Create;
    job.Broker := Self;
    job.Owner := Ctx.Reactor;
    job.Topic := msg.Topic;
    job.Payload := Copy(msg.Payload);
    job.PubQoS := msg.QoS;
    job.Retain := msg.Retain;
    job.Add(Ctx.Session.ID, Ord(msg.QoS), True);
    DeliverBatch(job);
    job.Free;
    msg.Free;
    Inc(count);
  until count > 10000;   // safety valve for pathological queues
end;

procedure TMqttBroker.StoreRetained(const Topic: TMqttText; const Payload: TBytes;
  const QoS: TMqttQoS);
var
  msg: TMqttMessage;
begin
  FState.Enter;
  try
    if Length(Payload) = 0 then
        FTree.SetRetained(Topic, nil) // empty retained payload clears the slot
    else
    begin
      msg := TMqttMessage.Create;
      msg.Topic := Topic;
      msg.Payload := Copy(Payload);
      msg.QoS := QoS;
      msg.Retain := True;
      FTree.SetRetained(Topic, msg);
    end;
  finally
      FState.Leave;
  end;
end;

procedure TMqttBroker.PublishWill(const Ctx: TMqttBrokerClient);
var
  w: TMqttWillOptions;
begin
  if (Ctx.Session = nil) or (not Ctx.Session.HasWill) then
      Exit;
  w := Ctx.Session.Will;
  Log(mllInfo, Format('publishing will for %s on %s', [MqttNativeText(Ctx.Session.ClientID), MqttNativeText(w.Topic)]));
  if w.Retain then
      StoreRetained(w.Topic, w.Payload, w.QoS);
  PublishInternal(w.Topic, Copy(w.Payload), w.QoS, w.Retain, Ctx.Session, Ctx.Session.ClientID);
  Ctx.Session.ClearWill;
end;

{ Helpers ---------------------------------------------------------------- }

function TMqttBroker.SessionOf(const ClientID: TMqttText): TMqttSession;
begin
  Result := TMqttSession(FSessions.Get(ClientID));
end;

function TMqttBroker.NewSession(const ClientID: TMqttText; const Version: TMqttVersion): TMqttSession;
begin
  Result := TMqttSession.Create(ClientID, Version);
  Result.ID := UInt64(BumpCounter(FNextSessionID));
  FSessions.Put(ClientID, Result);
  FBySessionID.Put(Pointer(Result.ID), Result);
end;

procedure TMqttBroker.DropSession(const S: TMqttSession);
begin
  if S = nil then
      Exit;
  if FSessions.Get(S.ClientID) = S then
      FSessions.Remove(S.ClientID);
  FBySessionID.Put(Pointer(S.ID), nil);   // nil marks the id as gone
  S.Free;
end;

procedure TMqttBroker.DetachSession(const S: TMqttSession);
begin
  // Removes the session from the lookup tables without freeing it: the context
  // that still points at it owns the free. Caller holds FState.
  if S = nil then
      Exit;
  if FSessions.Get(S.ClientID) = S then
      FSessions.Remove(S.ClientID);
  FBySessionID.Put(Pointer(S.ID), nil);
end;

function TMqttBroker.FindClientBySession(const S: TMqttSession): TMqttBrokerClient;
begin
  // Caller holds FState. The session carries a back reference maintained by the
  // broker, so resolving the socket is a pointer read, not a search.
  Result := nil;
  if S = nil then
      Exit;
  Result := TMqttBrokerClient(S.ClientRef);
  if (Result <> nil) and (Result.Session <> S) then
      Result := nil;
end;

function TMqttBroker.FindClientByID(const ClientID: TMqttText): TMqttBrokerClient;
begin
  // Caller holds FState.
  Result := TMqttBrokerClient(FClients.Get(ClientID));
end;

procedure TMqttBroker.PostToWorker(const R: TMqttReactor; const Job: TMqttReactorJob);
begin
  if (R = nil) or (FWorkerCount = 0) then
  begin
    Job.Free;
    Exit;
  end;
  R.PostJob(Job);   // takes the reactor job lock only, safe from any thread
end;

procedure TMqttBroker.SetLastError(const Text: string);
begin
  FErrLock.Enter;
  try
    FLastError := Text;
  finally
      FErrLock.Leave;
  end;
end;

function TMqttBroker.BumpCounter(var Counter: Int64): Int64;
begin
{$IFDEF FPC}
  Result := MqttAtomicAdd64(Counter, 1);
{$ELSE}
  Result := AtomicIncrement(Counter);
{$ENDIF}
end;

procedure TMqttBroker.CloseClientHere(const Seq: UInt64; const ClientID: TMqttText;
  const R: TMqttReactor);
var
  i, idx: Integer;
  Ctx, Hit: TMqttBrokerClient;
  List: TCore_List;
begin
  // Runs on the worker that owns R. The context is looked up in this worker's
  // own list by its unique sequence number: the client id map already points
  // at the new connection, and a stale pointer could have been freed.
  Hit := nil;
  idx := WorkerIndexOf(R);
  if (idx >= 0) and (FWorkerClients[idx] <> nil) then
  begin
    List := FWorkerClients[idx];
    for i := 0 to List.Count - 1 do
    begin
      Ctx := TMqttBrokerClient(List[i]);
      if Ctx.Seq = Seq then
      begin
        Hit := Ctx;
        Break;
      end;
    end;
  end;
  if Hit = nil then
      Exit;
  Hit.SuppressWill := True;
  Log(mllDebug, 'closing previous connection of ' + ClientID);
  R.AbortConn(Hit.Conn);
end;

procedure TMqttBroker.FireConnected(const ClientID: TMqttText);
begin
  if not Assigned(FOnClientConnected) then
      Exit;
  try
    FOnClientConnected(Self, ClientID);
  except
    on E: Core_Exception do
        Log(mllWarning, 'OnClientConnected handler error: ' + E.Message);
  end;
end;

procedure TMqttBroker.FireDisconnected(const ClientID: TMqttText);
begin
  if not Assigned(FOnClientDisconnected) then
      Exit;
  try
    FOnClientDisconnected(Self, ClientID);
  except
    on E: Core_Exception do
        Log(mllWarning, 'OnClientDisconnected handler error: ' + E.Message);
  end;
end;

procedure TMqttBroker.FireMessage(const ClientID, Topic: TMqttText; const Payload: TBytes;
  const QoS: TMqttQoS; const Retain: Boolean);
begin
  if not Assigned(FOnMessage) then
      Exit;
  try
    FOnMessage(Self, ClientID, Topic, Payload, QoS, Retain);
  except
    on E: Core_Exception do
        Log(mllWarning, 'OnMessage handler error: ' + E.Message);
  end;
end;

function TMqttBroker.EncodeFor(const S: TMqttSession; const Pkt: TMqttPacket; out Data: TBytes): Boolean;
var
  limit: Integer;
begin
  Data := Pkt.Encode(S.Version);
  limit := FMaxPacketSize;
  if (S.MaxPacketSize > 0) and (S.MaxPacketSize < UInt32(limit)) then
      limit := Integer(S.MaxPacketSize);
  Result := (limit <= 0) or (Length(Data) <= limit);
  if not Result then
  begin
    BumpCounter(FMsgDropped);
    Log(mllWarning, Format('packet to %s exceeds its maximum packet size', [MqttNativeText(S.ClientID)]));
  end;
end;

procedure TMqttBroker.SendPacket(const Ctx: TMqttBrokerClient; const Pkt: TMqttPacket);
var
  data: TBytes;
begin
  // Caller is the worker that owns Ctx.Conn, and holds no state lock.
  if Ctx.Phase = mbpClosed then
      Exit;
  // Before CONNECT there is no session, and rejections still have to be
  // answered. Encode with the version peeked from the CONNECT instead of
  // dereferencing a session that does not exist yet.
  if Ctx.Session = nil then
  begin
    data := Pkt.Encode(Ctx.Version);
    if Length(data) > 0 then
        Ctx.Reactor.Send(Ctx.Conn, @data[0], Length(data));
    Exit;
  end;
  if EncodeFor(Ctx.Session, Pkt, data) then
      Ctx.Reactor.Send(Ctx.Conn, @data[0], Length(data));
end;

procedure TMqttBroker.SendConnAck(const Ctx: TMqttBrokerClient; const Present: Boolean; const Code: Byte);
var
  Pkt: TMqttPacket;
  props: TMqttPropertyArray;
begin
  Pkt := TMqttPacket.Create(mptConnAck);
  try
    Pkt.SessionPresent := Present;
    Pkt.ReasonCode := Code;
    if Ctx.Version = mvMqtt5 then
    begin
      SetLength(props, 0);
      Pkt.Props := props;
    end;
    SendPacket(Ctx, Pkt);
  finally
      Pkt.Free;
  end;
end;

procedure TMqttBroker.SendSimpleAck(const Ctx: TMqttBrokerClient; const PType: TMqttPacketType;
  const PacketID: Word; const Code: Byte);
var
  Pkt: TMqttPacket;
begin
  Pkt := TMqttPacket.Create(PType);
  try
    Pkt.PacketID := PacketID;
    if Ctx.Session.Version = mvMqtt5 then
        Pkt.ReasonCode := Code;
    SendPacket(Ctx, Pkt);
  finally
      Pkt.Free;
  end;
end;

procedure TMqttBroker.CloseWithError(const Ctx: TMqttBrokerClient; const Code: Byte; const Text: string);
var
  Pkt: TMqttPacket;
begin
  Log(mllWarning, Format('closing %s: %s (0x%.2x)',
    [Ctx.Addr, Text, Code]));
  SetLastError(Text);
  if (Ctx.Session <> nil) and (Ctx.Session.Version = mvMqtt5) and (Ctx.Phase = mbpReady) then
  begin
    Pkt := TMqttPacket.Create(mptDisconnect);
    try
      Pkt.ReasonCode := Code;
      SendPacket(Ctx, Pkt);
    finally
        Pkt.Free;
    end;
  end;
  if Ctx.Session <> nil then
      Ctx.Session.ClearWill
  else
      Ctx.SuppressWill := True;
  Ctx.CleanDisconnect := True;
  Ctx.Phase := mbpClosed;
  Ctx.Reactor.CloseConn(Ctx.Conn);
end;

end.
