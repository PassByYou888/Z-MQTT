{
  Z.MQTT.Net - portable non blocking socket layer and poll based reactor.

  Why this exists instead of reusing an existing socket library:
    * The library must build from a plain source folder with Delphi and FPC on
      Windows, Linux and Android (verified constraint: FPC refuses a drive
      root as a unit search path, which rules out the repository root stack).
    * MQTT only needs a reliable byte stream.

  Platform support: Windows (WSAPoll) and Linux/Android (poll). macOS needs a
  sockaddr_in variant with sin_len and is not claimed as supported here.

  Threading model: one TMqttReactor owns one thread; all events fire on it.
  Listen/Connect/Send/Close are callable from other threads.
}

unit Z.MQTT.Net;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

{$IFDEF FPC}
  {$IF DEFINED(FREEBSD) OR DEFINED(DARWIN)}
    // BSD kernels have no epoll but do have kqueue. Without it the only POSIX
    // backend left is poll(), and FreeBSD degrades that to a linear scan of the
    // whole fd set once the set is large: measured 74836 sockets, one reactor
    // stuck inside sopoll_generic while the other workers idled. kqueue is the
    // difference between "works at 10k" and "holds 100k".
    {$DEFINE MQTT_HAVE_KQUEUE}
  {$ENDIF}
{$ENDIF FPC}

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  SysUtils, Z.Core, Z.MQTT.Types, Z.MQTT.Buffer;

const
  MQTT_NET_READ_CHUNK = 32 * 1024;
  /// Upper bound on how long Stop() waits for the compute task to leave the
  /// loop, and for the accept task to return, before reporting a timeout.
  MQTT_NET_STOP_TIMEOUT_MS = 5000;
  MQTT_NET_DEFAULT_BACKLOG = 65535; // 100k connects arrive far faster than any small backlog drains; the OS clamps this to its own ceiling (somaxconn on Linux/BSD)

  // poll event bits. IMPORTANT: Winsock uses different values than POSIX:
  // POLLIN=$0300, POLLOUT=$0010, POLLERR=$0001, POLLHUP=$0002, POLLNVAL=$0004.
  // Passing POSIX values to WSAPoll makes it fail with WSAEINVAL (10022).
  {$IFDEF MSWINDOWS}
  MQTT_POLLIN = $0300;   // POLLRDNORM or POLLRDBAND
  MQTT_POLLOUT = $0010;  // POLLWRNORM
  MQTT_POLLERR = $0001;
  MQTT_POLLHUP = $0002;
  MQTT_POLLNVAL = $0004;
  {$ELSE}
  MQTT_POLLIN = $0001;
  MQTT_POLLOUT = $0004;
  MQTT_POLLERR = $0008;
  MQTT_POLLHUP = $0010;
  MQTT_POLLNVAL = $0020;
  {$ENDIF}

type
  {$IFDEF MSWINDOWS}
  TSockHandle = NativeUInt;
  {$ELSE}
  TSockHandle = Integer;
  {$ENDIF MSWINDOWS}

  TMqttConnState = (mcsConnecting, mcsConnected, mcsClosed);

  TMqttPollFd = record
    FD: TSockHandle;
    Events: SmallInt;
    REvents: SmallInt;
  end;
  PMqttPollFd = ^TMqttPollFd;

  // One epoll_wait entry, kept as raw bytes on purpose. struct epoll_event
  // puts its payload either at offset 4 (packed ABI) or offset 8 (naturally
  // aligned ABI such as aarch64), and a wrong guess fails silently: the event
  // arrives, the payload reads as nil, the socket is never serviced. 24 bytes
  // cover both layouts; see SetEpollPayload/GetEpollPayload in the epoll
  // backend below.
  TMqttEpollRec = array[0..23] of Byte;

  {$IFDEF MQTT_HAVE_KQUEUE}
  // struct kevent (FreeBSD 12+ / macOS 10.15+, 64 bit): 8+2+2+4 = 16, then
  // two pointer sized fields => 32 bytes, then uint64_t ext[4] => 64 bytes.
  // The ext[] tail is part of the ABI: the kernel writes 64 bytes per event,
  // so a shortened record silently reads garbage from event 2 onwards and
  // overruns the event buffer by half. KQ_EVENT_SIZE guards this.
  TMqttKqEvent = record
    Ident: NativeUInt;    // fd
    Filter: SmallInt;     // EVFILT_READ / EVFILT_WRITE
    Flags: Word;          // EV_ADD, EV_DELETE, EV_EOF ...
    FFlags: LongWord;
    Data: NativeInt;
    UData: Pointer;       // TMqttNetConn, nil for the wake pipe
    Ext: array[0..3] of UInt64;   // kernel ABI tail, must not be trimmed
  end;
  PMqttKqEvent = ^TMqttKqEvent;

  TTimeSpec = record
    tv_sec: NativeInt;
    tv_nsec: NativeInt;
  end;
  PTimeSpec = ^TTimeSpec;
  {$ENDIF MQTT_HAVE_KQUEUE}

  {$IFDEF MSWINDOWS}
  // Overlapped operation context for the IOCP backend. The OVERLAPPED record
  // must sit at offset 0: the kernel writes its status words there.
  TMqttOverlapped = record
    Internal: NativeUInt;
    InternalHigh: NativeUInt;
    Offset: LongWord;
    OffsetHigh: LongWord;
    hEvent: NativeUInt;
  end;

  TMqttWSABuf = record
    Len: LongWord;
    Buf: PAnsiChar;
  end;
  PMqttWSABuf = ^TMqttWSABuf;

  TMqttIocpOpKind = (iokRecv, iokSend, iokConnect);

  // Recv and send share one buffer size on purpose: MQTT control packets are
  // small, and 100k connections x 2 x 4KB is the difference between 800MB and
  // 3.2GB of per-connection buffers.
  TMqttIocpBuf = array[0..1023] of Byte;

  PMqttIocpOv = ^TMqttIocpOv;
  TMqttIocpOv = record
    Ov: TMqttOverlapped;
    Kind: TMqttIocpOpKind;
    Owner: Pointer;      // TMqttNetConn, not owned
    BufLen: LongWord;
    Buf: TMqttIocpBuf;
  end;
  {$ENDIF MSWINDOWS}

  TMqttNetConn = class(TCore_Object_Intermediate)
  public
    Handle: TSockHandle;
    State: TMqttConnState;
    PeerAddr: string;
    PeerPort: Word;
    LocalPort: Word;
    IsListener: Boolean;
    UserData: TCore_Object;       // protocol layer payload, not owned here
    ReadQ: TMqttByteQueue;   // received bytes not yet parsed by the protocol
    WriteQ: TMqttByteQueue;  // bytes queued for sending
    // Raw byte counters as seen by the socket layer. BytesIn growing while the
    // protocol parses fewer frames means the loss is inside the read queue or
    // the parser, not on the wire.
    BytesIn: Int64;
    BytesOut: Int64;
    LastActive: UInt64;
    CloseAfterFlush: Boolean;
    PeerClosed: Boolean; // peer sent FIN; deliver buffered bytes, then close
    Doomed: Boolean;            // closed, waiting to be freed
    EpollMask: LongWord;        // interest currently registered with epoll (POSIX only)
    {$IFDEF MQTT_HAVE_KQUEUE}
    KqMask: LongWord;           // bit 1 = EVFILT_READ armed, bit 2 = EVFILT_WRITE armed
    {$ENDIF MQTT_HAVE_KQUEUE}
    ConnSlot: Integer;          // index in TMqttReactor.FConns, -1 when untracked
    {$IFDEF MSWINDOWS}
    // IOCP backend state. PendingOps counts outstanding overlapped calls so the
    // object is only freed after the last completion has been consumed.
    OvRecv: PMqttIocpOv;
    OvSend: PMqttIocpOv;
    Sending: Boolean;
    // Bytes of OvSend^.Buf already acknowledged by the kernel. A stream socket
    // may complete a send with fewer bytes than requested; without this offset
    // the tail of that chunk was silently dropped and the protocol stream lost
    // whole packets (rare, load dependent, and invisible to the caller).
    SendOff: Integer;
    RecvPosted: Boolean;
    PendingOps: Integer;
    {$ENDIF MSWINDOWS}
    constructor Create;
    destructor Destroy; override;
    function PendingWrite: Integer;
  end;

  TMqttNetConnEvent = procedure(Sender: TCore_Object; Conn: TMqttNetConn) of object;
  TMqttNetTimerEvent = procedure(Sender: TCore_Object; NowTick: UInt64) of object;

  /// A unit of work handed to a reactor thread by another thread.
  ///
  /// Connection state (WriteQ, session bookkeeping, packet ids) is only ever
  /// touched on the reactor that owns the socket. When one reactor needs
  /// something done on another - a publish reaching a subscriber that lives on
  /// a different worker - it posts a job instead of touching the data directly.
  /// The reactor runs it on its own thread and frees it afterwards.
  TMqttReactorJob = class(TCore_Object_Intermediate)
  public
    procedure Run; virtual; abstract;
  end;

  TMqttReactor = class;

  /// Asked for every accepted socket: which reactor should own it. One listener
  /// accepts, the workers get the sockets round robin, so a single accept path
  /// serves any number of threads.
  TMqttReactorPickEvent = function(Sender: TCore_Object): TMqttReactor of object;

  /// One reactor = one thread = one event loop = N sockets.
  ///
  /// Several reactors can serve one broker: reactor 0 owns the listener and
  /// hands accepted sockets to the others, which run their own loop on their own
  /// thread. Nothing is shared between loops except what the protocol layer
  /// explicitly posts.
  ///
  /// The loop body runs as a Z.Core TCompute task, so the library uses the Z
  /// thread pool instead of owning an RTL thread per reactor. TCompute offers
  /// no WaitFor, therefore the reactor tracks its own thread id and a running
  /// flag, and Stop() waits on that flag.
  TMqttReactor = class(TCore_Object)
  private
    FLock: TCritical;
    FConns: TCore_List;      // TMqttNetConn, owned
    FListens: TCore_List;    // TMqttNetConn with IsListener, owned
    FStopping: Boolean;
    FRunning: Boolean;
    // NativeUInt, not TThreadID: on FreeBSD 15.1 + FPC 3.2.3 TThreadID is a
    // distinct 8-byte type that cannot be compared against 0 or assigned a
    // shortint, so every comparison in this unit would fail to compile. The
    // numeric value is identical, only the declared type differs.
    FThreadID: NativeUInt;     // set by the compute task, 0 until it starts
    // In-flight marker owned by TCompute. The dispatch overload that takes
    // IsRuning/IsExit sets it to True before the task is queued and back to
    // False only after the callback has returned. Stop must wait on it, not on
    // FRunning: between RunM and the pool actually picking the task up FRunning
    // is still False, and a reactor freed inside that window is entered by the
    // pool thread afterwards - the loop then runs on a released object and the
    // heap dies later, as EInvalidPointer inside an unrelated Free.
    FInFlight: Boolean;
    FExitFlag: Boolean;     // task cancellation flag maintained by TCompute
    FMaxConnections: Integer;
    FTimerInterval: Integer;
    FLastTimer: UInt64;
    FBytesIn: Int64;
    FBytesOut: Int64;
    FOnConnected: TMqttNetConnEvent;
    FOnDisconnected: TMqttNetConnEvent;
    FOnData: TMqttNetConnEvent;
    FOnTimer: TMqttNetTimerEvent;
    FErrorText: string;
    FUsePoll: Boolean; // Windows only switch, declared everywhere for the property
    FGarbage: TCore_List;   // closed connections waiting for the batch to finish
    FGarbageLock: TCritical;
    // Cross-thread handoff. Both queues are leaf locks: nothing is called while
    // they are held, so they can never take part in a deadlock with FLock.
    FJobs: TCore_List;
    FJobLock: TCritical;
    FPending: TCore_List;   // accepted sockets that another reactor handed over
    FPendingLock: TCritical;
    FOnPickAcceptTarget: TMqttReactorPickEvent;
    {$IFNDEF MSWINDOWS}
    FWakeFd: Integer;  // eventfd used to break epoll_wait when work arrives
    FEpollWakeEv: TMqttEpollRec;
    // epoll backend (Linux and Android). FEpoll is -1 until the loop opens it;
    // 0 or a negative value after that means the kernel said no and the poll
    // loop takes over.
    FEpoll: Integer;
    FEpollPayOff: Integer;    // 4 or 8, measured by CalibrateEpoll; 0 = not yet
    FEpollStride: Integer;    // 12 or 16, event array stride, measured with it
    FEpollBuf: array of Byte; // rc * FEpollStride bytes of raw events
    FEpollCap: Integer;       // events the buffer holds
    {$IFDEF MQTT_HAVE_KQUEUE}
    // kqueue backend (FreeBSD, macOS). FWakeRd is the read end of a pipe that
    // stands in for eventfd, which those kernels do not have.
    FKq: Integer;
    FWakeRd: Integer;
    FKqBuf: array of TMqttKqEvent;
    FKqCap: Integer;
    {$ENDIF MQTT_HAVE_KQUEUE}
    {$ENDIF MSWINDOWS}
    {$IFDEF MSWINDOWS}
    // IOCP backend (Windows). One completion port, one reactor thread; all
    // connection state is mutated on that thread only.
    FIocp: NativeUInt;
    FAcceptQ: TCore_List;          // accepted TSockHandle values awaiting wrapping
    FAcceptLock: TCritical; // separate from FLock: accept must never wait on protocol work
    FAcceptThread: TCore_Object;   // TMqttAcceptThread, declared in the implementation
    FAcceptDone: Integer;     // 0 while the accept task runs, 1 when it returned
    FConnectExProc: Pointer;
    {$ENDIF MSWINDOWS}
    procedure RunJobs;
    procedure DrainPendingConns;
    function PickAcceptTarget: TMqttReactor;
    {$IFNDEF MSWINDOWS}
    function BeginEpoll: Boolean;
    function CalibrateEpoll: Boolean;
    procedure SetEpollPayload(const Ev: Pointer; const Mask: LongWord; const Payload: Pointer);
    function GetEpollPayload(const Ev: Pointer): Pointer;
    procedure SetInterest(const Conn: TMqttNetConn; const Mask: LongWord);
    procedure ProcessEpollConn(const Conn: TMqttNetConn; const Events: LongWord);
    procedure EpollLoop;
    {$ENDIF MSWINDOWS}
    {$IFDEF MQTT_HAVE_KQUEUE}
    function BeginKqueue: Boolean;
    procedure SetKqInterest(const Conn: TMqttNetConn; const Mask: LongWord);
    procedure ProcessKqConn(const Conn: TMqttNetConn; const Ev: PMqttKqEvent);
    procedure KqLoop;
    {$ENDIF MQTT_HAVE_KQUEUE}
    procedure DoCloseConn(const Conn: TMqttNetConn; const Notify: Boolean);
    procedure TrackConn(const Conn: TMqttNetConn);
    procedure UntrackConn(const Conn: TMqttNetConn);
    /// Removes Conn from every ownership list. Call this right before freeing a
    /// connection: a stale pointer left in one list is what turns a shutdown
    /// race into EInvalidPointer on the second Free.
    procedure ForgetConn(const Conn: TMqttNetConn);
    procedure FlushWrite(const Conn: TMqttNetConn);
    function FillRead(const Conn: TMqttNetConn): Integer;
    procedure AcceptPending(const Listener: TMqttNetConn);
    procedure ProcessConns(const Conns: TCore_List; const Fds: PMqttPollFd; const Base: Integer);
    procedure FreeGarbage;
    procedure TimerTick;
    {$IFDEF MSWINDOWS}
    procedure IocpAcceptLoop;
    procedure IocpLoop;
    procedure IocpDrainAccepts;
    procedure IocpPostRecv(const Conn: TMqttNetConn);
    procedure IocpStartSend(const Conn: TMqttNetConn);
    procedure IocpOnRecv(const Conn: TMqttNetConn; Bytes: LongWord; ErrorCode: Integer);
    procedure IocpOnSend(const Conn: TMqttNetConn; Bytes: LongWord; ErrorCode: Integer);
    procedure IocpOnConnect(const Conn: TMqttNetConn; ErrorCode: Integer);
    procedure IocpReleaseConn(const Conn: TMqttNetConn);
    function IocpAssociate(const Conn: TMqttNetConn): Boolean;
    {$ENDIF MSWINDOWS}
  protected
    /// Loop body. Called on the TCompute task thread, never directly.
    procedure Execute;
    /// TCompute entry point: records the task thread id, then runs Execute.
    procedure ComputeEntry(Sender: TCompute);
  public
    constructor Create;
    destructor Destroy; override;

    /// Port 0 asks the OS for a free port; Listener.LocalPort then holds it.
    function Listen(const Host: string; const Port: Word; out Listener: TMqttNetConn;
      out ErrorText: string): Boolean;
    /// Asynchronous connect; the connection is usable once OnConnected fired.
    function Connect(const Host: string; const Port: Word;
      out Conn: TMqttNetConn; out ErrorText: string): Boolean;
    /// Same as Connect, but binds the local endpoint first. Needed to run more
    /// than 64k outgoing connections from one host: Windows hands out ephemeral
    /// ports from one global pool, so a caller must supply (IP, port) pairs.
    function ConnectEx(const Host: string; const Port: Word;
      const LocalAddr: string; const LocalPort: Word;
      out Conn: TMqttNetConn; out ErrorText: string): Boolean;

    function Send(const Conn: TMqttNetConn; const Buf: Pointer; const Len: Integer): Boolean;
    procedure CloseConn(const Conn: TMqttNetConn); // flush, then close
    procedure AbortConn(const Conn: TMqttNetConn); // close now

    /// Take ownership of an already connected socket. Safe from any thread: the
    /// socket is queued and registered by this reactor's own loop.
    procedure AttachConn(const Conn: TMqttNetConn);
    /// Run Job on this reactor's thread (called from any thread, takes ownership).
    procedure PostJob(const Job: TMqttReactorJob);
    /// Break the loop's wait so queued work is picked up immediately.
    procedure Wakeup;
    /// Identify the loop calling back, without the caller carrying an index.
    function SelfIdentity: TCore_Object;

    procedure Stop;
    /// Starts the loop on a Z.Core TCompute task. Returns immediately.
    procedure Start;
    function ConnectionCount: Integer;
    function ListenerCount: Integer;
    property Running: Boolean read FRunning;

    property OnConnected: TMqttNetConnEvent read FOnConnected write FOnConnected;
    property OnDisconnected: TMqttNetConnEvent read FOnDisconnected write FOnDisconnected;
    property OnData: TMqttNetConnEvent read FOnData write FOnData;
    property OnTimer: TMqttNetTimerEvent read FOnTimer write FOnTimer;
    property MaxConnections: Integer read FMaxConnections write FMaxConnections;
    property TimerInterval: Integer read FTimerInterval write FTimerInterval;
    /// Called once per accepted socket to choose the owning reactor; nil keeps
    /// every socket on the accepting reactor.
    property OnPickAcceptTarget: TMqttReactorPickEvent read FOnPickAcceptTarget
      write FOnPickAcceptTarget;
    property BytesIn: Int64 read FBytesIn;
    property BytesOut: Int64 read FBytesOut;
    property ErrorText: string read FErrorText;
    /// Force the poll backend. Windows defaults to IOCP and POSIX to epoll;
    /// poll is O(n) per call and caps a single reactor at a few thousand
    /// sockets. Kept as an escape hatch for kernels where epoll misbehaves and
    /// for A/B measurement.
    property UsePoll: Boolean read FUsePoll write FUsePoll;
    /// Diagnostics: which backend the last loop actually used.
    function BackendName: string;
    /// Diagnostics: backend detail, e.g. the measured epoll payload offset.
    function BackendDetail: string;
  end;

