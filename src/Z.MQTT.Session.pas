{
  Z.MQTT.Session - per client protocol state shared by the broker and client.

  A session is deliberately socket agnostic: it holds subscriptions, in flight
  QoS state, the offline queue, topic alias tables and packet identifiers.
  The transport layer only moves bytes, the broker/client decide what to do.
}

unit Z.MQTT.Session;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  SysUtils, Z.Core, Z.MQTT.Types;

const
  MQTT_DEFAULT_PENDING_LIMIT = 1000;   // offline queue per session
  MQTT_DEFAULT_INFLIGHT_LIMIT = 65535; // protocol ceiling

type
  TMqttOutState = (
    mosQueued,     // waiting for a free slot / offline
    mosPublishSent,// PUBLISH handed to the transport
    mosPubrelSent  // QoS 2: PUBREC received, PUBREL sent
  );

  TMqttInflight = class(TCore_Object_Intermediate)
  public
    PacketID: Word;
    Msg: TMqttMessage;
    State: TMqttOutState;
    SentTick: UInt64;
    Retries: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

  /// One row of the outbound topic alias table.
  TMqttAliasEntry = record
    Topic: TMqttText;
    Alias: Word;
  end;

  /// Allocates free 16 bit packet identifiers in O(1) amortised time.
  TMqttPacketIdPool = class(TCore_Object_Intermediate)
  private
    FUsed: array [0 .. 8191] of Byte; // 65536 bits
    FCursor: Word;
    FInUse: Integer;
    function IsUsed(const ID: Word): Boolean;
    procedure SetUsed(const ID: Word; const Value: Boolean);
  public
    constructor Create;
    function Allocate: Word; // 0 when the whole space is exhausted
    procedure Release(const ID: Word);
    procedure Clear;
    property InUse: Integer read FInUse;
  end;

  TMqttSession = class(TCore_Object_Intermediate)
  private
    FClientID: TMqttText;
    FVersion: TMqttVersion;
    FCleanStart: Boolean;
    FKeepAlive: Word;
    FExpiryInterval: UInt32;
    FReceiveMaximum: Word;
    FMaxPacketSize: UInt32;
    FSubscriptions: TMqttSubscriptionArray;
    FSubCount: Integer;
    FOutbound: TCore_List;   // TMqttInflight, owned
    FInbound: TCore_List;    // TMqttInflight, owned
    FPending: TCore_List;    // TMqttMessage, owned, queued while offline
    FPendingLimit: Integer;
    FPacketIDs: TMqttPacketIdPool;
    /// Outbound alias table: topic -> alias number. A plain array, not a

    /// TStringList: TStringList hands the text back as native string, which on

    /// FPC would convert UTF-8 to the system code page and lose characters.

    FAliasOut: array of TMqttAliasEntry;
    FAliasIn: array of TMqttText; // alias -> topic
    FWill: TMqttWillOptions;
    FHasWill: Boolean;
    FConnected: Boolean;
    FLastSeen: UInt64;
    FCreated: UInt64;
    FDestroyed: Boolean;
    FID: UInt64;         // immutable session id, broker side routing key
    FOwnerSeq: UInt64;    // broker context currently owning the session (0 = none)
    FRetired: Boolean;    // replaced by a newer connection, the old owner frees it
    /// Opaque back reference to the broker connection context that currently
    /// serves this session. Owned by the broker: set and cleared under the
    /// broker state lock, never dereferenced by this unit.
    FClientRef: Pointer;
    function GetSubscription(const Index: Integer): TMqttSubscription;
    function GetOutbound(const Index: Integer): TMqttInflight;
    function GetInbound(const Index: Integer): TMqttInflight;
    function GetPending(const Index: Integer): TMqttMessage;
    function GetOutboundCount: Integer;
    function GetInboundCount: Integer;
  public
    constructor Create(const AClientID: TMqttText; const AVersion: TMqttVersion);
    destructor Destroy; override;

    procedure Reset; // drops all protocol state but keeps the client id

    /// Adds or replaces a subscription; returns the granted QoS.
    function AddSubscription(const Sub: TMqttSubscription): Byte;
    function RemoveSubscription(const Filter: TMqttText): Boolean;
    function FindSubscription(const Filter: TMqttText): Integer;
    function HasSubscriptions: Boolean;
    function SubscriptionQoS(const Filter: TMqttText): Byte;

    function AllocatePacketID: Word;
    procedure ReleasePacketID(const ID: Word);

    /// Creates an in flight entry for an outbound PUBLISH.
    function AddOutbound(const PacketID: Word; const Msg: TMqttMessage): TMqttInflight;
    function FindOutbound(const PacketID: Word): TMqttInflight;
    procedure RemoveOutbound(const PacketID: Word);

    function AddInbound(const PacketID: Word; const Msg: TMqttMessage): TMqttInflight;
    function FindInbound(const PacketID: Word): TMqttInflight;
    procedure RemoveInbound(const PacketID: Word);

    /// Queues a message for a disconnected client. Returns False when the
    /// queue is full and the message was dropped (QoS 0 style behaviour).
    function QueuePending(const Msg: TMqttMessage): Boolean;
    function TakePending(const Index: Integer): TMqttMessage; // transfers ownership
    function PendingCount: Integer;
    procedure ClearPending;

    function AliasForTopic(const Topic: TMqttText; const Alias: Word): Boolean;
    function TopicForAlias(const Alias: Word): TMqttText;
    procedure SetAliasIn(const Alias: Word; const Topic: TMqttText);
    procedure ClearAliases;

    procedure SetWill(const W: TMqttWillOptions);
    procedure ClearWill;

    property ClientID: TMqttText read FClientID;
    property Version: TMqttVersion read FVersion write FVersion;
    property CleanStart: Boolean read FCleanStart write FCleanStart;
    property KeepAlive: Word read FKeepAlive write FKeepAlive;
    property ExpiryInterval: UInt32 read FExpiryInterval write FExpiryInterval;
    property ReceiveMaximum: Word read FReceiveMaximum write FReceiveMaximum;
    property MaxPacketSize: UInt32 read FMaxPacketSize write FMaxPacketSize;
    property Subscriptions[const Index: Integer]: TMqttSubscription read GetSubscription;
    property SubscriptionCount: Integer read FSubCount;
    property Outbound[const Index: Integer]: TMqttInflight read GetOutbound;
    property OutboundCount: Integer read GetOutboundCount;
    property Inbound[const Index: Integer]: TMqttInflight read GetInbound;
    property InboundCount: Integer read GetInboundCount;
    property Pending[const Index: Integer]: TMqttMessage read GetPending;
    property PendingLimit: Integer read FPendingLimit write FPendingLimit;
    property Will: TMqttWillOptions read FWill;
    property HasWill: Boolean read FHasWill write FHasWill;
    property Connected: Boolean read FConnected write FConnected;
    property LastSeen: UInt64 read FLastSeen write FLastSeen;
    property Created: UInt64 read FCreated;
    property Destroyed: Boolean read FDestroyed write FDestroyed;
    /// Immutable identity of the session itself: fanout routing key.
    property ID: UInt64 read FID write FID;
    /// Identity of the broker context that owns this session right now.
    /// Sessions are freed only by their owner, never by a takeover.
    property OwnerSeq: UInt64 read FOwnerSeq write FOwnerSeq;
    /// Set when a newer connection replaced this session: the previous owner
    /// must free it, even if the session would otherwise be kept.
    property Retired: Boolean read FRetired write FRetired;
    /// Back reference used by the broker to jump from a session to the
    /// connection that serves it, without a name lookup per message.
    property ClientRef: Pointer read FClientRef write FClientRef;
    property PacketIDs: TMqttPacketIdPool read FPacketIDs;
  end;

