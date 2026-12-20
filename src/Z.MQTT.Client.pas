{
  Z.MQTT.Client - MQTT 3.1.1 / 5.0 client built on Z.MQTT.Net.

  Design notes:
    * One reactor per client keeps ordering and shutdown simple. Applications
      that need many connections should use the broker/harness primitives
      rather than thousands of client objects (see t05_scale).
    * QoS 1/2 outbound state lives in TMqttSession; inbound QoS 2 messages are
      held until PUBREL so delivery is exactly once to the application.
    * Reconnect is opt in: the client retries with a fixed delay while the
      user did not call Disconnect explicitly.
}

unit Z.MQTT.Client;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  SysUtils,
  Z.Core, Z.ListEngine, Z.MQTT.Types, Z.MQTT.Buffer, Z.MQTT.Packet, Z.MQTT.Topic, Z.MQTT.Session,
  Z.MQTT.Net;

type
  TMqttClientState = (mccIdle, mccConnecting, mccConnected, mccDisconnected);

  TMqttClientNotify = procedure(Sender: TCore_Object) of object;
  TMqttClientMessageEvent = procedure(Sender: TCore_Object; const Topic: string;
    const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean) of object;
  TMqttClientSubAckEvent = procedure(Sender: TCore_Object; const PacketID: Word;
    const Codes: TBytes) of object;
  TMqttClientPubAckEvent = procedure(Sender: TCore_Object; const PacketID: Word) of object;
  TMqttClientErrorEvent = procedure(Sender: TCore_Object; const Text: string) of object;

  TMqttClient = class(TCore_Object_Intermediate)
  private
    FReactor: TMqttReactor;
    FConn: TMqttNetConn;
    FSession: TMqttSession;
    FState: TMqttClientState;
    FOptions: TMqttConnectOptions;
    FHost: string;
    FPort: Word;
    FAutoReconnect: Boolean;
    FReconnectDelay: Integer;
    FNextReconnect: UInt64;
    FManualClose: Boolean;
    FLastSend: UInt64;
    FPingOutstanding: Boolean;
    FSubAckWaiters: TListPascalString; // packet id -> nothing, kept for diagnostics
    // Guards everything both threads touch on the client: FSubscriptions (the
    // skeleton of subscription state, replayed by the loop thread on CONNACK and
    // extended by Subscribe from the caller's thread) and FLastError. Without it
    // a SetLength of the subscription array on one thread reallocates while the
    // other iterates it, and the resulting heap damage surfaces later as
    // EInvalidPointer inside an unrelated Free.
    FSubLock: TCritical;
    FSubscriptions: TMqttSubscriptionArray; // restored after a reconnect
    FResubscribeOnReconnect: Boolean;
    FOnConnected: TMqttClientNotify;
    FOnDisconnected: TMqttClientNotify;
    FOnMessage: TMqttClientMessageEvent;
    FOnSubAck: TMqttClientSubAckEvent;
    FOnPubAck: TMqttClientPubAckEvent;
    FOnLog: TMqttLogEvent;
    FOnError: TMqttClientErrorEvent;
    FLogLevel: TMqttLogLevel;
    FLastError: string;
    FPacketsIn: Int64;
    FPacketsOut: Int64;
    // Subscriber-side mirror of TMqttBroker.PublishesDelivered: how many PUBLISH
    // frames reached the application layer and how many payload bytes they held.
    FPublishesIn: Int64;
    FPublishBytesIn: Int64;
    function GetBytesIn: Int64;
    function GetLastError: string;
    procedure Log(const Level: TMqttLogLevel; const Text: string);
    procedure Fail(const Text: string);
    procedure ReactorConnected(Sender: TCore_Object; Conn: TMqttNetConn);
    procedure ReactorDisconnected(Sender: TCore_Object; Conn: TMqttNetConn);
    procedure ReactorData(Sender: TCore_Object; Conn: TMqttNetConn);
    procedure ReactorTimer(Sender: TCore_Object; NowTick: UInt64);
    procedure HandleFrame(const Data: PByte; const Len: Integer);
    procedure HandleConnAck(const Pkt: TMqttPacket);
    procedure HandlePublish(const Pkt: TMqttPacket);
    procedure HandlePubAck(const Pkt: TMqttPacket);
    procedure HandlePubRec(const Pkt: TMqttPacket);
    procedure HandlePubRel(const Pkt: TMqttPacket);
    procedure HandlePubComp(const Pkt: TMqttPacket);
    procedure HandleSubAck(const Pkt: TMqttPacket);
    procedure HandleUnsubAck(const Pkt: TMqttPacket);
    procedure SendConnect;
    procedure SendPacket(const Pkt: TMqttPacket);
    procedure DispatchMessage(const Pkt: TMqttPacket);
    function GetConnected: Boolean;
    procedure DoConnect;
    procedure TrackSubscription(const Sub: TMqttSubscription);
    procedure UntrackSubscription(const Filter: TMqttText);
    procedure SendSimpleClientAck(const PType: TMqttPacketType; const ID: Word; const Code: Byte);
    function CloneMessage(const Pkt: TMqttPacket): TMqttMessage;
  public
    constructor Create;
    destructor Destroy; override;

    /// Starts an asynchronous connect; OnConnected fires after CONNACK.
    function Connect(const Host: string; const Port: Word): Boolean;
    /// Sends DISCONNECT and stops the reactor.
    procedure Disconnect;
    /// Closes the socket without DISCONNECT (tests and failure paths).
    procedure AbortConnection;

    /// Publishes a payload. Returns the packet id (0 for QoS 0).
    function Publish(const Topic: string; const Payload: TBytes;
      const QoS: TMqttQoS; const Retain: Boolean): Word; overload;
    function PublishText(const Topic, Text: string; const QoS: TMqttQoS;
      const Retain: Boolean): Word;

    function Subscribe(const Filter: string; const QoS: TMqttQoS): Word;
    procedure SubscribeMany(const Subs: TMqttSubscriptionArray);
    function Unsubscribe(const Filter: string): Word;

    property Options: TMqttConnectOptions read FOptions;
    property State: TMqttClientState read FState;
    property Session: TMqttSession read FSession;
    property Connected: Boolean read GetConnected;
    property AutoReconnect: Boolean read FAutoReconnect write FAutoReconnect;
    property ReconnectDelay: Integer read FReconnectDelay write FReconnectDelay;
    /// Replays every live subscription once CONNACK arrives, which also covers
    /// the reconnect path. Enabled by default, since a client that loses its
    /// subscriptions on a transient drop is rarely what the caller wants.
    property ResubscribeOnReconnect: Boolean read FResubscribeOnReconnect
      write FResubscribeOnReconnect;
    property LastError: string read GetLastError;
    property PacketsIn: Int64 read FPacketsIn;
    property PacketsOut: Int64 read FPacketsOut;
    property PublishesIn: Int64 read FPublishesIn;
    // Raw socket-level bytes, for telling wire loss apart from parser loss.
    property BytesIn: Int64 read GetBytesIn;
    property PublishBytesIn: Int64 read FPublishBytesIn;
    property LogLevel: TMqttLogLevel read FLogLevel write FLogLevel;

    property OnConnected: TMqttClientNotify read FOnConnected write FOnConnected;
    property OnDisconnected: TMqttClientNotify read FOnDisconnected write FOnDisconnected;
    property OnMessage: TMqttClientMessageEvent read FOnMessage write FOnMessage;
    property OnSubAck: TMqttClientSubAckEvent read FOnSubAck write FOnSubAck;
    property OnPubAck: TMqttClientPubAckEvent read FOnPubAck write FOnPubAck;
    property OnLog: TMqttLogEvent read FOnLog write FOnLog;
    property OnError: TMqttClientErrorEvent read FOnError write FOnError;

  end;