{ Low level helpers, also used directly by tests ------------------------ }

function MqttNetInit: Boolean;
procedure MqttNetDone;
function MqttHostToIPv4(const Host: string; out AddrNetworkOrder: LongWord): Boolean;
function MqttIPv4ToText(const AddrNetworkOrder: LongWord): string;
function MqttLastSocketError: Integer;
function MqttSocketErrorText(const Code: Integer): string;
function MqttSocketPoll(const Fds: PMqttPollFd; const Count: Integer; const TimeoutMs: Integer): Integer;


implementation

// Copies a pointer list across every supported compiler: FPC TCore_List is a
// Classes.TList subclass and has Assign, Delphi TCore_List derives from the
// generic list which does not, so the copy is done element by element.
procedure CopyPointerList(const Dst, Src: TCore_List);
var
  i: Integer;
begin
  Dst.Clear;
  for i := 0 to Src.Count - 1 do
      Dst.Add(Src[i]);
end;

{$IFDEF MSWINDOWS}
// NOTE: the Windows unit is deliberately not used here: FPC's Windows unit
// re-exports TCritical as TRTLCriticalSection, shadowing SyncObjs.

const
  WS_LIB = 'ws2_32.dll';
  AF_INET = 2;
  SOCK_STREAM = 1;
  IPPROTO_TCP = 6;
  SOL_SOCKET = $FFFF;
  SO_REUSEADDR = $0004;
  // -5 as a signed option name; WinSock only makes a port exclusive when this
  // is set before bind(), which is what a broker listener needs.
  SO_EXCLUSIVEADDRUSE = -5;
  SO_ERROR = $1007;
  FIONBIO = $8004667E;
  WSAEWOULDBLOCK = 10035;
  WSAEINPROGRESS = 10036;
  WSAEALREADY = 10037;

type
  TWSAData = record
    wVersion: Word;
    wHighVersion: Word;
    szDescription: array [0 .. 256] of AnsiChar;
    szSystemStatus: array [0 .. 128] of AnsiChar;
    iMaxSockets: Word;
    iMaxUdpDg: Word;
    lpVendorInfo: PAnsiChar;
  end;

  PAddrInfoW = ^TAddrInfoW;
  TAddrInfoW = record
    ai_flags: Integer;
    ai_family: Integer;
    ai_socktype: Integer;
    ai_protocol: Integer;
    ai_addrlen: NativeUInt;
    ai_canonname: PAnsiChar;
    ai_addr: Pointer;
    ai_next: PAddrInfoW;
  end;

// Cancels outstanding overlapped I/O before the socket is closed. Without it
// the kernel may still write into a buffer we are about to release, which shows
// up later as heap corruption (EInvalidPointer) far away from the real site.
function ws_cancelioex(hFile: THandle; lpOverlapped: Pointer): LongBool; stdcall;
  external 'kernel32.dll' name 'CancelIoEx';

function ws_startup(wVersionRequested: Word; var lpWSAData: TWSAData): Integer; stdcall; external WS_LIB name 'WSAStartup';
function ws_cleanup: Integer; stdcall; external WS_LIB name 'WSACleanup';
function ws_lasterror: Integer; stdcall; external WS_LIB name 'WSAGetLastError';
function ws_socket(af, struct, protocol: Integer): TSockHandle; stdcall; external WS_LIB name 'socket';
function ws_close(s: TSockHandle): Integer; stdcall; external WS_LIB name 'closesocket';
function ws_bind(s: TSockHandle; const addr: Pointer; namelen: Integer): Integer; stdcall; external WS_LIB name 'bind';
function ws_listen(s: TSockHandle; backlog: Integer): Integer; stdcall; external WS_LIB name 'listen';
function ws_accept(s: TSockHandle; addr: Pointer; var addrlen: Integer): TSockHandle; stdcall; external WS_LIB name 'accept';
function ws_connect(s: TSockHandle; const addr: Pointer; namelen: Integer): Integer; stdcall; external WS_LIB name 'connect';
function ws_send(s: TSockHandle; const buf: Pointer; len, flags: Integer): Integer; stdcall; external WS_LIB name 'send';
function ws_recv(s: TSockHandle; const buf: Pointer; len, flags: Integer): Integer; stdcall; external WS_LIB name 'recv';
function ws_setsockopt(s: TSockHandle; level, optname: Integer; const optval: Pointer; optlen: Integer): Integer; stdcall; external WS_LIB name 'setsockopt';
function ws_getsockopt(s: TSockHandle; level, optname: Integer; optval: Pointer; var optlen: Integer): Integer; stdcall; external WS_LIB name 'getsockopt';
function ws_ioctlsocket(s: TSockHandle; cmd: Cardinal; var argp: Cardinal): Integer; stdcall; external WS_LIB name 'ioctlsocket';
function ws_getsockname(s: TSockHandle; name: Pointer; var namelen: Integer): Integer; stdcall; external WS_LIB name 'getsockname';
function ws_getpeername(s: TSockHandle; name: Pointer; var namelen: Integer): Integer; stdcall; external WS_LIB name 'getpeername';
function ws_htons(hostshort: Word): Word; stdcall; external WS_LIB name 'htons';
function ws_getaddrinfo(nodename, servname: PAnsiChar; const hints: Pointer; var res: PAddrInfoW): Integer; stdcall; external WS_LIB name 'getaddrinfo';
procedure ws_freeaddrinfo(res: PAddrInfoW); stdcall; external WS_LIB name 'freeaddrinfo';
function ws_inet_ntoa(inaddr: LongWord): PAnsiChar; stdcall; external WS_LIB name 'inet_ntoa';
function ws_poll(fdarray: PMqttPollFd; fds: Cardinal; timeout: Integer): Integer; stdcall; external WS_LIB name 'WSAPoll';

// --- IOCP backend primitives (kernel32 for the port, ws2_32 for overlapped IO)
const
  MQTT_WSA_FLAG_OVERLAPPED = 1;
  MQTT_WSA_IO_PENDING = 997;
  MQTT_ERROR_IO_PENDING = 997;
  MQTT_ERROR_OPERATION_ABORTED = 995;
  MQTT_SIO_GET_EXTENSION_FUNCTION_POINTER = $C8000006;
  // {25a207b9-ddf3-4660-8ee9-76e58c74063e}
  MQTT_WSAID_CONNECTEX: TGUID = '{25A207B9-DDF3-4660-8EE9-76E58C74063E}';
  MQTT_IOCP_KEY_ACCEPT = 1;
  MQTT_IOCP_KEY_WAKE = 2;

type
  TConnectExProc = function(s: TSockHandle; const name: Pointer; namelen: Integer;
    lpSendBuffer: Pointer; dwSendDataLength: LongWord; lpdwBytesSent: PLongWord;
    lpOverlapped: Pointer): LongBool; stdcall;

function kernel_CreateIoCompletionPort(hFile: NativeUInt; hExisting: NativeUInt;
  key: NativeUInt; threads: LongWord): NativeUInt; stdcall;
  external 'kernel32' name 'CreateIoCompletionPort';
function kernel_GetQueuedCompletionStatus(hPort: NativeUInt; var bytes: LongWord;
  var key: NativeUInt; var ov: Pointer; timeout: LongWord): LongBool; stdcall;
  external 'kernel32' name 'GetQueuedCompletionStatus';
function kernel_PostQueuedCompletionStatus(hPort: NativeUInt; bytes: LongWord;
  key: NativeUInt; ov: Pointer): LongBool; stdcall;
  external 'kernel32' name 'PostQueuedCompletionStatus';
function kernel_CloseHandle(h: NativeUInt): LongBool; stdcall;
  external 'kernel32' name 'CloseHandle';

function ws_recv_ov(s: TSockHandle; lpBuffers: PMqttWSABuf; dwBufferCount: LongWord;
  var lpNumberOfBytesRecvd: LongWord; var lpFlags: LongWord; lpOverlapped: Pointer;
  lpCompletionRoutine: Pointer): Integer; stdcall; external WS_LIB name 'WSARecv';
function ws_send_ov(s: TSockHandle; lpBuffers: PMqttWSABuf; dwBufferCount: LongWord;
  var lpNumberOfBytesSent: LongWord; dwFlags: LongWord; lpOverlapped: Pointer;
  lpCompletionRoutine: Pointer): Integer; stdcall; external WS_LIB name 'WSASend';
function ws_wsaioctl(s: TSockHandle; code: LongWord; inBuf: Pointer; inSize: LongWord;
  outBuf: Pointer; outSize: LongWord; var returned: LongWord; ov: Pointer;
  routine: Pointer): Integer; stdcall; external WS_LIB name 'WSAIoctl';

{$ELSE MSWINDOWS}


const
  {$IFDEF ANDROID}
  C_LIB = 'libc.so';
  {$ELSE}
  C_LIB = 'c';
  {$ENDIF}
  AF_INET = 2;
  AF_UNIX = 1;
  SOCK_STREAM = 1;
  IPPROTO_TCP = 6;
  F_GETFL = 3;
  F_SETFL = 4;
  SIGPIPE = 13;
  {$IF DEFINED(FREEBSD) OR DEFINED(DARWIN)}
  // BSD sockets number these differently from Linux, and the mismatch is
  // silent: a wrong O_NONBLOCK leaves the listener blocking, so accept() never
  // returns and the reactor hangs with no error at all. SO_REUSEADDR would
  // land on an unrelated option the same way.
  SOL_SOCKET = $FFFF;
  SO_REUSEADDR = $0004;
  SO_ERROR = $1007;
  O_NONBLOCK_FLAG = $0004;
  EAGAIN_ERRNO = 35;
  EINPROGRESS = 36;
  EALREADY = 37;
  ENOTCONN = 57;
  E_ECONNABORTED = 53;
  E_ECONNRESET = 54;
  E_EISCONN = 56;
  E_ECONNREFUSED = 61;
  E_EHOSTUNREACH = 65;
  E_EPIPE = 32;
  {$ELSE}
  SOL_SOCKET = 1;
  SO_REUSEADDR = 2;
  SO_ERROR = 4;
  O_NONBLOCK_FLAG = $800; // Linux and Android share this value
  EAGAIN_ERRNO = 11;
  EINPROGRESS = 115;
  EALREADY = 114;
  ENOTCONN = 107;
  E_ECONNABORTED = 103;
  E_ECONNRESET = 104;
  E_EISCONN = 106;
  E_ECONNREFUSED = 111;
  E_EHOSTUNREACH = 113;
  E_EPIPE = 32;
  {$ENDIF}
  // epoll. Values are the same on Linux and bionic (Android).
  EPOLLIN = $0001;
  EPOLLOUT = $0004;
  EPOLLERR = $0008;
  EPOLLHUP = $0010;
  EPOLLRDHUP = $2000;
  EPOLL_CTL_ADD = 1;
  EPOLL_CTL_DEL = 2;
  EPOLL_CTL_MOD = 3;
  EPOLL_CLOEXEC = $80000;
  ENOENT_ERRNO = 2;
  {$IFDEF MQTT_HAVE_KQUEUE}
  // kqueue. Identical values on FreeBSD and macOS.
  EVFILT_READ = -1;
  EVFILT_WRITE = -2;
  EV_ADD = $0001;
  EV_DELETE = $0002;
  EV_ENABLE = $0004;
  EV_ONESHOT = $0010;
  EV_CLEAR = $0020;
  EV_EOF = $8000;
  EV_ERROR = $4000;
  // Compile time assertion: a wrong kevent size is a silent heap overrun, the
  // worst possible failure mode, so refuse to build instead of shipping it.
  // Ord(false) = 0 turns the bound into 0..-1, which is not a valid range.
  KqEventSizeGuard: array[0..Ord(SizeOf(TMqttKqEvent) = 64) - 1] of Byte = (0);
  {$ENDIF MQTT_HAVE_KQUEUE}

type
  PAddrInfo = ^TAddrInfo;
  TAddrInfo = record
    ai_flags: Integer;
    ai_family: Integer;
    ai_socktype: Integer;
    ai_protocol: Integer;
    ai_addrlen: Cardinal;
    ai_addr: Pointer;
    ai_canonname: PAnsiChar;
    ai_next: PAddrInfo;
  end;

function ws_socket(af, struct, protocol: Integer): Integer; cdecl; external C_LIB name 'socket';
function ws_close(fd: Integer): Integer; cdecl; external C_LIB name 'close';
function ws_bind(fd: Integer; const addr: Pointer; namelen: Cardinal): Integer; cdecl; external C_LIB name 'bind';
function ws_listen(fd, backlog: Integer): Integer; cdecl; external C_LIB name 'listen';
function ws_accept(fd: Integer; addr: Pointer; var addrlen: Cardinal): Integer; cdecl; external C_LIB name 'accept';
function ws_connect(fd: Integer; const addr: Pointer; namelen: Cardinal): Integer; cdecl; external C_LIB name 'connect';
function ws_send(fd: Integer; const buf: Pointer; len: NativeUInt; flags: Integer): NativeInt; cdecl; external C_LIB name 'send';
function ws_recv(fd: Integer; const buf: Pointer; len: NativeUInt; flags: Integer): NativeInt; cdecl; external C_LIB name 'recv';
function ws_setsockopt(fd, level, optname: Integer; const optval: Pointer; optlen: Cardinal): Integer; cdecl; external C_LIB name 'setsockopt';
function ws_getsockopt(fd, level, optname: Integer; optval: Pointer; var optlen: Cardinal): Integer; cdecl; external C_LIB name 'getsockopt';
function ws_fcntl(fd, cmd, arg: Integer): Integer; cdecl; external C_LIB name 'fcntl';
function ws_getsockname(fd: Integer; name: Pointer; var namelen: Cardinal): Integer; cdecl; external C_LIB name 'getsockname';
function ws_htons(hostshort: Word): Word; cdecl; external C_LIB name 'htons';
function ws_getaddrinfo(nodename, servname: PAnsiChar; const hints: Pointer; var res: PAddrInfo): Integer; cdecl; external C_LIB name 'getaddrinfo';
procedure ws_freeaddrinfo(res: PAddrInfo); cdecl; external C_LIB name 'freeaddrinfo';
function ws_inet_ntoa(inaddr: LongWord): PAnsiChar; cdecl; external C_LIB name 'inet_ntoa';
function ws_poll(fds: PMqttPollFd; nfds: Cardinal; timeout: Integer): Integer; cdecl; external C_LIB name 'poll';
function ws_socketpair(domain, stype, protocol: Integer; sv: PInteger): Integer; cdecl; external C_LIB name 'socketpair';
function ws_write(fd: Integer; const buf: Pointer; count: NativeUInt): NativeInt; cdecl; external C_LIB name 'write';
function ws_read(fd: Integer; buf: Pointer; count: NativeUInt): NativeInt; cdecl; external C_LIB name 'read';
{$IFDEF LINUX}
function ws_epoll_create1(flags: Integer): Integer; cdecl; external C_LIB name 'epoll_create1';
function ws_epoll_create(size: Integer): Integer; cdecl; external C_LIB name 'epoll_create';
function ws_epoll_ctl(epfd, op, fd: Integer; event: Pointer): Integer; cdecl; external C_LIB name 'epoll_ctl';
function ws_epoll_wait(epfd: Integer; events: Pointer; maxevents, timeout: Integer): Integer; cdecl; external C_LIB name 'epoll_wait';
function ws_eventfd(initval: LongWord; flags: Integer): Integer; cdecl; external C_LIB name 'eventfd';
{$ELSE}
// FreeBSD / macOS and other POSIX systems have no epoll. Stubs keep the unit
// linkable; BeginEpoll then fails on the first call and the reactor falls back
// to the poll backend it already carries. Without these the linker rejects the
// whole unit on FreeBSD ("undefined reference to epoll_ctl").
// eventfd is stubbed for the same reason: FreeBSD 13+ happens to export it in
// libc, macOS does not, and a declaration alone makes the linker demand the
// symbol from every unit that mentions it — even on the branch that never runs.
function ws_eventfd(initval: LongWord; flags: Integer): Integer; cdecl;
begin
  Result := -1;