implementation

{ TMqttInflight --------------------------------------------------------- }

constructor TMqttInflight.Create;
begin
  inherited Create;
  PacketID := 0;
  Msg := nil;
  State := mosQueued;
  SentTick := 0;
  Retries := 0;
end;

destructor TMqttInflight.Destroy;
begin
  Msg.Free;
  inherited Destroy;
end;

{ TMqttPacketIdPool ----------------------------------------------------- }

constructor TMqttPacketIdPool.Create;
begin
  inherited Create;
  Clear;
end;

function TMqttPacketIdPool.IsUsed(const ID: Word): Boolean;
begin
  Result := (FUsed[ID shr 3] and (1 shl (ID and 7))) <> 0;
end;

procedure TMqttPacketIdPool.SetUsed(const ID: Word; const Value: Boolean);
begin
  if Value then
      FUsed[ID shr 3] := FUsed[ID shr 3] or (1 shl (ID and 7))
  else
      FUsed[ID shr 3] := FUsed[ID shr 3] and not (1 shl (ID and 7));
end;

procedure TMqttPacketIdPool.Clear;
begin
  FillPtr(@FUsed, SizeOf(FUsed), 0);
  FCursor := 0;
  FInUse := 0;
end;

function TMqttPacketIdPool.Allocate: Word;
var
  i: Integer;
  id: Word;
begin
  Result := 0;
  if FInUse >= 65535 then
      Exit;
  id := FCursor;
  for i := 0 to 65534 do
  begin
    Inc(id);
    if id = 0 then
        id := 1; // packet id 0 is not allowed
    if not IsUsed(id) then
    begin
      SetUsed(id, True);
      FCursor := id;
      Inc(FInUse);
      Exit(id);
    end;
  end;
end;