implementation

// A Delphi-only "external 'Z.MQTT.Net'" stub used to live here. It was never
// called, and FPC turns a unit-name external target into a link request for
// libZ.MQTT.Net, which has no meaning on Linux/FreeBSD. Removed so both
// compilers see the same code.

constructor TMqttClient.Create;
begin
  inherited Create;
  FOptions := TMqttConnectOptions.Create;
  FOptions.SetDefaults;
  FOptions.Version := mvMqtt5;
  FOptions.ClientID := MqttNewClientID;
  FSession := TMqttSession.Create(FOptions.ClientID, FOptions.Version);
  FState := mccIdle;
  FReactor := TMqttReactor.Create;
  FReactor.OnConnected := ReactorConnected;
  FReactor.OnDisconnected := ReactorDisconnected;
  FReactor.OnData := ReactorData;
  FReactor.OnTimer := ReactorTimer;
  FSubAckWaiters := TListPascalString.Create;
  FSubLock := TCritical.Create;
  FSubscriptions := nil;
  FResubscribeOnReconnect := True;
  FAutoReconnect := False;
  FReconnectDelay := 2000;
  FNextReconnect := 0;
  FManualClose := False;
  FLogLevel := mllInfo;
  FPacketsIn := 0;
  FPacketsOut := 0;
end;