end;
function ws_epoll_create1(flags: Integer): Integer; cdecl;
begin
  Result := -1;
end;
function ws_epoll_create(size: Integer): Integer; cdecl;
begin
  Result := -1;
end;
function ws_epoll_ctl(epfd, op, fd: Integer; event: Pointer): Integer; cdecl;
begin
  Result := -1;
end;
function ws_epoll_wait(epfd: Integer; events: Pointer; maxevents, timeout: Integer): Integer; cdecl;
begin
  Result := -1;
end;
{$ENDIF LINUX}
{$IFDEF MQTT_HAVE_KQUEUE}
function ws_kqueue: Integer; cdecl; external C_LIB name 'kqueue';
function ws_kevent(kq: Integer; changes: PMqttKqEvent; nchanges: Integer;
  events: PMqttKqEvent; nevents: Integer; const timeout: PTimeSpec): Integer; cdecl; external C_LIB name 'kevent';
function ws_pipe(fds: PInteger): Integer; cdecl; external C_LIB name 'pipe';
{$ENDIF MQTT_HAVE_KQUEUE}
function csignal(sig: Integer; handler: Pointer): Pointer; cdecl; external C_LIB name 'signal';
// errno lives behind libc accessors; BaseUnix.fpGetErrno returned 0 for
// EINPROGRESS under FPC, so both compilers read libc directly here. glibc
// exports __errno_location, bionic exports __errno.
{$IFDEF ANDROID}
function posix_errno: PInteger; cdecl; external C_LIB name '__errno';
{$ELSE}
  {$IF DEFINED(FREEBSD) OR DEFINED(DARWIN)}
// BSD keeps errno behind __error(), not glibc's __errno_location. FreeBSD and
// macOS share this; Android and Linux use the other branches.
function posix_errno: PInteger; cdecl; external C_LIB name '__error';
  {$ELSE}
function posix_errno: PInteger; cdecl; external C_LIB name '__errno_location';
  {$IFEND}
{$ENDIF ANDROID}
{$ENDIF MSWINDOWS}

type
{$IFDEF FPC}
  {$IF DEFINED(FREEBSD) OR DEFINED(DARWIN)}
    {$DEFINE MQTT_BSD_SOCKADDR}
  {$ENDIF}
{$ENDIF FPC}
{$IFDEF MQTT_BSD_SOCKADDR}
  // BSD (FreeBSD, macOS) puts a leading length byte in sockaddr_in, which makes
  // sin_family a single byte instead of a word. Building the Linux layout here
  // makes bind() fail with EINVAL on those systems.
  TSockAddrIn = packed record
    SinLen: Byte;
    SinFamily: Byte;
    SinPort: Word;
    SinAddr: LongWord;
    SinZero: array [0 .. 7] of Byte;
  end;
{$ELSE}
  TSockAddrIn = packed record
    SinFamily: Word;
    SinPort: Word;
    SinAddr: LongWord;
    SinZero: array [0 .. 7] of Byte;
  end;
{$ENDIF MQTT_BSD_SOCKADDR}
  PSockAddrIn = ^TSockAddrIn;

var
  NetInitialized: Boolean = False;
  NetLock: TCritical;

function MqttNetInit: Boolean;
{$IFDEF MSWINDOWS}
var
  wsa: TWSAData;
{$ENDIF}
begin
  NetLock.Enter;
  try
    if NetInitialized then
        Exit(True);
{$IFDEF MSWINDOWS}
    Result := ws_startup($0202, wsa) = 0;
{$ELSE}
    // A peer vanishing mid-send must not kill the process with SIGPIPE.
    csignal(SIGPIPE, Pointer(1)); // SIG_IGN
    Result := True;
{$ENDIF}
    NetInitialized := Result;
  finally
      NetLock.Leave;
  end;
end;

procedure MqttNetDone;
begin
  NetLock.Enter;
  try
    if not NetInitialized then
        Exit;
{$IFDEF MSWINDOWS}
    ws_cleanup;
{$ENDIF}
    NetInitialized := False;
  finally
      NetLock.Leave;
  end;
end;

function MqttLastSocketError: Integer;
begin
{$IFDEF MSWINDOWS}
  Result := ws_lasterror;
{$ELSE}
  Result := posix_errno^;
{$ENDIF}
end;

function MqttSocketErrorText(const Code: Integer): string;
begin
  case Code of
{$IFDEF MSWINDOWS}
    10035: Result := 'WSAEWOULDBLOCK';
    10036: Result := 'WSAEINPROGRESS';
    10037: Result := 'WSAEALREADY';
    10053: Result := 'WSAECONNABORTED';
    10054: Result := 'WSAECONNRESET';
    10056: Result := 'WSAEISCONN';
    10057: Result := 'WSAENOTCONN';
    10061: Result := 'WSAECONNREFUSED';
    10065: Result := 'WSAEHOSTUNREACH';
{$ELSE}
    4: Result := 'EINTR';
    EAGAIN_ERRNO: Result := 'EAGAIN';
    E_ECONNABORTED: Result := 'ECONNABORTED';
    E_ECONNRESET: Result := 'ECONNRESET';
    E_EISCONN: Result := 'EISCONN';
    ENOTCONN: Result := 'ENOTCONN';
    E_ECONNREFUSED: Result := 'ECONNREFUSED';
    E_EHOSTUNREACH: Result := 'EHOSTUNREACH';
    EALREADY: Result := 'EALREADY';
    EINPROGRESS: Result := 'EINPROGRESS';
    E_EPIPE: Result := 'EPIPE';
{$ENDIF}
  else
    Result := 'socket error ' + IntToStr(Code);
  end;
end;

function SockWouldBlock(const Code: Integer): Boolean;
begin
{$IFDEF MSWINDOWS}
  Result := Code = WSAEWOULDBLOCK;
{$ELSE}
  Result := (Code = EAGAIN_ERRNO) or (Code = EINPROGRESS); // would block on non blocking I/O
{$ENDIF}
end;

function SockInProgress(const Code: Integer): Boolean;
begin
{$IFDEF MSWINDOWS}
  Result := (Code = WSAEWOULDBLOCK) or (Code = WSAEINPROGRESS) or (Code = WSAEALREADY);
{$ELSE}
  Result := (Code = EINPROGRESS) or (Code = EALREADY) or (Code = EAGAIN_ERRNO);
{$ENDIF}
end;

function SockSetNonBlocking(const S: TSockHandle): Boolean;
{$IFDEF MSWINDOWS}
var
  mode: Cardinal;
begin
  mode := 1;
  Result := ws_ioctlsocket(S, FIONBIO, mode) = 0;
end;
{$ELSE}
var
  flags: Integer;
begin
  flags := ws_fcntl(S, F_GETFL, 0);
  if flags < 0 then
      Exit(False);
  Result := ws_fcntl(S, F_SETFL, flags or O_NONBLOCK_FLAG) = 0;
end;
{$ENDIF}

function SockSetReuseAddr(const S: TSockHandle): Boolean;
var
  one: Integer;
begin
  one := 1;
  Result := ws_setsockopt(S, SOL_SOCKET, SO_REUSEADDR, @one, SizeOf(one)) = 0;
end;

{$IFDEF MSWINDOWS}
// WinSock accepts SO_REUSEADDR before bind() even when another live socket owns
// the port; only SO_EXCLUSIVEADDRUSE turns that into WSAEADDRINUSE.
function SockSetExclusiveAddr(const S: TSockHandle): Boolean;
var
  one: Integer;
begin
  one := 1;
  Result := ws_setsockopt(S, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, @one, SizeOf(one)) = 0;
end;
{$ENDIF}

function SockClose(const S: TSockHandle): Integer;
begin
  Result := ws_close(S);
end;

// Parses a dotted quad without touching libc. Numeric literals are the common
// case for brokers, and bionic's getaddrinfo rejected "127.0.0.1" on the
// Android 7 emulator, so the numeric form must not depend on the resolver.
function MqttParseIPv4(const Host: string; out AddrNetworkOrder: LongWord): Boolean;
var
  Part: array [0 .. 3] of Integer;
  Bytes: array [0 .. 3] of Byte;
  Value, Digits, Idx: Integer;
  i: Integer;
begin
  Result := False;
  AddrNetworkOrder := 0;
  Idx := 0;
  Value := 0;
  Digits := 0;
  for i := 1 to Length(Host) do
  begin
    case Host[i] of
      '0' .. '9':
        begin
          Value := Value * 10 + (Ord(Host[i]) - Ord('0'));
          Inc(Digits);
          if (Value > 255) or (Digits > 3) then
              Exit;
        end;
      '.':
        begin
          if Digits = 0 then
              Exit;
          if Idx > 2 then
              Exit;
          Part[Idx] := Value;
          Inc(Idx);
          Value := 0;
          Digits := 0;
        end;
    else
      Exit;
    end;
  end;
  if (Idx <> 3) or (Digits = 0) then
      Exit;
  Part[3] := Value;
  // Fill the four bytes in network order instead of shifting a LongWord: the
  // value is consumed as an opaque sockaddr_in.sin_addr image, so building it
  // byte by byte keeps host endianness out of the result.
  Bytes[0] := Byte(Part[0]);
  Bytes[1] := Byte(Part[1]);
  Bytes[2] := Byte(Part[2]);
  Bytes[3] := Byte(Part[3]);
  CopyPtr(@Bytes[0], @AddrNetworkOrder, SizeOf(AddrNetworkOrder));
  Result := True;
end;

function MqttHostToIPv4(const Host: string; out AddrNetworkOrder: LongWord): Boolean;
var
  hints: array [0 .. 63] of Byte; // zeroed addrinfo head
  res: {$IFDEF MSWINDOWS}PAddrInfoW{$ELSE}PAddrInfo{$ENDIF};
  rc: Integer;
  sa: PSockAddrIn;
  node: AnsiString;
begin
  if MqttParseIPv4(Host, AddrNetworkOrder) then
      Exit(True);
  AddrNetworkOrder := 0;
  FillPtr(@hints[0], SizeOf(hints), 0);
  // ai_flags/ai_family/ai_socktype share the same offsets on every supported
  // platform, so the head can be filled without a full record declaration.
  PInteger(@hints[0])^ := 0;           // ai_flags
  PInteger(@hints[4])^ := AF_INET;     // ai_family
  PInteger(@hints[8])^ := SOCK_STREAM; // ai_socktype
  node := AnsiString(Host);
  res := nil;
  rc := ws_getaddrinfo(PAnsiChar(node), nil, @hints[0], res);
  if (rc <> 0) or (res = nil) then
      Exit(False);
  try
    sa := PSockAddrIn(res^.ai_addr);
    if sa = nil then
        Exit(False);
    AddrNetworkOrder := sa^.SinAddr;
    Result := True;
  finally
      ws_freeaddrinfo(res);
  end;
end;

function MqttIPv4ToText(const AddrNetworkOrder: LongWord): string;
var
  p: PAnsiChar;
begin
  p := ws_inet_ntoa(AddrNetworkOrder);
  if p = nil then
      Result := '0.0.0.0'
  else
      Result := string(AnsiString(p));
end;

function MqttSocketPoll(const Fds: PMqttPollFd; const Count: Integer; const TimeoutMs: Integer): Integer;
begin
  Result := ws_poll(Fds, Cardinal(Count), TimeoutMs);
end;


{ TMqttNetConn ----------------------------------------------------------- }

constructor TMqttNetConn.Create;
begin
  inherited Create;
  Handle := TSockHandle(-1);
  State := mcsClosed;
  PeerAddr := '';
  PeerPort := 0;
  LocalPort := 0;
  IsListener := False;
  UserData := nil;
  ReadQ := TMqttByteQueue.Create(1024); // small baseline: 10k idle connections must stay cheap
  WriteQ := TMqttByteQueue.Create(1024);
  LastActive := MqttTickMs;
  CloseAfterFlush := False;
  PeerClosed := False;
  Doomed := False;
  EpollMask := 0;
  {$IFDEF MQTT_HAVE_KQUEUE}
  KqMask := 0;
  {$ENDIF MQTT_HAVE_KQUEUE}
  ConnSlot := -1;
  {$IFDEF MSWINDOWS}
  OvRecv := nil;
  OvSend := nil;
  Sending := False;
  SendOff := 0;
  RecvPosted := False;
  PendingOps := 0;
  {$ENDIF MSWINDOWS}
end;

destructor TMqttNetConn.Destroy;
begin
  if Handle <> TSockHandle(-1) then
  begin
    SockClose(Handle);
    Handle := TSockHandle(-1);
  end;
  ReadQ.Free;
  WriteQ.Free;
  {$IFDEF MSWINDOWS}
  // Overlapped buffers belong to the kernel while an operation is posted. When a
  // connection is torn down with I/O still in flight after Stop, the completion
  // may never be dispatched, so the buffers are deliberately leaked rather than
  // handed to the allocator while the kernel can still write into them. That
  // costs one buffer pair on an abnormal shutdown and removes a whole class of
  // heap corruption that only surfaced later, during an unrelated Free.
  if PendingOps <= 0 then
  begin
    if OvRecv <> nil then
        FreeMem(OvRecv);
    if OvSend <> nil then
        FreeMem(OvSend);
  end;
  {$ENDIF MSWINDOWS}
  inherited Destroy;
end;

function TMqttNetConn.PendingWrite: Integer;
begin
  Result := WriteQ.Count;
end;

{ TMqttReactor ----------------------------------------------------------- }

constructor TMqttReactor.Create;
begin
  inherited Create;
  FThreadID := 0;
  FLock := TCritical.Create;
  FGarbageLock := TCritical.Create;
  FConns := TCore_List.Create;
  FListens := TCore_List.Create;
  FStopping := False;
  FRunning := False;
  FInFlight := False;
  FExitFlag := False;
  FMaxConnections := 20000;
  FTimerInterval := 100;
  FLastTimer := 0;
  FBytesIn := 0;
  FBytesOut := 0;
  FUsePoll := False;
  FGarbage := TCore_List.Create;
  FJobs := TCore_List.Create;
  FJobLock := TCritical.Create;
  FPending := TCore_List.Create;
  FPendingLock := TCritical.Create;
  FOnPickAcceptTarget := nil;
  {$IFDEF MSWINDOWS}
  FIocp := 0;              // IOCP is the default backend on Windows
  FAcceptQ := TCore_List.Create;
  FAcceptLock := TCritical.Create;
  FAcceptThread := nil;
  FAcceptDone := 1;        // no accept task yet, so "finished" holds
  FConnectExProc := nil;
  {$ELSE}
  FEpoll := -1;            // opened by Start, before the loop thread runs
  FEpollPayOff := 0;       // measured by CalibrateEpoll on the first Start
  FEpollStride := 0;
  FEpollCap := 0;
  FWakeFd := -1;           // eventfd, opened by Start with epoll
  {$IFDEF MQTT_HAVE_KQUEUE}
  FKq := -1;               // opened by Start on BSD
  FWakeRd := -1;
  FKqCap := 0;
  {$ENDIF MQTT_HAVE_KQUEUE}
  {$ENDIF MSWINDOWS}
  if not MqttNetInit then
      FErrorText := 'socket subsystem initialisation failed';
end;

destructor TMqttReactor.Destroy;
var
  i, k: Integer;
  victims: TCore_List;

  // A connection can be reachable from more than one bookkeeping list after a
  // rough shutdown: a closed socket parks itself for the loop while an older
  // snapshot may still list it, and the accept path can hand one over between
  // workers. Freeing per list therefore hands the same object to Free twice,
  // which surfaces as EInvalidPointer somewhere unrelated. Collect every
  // distinct connection first and free it exactly once.
  procedure Collect(const List: TCore_List);
  var
    j: Integer;
  begin
    if List = nil then
        Exit;
    for j := 0 to List.Count - 1 do
      if victims.IndexOf(List[j]) < 0 then
          victims.Add(List[j]);
  end;

