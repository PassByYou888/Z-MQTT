{
  Z.MQTT.Collections - small containers used by the broker and server.

  Every container here is a thin adapter over the Z base library hash/queue
  types (Z.Core): TBig_Hash_Pair_Pool provides the keyed lookup and the
  global queue used for iteration, TBigList provides the pointer array.
  The public surface is kept intentionally small so call sites do not depend
  on a particular container implementation.

  TMqttStrMap is case sensitive, which is required: MQTT client identifiers and
  topic names are case sensitive. The Z hash pool is asked to hash the UTF-8
  bytes of the key and to compare through the TMqttText equality operator, so
  the hash stays identical on Delphi and FPC and no RTL string list is used.
}

unit Z.MQTT.Collections;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  Z.Core, Z.MQTT.Types;

type
  TMqttStrMap = class;

  /// Z hash pool specialized for TMqttText -> Pointer. It is only a spelling
  /// aid for the nested pointer types used by the hook signatures.
  TMqttStrPool = class(TBig_Hash_Pair_Pool<TMqttText, Pointer>);
  TMqttPtrPool = class(TBig_Hash_Pair_Pool<Pointer, Pointer>);

  /// Hash map: TMqttText key -> Pointer value.
  /// Values are NOT owned; the caller decides the lifetime.
  TMqttStrMap = class(TCore_Object_Intermediate)
  private
    FMap: TMqttStrPool;
    procedure DoHashKey(const Key_: TMqttStrPool.PKey_; var Hash: THash);
    procedure DoCompareKey(const Key_1, Key_2: TMqttStrPool.PKey_; var IsSame: Boolean);
  public
    constructor Create(const InitialCapacity: Integer = 64);
    destructor Destroy; override;
    function Get(const Key: TMqttText): Pointer;
    function Put(const Key: TMqttText; const Value: Pointer): Boolean; // True = new key
    function Remove(const Key: TMqttText): Pointer;                    // returns old value
    procedure Clear;
    /// Dense iteration over live entries: returns False when Index is out of
    /// range. The Z hash pool keeps a global queue of entries, so no probing
    /// over bucket holes is needed.
    function GetAt(const Index: Integer; out Key: TMqttText; out Value: Pointer): Boolean;
    function Capacity: Integer;
    property Count: Integer read Capacity;
  end;

  /// Hash map: Pointer key -> Pointer value.
  /// Exists so a broker fanout over a six-figure subscriber set can dedupe
  /// sessions in O(1) per target instead of rescanning the target array.
  TMqttPtrMap = class(TCore_Object_Intermediate)
  private
    FMap: TMqttPtrPool;
  public
    constructor Create(const InitialCapacity: Integer = 64);
    destructor Destroy; override;
    /// Returns False when the key is absent; Value is only written on a hit.
    function Get(const Key: Pointer; out Value: Pointer): Boolean;
    procedure Put(const Key: Pointer; const Value: Pointer);
    procedure Clear;
    /// Dense iteration over live entries: returns False when Index is out of
    /// range.
    function GetAt(const Index: Integer; out Key, Value: Pointer): Boolean;
    function Capacity: Integer;
    property Count: Integer read Capacity;
  end;

  /// Simple growable array of Pointer with O(1) append and swap-remove,
  /// backed by the Z.Core TBigList node list.
  TMqttPointerList = class(TCore_Object_Intermediate)
  private
    FItems: TBigList<Pointer>;
    function GetCount: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const P: Pointer);
    procedure Clear;
    function RemoveAt(const Index: Integer): Pointer; // swap with last
    function IndexOf(const P: Pointer): Integer;
    function Item(const Index: Integer): Pointer;
    property Count: Integer read GetCount;
  end;

implementation

{ TMqttStrMap ------------------------------------------------------------ }

constructor TMqttStrMap.Create(const InitialCapacity: Integer);
var
  buckets: Integer;
begin
  inherited Create;
  // Z hash pool buckets are fixed at creation and allocated lazily; pick a
  // power of two comfortably above the requested hint so chaining stays short.
  buckets := 64;
  while buckets < InitialCapacity * 8 do
      buckets := buckets * 2;
  FMap := TMqttStrPool.Create(buckets);
  FMap.On_Get_Key := DoHashKey;
  FMap.On_Compare_Key := DoCompareKey;
end;

destructor TMqttStrMap.Destroy;
begin
  FMap.Free;
  inherited Destroy;
end;

procedure TMqttStrMap.DoHashKey(const Key_: TMqttStrPool.PKey_; var Hash: THash);
var
  B: TBytes;
  i: Integer;
  h: UInt32;
begin
  // FNV-1a, 32 bit, over the UTF-8 bytes of the key. Hashing bytes rather
  // than characters keeps the hash identical on Delphi and FPC.
  B := MqttTextBytes(Key_^);
  h := 2166136261;
  for i := 0 to High(B) do
  begin
    h := h xor UInt32(B[i]);
    h := h * 16777619;
  end;
  if h = 0 then
      h := 1; // the Z pool treats 0 as a valid hash; keep the old guard anyway
  Hash := THash(h);
end;

procedure TMqttStrMap.DoCompareKey(const Key_1, Key_2: TMqttStrPool.PKey_;
  var IsSame: Boolean);