destructor TMqttClient.Destroy;
begin
  FManualClose := True;
  if FReactor <> nil then
      FReactor.Stop;
  FReactor.Free;
  FSession.Free;
  FOptions.Free;
  FSubAckWaiters.Free;
  FSubLock.Free;
  inherited Destroy;
end;

procedure TMqttClient.Log(const Level: TMqttLogLevel; const Text: string);
var
  Handler: TMqttLogEvent;
begin
  Handler := FOnLog;
  if (not Assigned(Handler)) or (Level < FLogLevel) then
      Exit;
  try
    Handler(Level, Text);
  except
  end;
end;

procedure TMqttClient.Fail(const Text: string);
var
  Handler: TMqttClientErrorEvent;
begin
  // Fail is reached from the reactor thread (protocol errors) and from the
  // caller's thread (usage errors). Two unsynchronised assignments of the same
  // refcounted string can drop a block that the other thread still holds.
  FSubLock.Enter;
  try
    FLastError := Text;
  finally
    FSubLock.Leave;
  end;
  Log(mllError, Text);
  Handler := FOnError;
  if Assigned(Handler) then
  begin
    try
      Handler(Self, Text);
    except
    end;
  end;
end;

function TMqttClient.GetConnected: Boolean;
begin
  Result := FState = mccConnected;
end;

function TMqttClient.Connect(const Host: string; const Port: Word): Boolean;
var
  err: string;
  conn: TMqttNetConn;
begin
  Result := False;
  // Misuse guards: every one of these would otherwise leak a socket or put
  // the state machine somewhere the caller cannot recover from.
  if FConn <> nil then
  begin
    Fail('connect ignored: already connected or connecting');
    Exit;
  end;
  if Host = '' then
  begin
    Fail('connect failed: empty host');
    Exit;
  end;
  if Port = 0 then
  begin
    Fail('connect failed: port 0 cannot be a server port');
    Exit;
  end;
  if (FOptions.ClientID = '') and (not FOptions.CleanStart) then
  begin
    Fail('connect failed: empty ClientID requires CleanStart=True');
    Exit;
  end;
  FHost := Host;
  FPort := Port;
  FManualClose := False;
  if not FReactor.Running then
      FReactor.Start;
  if not FReactor.Connect(Host, Port, conn, err) then
  begin
    Fail('connect failed: ' + err);
    Exit;
  end;
  FConn := conn;
  FState := mccConnecting;
  Result := True;
end;

procedure TMqttClient.DoConnect;
begin
  FState := mccConnecting;
  FSession.Version := FOptions.Version;
  FSession.CleanStart := FOptions.CleanStart;
  FSession.KeepAlive := FOptions.KeepAlive;
  SendConnect;
end;

procedure TMqttClient.Disconnect;
var
  Pkt: TMqttPacket;
begin
  FManualClose := True;
  if (FConn <> nil) and (FState = mccConnected) then
  begin
    Pkt := TMqttPacket.Create(mptDisconnect);
    try
      if FOptions.Version = mvMqtt5 then
          Pkt.ReasonCode := MQTT_RC_SUCCESS;
      SendPacket(Pkt);
    finally
        Pkt.Free;
    end;
    FState := mccDisconnected;
    FReactor.CloseConn(FConn);
  end
  else if FConn <> nil then
      FReactor.AbortConn(FConn);
  FState := mccDisconnected;
end;

procedure TMqttClient.AbortConnection;
begin
  FManualClose := True;
  if FConn <> nil then
      FReactor.AbortConn(FConn);
  FState := mccDisconnected;
end;

function TMqttClient.Publish(const Topic: string; const Payload: TBytes;
  const QoS: TMqttQoS; const Retain: Boolean): Word;
var
  Pkt: TMqttPacket;
  msg: TMqttMessage;
  T: TMqttText;