begin
  Stop;
  victims := TCore_List.Create;
  try
    Collect(FPending);
    Collect(FConns);
    Collect(FListens);
    Collect(FGarbage);
    for i := 0 to victims.Count - 1 do
    begin
      ForgetConn(TMqttNetConn(victims[i]));
      if TMqttNetConn(victims[i]).Handle <> TSockHandle(-1) then
          SockClose(TMqttNetConn(victims[i]).Handle);
      TMqttNetConn(victims[i]).Free;
    end;
  finally
    victims.Free;
  end;
  FPending.Clear;
  FConns.Clear;
  FListens.Clear;
  FGarbage.Clear;
  for i := 0 to FJobs.Count - 1 do
      TMqttReactorJob(FJobs[i]).Free;
  FJobs.Clear;
  FJobs.Free;
  FJobLock.Free;
  FPending.Free;
  FPendingLock.Free;
  FGarbage.Free;
  FGarbageLock.Free;
  FConns.Free;
  FListens.Free;
  {$IFDEF MSWINDOWS}
  FAcceptLock.Free;
  FAcceptQ.Free;
  {$ELSE}
  if FWakeFd >= 0 then
      ws_close(FWakeFd);
  {$IFDEF MQTT_HAVE_KQUEUE}
  if FWakeRd >= 0 then
      ws_close(FWakeRd);
  if FKq >= 0 then
      ws_close(FKq);
  {$ENDIF MQTT_HAVE_KQUEUE}
  {$ENDIF MSWINDOWS}
  FLock.Free;
  inherited Destroy;
end;

{ Cross-thread handoff ---------------------------------------------------- }

function TMqttReactor.SelfIdentity: TCore_Object;
begin
  Result := Self;
end;

function TMqttReactor.PickAcceptTarget: TMqttReactor;
begin
  Result := Self;
  if Assigned(FOnPickAcceptTarget) then
  begin
    try
      Result := FOnPickAcceptTarget(Self);
    except
      on E: Core_Exception do
      begin
        FErrorText := 'accept target picker error: ' + E.Message;
        Result := Self;
      end;
    end;
  end;
  if Result = nil then
      Result := Self;
end;

procedure TMqttReactor.Wakeup;
{$IFNDEF MSWINDOWS}
var
  one: UInt64;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  // Any thread may post; the loop already handles KEY_WAKE.
  if FIocp <> 0 then
      kernel_PostQueuedCompletionStatus(FIocp, 0, MQTT_IOCP_KEY_WAKE, nil);
  {$ELSE}
  if FWakeFd >= 0 then
  begin
    one := 1;
    ws_write(FWakeFd, @one, SizeOf(one));
  end;
  {$ENDIF}
end;

procedure TMqttReactor.PostJob(const Job: TMqttReactorJob);
begin
  if Job = nil then
      Exit;
  if FStopping or (not FRunning) then
  begin
    // The reactor is gone or going away: nobody will ever run this job. Freeing
    // it here is what keeps the broker from writing into a reactor that its
    // owner already destroyed (a session outliving its client).
    Job.Free;
    Exit;
  end;
  FJobLock.Enter;
  try
    FJobs.Add(Job);
  finally
      FJobLock.Leave;
  end;
  Wakeup;
end;

procedure TMqttReactor.AttachConn(const Conn: TMqttNetConn);
begin
  if Conn = nil then
      Exit;
  FPendingLock.Enter;
  try
    FPending.Add(Conn);
  finally
      FPendingLock.Leave;
  end;
  Wakeup;
end;

procedure TMqttReactor.RunJobs;
var
  jobs: TCore_List;
  i: Integer;
  job: TMqttReactorJob;
begin
  FJobLock.Enter;
  try
    if FJobs.Count = 0 then
        Exit;
    jobs := TCore_List.Create;
    CopyPointerList(jobs, FJobs);
    FJobs.Clear;
  finally
      FJobLock.Leave;
  end;
  try
    for i := 0 to jobs.Count - 1 do
    begin
      job := TMqttReactorJob(jobs[i]);
      try
        job.Run;
      except
        on E: Core_Exception do
            FErrorText := 'reactor job error: ' + E.Message;
      end;
      job.Free;
    end;
  finally
      jobs.Free;
  end;
end;

procedure TMqttReactor.DrainPendingConns;
var
  list: TCore_List;
  i: Integer;
  conn: TMqttNetConn;
  skip: Boolean;
begin
  FPendingLock.Enter;
  try
    if FPending.Count = 0 then
        Exit;
    list := TCore_List.Create;
    CopyPointerList(list, FPending);
    FPending.Clear;
  finally
      FPendingLock.Leave;
  end;
  try
    for i := 0 to list.Count - 1 do
    begin
      conn := TMqttNetConn(list[i]);
      // Adoption mutates the three ownership lists and may free the connection
      // on a reject path, so it is one step under FLock. Without the lock the
      // loop thread's swap-remove in UntrackConn can reallocate FConns while
      // this thread appends to it, and the slot fixup then writes a ConnSlot
      // through whatever pointer the stale array holds - the heap corruption
      // that surfaced as EInvalidPointer inside an unrelated Free.
      skip := False;
      FLock.Enter;
      try
        if FStopping or (conn.State = mcsClosed) then
        begin
          ForgetConn(conn);
          SockClose(conn.Handle);
          conn.Free;
          skip := True;
        end
        else
        begin
          TrackConn(conn);
          {$IFDEF MSWINDOWS}
          if not IocpAssociate(conn) then
          begin
            ForgetConn(conn);
            SockClose(conn.Handle);
            conn.Free;
            skip := True;
          end;
          {$ELSE}
          // The socket was accepted by another loop, so nothing is registered
          // here yet; this is a plain ADD and the mask bookkeeping follows.
          if FEpoll >= 0 then
              SetInterest(conn, EPOLLIN);
          {$ENDIF}
        end;
      finally
          FLock.Leave;
      end;
      if skip then
          Continue;
      try
        if Assigned(FOnConnected) then
            FOnConnected(Self, conn);
      except
        on E: Core_Exception do
        begin
          FErrorText := 'OnConnected handler error: ' + E.Message;
          DoCloseConn(conn, True);
          Continue;
        end;
      end;
      {$IFDEF MSWINDOWS}
      if conn.State <> mcsClosed then
          IocpPostRecv(conn);
      {$ENDIF}
    end;
  finally
      list.Free;
  end;
end;

function TMqttReactor.Listen(const Host: string; const Port: Word; out Listener: TMqttNetConn;
  out ErrorText: string): Boolean;
var
  s: TSockHandle;
  addr: TSockAddrIn;
  ip: LongWord;
  namelen: {$IFDEF MSWINDOWS}Integer{$ELSE}Cardinal{$ENDIF};
  conn: TMqttNetConn;
  hostText: string;
  boundPort: Word;
begin
  Result := False;
  Listener := nil;
  ErrorText := '';
  hostText := Host;
  if (hostText = '') or (hostText = '*') then
      hostText := '0.0.0.0';
  if not MqttHostToIPv4(hostText, ip) then
  begin
    ErrorText := 'cannot resolve listen address: ' + hostText;
    Exit;
  end;

  s := ws_socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if s = TSockHandle(-1) then
  begin
    ErrorText := 'socket() failed: ' + MqttSocketErrorText(MqttLastSocketError);
    Exit;
  end;
  try
    // A listener must own its port outright. SO_REUSEADDR on Windows lets a
    // second process bind the same address:port and the kernel then hands each
    // incoming connection to whichever socket it likes, so two brokers both
    // report "listening on 1883" and each silently serves part of the clients.
    {$IFDEF MSWINDOWS}
    SockSetExclusiveAddr(s);
    {$ELSE}
    SockSetReuseAddr(s);
    {$ENDIF}
    FillPtr(@addr, SizeOf(addr), 0);
    {$IFDEF MQTT_BSD_SOCKADDR}
    addr.SinLen := SizeOf(addr);
    {$ENDIF}
    addr.SinFamily := AF_INET;
    addr.SinPort := ws_htons(Port);
    addr.SinAddr := ip;
    if ws_bind(s, @addr, SizeOf(addr)) <> 0 then
    begin
      ErrorText := 'bind() failed: ' + MqttSocketErrorText(MqttLastSocketError);
      SockClose(s);
      Exit;
    end;
    if ws_listen(s, MQTT_NET_DEFAULT_BACKLOG) <> 0 then
    begin
      ErrorText := 'listen() failed: ' + MqttSocketErrorText(MqttLastSocketError);
      SockClose(s);
      Exit;
    end;
    if not SockSetNonBlocking(s) then
    begin
      ErrorText := 'cannot switch listener to non blocking mode';
      SockClose(s);
      Exit;
    end;

    namelen := SizeOf(addr);
    boundPort := Port;
    if ws_getsockname(s, @addr, namelen) = 0 then
        boundPort := ws_htons(addr.SinPort);

    conn := TMqttNetConn.Create;
    conn.Handle := s;
    conn.State := mcsConnected;
    conn.IsListener := True;
    conn.PeerAddr := hostText;
    conn.PeerPort := boundPort;
    conn.LocalPort := boundPort;
    FLock.Enter;
    try
      FListens.Add(conn);
    finally
        FLock.Leave;
    end;
    Listener := conn;
    Result := True;
  except
    on E: Core_Exception do
    begin
      ErrorText := E.Message;
      SockClose(s);
    end;
  end;
end;

function TMqttReactor.Connect(const Host: string; const Port: Word;
  out Conn: TMqttNetConn; out ErrorText: string): Boolean;
begin
  Result := ConnectEx(Host, Port, '', 0, Conn, ErrorText);
end;

function TMqttReactor.ConnectEx(const Host: string; const Port: Word;
  const LocalAddr: string; const LocalPort: Word;
  out Conn: TMqttNetConn; out ErrorText: string): Boolean;
var
  s: TSockHandle;
  addr, laddr: TSockAddrIn;
  ip, lip: LongWord;
  rc: Integer;
  DidBind: Boolean;
  One: Integer;
  {$IFDEF MSWINDOWS}
  fn: Pointer;
  returned: LongWord;
  okc: LongBool;
  {$ENDIF MSWINDOWS}
begin
  Result := False;
  Conn := nil;
  ErrorText := '';
  DidBind := False;
  if not MqttHostToIPv4(Host, ip) then
  begin
    ErrorText := 'cannot resolve host: ' + Host;
    Exit;
  end;

  s := ws_socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if s = TSockHandle(-1) then
  begin
    ErrorText := 'socket() failed: ' + MqttSocketErrorText(MqttLastSocketError);
    Exit;
  end;

  // Optional local bind. More than ~64k outgoing connections from one host is
  // impossible without it: Windows allocates ephemeral ports from a single
  // global pool, so callers must supply distinct (address, port) pairs.
  if (LocalPort <> 0) or ((LocalAddr <> '') and (LocalAddr <> '0.0.0.0')) then
  begin
    lip := 0;
    if (LocalAddr <> '') and (LocalAddr <> '0.0.0.0') then
    begin
      if not MqttHostToIPv4(LocalAddr, lip) then
      begin
        ErrorText := 'cannot resolve local address: ' + LocalAddr;
        SockClose(s);
        Exit;
      end;
    end;
    FillPtr(@laddr, SizeOf(laddr), 0);
    {$IFDEF MQTT_BSD_SOCKADDR}
    laddr.SinLen := SizeOf(laddr);
    {$ENDIF}
    laddr.SinFamily := AF_INET;
    laddr.SinPort := ws_htons(LocalPort);
    laddr.SinAddr := lip;
    // Reuse a local port that is still in TIME_WAIT: capacity tests and fast
    // reconnects from a fixed source port need this, otherwise a second run
    // fails with WSAEADDRINUSE on the first few hundred sockets.
    One := 1;
    ws_setsockopt(s, SOL_SOCKET, SO_REUSEADDR, @One, SizeOf(One));
    if ws_bind(s, @laddr, SizeOf(laddr)) <> 0 then
    begin
      ErrorText := 'bind(' + LocalAddr + ':' + IntToStr(LocalPort) + ') failed: ' +
        MqttSocketErrorText(MqttLastSocketError);
      SockClose(s);
      Exit;
    end;
    DidBind := True;
  end;

  FillPtr(@addr, SizeOf(addr), 0);
  {$IFDEF MQTT_BSD_SOCKADDR}
  addr.SinLen := SizeOf(addr);
  {$ENDIF}
  addr.SinFamily := AF_INET;
  addr.SinPort := ws_htons(Port);
  addr.SinAddr := ip;

  Conn := TMqttNetConn.Create;
  Conn.Handle := s;
  Conn.State := mcsConnecting;
  Conn.PeerAddr := Host;
  Conn.PeerPort := Port;

  {$IFDEF MSWINDOWS}
  if FIocp <> 0 then
  begin
    // ConnectEx requires a bound socket even when the caller does not care
    // about the local endpoint.
    if not DidBind then
    begin
      FillPtr(@laddr, SizeOf(laddr), 0);
      {$IFDEF MQTT_BSD_SOCKADDR}
      laddr.SinLen := SizeOf(laddr);
      {$ENDIF}
      laddr.SinFamily := AF_INET;
      laddr.SinPort := 0;
      laddr.SinAddr := 0;
      if ws_bind(s, @laddr, SizeOf(laddr)) <> 0 then
      begin
        ErrorText := 'implicit bind() failed: ' + MqttSocketErrorText(MqttLastSocketError);
        Conn.Free;
        SockClose(s);
        Conn := nil;
        Exit;
      end;
    end;
    if not IocpAssociate(Conn) then
    begin
      ErrorText := FErrorText;
      Conn.Free;
      SockClose(s);
      Conn := nil;
      Exit;
    end;
    if FConnectExProc = nil then
    begin
      fn := nil;
      returned := 0;
      if ws_wsaioctl(s, MQTT_SIO_GET_EXTENSION_FUNCTION_POINTER,
        @MQTT_WSAID_CONNECTEX, SizeOf(TGUID), @fn, SizeOf(fn), returned, nil, nil) <> 0 then
      begin
        ErrorText := 'cannot resolve ConnectEx: ' + MqttSocketErrorText(MqttLastSocketError);
        Conn.Free;
        SockClose(s);
        Conn := nil;
        Exit;
      end;
      FConnectExProc := fn;
    end;
    if Conn.OvSend = nil then
    begin
      GetMem(Conn.OvSend, SizeOf(TMqttIocpOv));
      FillPtr(Conn.OvSend, SizeOf(TMqttIocpOv), 0);
    end;
    Conn.OvSend^.Kind := iokConnect;
    Conn.OvSend^.Owner := Pointer(Conn);
    Inc(Conn.PendingOps);
    FLock.Enter;
    try
      TrackConn(Conn);
    finally
        FLock.Leave;
    end;
    okc := TConnectExProc(FConnectExProc)(s, @addr, SizeOf(addr), nil, 0, nil,
      @Conn.OvSend^.Ov);
    if (not okc) and (MqttLastSocketError <> MQTT_WSA_IO_PENDING) then
    begin
      ErrorText := 'ConnectEx failed: ' + MqttSocketErrorText(MqttLastSocketError);
      Dec(Conn.PendingOps);
      FLock.Enter;
      try
        DoCloseConn(Conn, False);
      finally
          FLock.Leave;
      end;
      Conn := nil;
      Exit;
    end;
    Result := True;
    Exit;
  end;
  {$ENDIF MSWINDOWS}

  if not SockSetNonBlocking(s) then
  begin
    ErrorText := 'cannot switch socket to non blocking mode';
    Conn.Free;
    SockClose(s);
    Conn := nil;
    Exit;
  end;
  rc := ws_connect(s, @addr, SizeOf(addr));
  if (rc <> 0) and (not SockInProgress(MqttLastSocketError)) then
  begin
    ErrorText := 'connect() failed: ' + MqttSocketErrorText(MqttLastSocketError);
    Conn.Free;
    SockClose(s);
    Conn := nil;
    Exit;
  end;
  FLock.Enter;
  try
    TrackConn(Conn);
  finally
      FLock.Leave;
  end;
  Result := True;
end;

procedure TMqttReactor.ForgetConn(const Conn: TMqttNetConn);
var
  i: Integer;
begin
  if Conn = nil then
      Exit;
  i := FConns.IndexOf(Conn);
  if i >= 0 then
  begin
    FConns.Delete(i);
    Conn.ConnSlot := -1;
  end;
  i := FListens.IndexOf(Conn);
  if i >= 0 then
      FListens.Delete(i);
  FPendingLock.Enter;
  try
    i := FPending.IndexOf(Conn);
    if i >= 0 then
        FPending.Delete(i);
  finally
    FPendingLock.Leave;
  end;
  FGarbageLock.Enter;
  try
    i := FGarbage.IndexOf(Conn);
    if i >= 0 then
        FGarbage.Delete(i);
  finally
    FGarbageLock.Leave;
  end;
end;

function TMqttReactor.Send(const Conn: TMqttNetConn; const Buf: Pointer; const Len: Integer): Boolean;
begin
  Result := False;
  if (Conn = nil) or (Len <= 0) or Conn.IsListener then
      Exit;
  FLock.Enter;
  try
    if (Conn.State = mcsClosed) or (Conn.Handle = TSockHandle(-1)) then
        Exit;
    Conn.WriteQ.Write(Buf, Len);
    {$IFDEF MSWINDOWS}
    if FIocp <> 0 then
        IocpStartSend(Conn);
    {$ENDIF MSWINDOWS}
    Result := True;
  finally
      FLock.Leave;
  end;
end;