procedure TMqttPacketIdPool.Release(const ID: Word);
begin
  if (ID = 0) or (not IsUsed(ID)) then
      Exit;
  SetUsed(ID, False);
  Dec(FInUse);
end;

{ TMqttSession ---------------------------------------------------------- }

constructor TMqttSession.Create(const AClientID: TMqttText; const AVersion: TMqttVersion);
begin
  inherited Create;
  FClientID := AClientID;
  FVersion := AVersion;
  FCleanStart := True;
  FKeepAlive := 60;
  FExpiryInterval := 0;
  FReceiveMaximum := 20;
  FMaxPacketSize := 0;
  SetLength(FSubscriptions, 8);
  FSubCount := 0;
  FOutbound := TCore_List.Create;
  FInbound := TCore_List.Create;
  FPending := TCore_List.Create;
  FPendingLimit := MQTT_DEFAULT_PENDING_LIMIT;
  FPacketIDs := TMqttPacketIdPool.Create;
  SetLength(FAliasOut, 0);
  FWill := TMqttWillOptions.Create;
  FHasWill := False;
  FConnected := False;
  FCreated := MqttTickMs;
  FLastSeen := FCreated;
  FDestroyed := False;
end;

destructor TMqttSession.Destroy;
var
  i: Integer;
begin
  for i := 0 to FOutbound.Count - 1 do
      TMqttInflight(FOutbound[i]).Free;
  for i := 0 to FInbound.Count - 1 do
      TMqttInflight(FInbound[i]).Free;
  for i := 0 to FPending.Count - 1 do
      TMqttMessage(FPending[i]).Free;
  FOutbound.Free;
  FInbound.Free;
  FPending.Free;
  FPacketIDs.Free;
  FWill.Free;
  inherited Destroy;
end;

procedure TMqttSession.Reset;
var
  i: Integer;
begin
  for i := 0 to FOutbound.Count - 1 do
      TMqttInflight(FOutbound[i]).Free;
  FOutbound.Clear;
  for i := 0 to FInbound.Count - 1 do
      TMqttInflight(FInbound[i]).Free;
  FInbound.Clear;
  ClearPending;
  FPacketIDs.Clear;
  FSubCount := 0;
  SetLength(FSubscriptions, 8);
  ClearAliases;
  ClearWill;
  FConnected := False;
end;

function TMqttSession.GetSubscription(const Index: Integer): TMqttSubscription;
begin
  Result := FSubscriptions[Index];
end;

function TMqttSession.FindSubscription(const Filter: TMqttText): Integer;
var
  i: Integer;
begin
  for i := 0 to FSubCount - 1 do
      if FSubscriptions[i].Filter = Filter then
          Exit(i);
  Result := -1;
end;

function TMqttSession.AddSubscription(const Sub: TMqttSubscription): Byte;
var
  idx: Integer;
begin
  idx := FindSubscription(Sub.Filter);
  if idx < 0 then
  begin
    if FSubCount >= Length(FSubscriptions) then
        SetLength(FSubscriptions, Length(FSubscriptions) * 2 + 4);
    idx := FSubCount;
    Inc(FSubCount);
  end;
  FSubscriptions[idx] := Sub;
  Result := Ord(Sub.QoS);
end;

function TMqttSession.RemoveSubscription(const Filter: TMqttText): Boolean;
var
  idx, i: Integer;
begin
  idx := FindSubscription(Filter);
  Result := idx >= 0;
  if not Result then
      Exit;
  for i := idx to FSubCount - 2 do
      FSubscriptions[i] := FSubscriptions[i + 1];
  Dec(FSubCount);
end;

function TMqttSession.HasSubscriptions: Boolean;
begin
  Result := FSubCount > 0;
end;

function TMqttSession.SubscriptionQoS(const Filter: TMqttText): Byte;
var
  idx: Integer;
begin
  idx := FindSubscription(Filter);
  if idx < 0 then
      Result := 255 // no such subscription
  else
      Result := Ord(FSubscriptions[idx].QoS);
end;

function TMqttSession.AllocatePacketID: Word;
begin
  Result := FPacketIDs.Allocate;
end;

procedure TMqttSession.ReleasePacketID(const ID: Word);
begin
  FPacketIDs.Release(ID);
end;

function TMqttSession.GetOutbound(const Index: Integer): TMqttInflight;
begin
  Result := TMqttInflight(FOutbound[Index]);
end;

function TMqttSession.GetInbound(const Index: Integer): TMqttInflight;
begin
  Result := TMqttInflight(FInbound[Index]);
end;

function TMqttSession.GetPending(const Index: Integer): TMqttMessage;
begin
  Result := TMqttMessage(FPending[Index]);
end;

function TMqttSession.GetOutboundCount: Integer;
begin
  Result := FOutbound.Count;