begin
  Result := 0;
  if (FConn = nil) or (FState <> mccConnected) then
  begin
    Fail('publish while not connected: ' + Topic);
    Exit;
  end;
  if Ord(QoS) > Ord(mqExactlyOnce) then
  begin
    Fail(Format('publish rejected: QoS %d is not 0..2 (topic %s)',
      [Ord(QoS), Topic]));
    Exit;
  end;
  // One representation inside the library: UTF-8 tagged as UTF-8. On FPC a
  // caller string with the system code page is re-encoded here, so the topic
  // that is validated, stored in the outbound record and written to the wire is
  // the same byte sequence on every compiler.
  T := MqttUtf8Canonical(Topic);
  if not MqttValidateTopicName(T) then
  begin
    Fail('publish rejected: invalid topic name (empty or contains wildcard): ' +
      T);
    Exit;
  end;
  if Length(Payload) > MQTT_MAX_REMAINING_LENGTH - 64 then
  begin
    Fail(Format('publish rejected: payload %d bytes exceeds protocol limit',
      [Length(Payload)]));
    Exit;
  end;
  Pkt := TMqttPacket.Create(mptPublish);
  try
    Pkt.Topic := T;
    Pkt.Payload := Payload;
    Pkt.QoS := QoS;
    Pkt.Retain := Retain;
    if QoS > mqAtMostOnce then
    begin
      // Packet id allocation and the outbound record are session state that the
      // loop thread also mutates (PUBACK removes the record, PUBREC moves it).
      // Both sides take FSubLock; the send below stays outside it so the lock
      // order is never FSubLock -> reactor lock.
      FSubLock.Enter;
      try
        Result := FSession.AllocatePacketID;
        if Result = 0 then
        begin
          Fail('packet id pool exhausted');
          Exit;
        end;
        Pkt.PacketID := Result;
        msg := TMqttMessage.Create;
        msg.Topic := T;
        msg.Payload := Payload;
        msg.QoS := QoS;
        msg.Retain := Retain;
        FSession.AddOutbound(Result, msg);
      finally
        FSubLock.Leave;
      end;
    end;
    SendPacket(Pkt);
  finally
      Pkt.Free;
  end;
end;

function TMqttClient.PublishText(const Topic, Text: string; const QoS: TMqttQoS;
  const Retain: Boolean): Word;
var
  m: TMqttMessage;
begin
  m := TMqttMessage.Create;
  try
    m.SetPayloadText(Text);
    Result := Publish(Topic, m.Payload, QoS, Retain);
  finally
      m.Free;
  end;
end;

procedure TMqttClient.TrackSubscription(const Sub: TMqttSubscription);
var
  i: Integer;
begin
  FSubLock.Enter;
  try
    for i := 0 to High(FSubscriptions) do
        if FSubscriptions[i].Filter = Sub.Filter then
        begin
          // Same filter subscribed again: only the granted QoS can differ.
          FSubscriptions[i] := Sub;
          Exit;
        end;
    SetLength(FSubscriptions, Length(FSubscriptions) + 1);
    FSubscriptions[High(FSubscriptions)] := Sub;
  finally
    FSubLock.Leave;
  end;
  Log(mllDebug, Format('tracked subscription %s (total %d)',
    [MqttNativeText(Sub.Filter), Length(FSubscriptions)]));
end;

procedure TMqttClient.UntrackSubscription(const Filter: TMqttText);
var
  i: Integer;
begin
  FSubLock.Enter;
  try
    for i := 0 to High(FSubscriptions) do
        if FSubscriptions[i].Filter = Filter then
        begin
          FSubscriptions[i] := FSubscriptions[High(FSubscriptions)];
          SetLength(FSubscriptions, Length(FSubscriptions) - 1);
          Exit;
        end;
  finally
    FSubLock.Leave;
  end;
end;

function TMqttClient.Subscribe(const Filter: string; const QoS: TMqttQoS): Word;
var
  Pkt: TMqttPacket;
  sub: TMqttSubscription;
  F: TMqttText;
begin
  Result := 0;
  if (FConn = nil) or (FState <> mccConnected) then
  begin
    Fail('subscribe while not connected: ' + Filter);
    Exit;
  end;
  F := MqttUtf8Canonical(Filter);
  if not MqttValidateTopicFilter(F) then
  begin
    Fail('subscribe rejected: invalid topic filter: ' + F);
    Exit;
  end;
  if Ord(QoS) > Ord(mqExactlyOnce) then
  begin
    Fail(Format('subscribe rejected: QoS %d is not 0..2 (filter %s)',
      [Ord(QoS), MqttNativeText(F)]));
    Exit;
  end;
  FSubLock.Enter;
  try
    Result := FSession.AllocatePacketID;
  finally
    FSubLock.Leave;
  end;
  if Result = 0 then
  begin
    Fail('packet id pool exhausted');
    Exit;
  end;
  Pkt := TMqttPacket.Create(mptSubscribe);
  try
    Pkt.PacketID := Result;
    sub.Filter := F;
    sub.QoS := QoS;
    sub.NoLocal := False;
    sub.RetainAsPublished := False;
    sub.RetainHandling := rhSendAtSubscribe;
    sub.SubscriptionID := 0;
    SetLength(Pkt.Subscriptions, 1);
    Pkt.Subscriptions[0] := sub;
    SendPacket(Pkt);
    TrackSubscription(sub);
  finally
      Pkt.Free;
  end;
end;

procedure TMqttClient.SubscribeMany(const Subs: TMqttSubscriptionArray);
var
  Pkt: TMqttPacket;
  id: Word;
  i: Integer;
  L: TMqttSubscriptionArray;