procedure TMqttReactor.CloseConn(const Conn: TMqttNetConn);
begin
  if Conn = nil then
      Exit;
  FLock.Enter;
  try
    if Conn.State = mcsClosed then
        Exit;
    Conn.CloseAfterFlush := True;
    {$IFDEF MSWINDOWS}
    if FIocp <> 0 then
        IocpStartSend(Conn);
    {$ENDIF MSWINDOWS}
  finally
      FLock.Leave;
  end;
end;

procedure TMqttReactor.AbortConn(const Conn: TMqttNetConn);
begin
  if Conn = nil then
      Exit;
  FLock.Enter;
  try
    DoCloseConn(Conn, True);
  finally
      FLock.Leave;
  end;
end;

procedure TMqttReactor.TrackConn(const Conn: TMqttNetConn);
begin
  Conn.ConnSlot := FConns.Count;
  FConns.Add(Conn);
end;

procedure TMqttReactor.UntrackConn(const Conn: TMqttNetConn);
var
  i, last: Integer;
  moved: TMqttNetConn;
begin
  // Swap-remove instead of IndexOf + Delete: FConns holds every socket of this
  // reactor, and a teardown storm closes them one by one. A linear scan plus an
  // array shift per close is O(n^2) for the whole storm - 100k sockets spent
  // about a minute of pure pointer shuffling before this.
  i := Conn.ConnSlot;
  if (i < 0) or (i >= FConns.Count) or (FConns[i] <> Conn) then
  begin
    i := FConns.IndexOf(Conn);   // slot lost: fall back to the scan
    if i < 0 then
        Exit;
  end;
  last := FConns.Count - 1;
  if i <> last then
  begin
    moved := TMqttNetConn(FConns[last]);
    FConns[i] := moved;
    moved.ConnSlot := i;
  end;
  FConns.Delete(last);
  Conn.ConnSlot := -1;
end;

procedure TMqttReactor.DoCloseConn(const Conn: TMqttNetConn; const Notify: Boolean);
var
  idx: Integer;
  notifyNow: Boolean;
begin
  if Conn = nil then
      Exit;
  notifyNow := False;
  // Close is callable from the loop (completion handlers) and from any thread
  // (Abort/Close/Stop). The "already closed" test, the socket release, the
  // untracking and the parking have to be one step: two threads that both pass
  // the test park the same connection twice and the second Free lands on a
  // block the allocator already reused. That is the EInvalidPointer seen during
  // reactor teardown.
  FLock.Enter;
  try
    if Conn.State = mcsClosed then
        Exit;
    Conn.State := mcsClosed;
    if Conn.Handle <> TSockHandle(-1) then
    begin
      // Cancel first, close second: an overlapped operation that is still in
      // flight may otherwise complete into a buffer released by the destructor.
      {$IFDEF MSWINDOWS}
      if Conn.PendingOps > 0 then
          ws_cancelioex(THandle(Conn.Handle), nil);
      {$ENDIF MSWINDOWS}
      SockClose(Conn.Handle);
      Conn.Handle := TSockHandle(-1);
    end;
    if Conn.IsListener then
    begin
      idx := FListens.IndexOf(Conn);
      if idx >= 0 then
          FListens.Delete(idx);
    end
    else
    begin
      UntrackConn(Conn);
    end;
    // Single owner: the object is parked here and freed by FreeGarbage once the
    // last overlapped completion has been dispatched (poll/epoll: when the batch
    // that may still hold it in a snapshot is done). Freeing inside this
    // section would race with a completion that still references the object.
    Conn.Doomed := True;
    FGarbageLock.Enter;
    try
      FGarbage.Add(Conn);
    finally
      FGarbageLock.Leave;
    end;
    notifyNow := Notify;
  finally
      FLock.Leave;
  end;
  // Reported after the bookkeeping is committed and the lock is gone: the
  // handler is allowed to publish, and that walks other reactors.
  if notifyNow then
  begin
    try
      if Assigned(FOnDisconnected) then
          FOnDisconnected(Self, Conn);
    except
      on E: Core_Exception do
          FErrorText := 'OnDisconnected handler error: ' + E.ClassName + ': ' + E.Message;
    end;
  end;
end;

procedure TMqttReactor.FreeGarbage;
var
  i: Integer;
  batch: TCore_List;
begin
  if FGarbage.Count = 0 then
      Exit;
  // Take a snapshot under the garbage lock: DoCloseConn may run on another
  // thread (abort from the broker), and a connection must be freed by exactly
  // one owner or the reactor dies with EInvalidPointer during teardown.
  batch := TCore_List.Create;
  FGarbageLock.Enter;
  try
    CopyPointerList(batch, FGarbage);
    FGarbage.Clear;
  finally
    FGarbageLock.Leave;
  end;
  try
    for i := 0 to batch.Count - 1 do
    begin
      {$IFDEF MSWINDOWS}
      if TMqttNetConn(batch[i]).PendingOps <= 0 then
      begin
        // The connection was untracked when it was closed, so only the garbage
        // list (already swapped out above) still refers to it.
        TMqttNetConn(batch[i]).Free;
      end
      else
      begin
        // A completion is still in flight; park it again and let the next pass
        // free it. The completion path never frees connections itself.
        FGarbageLock.Enter;
        try
          FGarbage.Add(batch[i]);
        finally
          FGarbageLock.Leave;
        end;
      end;
      {$ELSE}
      // epoll/kqueue: there is no overlapped I/O, so nothing can still hold the
      // object once the batch snapshot above was taken; free it right away.
      // PendingOps is IOCP state and does not exist in this backend.
      TMqttNetConn(batch[i]).Free;
      {$ENDIF MSWINDOWS}
    end;
  finally
    batch.Free;
  end;
end;

procedure TMqttReactor.FlushWrite(const Conn: TMqttNetConn);
var
  p: PByte;
  n, sent, err: Integer;
begin
  while Conn.WriteQ.Count > 0 do
  begin
    p := Conn.WriteQ.Peek(n);
    if (p = nil) or (n <= 0) then
        Break;
    sent := ws_send(Conn.Handle, p, n, 0);
    if sent > 0 then
    begin
      Conn.WriteQ.Skip(sent);
      Inc(FBytesOut, sent);
      Conn.LastActive := MqttTickMs;
      Continue;
    end;
    err := MqttLastSocketError;
    if SockWouldBlock(err) then
        Break;
    DoCloseConn(Conn, True);
    Exit;
  end;
  if (Conn.WriteQ.Count = 0) and Conn.CloseAfterFlush then
      DoCloseConn(Conn, True);
end;

function TMqttReactor.FillRead(const Conn: TMqttNetConn): Integer;
var
  buf: array [0 .. MQTT_NET_READ_CHUNK - 1] of Byte;
  got, err: Integer;
begin
  Result := 0;
  repeat
    got := ws_recv(Conn.Handle, @buf[0], SizeOf(buf), 0);
    if got > 0 then
    begin
      Inc(Result, got);
      Inc(FBytesIn, got);
      Conn.ReadQ.Write(@buf[0], got);
      Conn.LastActive := MqttTickMs;
      Continue;
    end;
    if got = 0 then
    begin
      // Graceful peer close. Do NOT close here: the bytes already buffered
      // (for example a final CONNACK/DISCONNECT the peer wrote before its
      // FIN) must reach the protocol layer first, so only mark the state and
      // let ProcessConns run OnData, then close.
      Conn.PeerClosed := True;
      Exit;
    end;
    err := MqttLastSocketError;
    if SockWouldBlock(err) then
        Exit;
    DoCloseConn(Conn, True);
    Exit;
  until False;
end;

procedure TMqttReactor.AcceptPending(const Listener: TMqttNetConn);
var
  addr: TSockAddrIn;
  alen: {$IFDEF MSWINDOWS}Integer{$ELSE}Cardinal{$ENDIF};
  ns: TSockHandle;
  nc: TMqttNetConn;
  target: TMqttReactor;
  errCode, abortStreak: Integer;
const
  {$IFDEF MSWINDOWS}
  ACCEPT_ABORTED = 10053;  // WSAECONNABORTED
  ACCEPT_INTR = 10004;     // WSAEINTR
  {$ELSE}
  ACCEPT_ABORTED = E_ECONNABORTED;
  ACCEPT_INTR = 4;
  {$ENDIF}
begin
  abortStreak := 0;
  while True do
  begin
    alen := SizeOf(addr);
    ns := ws_accept(Listener.Handle, @addr, alen);
    if ns = TSockHandle(-1) then
    begin
      errCode := MqttLastSocketError;
      // ECONNABORTED / EINTR mean one queued connection died before it reached
      // us (the peer reset, or a signal). The socket is already gone, but the
      // queue behind it is still full of live connections: returning here
      // strands them, because the listener keeps looking readable and every
      // other worker is idle. Keep draining, with a cap so a listener that
      // aborts forever cannot spin the loop.
      if (errCode = ACCEPT_ABORTED) or (errCode = ACCEPT_INTR) then
      begin
        Inc(abortStreak);
        if abortStreak < 1024 then
            Continue;
        Exit;
      end;
      // "No pending connection" and "out of file descriptors" both return -1.
      // In the second case the listener stays readable, so returning without a
      // pause turns the reactor into a 100% CPU spin that also starves every
      // established connection. Back off briefly instead.
      if (errCode = 24) or (errCode = 23) or (errCode = 12) or (errCode = 10024) then
      begin
        FErrorText := 'accept failed: ' + MqttSocketErrorText(errCode) +
          ' (file descriptor limit reached)';
        TCompute.Sleep(50);
      end;
      Exit;
    end;
    if (FMaxConnections > 0) and (FConns.Count >= FMaxConnections) then
    begin
      FErrorText := 'connection refused: MaxConnections reached';
      SockClose(ns);
      Continue;
    end;
    SockSetNonBlocking(ns);
    nc := TMqttNetConn.Create;
    nc.Handle := ns;
    nc.State := mcsConnected;
    nc.PeerAddr := MqttIPv4ToText(addr.SinAddr);
    nc.PeerPort := ws_htons(addr.SinPort);
    nc.LocalPort := Listener.LocalPort;
    target := PickAcceptTarget;
    if target <> Self then
    begin
      // Ownership moves to the other loop: it registers the socket and fires
      // OnConnected on its own thread.
      target.AttachConn(nc);
      Continue;
    end;
    TrackConn(nc);
    if Assigned(FOnConnected) then
    begin
      try
        FOnConnected(Self, nc);
      except
        on E: Core_Exception do
        begin
          FErrorText := 'OnConnected handler error: ' + E.Message;
          DoCloseConn(nc, True);
        end;
      end;
    end;
  end;
end;

procedure TMqttReactor.ProcessConns(const Conns: TCore_List; const Fds: PMqttPollFd; const Base: Integer);
var
  i: Integer;
  conn: TMqttNetConn;
  rev: SmallInt;
  soErr, l: {$IFDEF MSWINDOWS}Integer{$ELSE}Cardinal{$ENDIF};
begin
  for i := 0 to Conns.Count - 1 do
  begin
    conn := TMqttNetConn(Conns[i]);
    if conn.State = mcsClosed then
        Continue;
    rev := PMqttPollFd(PByte(Fds) + (Base + i) * SizeOf(TMqttPollFd))^.REvents;

    if conn.State = mcsConnecting then
    begin
      if (rev and (MQTT_POLLOUT or MQTT_POLLERR or MQTT_POLLHUP or MQTT_POLLNVAL)) = 0 then
          Continue;
      soErr := 0;
      l := SizeOf(soErr);
      ws_getsockopt(conn.Handle, SOL_SOCKET, SO_ERROR, @soErr, l);
      if soErr <> 0 then
      begin
        DoCloseConn(conn, True);
        Continue;
      end;
      conn.State := mcsConnected;
      try
        if Assigned(FOnConnected) then
            FOnConnected(Self, conn);
      except
        on E: Core_Exception do
        begin
          FErrorText := 'OnConnected handler error: ' + E.Message;
          DoCloseConn(conn, True);
        end;
      end;
      Continue;
    end;

    if (rev and MQTT_POLLOUT) <> 0 then
    begin
      FlushWrite(conn);
      if conn.State = mcsClosed then
          Continue;
    end;

    if (rev and (MQTT_POLLIN or MQTT_POLLHUP or MQTT_POLLERR or MQTT_POLLNVAL)) <> 0 then
    begin
      if FillRead(conn) > 0 then
      begin
        try
          if Assigned(FOnData) then
              FOnData(Self, conn);
        except
          on E: Core_Exception do
          begin
            FErrorText := 'OnData handler error: ' + E.Message;
            DoCloseConn(conn, True);
          end;
        end;
      end;
      if conn.State = mcsClosed then
          Continue;
    end;

    if (conn.WriteQ.Count > 0) and (conn.State <> mcsClosed) then
        FlushWrite(conn);
    // Flush first, then honour the peer's FIN or a requested close.
    if (conn.State <> mcsClosed) and (conn.WriteQ.Count = 0) and conn.PeerClosed then
        DoCloseConn(conn, True)
    else if (conn.WriteQ.Count = 0) and Conn.CloseAfterFlush and (conn.State = mcsConnected) then
        DoCloseConn(conn, True);
  end;
end;

procedure TMqttReactor.TimerTick;
begin
  if Assigned(FOnTimer) then
  begin
    try
      FOnTimer(Self, MqttTickMs);
    except
      on E: Core_Exception do
          FErrorText := 'OnTimer handler error: ' + E.Message;
    end;
  end;
end;

{$IFDEF MSWINDOWS}

{ IOCP backend ------------------------------------------------------------ }

type
  /// Accept task. IOCP needs the accepts to be driven independently of the
  /// completion loop, otherwise a burst of connectors starves completions.
  /// It runs as a Z.Core TCompute task, exactly like the reactor loop.
  TMqttAcceptThread = class(TCore_Object)
  private
    FReactor: TMqttReactor;
  public
    constructor Create(AReactor: TMqttReactor);
    procedure RunTask(Sender: TCompute);
  end;

constructor TMqttAcceptThread.Create(AReactor: TMqttReactor);
begin
  inherited Create;
  FReactor := AReactor;
end;

procedure TMqttAcceptThread.RunTask(Sender: TCompute);
begin
  try
    FReactor.IocpAcceptLoop;
  finally
    // Stop() polls this flag instead of calling WaitFor.
    AtomInc(FReactor.FAcceptDone)   // 0 -> 1, Z.Core atomic;
  end;
end;

function TMqttReactor.BackendDetail: string;
begin
  if (FIocp <> 0) and (not FUsePoll) then
      Result := 'IOCP completion port'
  else
      Result := 'WSAPoll, ' + IntToStr(FConns.Count) + ' connections per call';
end;

function TMqttReactor.BackendName: string;
begin
  if (FIocp <> 0) and (not FUsePoll) then
      Result := 'iocp'
  else
      Result := 'wsapoll';
end;

function TMqttReactor.IocpAssociate(const Conn: TMqttNetConn): Boolean;
begin
  Result := False;
  if FIocp = 0 then
      Exit;
  if kernel_CreateIoCompletionPort(Conn.Handle, FIocp, NativeUInt(Pointer(Conn)), 0) = 0 then
  begin
    FErrorText := 'CreateIoCompletionPort failed: ' + MqttSocketErrorText(MqttLastSocketError);
    Exit;
  end;
  Result := True;
end;

procedure TMqttReactor.IocpPostRecv(const Conn: TMqttNetConn);
var
  wbuf: TMqttWSABuf;
  flags: LongWord;
  rc: Integer;
  closeIt: Boolean;
begin
  if (Conn = nil) or (Conn.State = mcsClosed) or (Conn.Handle = TSockHandle(-1)) then
      Exit;
  closeIt := False;
  // The completion that clears RecvPosted runs on the loop thread; this can be
  // called from the loop too (after OnData) and from TrackConn on another
  // thread. One critical section keeps "posted" and PendingOps in step so a
  // connection is never released while a receive still owns its buffer.
  FLock.Enter;
  try
    if not Conn.RecvPosted then
    begin
      if Conn.OvRecv = nil then
      begin
        GetMem(Conn.OvRecv, SizeOf(TMqttIocpOv));
        FillPtr(Conn.OvRecv, SizeOf(TMqttIocpOv), 0);
      end;
      Conn.OvRecv^.Kind := iokRecv;
      Conn.OvRecv^.Owner := Pointer(Conn);
      wbuf.Len := SizeOf(TMqttIocpBuf);
      wbuf.Buf := @Conn.OvRecv^.Buf[0];
      flags := 0;
      Conn.OvRecv^.BufLen := SizeOf(TMqttIocpBuf);
      Inc(Conn.PendingOps);
      rc := ws_recv_ov(Conn.Handle, @wbuf, 1, Conn.OvRecv^.BufLen, flags,
        @Conn.OvRecv^.Ov, nil);
      if (rc <> 0) and (ws_lasterror <> MQTT_WSA_IO_PENDING) then
      begin
        Dec(Conn.PendingOps);
        closeIt := True;
      end
      else
          Conn.RecvPosted := True;
    end;
  finally
      FLock.Leave;
  end;
  if closeIt then
      DoCloseConn(Conn, True);
end;

procedure TMqttReactor.IocpStartSend(const Conn: TMqttNetConn);
var
  wbuf: TMqttWSABuf;
  n, rc, remaining: Integer;
  sent: LongWord;
  closeNow: Boolean;