begin
  // TMqttText equality is the exact comparison: case sensitive, UTF-16 exact.
  IsSame := Key_1^ = Key_2^;
end;

function TMqttStrMap.Get(const Key: TMqttText): Pointer;
begin
  if FMap.Exists_Key(Key) then
      Result := FMap.Get_Key_Value(Key)
  else
      Result := nil;
end;

function TMqttStrMap.Put(const Key: TMqttText; const Value: Pointer): Boolean;
begin
  Result := not FMap.Exists_Key(Key);
  FMap.Set_Key_Value(Key, Value);
end;

function TMqttStrMap.Remove(const Key: TMqttText): Pointer;
begin
  if not FMap.Exists_Key(Key) then
      Exit(nil);
  Result := FMap.Get_Key_Value(Key);
  FMap.Delete(Key);
end;

procedure TMqttStrMap.Clear;
begin
  FMap.Clear;
end;

function TMqttStrMap.GetAt(const Index: Integer; out Key: TMqttText; out Value: Pointer): Boolean;
var
  node: TMqttStrPool.TPool_Queue_Ptr___;
  pair: TMqttStrPool.PPair_Pool_Value__;
begin
  Key.Clear;
  Value := nil;
  if (Index < 0) or (Index >= FMap.Count) then
      Exit(False);
  node := FMap.Queue_Pool.GetList(Index);
  if node = nil then
      Exit(False);
  pair := node^.Data;
  if pair = nil then
      Exit(False);
  Key := pair^.Data.Primary;
  Value := pair^.Data.Second;
  Result := True;
end;

function TMqttStrMap.Capacity: Integer;
begin
  // The wrapper exposes the live entry count as the iteration bound; GetAt
  // accepts every index in [0, Count).
  Result := FMap.Count;
end;

{ TMqttPtrMap ------------------------------------------------------------ }

constructor TMqttPtrMap.Create(const InitialCapacity: Integer);
var
  buckets: Integer;
begin
  inherited Create;
  buckets := 64;
  while buckets < InitialCapacity * 8 do
      buckets := buckets * 2;
  // Pointer keys are hashed and compared by the Z pool defaults (CRC32 over
  // the pointer bytes, byte-wise equality), which is exactly key equality.
  FMap := TMqttPtrPool.Create(buckets);
end;

destructor TMqttPtrMap.Destroy;
begin
  FMap.Free;
  inherited Destroy;
end;

function TMqttPtrMap.Get(const Key: Pointer; out Value: Pointer): Boolean;
begin
  Value := nil;
  if FMap.Exists_Key(Key) then
  begin
    Value := FMap.Get_Key_Value(Key);
    Result := True;
  end
  else
      Result := False;
end;

procedure TMqttPtrMap.Put(const Key: Pointer; const Value: Pointer);
begin
  FMap.Set_Key_Value(Key, Value);
end;

procedure TMqttPtrMap.Clear;
begin
  FMap.Clear;
end;

function TMqttPtrMap.GetAt(const Index: Integer; out Key, Value: Pointer): Boolean;
var
  node: TMqttPtrPool.TPool_Queue_Ptr___;
  pair: TMqttPtrPool.PPair_Pool_Value__;
begin
  Key := nil;
  Value := nil;
  if (Index < 0) or (Index >= FMap.Count) then
      Exit(False);
  node := FMap.Queue_Pool.GetList(Index);
  if node = nil then
      Exit(False);
  pair := node^.Data;
  if pair = nil then
      Exit(False);
  Key := pair^.Data.Primary;
  Value := pair^.Data.Second;
  Result := True;
end;

function TMqttPtrMap.Capacity: Integer;
begin
  Result := FMap.Count;
end;

{ TMqttPointerList ------------------------------------------------------- }

constructor TMqttPointerList.Create;
begin
  inherited Create;
  FItems := TBigList<Pointer>.Create;
end;

destructor TMqttPointerList.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

function TMqttPointerList.GetCount: Integer;
begin
  Result := Integer(FItems.Count);
end;

procedure TMqttPointerList.Add(const P: Pointer);
begin
  FItems.Add(P);
end;

procedure TMqttPointerList.Clear;
begin
  FItems.Clear;
end;

function TMqttPointerList.RemoveAt(const Index: Integer): Pointer;
var
  node, lastNode: TBigList<Pointer>.PQueueStruct;
begin
  if (Index < 0) or (Index >= FItems.Count) then
      Exit(nil);
  node := FItems.GetList(Index);
  Result := node^.Data;
  lastNode := FItems.Last;
  if node <> lastNode then
  begin
    FItems.Exchange(node, lastNode);
    FItems.Remove_P(lastNode);
  end
  else
      FItems.Remove_P(node);
end;

function TMqttPointerList.Item(const Index: Integer): Pointer;
var
  node: TBigList<Pointer>.PQueueStruct;
begin
  if (Index < 0) or (Index >= FItems.Count) then
      Exit(nil);
  node := FItems.GetList(Index);
  Result := node^.Data;
end;

function TMqttPointerList.IndexOf(const P: Pointer): Integer;
var
  i: Integer;
  node: TBigList<Pointer>.PQueueStruct;
begin
  for i := 0 to FItems.Count - 1 do
  begin
    node := FItems.GetList(i);
    if node^.Data = P then
        Exit(i);
  end;
  Result := -1;
end;

end.