begin
  if (FConn = nil) or (FState <> mccConnected) then
  begin
    Fail('subscribe while not connected');
    Exit;
  end;
  if Length(Subs) = 0 then
  begin
    Fail('subscribe rejected: empty subscription list');
    Exit;
  end;
  // Canonicalise once: the filter that is validated, written to the wire and
  // remembered for resubscribe must be the same UTF-8 sequence.
  SetLength(L, Length(Subs));
  for i := 0 to High(Subs) do
  begin
    L[i] := Subs[i];
    L[i].Filter := MqttUtf8Canonical(Subs[i].Filter);
  end;
  // Validate the whole batch first so a typo cannot leave half of it live.
  for i := 0 to High(L) do
  begin
    if not MqttValidateTopicFilter(L[i].Filter) then
    begin
      Fail('subscribe rejected: invalid topic filter: ' + L[i].Filter);
      Exit;
    end;
    if Ord(L[i].QoS) > Ord(mqExactlyOnce) then
    begin
      Fail(Format('subscribe rejected: QoS %d is not 0..2 (filter %s)',
        [Ord(L[i].QoS), MqttNativeText(L[i].Filter)]));
      Exit;
    end;
  end;
  FSubLock.Enter;
  try
    id := FSession.AllocatePacketID;
  finally
    FSubLock.Leave;
  end;
  if id = 0 then
      Exit;
  Pkt := TMqttPacket.Create(mptSubscribe);
  try
    Pkt.PacketID := id;
    Pkt.Subscriptions := L;
    SendPacket(Pkt);
    for i := 0 to High(L) do
        TrackSubscription(L[i]);
  finally
      Pkt.Free;
  end;
end;

function TMqttClient.Unsubscribe(const Filter: string): Word;
var
  Pkt: TMqttPacket;
  sub: TMqttSubscription;
  F: TMqttText;
begin
  Result := 0;
  if (FConn = nil) or (FState <> mccConnected) then
  begin
    Fail('unsubscribe while not connected: ' + Filter);
    Exit;
  end;
  F := MqttUtf8Canonical(Filter);
  if not MqttValidateTopicFilter(F) then
  begin
    Fail('unsubscribe rejected: invalid topic filter: ' + F);
    Exit;
  end;
  FSubLock.Enter;
  try
    Result := FSession.AllocatePacketID;
  finally
    FSubLock.Leave;
  end;
  if Result = 0 then
      Exit;
  Pkt := TMqttPacket.Create(mptUnsubscribe);
  try
    Pkt.PacketID := Result;
    sub.Filter := F;
    SetLength(Pkt.Subscriptions, 1);
    Pkt.Subscriptions[0] := sub;
    SendPacket(Pkt);
    UntrackSubscription(F);
  finally
      Pkt.Free;
  end;
end;

procedure TMqttClient.SendPacket(const Pkt: TMqttPacket);
var
  data: TBytes;
begin
  if FConn = nil then
      Exit;
  try
    data := Pkt.Encode(FOptions.Version);
  except
    on E: Core_Exception do
    begin
      // Encoding failures are caller errors (oversized field, bad UTF-8...).
      // Report them through OnError instead of throwing into a random thread.
      Fail('encode failed (' + MqttPacketTypeName(Pkt.PacketType) + '): ' +
        E.Message);
      Exit;
    end;
  end;
  if Length(data) = 0 then
      Exit;
  if FReactor.Send(FConn, @data[0], Length(data)) then
  begin
    Inc(FPacketsOut);
    FLastSend := MqttTickMs;
  end
  else
      Fail('send failed: ' + MqttPacketTypeName(Pkt.PacketType));
end;

procedure TMqttClient.SendSimpleClientAck(const PType: TMqttPacketType; const ID: Word; const Code: Byte);
var
  Pkt: TMqttPacket;
begin
  Pkt := TMqttPacket.Create(PType);
  try
    Pkt.PacketID := ID;
    if FOptions.Version = mvMqtt5 then
        Pkt.ReasonCode := Code;
    SendPacket(Pkt);
  finally
      Pkt.Free;
  end;
end;

function TMqttClient.CloneMessage(const Pkt: TMqttPacket): TMqttMessage;
begin
  Result := TMqttMessage.Create;
  Result.Topic := Pkt.Topic;
  Result.Payload := Copy(Pkt.Payload);
  Result.QoS := Pkt.QoS;
  Result.Retain := Pkt.Retain;
  Result.Dup := Pkt.Dup;
end;