begin
  if Conn = nil then
      Exit;
  // Send is callable from any thread while the loop is dispatching a
  // completion, so the whole "is a send in flight / build the next one" step
  // has to be one critical section. Without it two threads can both decide that
  // nothing is in flight, both post the same OvSend, and the second post makes
  // the kernel overwrite an OVERLAPPED that is still queued. That corrupts the
  // completion stream, the PendingOps count drifts, and a connection gets
  // released while an operation still owns its buffers - which shows up much
  // later as a heap fault inside an unrelated Free.
  closeNow := False;
  FLock.Enter;
  try
    if (not Conn.Sending) and (Conn.State <> mcsClosed) and
       (Conn.Handle <> TSockHandle(-1)) then
    begin
      if Conn.OvSend = nil then
      begin
        GetMem(Conn.OvSend, SizeOf(TMqttIocpOv));
        FillPtr(Conn.OvSend, SizeOf(TMqttIocpOv), 0);
        Conn.SendOff := 0;
      end;
      // Only pull a new chunk once the previous one is fully acknowledged; a
      // short completion leaves SendOff < BufLen and the remainder is sent next
      // round.
      if Conn.SendOff >= Integer(Conn.OvSend^.BufLen) then
      begin
        Conn.SendOff := 0;
        n := Conn.WriteQ.Read(@Conn.OvSend^.Buf[0], SizeOf(TMqttIocpBuf));
        Conn.OvSend^.BufLen := LongWord(n);
        if n <= 0 then
        begin
          // Nothing left to flush: honour a pending graceful close. Without
          // this a CloseConn issued while the queue is already empty would never
          // complete. The close itself runs after the lock is released because
          // it reports OnDisconnected, and that handler is allowed to publish.
          closeNow := Conn.CloseAfterFlush;
        end;
      end;
      if not closeNow then
      begin
        remaining := Integer(Conn.OvSend^.BufLen) - Conn.SendOff;
        if remaining > 0 then
        begin
          Conn.OvSend^.Kind := iokSend;
          Conn.OvSend^.Owner := Pointer(Conn);
          wbuf.Len := LongWord(remaining);
          wbuf.Buf := @Conn.OvSend^.Buf[Conn.SendOff];
          sent := 0;
          Inc(Conn.PendingOps);
          Conn.Sending := True;
          rc := ws_send_ov(Conn.Handle, @wbuf, 1, sent, 0, @Conn.OvSend^.Ov, nil);
          if (rc <> 0) and (ws_lasterror <> MQTT_WSA_IO_PENDING) then
          begin
            Dec(Conn.PendingOps);
            Conn.Sending := False;
            closeNow := True;
          end;
        end;
      end;
    end;
  finally
      FLock.Leave;
  end;
  if closeNow then
      DoCloseConn(Conn, True);
end;

procedure TMqttReactor.IocpReleaseConn(const Conn: TMqttNetConn);
begin
  // Intentionally a no-op: a doomed connection is owned by FGarbage and freed
  // from the loop pass, never from a completion. Freeing here as well used to
  // hand the same object to two owners and surfaced as EInvalidPointer.
end;

procedure TMqttReactor.IocpOnRecv(const Conn: TMqttNetConn; Bytes: LongWord;
  ErrorCode: Integer);
var
  closed: Boolean;
begin
  closed := False;
  FLock.Enter;
  try
    Dec(Conn.PendingOps);
    Conn.RecvPosted := False;
    closed := Conn.State = mcsClosed;
  finally
      FLock.Leave;
  end;
  if closed then
  begin
    IocpReleaseConn(Conn);
    Exit;
  end;
  if ErrorCode <> 0 then
  begin
    DoCloseConn(Conn, True);
    Exit;
  end;

  if Bytes > 0 then
  begin
    Conn.ReadQ.Write(@Conn.OvRecv^.Buf[0], Bytes);
    Inc(FBytesIn, Bytes);
    Inc(Conn.BytesIn, Bytes);
    Conn.LastActive := MqttTickMs;
    try
      if Assigned(FOnData) then
          FOnData(Self, Conn);
    except
      on E: Core_Exception do
      begin
        FErrorText := 'OnData handler error: ' + E.Message;
        DoCloseConn(Conn, True);
        Exit;
      end;
    end;
    if Conn.State <> mcsClosed then
        IocpPostRecv(Conn);
  end
  else
  begin
    // Zero bytes means the peer sent FIN. Whatever is already in ReadQ must be
    // handed to the protocol layer before the socket goes away.
    Conn.PeerClosed := True;
    try
      if Assigned(FOnData) then
          FOnData(Self, Conn);
    except
      on E: Core_Exception do
          FErrorText := 'OnData handler error: ' + E.Message;
    end;
    if Conn.State = mcsClosed then
        Exit;
    if Conn.WriteQ.Count <= 0 then
        DoCloseConn(Conn, True)
    else
        IocpStartSend(Conn);
  end;
end;

procedure TMqttReactor.IocpOnSend(const Conn: TMqttNetConn; Bytes: LongWord;
  ErrorCode: Integer);
var
  closed, closeNow, needSend: Boolean;
begin
  closed := False;
  closeNow := False;
  needSend := False;
  // The completion clears the in-flight marker and advances SendOff while a
  // publisher on another thread may be queueing the next chunk through
  // IocpStartSend. Both sides take FLock so the marker, the offset and
  // PendingOps move together; otherwise a second post can land on an
  // OVERLAPPED the kernel still owns, which corrupts the completion stream.
  FLock.Enter;
  try
    Dec(Conn.PendingOps);
    Conn.Sending := False;
    if Conn.State = mcsClosed then
        closed := True
    else if ErrorCode <> 0 then
        closeNow := True
    else if (Bytes = 0) and (Conn.OvSend <> nil) and (Conn.OvSend^.BufLen > 0) then
        // A zero-byte completion with no error cannot make progress; treating it
        // as success would spin forever re-sending the same chunk.
        closeNow := True
    else
    begin
      Inc(FBytesOut, Bytes);
      Inc(Conn.BytesOut, Bytes);
      Conn.LastActive := MqttTickMs;
      if Conn.OvSend <> nil then
          Inc(Conn.SendOff, Integer(Bytes));
      // A short completion leaves the tail of the chunk unsent: keep the offset
      // and let IocpStartSend resume from it instead of discarding those bytes.
      if ((Conn.OvSend <> nil) and (Conn.SendOff < Integer(Conn.OvSend^.BufLen))) or
         (Conn.WriteQ.Count > 0) then
          needSend := True
      else if Conn.CloseAfterFlush then
          closeNow := True;
    end;
  finally
      FLock.Leave;
  end;
  if closed then
      IocpReleaseConn(Conn)
  else if closeNow then
      DoCloseConn(Conn, True)
  else if needSend then
      IocpStartSend(Conn);
end;

procedure TMqttReactor.IocpOnConnect(const Conn: TMqttNetConn; ErrorCode: Integer);
var
  soErr, l: Integer;
  closed: Boolean;
begin
  closed := False;
  FLock.Enter;
  try
    Dec(Conn.PendingOps);
    closed := Conn.State = mcsClosed;
  finally
      FLock.Leave;
  end;
  if closed then
  begin
    IocpReleaseConn(Conn);
    Exit;
  end;
  if ErrorCode <> 0 then
  begin
    DoCloseConn(Conn, True);
    Exit;
  end;
  soErr := 0;
  l := SizeOf(soErr);
  ws_getsockopt(Conn.Handle, SOL_SOCKET, SO_ERROR, @soErr, l);
  if soErr <> 0 then
  begin
    DoCloseConn(Conn, True);
    Exit;
  end;
  Conn.State := mcsConnected;
  try
    if Assigned(FOnConnected) then
        FOnConnected(Self, Conn);
  except
    on E: Core_Exception do
    begin
      FErrorText := 'OnConnected handler error: ' + E.Message;
      DoCloseConn(Conn, True);
      Exit;
    end;
  end;
  if Conn.State <> mcsClosed then
      IocpPostRecv(Conn);
end;

procedure TMqttReactor.IocpDrainAccepts;
var
  h: TSockHandle;
  conn: TMqttNetConn;
  addr: TSockAddrIn;
  alen: Integer;
  target: TMqttReactor;
begin
  while True do
  begin
    FAcceptLock.Enter;
    try
      if FAcceptQ.Count = 0 then
          Exit;
      h := TSockHandle(NativeUInt(FAcceptQ[0]));
      FAcceptQ.Delete(0);
    finally
        FAcceptLock.Leave;
    end;

    if (FMaxConnections > 0) and (FConns.Count >= FMaxConnections) then
    begin
      FErrorText := 'connection refused: MaxConnections reached';
      SockClose(h);
      Continue;
    end;

    conn := TMqttNetConn.Create;
    conn.Handle := h;
    conn.State := mcsConnected;
    alen := SizeOf(addr);
    if ws_getpeername(h, @addr, alen) = 0 then
    begin
      conn.PeerAddr := MqttIPv4ToText(addr.SinAddr);
      conn.PeerPort := ws_htons(addr.SinPort);
    end;
    target := PickAcceptTarget;
    if target <> Self then
    begin
      // Not associated with this completion port yet, so another loop can adopt
      // it cleanly: IOCP association is set exactly once, by the owner.
      target.AttachConn(conn);
      Continue;
    end;
    if not IocpAssociate(conn) then
    begin
      ForgetConn(conn);
      SockClose(h);
      conn.Free;
      Continue;
    end;
    FLock.Enter;
    try
      TrackConn(conn);
    finally
        FLock.Leave;
    end;
    try
      if Assigned(FOnConnected) then
          FOnConnected(Self, conn);
    except
      on E: Core_Exception do
      begin
        FErrorText := 'OnConnected handler error: ' + E.Message;
        DoCloseConn(conn, True);
        Continue;
      end;
    end;
    IocpPostRecv(conn);
  end;
end;

procedure TMqttReactor.IocpAcceptLoop;
var
  fds: array of TMqttPollFd;
  listens: TCore_List;
  i, rc, alen: Integer;
  ns: TSockHandle;
  addr: TSockAddrIn;
  errCode: Integer;
  conn: TMqttNetConn;
begin
  listens := TCore_List.Create;
  fds := nil;
  try
    while not FStopping do
    begin
      FLock.Enter;
      try
        CopyPointerList(listens, FListens);
      finally
          FLock.Leave;
      end;
      if listens.Count = 0 then
      begin
        TCompute.Sleep(20);
        Continue;
      end;
      if Length(fds) < listens.Count then
          SetLength(fds, listens.Count);
      for i := 0 to listens.Count - 1 do
      begin
        conn := TMqttNetConn(listens[i]);
        fds[i].FD := conn.Handle;
        fds[i].Events := MQTT_POLLIN;
        fds[i].REvents := 0;
      end;
      rc := ws_poll(@fds[0], listens.Count, 50);
      if rc <= 0 then
          Continue;
      for i := 0 to listens.Count - 1 do
      begin
        if (fds[i].REvents and MQTT_POLLIN) = 0 then
            Continue;
        while True do
        begin
          alen := SizeOf(addr);
          ns := ws_accept(TMqttNetConn(listens[i]).Handle, @addr, alen);
          if ns = TSockHandle(-1) then
          begin
            errCode := MqttLastSocketError;
            if (errCode = 24) or (errCode = 23) or (errCode = 12) or (errCode = 10024) then
            begin
              FErrorText := 'accept failed: ' + MqttSocketErrorText(errCode) +
                ' (file descriptor limit reached)';
              TCompute.Sleep(50);
            end;
            Break;
          end;
          FAcceptLock.Enter;
          try
            FAcceptQ.Add(Pointer(NativeUInt(ns)));
          finally
              FAcceptLock.Leave;
          end;
          if FIocp <> 0 then
              kernel_PostQueuedCompletionStatus(FIocp, 0, MQTT_IOCP_KEY_ACCEPT, nil);
        end;
      end;
    end;
  finally
      listens.Free;
  end;
end;

procedure TMqttReactor.IocpLoop;
var
  bytes: LongWord;
  key: NativeUInt;
  ovp: Pointer;
  ov: PMqttIocpOv;
  ok: LongBool;
  ec: Integer;
  nowTick: UInt64;
begin
  while not FStopping do
  begin
    ok := kernel_GetQueuedCompletionStatus(FIocp, bytes, key, ovp, 20);
    if (not ok) and (ovp = nil) then
    begin
      nowTick := MqttTickMs;
      if nowTick - FLastTimer >= UInt64(FTimerInterval) then
      begin
        FLastTimer := nowTick;
        TimerTick;
      end;
      Continue;
    end;

    ov := PMqttIocpOv(ovp);
    if ok and (key = MQTT_IOCP_KEY_ACCEPT) then
    begin
      // Must run without the reactor lock: the accept thread needs that lock to
      // hand new sockets over, and holding it across a whole burst is what
      // turned a 100k connect storm into a 3% connection loss.
      IocpDrainAccepts;
    end
    else if ok and (key = MQTT_IOCP_KEY_WAKE) and (ovp = nil) then
    begin
      // Work from another thread: sockets to adopt, jobs to run. Neither may be
      // done under FLock, same reason as accepts.
      DrainPendingConns;
      FLock.Enter;
      try
        RunJobs;
      finally
          FLock.Leave;
      end;
    end
    else
    begin
      FLock.Enter;
      try
        if ov <> nil then
        begin
        if ok then
            ec := 0
        else
            ec := -1;
        case ov^.Kind of
          iokRecv:
            IocpOnRecv(TMqttNetConn(ov^.Owner), bytes, ec);
          iokSend:
            IocpOnSend(TMqttNetConn(ov^.Owner), bytes, ec);
          iokConnect:
            IocpOnConnect(TMqttNetConn(ov^.Owner), ec);
        end;
        end;
      finally
          FLock.Leave;
      end;
    end;

    nowTick := MqttTickMs;
    if nowTick - FLastTimer >= UInt64(FTimerInterval) then
    begin
      FLastTimer := nowTick;
      TimerTick;
    end;
  end;
end;

{$ELSE MSWINDOWS}

{ epoll backend (Linux and Android) -------------------------------------- }

// struct epoll_event has two ABI traps, and both fail silently:
//   * the `data` union sits at offset 4 when the struct is packed (x86_64) but
//     at offset 8 when it is naturally aligned (aarch64, arm32). Read the wrong
//     offset and the payload is nil, so a live socket is never serviced again
//     and the reactor spins at 100% CPU.
//   * the struct itself is 12 bytes packed or 16 bytes aligned. An event array
//     read with the wrong stride returns the first event correctly and garbage
//     for every event after it, so a backlog of ready sockets is silently
//     dropped instead of served.
// Both numbers are measured once at Start with a socketpair self test: one
// socket finds the payload offset, two ready sockets at once find the stride.
// If either probe cannot be satisfied the reactor falls back to poll.

const
  MQTT_EPOLL_PAY_OFF1 = 4;
  MQTT_EPOLL_PAY_OFF2 = 8;
  MQTT_EPOLL_REC_SIZE = 24;      // >= any ABI's sizeof(struct epoll_event)

function TMqttReactor.CalibrateEpoll: Boolean;
var
  sv: array[0..1] of Integer;
  offs: array[0..1] of Integer;
  strides: array[0..3] of Integer;
  ep, rc, i, off, stride: Integer;
  ev: array[0..MQTT_EPOLL_REC_SIZE - 1] of Byte;
  buf: array[0..255] of Byte;
  marker, marker2, back: NativeUInt;
  b: Byte;

  procedure CloseAll;
  begin
    if ep >= 0 then
        ws_close(ep);
    if sv[0] >= 0 then
        ws_close(sv[0]);
    if sv[1] >= 0 then
        ws_close(sv[1]);
    ep := -1;
    sv[0] := -1;
    sv[1] := -1;
  end;

  function NewEpoll: Integer;
  begin
    Result := ws_epoll_create1(EPOLL_CLOEXEC);
    if Result < 0 then
        Result := ws_epoll_create(16);
  end;

  function OpenPair: Boolean;
  begin
    Result := ws_socketpair(AF_UNIX, SOCK_STREAM, 0, @sv[0]) = 0;
  end;