end;

function TMqttSession.GetInboundCount: Integer;
begin
  Result := FInbound.Count;
end;

function TMqttSession.AddOutbound(const PacketID: Word; const Msg: TMqttMessage): TMqttInflight;
begin
  Result := TMqttInflight.Create;
  Result.PacketID := PacketID;
  Result.Msg := Msg;
  Result.State := mosPublishSent;
  Result.SentTick := MqttTickMs;
  FOutbound.Add(Result);
end;

function TMqttSession.FindOutbound(const PacketID: Word): TMqttInflight;
var
  i: Integer;
begin
  for i := 0 to FOutbound.Count - 1 do
      if TMqttInflight(FOutbound[i]).PacketID = PacketID then
          Exit(TMqttInflight(FOutbound[i]));
  Result := nil;
end;

procedure TMqttSession.RemoveOutbound(const PacketID: Word);
var
  i: Integer;
  f: TMqttInflight;
begin
  for i := 0 to FOutbound.Count - 1 do
  begin
    f := TMqttInflight(FOutbound[i]);
    if f.PacketID = PacketID then
    begin
      FOutbound.Delete(i);
      FPacketIDs.Release(PacketID);
      f.Free;
      Exit;
    end;
  end;
end;

function TMqttSession.AddInbound(const PacketID: Word; const Msg: TMqttMessage): TMqttInflight;
begin
  Result := TMqttInflight.Create;
  Result.PacketID := PacketID;
  Result.Msg := Msg;
  Result.State := mosPublishSent;
  Result.SentTick := MqttTickMs;
  FInbound.Add(Result);
end;

function TMqttSession.FindInbound(const PacketID: Word): TMqttInflight;
var
  i: Integer;
begin
  for i := 0 to FInbound.Count - 1 do
      if TMqttInflight(FInbound[i]).PacketID = PacketID then
          Exit(TMqttInflight(FInbound[i]));
  Result := nil;
end;

procedure TMqttSession.RemoveInbound(const PacketID: Word);
var
  i: Integer;
  f: TMqttInflight;
begin
  for i := 0 to FInbound.Count - 1 do
  begin
    f := TMqttInflight(FInbound[i]);
    if f.PacketID = PacketID then
    begin
      FInbound.Delete(i);
      f.Free;
      Exit;
    end;
  end;
end;

function TMqttSession.QueuePending(const Msg: TMqttMessage): Boolean;
begin
  Result := False;
  if (Msg = nil) or (FPending.Count >= FPendingLimit) then
  begin
    Msg.Free;
    Exit;
  end;
  FPending.Add(Msg);
  Result := True;
end;

function TMqttSession.TakePending(const Index: Integer): TMqttMessage;
begin
  Result := TMqttMessage(FPending[Index]);
  FPending.Delete(Index);
end;

function TMqttSession.PendingCount: Integer;
begin
  Result := FPending.Count;
end;

procedure TMqttSession.ClearPending;
var
  i: Integer;
begin
  for i := 0 to FPending.Count - 1 do
      TMqttMessage(FPending[i]).Free;
  FPending.Clear;
end;

function TMqttSession.AliasForTopic(const Topic: TMqttText; const Alias: Word): Boolean;
var
  i: Integer;
begin
  // True when this exact mapping already exists; the caller then omits the topic
  // name and sends only the alias. Records the mapping either way.
  for i := 0 to High(FAliasOut) do
      if FAliasOut[i].Topic = Topic then
      begin
        Result := FAliasOut[i].Alias = Alias;
        Exit;
      end;
  i := Length(FAliasOut);
  SetLength(FAliasOut, i + 1);
  FAliasOut[i].Topic := Topic;
  FAliasOut[i].Alias := Alias;
  Result := False;
end;

function TMqttSession.TopicForAlias(const Alias: Word): TMqttText;
begin
  if (Alias = 0) or (Alias > Length(FAliasIn)) then
      Result.Len := 0
  else
      Result := FAliasIn[Alias - 1];
end;

procedure TMqttSession.SetAliasIn(const Alias: Word; const Topic: TMqttText);
begin
  if Alias = 0 then
      Exit;
  if Alias > Length(FAliasIn) then
      SetLength(FAliasIn, Alias);
  FAliasIn[Alias - 1] := Topic;
end;

procedure TMqttSession.ClearAliases;
begin
  SetLength(FAliasOut, 0);
  SetLength(FAliasIn, 0);
end;

procedure TMqttSession.SetWill(const W: TMqttWillOptions);
begin
  FHasWill := (W <> nil) and (W.Topic <> '');
  if FHasWill then
      FWill.Assign(W)
  else
      ClearWill;
end;

procedure TMqttSession.ClearWill;
begin
  FHasWill := False;
  FWill.Clear;
end;

end.