procedure TMqttClient.SendConnect;
var
  Pkt: TMqttPacket;
  pf: Byte;
  props: TMqttPropertyArray;
begin
  Pkt := TMqttPacket.Create(mptConnect);
  try
    // Name and level come from one place so a 3.1 CONNECT cannot be sent with
    // the 3.1.1 name by accident (the broker would reject it as malformed).
    Pkt.ProtocolName := MqttVersionProtocolName(FOptions.Version);
    Pkt.ProtocolLevel := MqttVersionLevel(FOptions.Version);
    pf := 0;
    if FOptions.CleanStart then
        pf := pf or $02;
    if FOptions.Will.Topic <> '' then
    begin
      pf := pf or $04;
      if FOptions.Will.Retain then
          pf := pf or $20;
      pf := pf or (Byte(Ord(FOptions.Will.QoS) and 3) shl 3);
    end;
    if FOptions.UserName <> '' then
        pf := pf or $80;
    if FOptions.Password <> '' then
        pf := pf or $40;
    Pkt.ConnectFlags := pf;
    Pkt.CleanStart := FOptions.CleanStart;
    Pkt.KeepAlive := FOptions.KeepAlive;
    Pkt.ClientID := FOptions.ClientID;
    if FOptions.Will.Topic <> '' then
    begin
      Pkt.WillTopic := FOptions.Will.Topic;
      Pkt.WillPayload := FOptions.Will.Payload;
      Pkt.WillQoS := FOptions.Will.QoS;
      Pkt.WillRetain := FOptions.Will.Retain;
    end;
    Pkt.UserName := FOptions.UserName;
    Pkt.Password := FOptions.Password;
    if FOptions.Version = mvMqtt5 then
    begin
      SetLength(props, 0);
      if FOptions.SessionExpiryInterval > 0 then
      begin
        SetLength(props, Length(props) + 1);
        props[High(props)].ID := MQTT_PROP_SESSION_EXPIRY_INTERVAL;
        props[High(props)].Num := FOptions.SessionExpiryInterval;
      end;
      if FOptions.ReceiveMaximum > 0 then
      begin
        SetLength(props, Length(props) + 1);
        props[High(props)].ID := MQTT_PROP_RECEIVE_MAXIMUM;
        props[High(props)].Num := FOptions.ReceiveMaximum;
      end;
      Pkt.Props := props;
    end;
    SendPacket(Pkt);
  finally
      Pkt.Free;
  end;
end;

procedure TMqttClient.ReactorConnected(Sender: TCore_Object; Conn: TMqttNetConn);
begin
  if Conn.IsListener then
      Exit;
  FConn := Conn;
  DoConnect;
end;

procedure TMqttClient.ReactorDisconnected(Sender: TCore_Object; Conn: TMqttNetConn);
var
  Handler: TMqttClientNotify;
begin
  if Conn.IsListener then
      Exit;
  if FConn = Conn then
      FConn := nil;
  FState := mccDisconnected;
  Handler := FOnDisconnected;
  if Assigned(Handler) then
  begin
    try
      Handler(Self);
    except
      on E: Core_Exception do
          Fail('OnDisconnected handler error: ' + E.Message);
    end;
  end;
  if FAutoReconnect and (not FManualClose) then
      FNextReconnect := MqttTickMs + UInt64(FReconnectDelay);
end;

function TMqttClient.GetLastError: string;
begin
  FSubLock.Enter;
  try
    Result := FLastError;
  finally
    FSubLock.Leave;
  end;
end;

function TMqttClient.GetBytesIn: Int64;
begin
  if FConn = nil then
      Result := 0
  else
      Result := FConn.BytesIn;
end;

procedure TMqttClient.ReactorData(Sender: TCore_Object; Conn: TMqttNetConn);
var
  avail, total, got, take, n: Integer;
  malformed: Boolean;
  p: PByte;
  data: TBytes;
begin
  if Conn <> FConn then
      Exit;
  while FConn <> nil do
  begin
    avail := Conn.ReadQ.Count;
    if avail <= 0 then
        Break;
    p := Conn.ReadQ.Peek(n);
    // A ring wrap splits the queued stream into two runs. Peek would then hand
    // MqttPeekFrame only the first run, which reports "needs more bytes" even
    // though the rest is already buffered, stalling the parser until new data
    // arrives - and with TCP no new data may ever arrive. Linearise first.
    if n < avail then
    begin
      Conn.ReadQ.Compact;
      p := Conn.ReadQ.Peek(n);
    end;
    if not MqttPeekFrame(p, n, 0, total, malformed) then
    begin
      if malformed then
      begin
        Fail('malformed packet from broker');
        AbortConnection;
      end;
      Break;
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
        Break;
    HandleFrame(@data[0], total);
  end;