begin
  Result := False;
  ep := -1;
  sv[0] := -1;
  sv[1] := -1;
  // Two different halves catch a payload read from the wrong end of the union.
  marker := $5A000000 + $0000A500;
  offs[0] := MQTT_EPOLL_PAY_OFF1;
  offs[1] := MQTT_EPOLL_PAY_OFF2;

  // Phase 1: where does the kernel keep `data`?
  try
    if not OpenPair then
        Exit;
    ep := NewEpoll;
    if ep < 0 then
        Exit;
    for i := 0 to 1 do
    begin
      off := offs[i];
      FillPtr(@ev[0], SizeOf(ev), 0);
      PLongWord(@ev[0])^ := EPOLLIN;
      CopyPtr(@marker, @ev[off], SizeOf(NativeUInt));
      if ws_epoll_ctl(ep, EPOLL_CTL_ADD, sv[0], @ev[0]) <> 0 then
          Continue;
      b := 1;
      ws_send(sv[1], @b, 1, 0);
      FillPtr(@ev[0], SizeOf(ev), 0);
      rc := ws_epoll_wait(ep, @ev[0], 1, 100);
      if rc = 1 then
      begin
        back := 0;
        CopyPtr(@ev[off], @back, SizeOf(NativeUInt));
        if (back = marker) and ((PLongWord(@ev[0])^ and EPOLLIN) <> 0) then
        begin
          FEpollPayOff := off;
          Result := True;
        end;
      end;
      ws_recv(sv[0], @b, 1, 0);        // drain so the next probe starts clean
      ws_epoll_ctl(ep, EPOLL_CTL_DEL, sv[0], nil);
      if Result then
          Break;
    end;
  finally
    CloseAll;
  end;
  if not Result then
      Exit;

  // Phase 2: what is the stride of the event array?
  Result := False;
  strides[0] := 12;
  strides[1] := 16;
  strides[2] := 24;
  strides[3] := 32;
  try
    if not OpenPair then
        Exit;
    ep := NewEpoll;
    if ep < 0 then
        Exit;
    // Two payloads that differ in one bit, so a stride read that lands on the
    // wrong entry is still recognisable as "one of ours".
    marker2 := marker + 1;
    FillPtr(@ev[0], SizeOf(ev), 0);
    PLongWord(@ev[0])^ := EPOLLIN;
    CopyPtr(@marker, @ev[FEpollPayOff], SizeOf(NativeUInt));
    if ws_epoll_ctl(ep, EPOLL_CTL_ADD, sv[0], @ev[0]) <> 0 then
        Exit;
    PLongWord(@ev[0])^ := EPOLLIN;
    CopyPtr(@marker2, @ev[FEpollPayOff], SizeOf(NativeUInt));
    if ws_epoll_ctl(ep, EPOLL_CTL_ADD, sv[1], @ev[0]) <> 0 then
        Exit;
    b := 1;
    ws_send(sv[1], @b, 1, 0);
    b := 2;
    ws_send(sv[0], @b, 1, 0);
    FillPtr(@buf[0], SizeOf(buf), 0);
    rc := ws_epoll_wait(ep, @buf[0], 2, 200);
    if rc = 2 then
        for i := 0 to 3 do
        begin
          stride := strides[i];
          back := 0;
          CopyPtr(@buf[stride + FEpollPayOff], @back, SizeOf(NativeUInt));
          if (back = marker) or (back = marker + 1) then
          begin
            FEpollStride := stride;
            Result := True;
            Break;
          end;
        end;
  finally
    CloseAll;
  end;
  if not Result then
      FErrorText := 'epoll event stride self test failed';
end;

function TMqttReactor.BeginEpoll: Boolean;
begin
  Result := False;
  if FEpoll < 0 then
      FEpoll := ws_epoll_create1(EPOLL_CLOEXEC);
  if FEpoll < 0 then
      FEpoll := ws_epoll_create(256);   // kernels before 2.6.27 have no create1
  if FEpoll < 0 then
  begin
    FEpoll := -1;
    FErrorText := 'epoll unavailable: ' + MqttSocketErrorText(MqttLastSocketError) +
      ' (falling back to poll)';
    Exit;
  end;
  if (FEpollPayOff = 0) or (FEpollStride = 0) then
  begin
    if not CalibrateEpoll then
    begin
      ws_close(FEpoll);
      FEpoll := -1;
      FErrorText := 'epoll payload layout self test failed (falling back to poll)';
      Exit;
    end;
  end;
  Result := True;
end;

procedure TMqttReactor.SetEpollPayload(const Ev: Pointer; const Mask: LongWord;
  const Payload: Pointer);
begin
  FillPtr(Ev, MQTT_EPOLL_REC_SIZE, 0);
  PLongWord(Ev)^ := Mask;
  CopyPtr(Payload, @PByte(Ev)[FEpollPayOff], SizeOf(Pointer));
end;

function TMqttReactor.GetEpollPayload(const Ev: Pointer): Pointer;
var
  v: NativeUInt;
begin
  v := 0;
  CopyPtr(@PByte(Ev)[FEpollPayOff], @v, SizeOf(Pointer));
  Result := Pointer(v);
end;

procedure TMqttReactor.SetInterest(const Conn: TMqttNetConn; const Mask: LongWord);
var
  ev: TMqttEpollRec;
begin
  if Conn.EpollMask = Mask then
      Exit;
  SetEpollPayload(@ev[0], Mask, Conn);
  if Conn.EpollMask = 0 then
  begin
    if ws_epoll_ctl(FEpoll, EPOLL_CTL_ADD, Conn.Handle, @ev[0]) = 0 then
        Conn.EpollMask := Mask
    else
        // Losing a registration means a live socket never gets an event again,
        // so the reason has to survive somewhere readable instead of a hang.
        FErrorText := 'epoll_ctl ADD failed: ' + MqttSocketErrorText(MqttLastSocketError);
    Exit;
  end;
  if ws_epoll_ctl(FEpoll, EPOLL_CTL_MOD, Conn.Handle, @ev[0]) = 0 then
  begin
    Conn.EpollMask := Mask;
    Exit;
  end;
  // MOD reports ENOENT when the fd is no longer in the set. Drop the cached
  // mask and register again rather than losing the connection silently.
  if MqttLastSocketError = ENOENT_ERRNO then
  begin
    Conn.EpollMask := 0;
    if ws_epoll_ctl(FEpoll, EPOLL_CTL_ADD, Conn.Handle, @ev[0]) = 0 then
        Conn.EpollMask := Mask;
  end;
end;

procedure TMqttReactor.ProcessEpollConn(const Conn: TMqttNetConn; const Events: LongWord);
var
  soErr, l: Cardinal;
begin
  if Conn.State = mcsConnecting then
  begin
    if (Events and (EPOLLOUT or EPOLLERR or EPOLLHUP)) = 0 then
        Exit;
    soErr := 0;
    l := SizeOf(soErr);
    ws_getsockopt(Conn.Handle, SOL_SOCKET, SO_ERROR, @soErr, l);
    if soErr <> 0 then
    begin
      DoCloseConn(Conn, True);
      Exit;
    end;
    Conn.State := mcsConnected;
    try
      if Assigned(FOnConnected) then
          FOnConnected(Self, Conn);
    except
      on E: Core_Exception do
      begin
        FErrorText := 'OnConnected handler error: ' + E.Message;
        DoCloseConn(Conn, True);
      end;
    end;
    Exit;
  end;

  if (Events and EPOLLOUT) <> 0 then
  begin
    FlushWrite(Conn);
    if Conn.State = mcsClosed then
        Exit;
  end;

  if (Events and (EPOLLIN or EPOLLHUP or EPOLLERR or EPOLLRDHUP)) <> 0 then
  begin
    if FillRead(Conn) > 0 then
    begin
      try
        if Assigned(FOnData) then
            FOnData(Self, Conn);
      except
        on E: Core_Exception do
        begin
          FErrorText := 'OnData handler error: ' + E.Message;
          DoCloseConn(Conn, True);
        end;
      end;
    end;
    if Conn.State = mcsClosed then
        Exit;
  end;

  if Conn.WriteQ.Count > 0 then
      FlushWrite(Conn);
  // Flush first, then honour the peer's FIN or a requested close.
  if (Conn.State <> mcsClosed) and (Conn.WriteQ.Count = 0) and Conn.PeerClosed then
      DoCloseConn(Conn, True)
  else if (Conn.WriteQ.Count = 0) and Conn.CloseAfterFlush and (Conn.State = mcsConnected) then
      DoCloseConn(Conn, True);
end;

procedure TMqttReactor.EpollLoop;
var
  listenSnap, connSnap: TCore_List;
  i, rc, n, errCode: Integer;
  conn: TMqttNetConn;
  mask: LongWord;
  nowTick: UInt64;
  evPtr: Pointer;
  evMask: LongWord;
  wakeCnt: UInt64;
begin
  listenSnap := TCore_List.Create;
  connSnap := TCore_List.Create;
  try
    while not FStopping do
    begin
      // Sockets handed over by another loop, then work posted by the protocol
      // layer. Both are drained under FLock like any other event.
      DrainPendingConns;
      RunJobs;

      FLock.Enter;
      try
        CopyPointerList(listenSnap, FListens);
        CopyPointerList(connSnap, FConns);
      finally
          FLock.Leave;
      end;

      // Interest is derived from connection state exactly like the poll backend
      // and pushed to the kernel only when it changed. The scan is O(n) in user
      // space but issues no syscall, and the kernel no longer walks the whole
      // fd set on every wakeup - that walk is what limited poll per reactor.
      for i := 0 to listenSnap.Count - 1 do
          SetInterest(TMqttNetConn(listenSnap[i]), EPOLLIN);
      for i := 0 to connSnap.Count - 1 do
      begin
        conn := TMqttNetConn(connSnap[i]);
        if conn.Doomed then
            Continue;
        if conn.State = mcsConnecting then
            mask := EPOLLOUT
        else if conn.WriteQ.Count > 0 then
            mask := EPOLLIN or EPOLLOUT
        else
            mask := EPOLLIN;
        SetInterest(conn, mask);
      end;

      if FEpollCap = 0 then
      begin
        FEpollCap := 256;
        SetLength(FEpollBuf, FEpollCap * FEpollStride);
      end;
      rc := ws_epoll_wait(FEpoll, @FEpollBuf[0], FEpollCap, 20);
      if rc < 0 then
      begin
        errCode := MqttLastSocketError;
        if errCode <> 4 then    // 4 = EINTR: a signal, not an error
        begin
          FErrorText := 'epoll_wait failed: ' + MqttSocketErrorText(errCode);
          TCompute.Sleep(10);
        end;
      end
      else if rc > 0 then
      begin
        FLock.Enter;
        try
          for n := 0 to rc - 1 do
          begin
            evPtr := @FEpollBuf[n * FEpollStride];
            evMask := PLongWord(evPtr)^;
            conn := TMqttNetConn(GetEpollPayload(evPtr));
            if conn = nil then
            begin
              // Wake channel: another thread handed work over. Empty the
              // counter; the next loop iteration drains the queues.
              if FWakeFd >= 0 then
              begin
                wakeCnt := 0;
                ws_read(FWakeFd, @wakeCnt, SizeOf(wakeCnt));
              end;
              Continue;
            end;
            // A handler may close any connection (session takeover does), so a
            // later event of the same batch can point at an already closed one.
            if conn.Doomed or (conn.State = mcsClosed) then
                Continue;
            if conn.IsListener then
            begin
              if (evMask and (EPOLLIN or EPOLLERR)) <> 0 then
                  AcceptPending(conn);
              Continue;
            end;
            ProcessEpollConn(conn, evMask);
          end;
        finally
            FLock.Leave;
        end;
        if rc = FEpollCap then
        begin
          FEpollCap := FEpollCap * 2;
          SetLength(FEpollBuf, FEpollCap * FEpollStride);
        end;
      end
      else
      begin
        // Timeout: same housekeeping the poll backend does when nothing is ready.
        FLock.Enter;
        try
          for i := 0 to connSnap.Count - 1 do
          begin
            conn := TMqttNetConn(connSnap[i]);
            if conn.Doomed then
                Continue;
            if (conn.State = mcsConnected) and (conn.WriteQ.Count > 0) then
                FlushWrite(conn);
            if (conn.State = mcsConnected) and (conn.WriteQ.Count = 0) and conn.CloseAfterFlush then
                DoCloseConn(conn, True);
          end;
        finally
            FLock.Leave;
        end;
      end;

      nowTick := MqttTickMs;
      if nowTick - FLastTimer >= UInt64(FTimerInterval) then
      begin
        FLastTimer := nowTick;
        TimerTick;
      end;

      FreeGarbage;
    end;
  finally
    listenSnap.Free;
    connSnap.Free;
  end;
end;

{$IFDEF MQTT_HAVE_KQUEUE}
{ kqueue backend (FreeBSD, macOS) ----------------------------------------- }


function TMqttReactor.BeginKqueue: Boolean;
begin
  Result := False;
  if FKq < 0 then
      FKq := ws_kqueue;
  if FKq < 0 then
  begin
    FKq := -1;
    FErrorText := 'kqueue unavailable: ' + MqttSocketErrorText(MqttLastSocketError) +
      ' (falling back to poll)';
    Exit;
  end;
  Result := True;
end;

procedure TMqttReactor.SetKqInterest(const Conn: TMqttNetConn; const Mask: LongWord);
var
  chg: TMqttKqEvent;
  wantR, wantW, haveR, haveW: Boolean;
  kqRc: Integer;
begin
  wantR := (Mask and EPOLLIN) <> 0;
  wantW := (Mask and EPOLLOUT) <> 0;
  haveR := (Conn.KqMask and 1) <> 0;
  haveW := (Conn.KqMask and 2) <> 0;

  if wantR <> haveR then
  begin
    FillPtr(@chg, SizeOf(chg), 0);
    chg.Ident := NativeUInt(Conn.Handle);
    chg.Filter := EVFILT_READ;
    if wantR then
    begin
      chg.Flags := EV_ADD or EV_ENABLE;
      chg.UData := Conn;
    end
    else
        chg.Flags := EV_DELETE;
    kqRc := ws_kevent(FKq, @chg, 1, nil, 0, nil);
    if kqRc >= 0 then
    begin
      if wantR then
          Conn.KqMask := Conn.KqMask or 1
      else
          Conn.KqMask := Conn.KqMask and not LongWord(1);
    end
    else if wantR then
        // Losing this registration means the socket is never read again, so
        // the reason has to be readable instead of turning into a silent stall.
        FErrorText := 'kevent ADD READ failed: ' + MqttSocketErrorText(MqttLastSocketError);
  end;

  if wantW <> haveW then
  begin
    FillPtr(@chg, SizeOf(chg), 0);
    chg.Ident := NativeUInt(Conn.Handle);
    chg.Filter := EVFILT_WRITE;
    if wantW then
    begin
      chg.Flags := EV_ADD or EV_ENABLE;
      chg.UData := Conn;
    end
    else
        chg.Flags := EV_DELETE;
    if ws_kevent(FKq, @chg, 1, nil, 0, nil) >= 0 then
    begin
      if wantW then
          Conn.KqMask := Conn.KqMask or 2
      else
          Conn.KqMask := Conn.KqMask and not LongWord(2);
    end
    else if wantW then
        FErrorText := 'kevent ADD WRITE failed: ' + MqttSocketErrorText(MqttLastSocketError);
  end;
end;

procedure TMqttReactor.ProcessKqConn(const Conn: TMqttNetConn; const Ev: PMqttKqEvent);
var
  soErr, l: Cardinal;
  readable, writable: Boolean;
begin
  readable := Ev^.Filter = EVFILT_READ;
  writable := Ev^.Filter = EVFILT_WRITE;

  if Conn.State = mcsConnecting then
  begin
    if not writable then
        Exit;
    soErr := 0;
    l := SizeOf(soErr);
    ws_getsockopt(Conn.Handle, SOL_SOCKET, SO_ERROR, @soErr, l);
    if soErr <> 0 then
    begin
      DoCloseConn(Conn, True);
      Exit;
    end;
    Conn.State := mcsConnected;
    try
      if Assigned(FOnConnected) then
          FOnConnected(Self, Conn);
    except
      on E: Core_Exception do
      begin
        FErrorText := 'OnConnected handler error: ' + E.Message;
        DoCloseConn(Conn, True);
      end;
    end;
    if Conn.State = mcsClosed then
        Exit;
  end;

  if writable then
  begin
    FlushWrite(Conn);
    if Conn.State = mcsClosed then
        Exit;
  end;

  if readable then
  begin
    // recv returning 0 inside FillRead marks PeerClosed; EV_EOF itself carries
    // no bytes, so the read still has to happen for the flag to be honoured.
    if FillRead(Conn) > 0 then
    begin
      try
        if Assigned(FOnData) then
            FOnData(Self, Conn);
      except
        on E: Core_Exception do
        begin
          FErrorText := 'OnData handler error: ' + E.Message;
          DoCloseConn(Conn, True);
        end;
      end;
    end;
    if Conn.State = mcsClosed then
        Exit;
  end;

  if Conn.WriteQ.Count > 0 then
      FlushWrite(Conn);
  // Flush first, then honour the peer's FIN or a requested close.
  if (Conn.State <> mcsClosed) and (Conn.WriteQ.Count = 0) and Conn.PeerClosed then
      DoCloseConn(Conn, True)
  else if (Conn.WriteQ.Count = 0) and Conn.CloseAfterFlush and (Conn.State = mcsConnected) then
      DoCloseConn(Conn, True);
end;

procedure TMqttReactor.KqLoop;
var
  listenSnap, connSnap: TCore_List;
  i, rc, n, errCode: Integer;
  conn: TMqttNetConn;
  mask: LongWord;
  nowTick: UInt64;
  ts: TTimeSpec;
  ev: PMqttKqEvent;
  drain: array [0 .. 255] of Byte;
begin
  listenSnap := TCore_List.Create;
  connSnap := TCore_List.Create;
  try
    while not FStopping do
    begin
      // A protocol handler raising must cost one iteration, not the whole
      // reactor: a dead loop thread leaves every socket on it unserviced and
      // the caller waiting forever with no error anywhere.
      try
      DrainPendingConns;
      RunJobs;

      FLock.Enter;
      try
        CopyPointerList(listenSnap, FListens);
        CopyPointerList(connSnap, FConns);
      finally
          FLock.Leave;
      end;

      // Same contract as the epoll backend: interest follows connection state,
      // and the kernel is only called when that state actually changed.
      for i := 0 to listenSnap.Count - 1 do
          SetKqInterest(TMqttNetConn(listenSnap[i]), EPOLLIN);
      for i := 0 to connSnap.Count - 1 do
      begin
        conn := TMqttNetConn(connSnap[i]);
        if conn.Doomed then
            Continue;
        if conn.State = mcsConnecting then
            mask := EPOLLOUT
        else if conn.WriteQ.Count > 0 then
            mask := EPOLLIN or EPOLLOUT
        else
            mask := EPOLLIN;
        SetKqInterest(conn, mask);
      end;

      if FKqCap = 0 then
      begin
        FKqCap := 256;
        SetLength(FKqBuf, FKqCap);
      end;
      ts.tv_sec := 0;
      ts.tv_nsec := 20 * 1000 * 1000;
      rc := ws_kevent(FKq, nil, 0, @FKqBuf[0], FKqCap, @ts);
      if rc < 0 then
      begin
        errCode := MqttLastSocketError;
        if errCode <> 4 then   // EINTR: a signal, not an error
        begin
          FErrorText := 'kevent failed: ' + MqttSocketErrorText(errCode);
          TCompute.Sleep(10);
        end;
      end
      else if rc > 0 then
      begin
        FLock.Enter;
        try
          for n := 0 to rc - 1 do
          begin
            ev := @FKqBuf[n];
            if ev^.UData = nil then
            begin
              // Wake pipe: self-pipe trick, the next iteration runs the queues.
              while ws_read(FWakeRd, @drain[0], SizeOf(drain)) > 0 do
                  ;
              Continue;
            end;
            conn := TMqttNetConn(ev^.UData);
            // A handler may close any connection, so a later event of the same
            // batch can point at an already closed one.
            if conn.Doomed or (conn.State = mcsClosed) then
                Continue;
            if conn.IsListener then
            begin
              if (ev^.Filter = EVFILT_READ) and ((ev^.Flags and EV_ERROR) = 0) then
                  AcceptPending(conn);
              Continue;
            end;
            ProcessKqConn(conn, ev);
          end;
        finally
            FLock.Leave;
        end;
        if rc = FKqCap then
        begin
          FKqCap := FKqCap * 2;
          SetLength(FKqBuf, FKqCap);
        end;
      end
      else
      begin
        FLock.Enter;
        try
          for i := 0 to connSnap.Count - 1 do
          begin
            conn := TMqttNetConn(connSnap[i]);
            if conn.Doomed then
                Continue;
            if (conn.State = mcsConnected) and (conn.WriteQ.Count > 0) then
                FlushWrite(conn);
            if (conn.State = mcsConnected) and (conn.WriteQ.Count = 0) and conn.CloseAfterFlush then
                DoCloseConn(conn, True);
          end;
        finally
            FLock.Leave;
        end;
      end;

      nowTick := MqttTickMs;
      if nowTick - FLastTimer >= UInt64(FTimerInterval) then
      begin
        FLastTimer := nowTick;
        TimerTick;
      end;

      FreeGarbage;
      except
        on E: Core_Exception do
        begin
          FErrorText := 'kqueue loop error: ' + E.ClassName + ': ' + E.Message;
          TCompute.Sleep(5);
        end;
      end;
    end;
  finally
    listenSnap.Free;
    connSnap.Free;
  end;
end;
{$ENDIF MQTT_HAVE_KQUEUE}

function TMqttReactor.BackendName: string;
begin
  if (FEpoll >= 0) and (not FUsePoll) then
      Result := 'epoll'
{$IFDEF MQTT_HAVE_KQUEUE}
  else if (FKq >= 0) and (not FUsePoll) then
      Result := 'kqueue'
{$ENDIF MQTT_HAVE_KQUEUE}
  else
      Result := 'poll';
end;

function TMqttReactor.BackendDetail: string;
begin
  if (FEpoll >= 0) and (not FUsePoll) then
      Result := 'epoll_wait, ' + IntToStr(FEpollStride) + ' byte events, payload at offset ' + IntToStr(FEpollPayOff)
{$IFDEF MQTT_HAVE_KQUEUE}
  else if (FKq >= 0) and (not FUsePoll) then
      Result := 'kevent, ' + IntToStr(FKqCap) + ' event buffer, udata carries the connection'
{$ENDIF MQTT_HAVE_KQUEUE}
  else
      Result := 'poll, ' + IntToStr(FConns.Count) + ' connections per call';
end;

{$ENDIF MSWINDOWS}

/// Thread id of the calling thread, as a plain unsigned integer. Delphi and FPC
/// both reach it through the RTL thread object; the cast to NativeUInt keeps the
/// value but gives the unit a type every compiler can compare (see FThreadID).
function MqttCurrentThreadID: NativeUInt;
begin
  Result := NativeUInt(TCore_Thread.CurrentThread.ThreadID);
end;

procedure TMqttReactor.ComputeEntry(Sender: TCompute);
begin
  FThreadID := MqttCurrentThreadID;
  try
    Execute;
  finally
    FRunning := False;
    FThreadID := 0;
  end;
end;

procedure TMqttReactor.Execute;
var
  fds: array of TMqttPollFd;
  listenSnap, connSnap: TCore_List;
  total, i, rc: Integer;
  conn: TMqttNetConn;
  nowTick: UInt64;
begin
  FRunning := True;
  {$IFDEF MSWINDOWS}
  if (FIocp <> 0) and (not FUsePoll) then
  begin
    IocpLoop;
    Exit;
  end;
  {$ELSE}
  // epoll is the default on Linux and Android: poll costs O(n) per call and
  // passes the whole fd table to the kernel, which is what capped the poll
  // backend at a few thousand sockets. Falls back to poll when the kernel
  // refuses (old Android, seccomp filter).
  if (not FUsePoll) and (FEpoll >= 0) then
  begin
    EpollLoop;
    Exit;
  end;
  {$IFDEF MQTT_HAVE_KQUEUE}
  if (not FUsePoll) and (FKq >= 0) then
  begin
    KqLoop;
    Exit;
  end;
  {$ENDIF MQTT_HAVE_KQUEUE}
  {$ENDIF MSWINDOWS}
  listenSnap := TCore_List.Create;
  connSnap := TCore_List.Create;
  SetLength(fds, 256);
  try
    while not FStopping do
    begin
      DrainPendingConns;
      FLock.Enter;
      try
        CopyPointerList(listenSnap, FListens);
        CopyPointerList(connSnap, FConns);
        total := listenSnap.Count + connSnap.Count;
        if total + 8 > Length(fds) then
        begin
          i := Length(fds);
          while i < total + 8 do
              i := i * 2;
          SetLength(fds, i);
        end;
        for i := 0 to listenSnap.Count - 1 do
        begin
          conn := TMqttNetConn(listenSnap[i]);
          fds[i].FD := conn.Handle;
          fds[i].Events := MQTT_POLLIN;
          fds[i].REvents := 0;
        end;
        for i := 0 to connSnap.Count - 1 do
        begin
          conn := TMqttNetConn(connSnap[i]);
          fds[listenSnap.Count + i].FD := conn.Handle;
          fds[listenSnap.Count + i].REvents := 0;
          if conn.State = mcsConnecting then
              fds[listenSnap.Count + i].Events := MQTT_POLLOUT
          else if conn.WriteQ.Count > 0 then
              fds[listenSnap.Count + i].Events := MQTT_POLLIN or MQTT_POLLOUT
          else
              fds[listenSnap.Count + i].Events := MQTT_POLLIN;
        end;
      finally
          FLock.Leave;
      end;

      if total = 0 then
          rc := 0
      else
          rc := MqttSocketPoll(@fds[0], total, 20);

      if rc < 0 then
          TCompute.Sleep(10)
      else if rc > 0 then
      begin
        FLock.Enter;
        try
          // Re-resolve snapshots: handlers may have closed connections.
          for i := 0 to listenSnap.Count - 1 do
          begin
            conn := TMqttNetConn(listenSnap[i]);
            if (conn.State <> mcsClosed) and ((fds[i].REvents and MQTT_POLLIN) <> 0) then
                AcceptPending(conn);
          end;
          ProcessConns(connSnap, @fds[0], listenSnap.Count);
        finally
            FLock.Leave;
        end;
      end
      else
      begin
        FLock.Enter;
        try
          for i := 0 to connSnap.Count - 1 do
          begin
            conn := TMqttNetConn(connSnap[i]);
            if (conn.State = mcsConnected) and (conn.WriteQ.Count > 0) then
                FlushWrite(conn);
            if (conn.State = mcsConnected) and (conn.WriteQ.Count = 0) and conn.CloseAfterFlush then
                DoCloseConn(conn, True);
          end;
        finally
            FLock.Leave;
        end;
      end;

      nowTick := MqttTickMs;
      if nowTick - FLastTimer >= UInt64(FTimerInterval) then
      begin
        FLastTimer := nowTick;
        TimerTick;
      end;

      FreeGarbage;   // snapshots are done with these objects
      // poll has no wake channel, so posted work is picked up once per pass.
      FLock.Enter;
      try
        RunJobs;
      finally
          FLock.Leave;
      end;
    end;
  finally
    listenSnap.Free;
    connSnap.Free;
  end;
end;

procedure TMqttReactor.Start;
{$IFDEF MQTT_HAVE_KQUEUE}
var
  kqPipe: array [0 .. 1] of Integer;
  kqChg: TMqttKqEvent;
  kqRc: Integer;
{$ENDIF MQTT_HAVE_KQUEUE}
begin
  FLock.Enter;
  try
    if FRunning then
        Exit;
    FRunning := True;
  finally
      FLock.Leave;
  end;
  {$IFDEF MSWINDOWS}
  if not FUsePoll then
  begin
    if FIocp = 0 then
        FIocp := kernel_CreateIoCompletionPort(NativeUInt(-1), 0, 0, 1);
    if FIocp = 0 then
    begin
      FErrorText := 'CreateIoCompletionPort failed: ' + MqttSocketErrorText(MqttLastSocketError);
      FUsePoll := True;   // degrade to WSAPoll instead of refusing to run
    end
    else
    begin
      // The accept path is its own Z task: it only waits on the listeners and
      // never touches protocol state, so it must not share the loop thread.
      FAcceptDone := 0;
      FAcceptThread := TMqttAcceptThread.Create(Self);
      TCompute.RunM(nil, TCore_Object(FAcceptThread), TMqttAcceptThread(FAcceptThread).RunTask, nil);
    end;
  end;
  {$ELSE}
  // Open epoll before the thread starts so BackendName and ErrorText are
  // meaningful to the caller right after Start, not in some later iteration.
  if not FUsePoll then
  begin
    BeginEpoll;
    // The wake channel exists so another thread can hand work over without
    // waiting up to a full poll timeout: eventfd readable => break epoll_wait.
    if (FEpoll >= 0) and (FWakeFd < 0) then
    begin
      FWakeFd := ws_eventfd(0, 0);
      if FWakeFd >= 0 then
      begin
        SetEpollPayload(@FEpollWakeEv[0], EPOLLIN, nil);
        if ws_epoll_ctl(FEpoll, EPOLL_CTL_ADD, FWakeFd, @FEpollWakeEv[0]) <> 0 then
        begin
          ws_close(FWakeFd);
          FWakeFd := -1;
        end;
      end;
    end;
  end;
  {$IFDEF MQTT_HAVE_KQUEUE}
  // BSD has no epoll. Try kqueue next; the wake channel is a self pipe, which
  // those kernels do have, instead of eventfd.
  if (not FUsePoll) and (FEpoll < 0) then
  begin
    if BeginKqueue then
    begin
      if FWakeFd < 0 then
      begin
        kqPipe[0] := -1;
        kqPipe[1] := -1;
        if ws_pipe(@kqPipe[0]) = 0 then
        begin
          FWakeRd := kqPipe[0];
          FWakeFd := kqPipe[1];
          SockSetNonBlocking(FWakeRd);
          SockSetNonBlocking(FWakeFd);
          FillPtr(@kqChg, SizeOf(kqChg), 0);
          kqChg.Ident := NativeUInt(FWakeRd);
          kqChg.Filter := EVFILT_READ;
          kqChg.Flags := EV_ADD or EV_ENABLE;
          kqChg.UData := nil;
          kqRc := ws_kevent(FKq, @kqChg, 1, nil, 0, nil);
          if kqRc < 0 then
          begin
            ws_close(FWakeRd);
            ws_close(FWakeFd);
            FWakeRd := -1;
            FWakeFd := -1;
          end;
        end;
      end;
    end;
  end;
  {$ENDIF MQTT_HAVE_KQUEUE}
  {$ENDIF MSWINDOWS}
  // Handing the loop to the Z thread pool replaces TThread.Start. The pool
  // thread may pick the task up later, so nothing below may assume the loop
  // has already produced an event. The IsRuning/IsExit overload is what makes
  // the delay observable: it raises FInFlight before the dispatch is queued and
  // clears it only after ComputeEntry has returned, so Stop can wait for a task
  // that has not started yet.
  FInFlight := False;
  FExitFlag := False;
  TCompute.RunM(nil, Self, ComputeEntry, nil, @FInFlight, @FExitFlag);
end;

procedure TMqttReactor.Stop;
var
  i: Integer;
  waitStart: UInt64;
  {$IFDEF MSWINDOWS}
  bytesD: LongWord;
  keyD: NativeUInt;
  ovD: Pointer;
  {$ENDIF MSWINDOWS}
begin
  // FInFlight covers the window between RunM and the pool entering the task;
  // FRunning/FThreadID cover the window between entering and leaving it. All
  // three must be quiet before anything below (and the destructor after it)
  // touches the object.
  if not (FRunning or FInFlight or (FThreadID <> 0)) then
      Exit;
  FStopping := True;
  {$IFDEF MSWINDOWS}
  if FIocp <> 0 then
      kernel_PostQueuedCompletionStatus(FIocp, 0, MQTT_IOCP_KEY_WAKE, nil);
  {$ENDIF MSWINDOWS}
  // A TCompute task has no WaitFor. Wait on the flags, bounded, and report a
  // loop that refuses to leave instead of blocking forever. A caller already
  // inside the loop thread (a job handler closing the reactor) must not wait on
  // itself.
  if MqttCurrentThreadID <> FThreadID then
  begin
    waitStart := MqttTickMs;
    // Wait for the task to leave ComputeEntry, not just to drop FRunning: the
    // entry point still writes FThreadID after clearing the flag, and a reactor
    // freed in that window corrupts the heap (it showed up as EInvalidPointer
    // inside an unrelated client destructor). FInFlight is the pre-start half of
    // the same wait: a task that has not been picked up yet still runs later.
    while (FInFlight or FRunning or (FThreadID <> 0)) and
          (MqttTickMs - waitStart < MQTT_NET_STOP_TIMEOUT_MS) do
        TCompute.Sleep(1);
    if FInFlight or FRunning or (FThreadID <> 0) then
        FErrorText := 'reactor stop timed out after ' + IntToStr(MQTT_NET_STOP_TIMEOUT_MS) + ' ms';
  end;
  {$IFDEF MSWINDOWS}
  if FAcceptThread <> nil then
  begin
    waitStart := MqttTickMs;
    while (FAcceptDone = 0) and (MqttTickMs - waitStart < MQTT_NET_STOP_TIMEOUT_MS) do
        TCompute.Sleep(1);
    FAcceptThread.Free;
    FAcceptThread := nil;
    FAcceptDone := 1;
  end;
  {$ENDIF MSWINDOWS}
  FLock.Enter;
  try
    // UntrackConn swaps the tail into the freed slot, so walk from the tail and
    // re-read the count each round instead of using a descending index.
    while FConns.Count > 0 do
        DoCloseConn(TMqttNetConn(FConns[FConns.Count - 1]), False);
    for i := FListens.Count - 1 downto 0 do
        DoCloseConn(TMqttNetConn(FListens[i]), False);
  finally
      FLock.Leave;
  end;
  FreeGarbage;  // nothing is dispatching any more
  {$IFNDEF MSWINDOWS}
  if FEpoll >= 0 then
  begin
    ws_close(FEpoll);
    FEpoll := -1;
  end;
  {$IFDEF MQTT_HAVE_KQUEUE}
  if FKq >= 0 then
  begin
    ws_close(FKq);
    FKq := -1;
  end;
  {$ENDIF MQTT_HAVE_KQUEUE}
  {$ENDIF MSWINDOWS}
  {$IFDEF MSWINDOWS}
  if FIocp <> 0 then
  begin
    // Drain completions for the sockets just closed before dropping the port.
    while kernel_GetQueuedCompletionStatus(FIocp, bytesD, keyD, ovD, 0) do
      ;
    kernel_CloseHandle(FIocp);
    FIocp := 0;
  end;
  {$ENDIF MSWINDOWS}
end;

function TMqttReactor.ConnectionCount: Integer;
begin
  FLock.Enter;
  try
    Result := FConns.Count;
  finally
      FLock.Leave;
  end;
end;

function TMqttReactor.ListenerCount: Integer;
begin
  FLock.Enter;
  try
    Result := FListens.Count;
  finally
      FLock.Leave;
  end;
end;

initialization
  NetLock := TCritical.Create;

finalization
  MqttNetDone;
  NetLock.Free;

end.