end;

procedure TMqttClient.ReactorTimer(Sender: TCore_Object; NowTick: UInt64);
var
  Pkt: TMqttPacket;
begin
  if (FState = mccDisconnected) and FAutoReconnect and (not FManualClose) and
    (FNextReconnect > 0) and (NowTick >= FNextReconnect) then
  begin
    FNextReconnect := 0;
    Log(mllInfo, Format('reconnecting to %s:%d', [FHost, FPort]));
    Connect(FHost, FPort);
    Exit;
  end;

  if FState <> mccConnected then
      Exit;
  if FSession.KeepAlive = 0 then
      Exit;
  if FPingOutstanding then
  begin
    // No PINGRESP within a full keepalive period: the link is dead.
    if (NowTick - FLastSend) > UInt64(FSession.KeepAlive) * 1000 then
    begin
      Fail('PINGRESP timeout');
      AbortConnection;
    end;
    Exit;
  end;
  if (NowTick - FLastSend) >= UInt64(FSession.KeepAlive) * 500 then
  begin
    Pkt := TMqttPacket.Create(mptPingReq);
    try
      SendPacket(Pkt);
      FPingOutstanding := True;
    finally
        Pkt.Free;
    end;
  end;
end;

procedure TMqttClient.HandleFrame(const Data: PByte; const Len: Integer);
var
  Pkt: TMqttPacket;
begin
  Pkt := MqttDecodePacket(Data, Len, FOptions.Version, 0);
  try
    Inc(FPacketsIn);
    case Pkt.PacketType of
      mptConnAck: HandleConnAck(Pkt);
      mptPublish: HandlePublish(Pkt);
      mptPubAck: HandlePubAck(Pkt);
      mptPubRec: HandlePubRec(Pkt);
      mptPubRel: HandlePubRel(Pkt);
      mptPubComp: HandlePubComp(Pkt);
      mptSubAck: HandleSubAck(Pkt);
      mptUnsubAck: HandleUnsubAck(Pkt);
      mptPingResp: FPingOutstanding := False;
      mptDisconnect:
        begin
          Log(mllWarning, Format('broker DISCONNECT reason 0x%.2x', [Pkt.ReasonCode]));
          AbortConnection;
        end;
    end;
  finally
      Pkt.Free;
  end;
end;

procedure TMqttClient.HandleConnAck(const Pkt: TMqttPacket);
var
  Handler: TMqttClientNotify;
  Replay: TMqttSubscriptionArray;
begin
  if Pkt.ReasonCode <> MQTT_RC_SUCCESS then
  begin
    Fail(Format('connection refused: %s (0x%.2x)',
      [MqttReasonName(Pkt.ReasonCode), Pkt.ReasonCode]));
    FState := mccDisconnected;
    AbortConnection;
    Exit;
  end;
  FState := mccConnected;
  FLastSend := MqttTickMs;
  FPingOutstanding := False;
  Log(mllInfo, Format('connected to %s:%d (session present=%s)',
    [FHost, FPort, BoolToStr(Pkt.SessionPresent, True)]));
  // A reconnect is the common reason to land here a second time: replay the
  // live subscriptions so callers do not have to track them themselves. The
  // replay runs on a copy: Subscribe from the caller's thread appends to
  // FSubscriptions while this runs, and iterating the live array across a
  // reallocation is exactly the race that used to corrupt the heap.
  FSubLock.Enter;
  try
    Replay := Copy(FSubscriptions, 0, Length(FSubscriptions));
  finally
    FSubLock.Leave;
  end;
  if FResubscribeOnReconnect and (Length(Replay) > 0) then
  begin
    Log(mllInfo, Format('restoring %d subscription(s)', [Length(Replay)]));
    SubscribeMany(Replay);
  end;
  Handler := FOnConnected;
  if Assigned(Handler) then
  begin
    try
      Handler(Self);
    except
      on E: Core_Exception do
          Fail('OnConnected handler error: ' + E.Message);
    end;
  end;
end;

procedure TMqttClient.DispatchMessage(const Pkt: TMqttPacket);
var
  Handler: TMqttClientMessageEvent;
begin
  Handler := FOnMessage;
  if not Assigned(Handler) then
      Exit;
  // Application code is untrusted input: a raising handler must cost the
  // message, never the connection or the reactor thread.
  try
    // One conversion, at the boundary: the event carries the caller's native string.
    Handler(Self, MqttNativeText(Pkt.Topic), Pkt.Payload, Pkt.QoS, Pkt.Retain);
  except
    on E: Core_Exception do
        Fail('OnMessage handler error: ' + E.Message);
  end;
end;

procedure TMqttClient.HandlePublish(const Pkt: TMqttPacket);
begin
  // Count before dispatch: the broker already counted this frame when it handed
  // the encoded bytes to its transport, so the two sides stay comparable even
  // if the application handler raises.
  if Pkt.QoS <> mqExactlyOnce then
  begin
    Inc(FPublishesIn);
    Inc(FPublishBytesIn, Length(Pkt.Payload));
  end;
  case Pkt.QoS of
    mqAtMostOnce: DispatchMessage(Pkt);
    mqAtLeastOnce:
      begin
        DispatchMessage(Pkt);
        if FOptions.Version = mvMqtt5 then
            SendSimpleClientAck(mptPubAck, Pkt.PacketID, MQTT_RC_SUCCESS)
        else
            SendSimpleClientAck(mptPubAck, Pkt.PacketID, 0);
      end;
    mqExactlyOnce:
      begin
        if FSession.FindInbound(Pkt.PacketID) = nil then
        begin
          FSession.AddInbound(Pkt.PacketID, CloneMessage(Pkt));
        end;
        SendSimpleClientAck(mptPubRec, Pkt.PacketID, MQTT_RC_SUCCESS);
      end;
  end;
end;

procedure TMqttClient.HandlePubAck(const Pkt: TMqttPacket);
begin
  FSubLock.Enter;
  try
    FSession.RemoveOutbound(Pkt.PacketID);
  finally
    FSubLock.Leave;
  end;
  if Assigned(FOnPubAck) then
    try
      FOnPubAck(Self, Pkt.PacketID);
    except
      on E: Core_Exception do
          Fail('OnPubAck handler error: ' + E.Message);
    end;
end;

procedure TMqttClient.HandlePubRec(const Pkt: TMqttPacket);
var
  f: TMqttInflight;
  rel: TMqttPacket;
begin
  f := FSession.FindOutbound(Pkt.PacketID);
  if f = nil then
  begin
    SendSimpleClientAck(mptPubRel, Pkt.PacketID, MQTT_RC_PACKET_IDENTIFIER_NOT_FOUND);
    Exit;
  end;
  f.State := mosPubrelSent;
  rel := TMqttPacket.Create(mptPubRel);
  try
    rel.PacketID := Pkt.PacketID;
    SendPacket(rel);
  finally
      rel.Free;
  end;
end;

procedure TMqttClient.HandlePubRel(const Pkt: TMqttPacket);
var
  f: TMqttInflight;
  Handler: TMqttClientMessageEvent;
  msg: TMqttMessage;
begin
  f := FSession.FindInbound(Pkt.PacketID);
  if f = nil then
  begin
    SendSimpleClientAck(mptPubComp, Pkt.PacketID, MQTT_RC_PACKET_IDENTIFIER_NOT_FOUND);
    Exit;
  end;
  msg := f.Msg;
  // QoS2 messages surface only here, on PUBREL, so they are counted here to
  // keep the same "one count per delivered PUBLISH" rule as QoS0/1.
  Inc(FPublishesIn);
  Inc(FPublishBytesIn, Length(msg.Payload));
  Handler := FOnMessage;
  if Assigned(Handler) then
  begin
    try
      Handler(Self, MqttNativeText(msg.Topic), Copy(msg.Payload), mqExactlyOnce, msg.Retain);
    except
      on E: Core_Exception do
          Fail('OnMessage handler error: ' + E.Message);
    end;
  end;
  FSession.RemoveInbound(Pkt.PacketID);
  SendSimpleClientAck(mptPubComp, Pkt.PacketID, MQTT_RC_SUCCESS);
end;

procedure TMqttClient.HandlePubComp(const Pkt: TMqttPacket);
begin
  FSubLock.Enter;
  try
    FSession.RemoveOutbound(Pkt.PacketID);
  finally
    FSubLock.Leave;
  end;
  if Assigned(FOnPubAck) then
      FOnPubAck(Self, Pkt.PacketID);
end;

procedure TMqttClient.HandleSubAck(const Pkt: TMqttPacket);
begin
  FSubLock.Enter;
  try
    FSession.ReleasePacketID(Pkt.PacketID);
  finally
    FSubLock.Leave;
  end;
  if Assigned(FOnSubAck) then
      FOnSubAck(Self, Pkt.PacketID, Pkt.ReasonCodes);
end;

procedure TMqttClient.HandleUnsubAck(const Pkt: TMqttPacket);
begin
  FSubLock.Enter;
  try
    FSession.ReleasePacketID(Pkt.PacketID);
  finally
    FSubLock.Leave;
  end;
end;

end.
