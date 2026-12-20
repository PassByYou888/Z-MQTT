{
  Z.MQTT.Topic - topic validation, wildcard matching and the subscription trie.

  The trie stores one node per topic level. Each node may hold:
    * subscription entries (TMqttTopicEntry) for an exact filter,
    * one retained message for an exact topic.

  Matching a published topic walks exact / '+' / '#' children. A '#' child
  collects its entries as soon as the walk reaches its parent node, which also
  implements the rule that "sport/#" matches "sport".

  Shared subscriptions ($share/group/filter) are stored under the real filter
  and tagged with the group name; the broker picks one member per group.

  Every text parameter and every stored level is TMqttText (UTF8String), so a
  Chinese or emoji topic is validated and compared on the same bytes the wire
  will carry. Callers convert once, at their own boundary.
}

unit Z.MQTT.Topic;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  SysUtils, Z.Core, Z.MQTT.Types, Z.MQTT.Collections;

type
  TMqttTrieNode = class;

  /// One subscription stored in the trie. Owner is a session owned by the
  /// broker; the trie never frees it.
  TMqttTopicEntry = class(TCore_Object_Intermediate)
  public
    Owner: TCore_Object;
    Filter: TMqttText;        // full filter including any $share prefix
    QoS: TMqttQoS;
    NoLocal: Boolean;
    RetainAsPublished: Boolean;
    SubscriptionID: UInt32;
    Group: TMqttText;         // shared subscription group, '' for normal
    // Back pointers that make removal O(1): a teardown storm removes 100k
    // entries from the same node, and scanning that list per disconnect was
    // the real cost of a 100k close (the O(n^2) behind a one-minute drain).
    Node: TMqttTrieNode;
    Slot: Integer;
  end;

  TMqttTrieNode = class(TCore_Object_Intermediate)
  private
    FChildren: TMqttStrMap;
    FEntries: TCore_List;
    FRetained: TMqttMessage;
  public
    Level: TMqttText;
    constructor Create(const ALevel: TMqttText);
    destructor Destroy; override;
    function GetChild(const Level: TMqttText; const CreateIt: Boolean): TMqttTrieNode;
    function ChildByName(const Level: TMqttText): TMqttTrieNode;
    function ChildByIndex(const Index: Integer; out Name: TMqttText): TMqttTrieNode;
    function ChildCount: Integer;
    property Map: TMqttStrMap read FChildren;
    property Retained: TMqttMessage read FRetained write FRetained;
    property Entries: TCore_List read FEntries;
  end;

  TMqttTopicTree = class(TCore_Object_Intermediate)
  private
    FRoot: TMqttTrieNode;
    FRetainedCount: Integer;
    FSubCount: Integer;
    // Owner -> TCore_List of its entries, so RemoveOwner never scans the trie.
    FByOwner: TMqttPtrMap;
    procedure MatchNode(const Node: TMqttTrieNode; const Levels: TMqttStringArray;
      const Index: Integer; const List: TCore_List; const WildcardAllowed: Boolean);
    procedure RetainedNode(const Node: TMqttTrieNode; const Levels: TMqttStringArray;
      const Index: Integer; const List: TCore_List);
    procedure RetainedSubtree(const Node: TMqttTrieNode; const List: TCore_List;
      const IncludeSelf, SkipDollar: Boolean);
    procedure AddEntries(const Node: TMqttTrieNode; const List: TCore_List);
    function WalkTo(const Levels: TMqttStringArray; const CreateIt: Boolean): TMqttTrieNode;
    function OwnerList(const Owner: TCore_Object; const CreateIt: Boolean): TCore_List;
    procedure FreeOwnerLists;
    procedure DetachEntry(const Entry: TMqttTopicEntry);
    procedure DropEntry(const Entry: TMqttTopicEntry; const Owner: TCore_Object);
  public
    constructor Create;
    destructor Destroy; override;

    /// Adds a subscription entry. Ownership of Entry transfers to the tree.
    procedure AddSubscription(const Filter: TMqttText; const Entry: TMqttTopicEntry);
    /// Removes every entry of Owner for the given filter.
    procedure RemoveSubscription(const Filter: TMqttText; const Owner: TCore_Object);
    /// Removes all entries of Owner and prunes empty nodes.
    procedure RemoveOwner(const Owner: TCore_Object);
    /// Appends matching entries (not owned) to List.
    procedure Match(const Topic: TMqttText; const List: TCore_List);
    /// Appends retained messages (not owned) matching a filter to List.
    procedure RetainedFor(const Filter: TMqttText; const List: TCore_List);
    /// Stores a retained message; Nil clears it. Ownership transfers to tree.
    procedure SetRetained(const Topic: TMqttText; const Msg: TMqttMessage);
    /// Returns the retained message for a concrete topic (not owned) or Nil.
    function GetRetained(const Topic: TMqttText): TMqttMessage;
    function RetainedCount: Integer;
    function SubscriptionCount: Integer;
    procedure Clear;
  end;

{ Validation helpers ------------------------------------------------------ }

/// Splits a topic on '/', preserving empty levels.
function MqttSplitTopic(const S: TMqttText): TMqttStringArray;

/// Validates a topic name used in PUBLISH (non empty, no wildcards).
function MqttValidateTopicName(const Topic: TMqttText): Boolean;
/// Validates a subscription filter, including $share syntax.
function MqttValidateTopicFilter(const Filter: TMqttText): Boolean;
/// Matches one filter against one concrete topic.
function MqttTopicMatches(const Filter, Topic: TMqttText): Boolean;
/// Parses "$share/group/filter". For normal filters Group = '' and True.
function MqttParseSharedFilter(const Filter: TMqttText; out Group, RealFilter: TMqttText): Boolean;

implementation

{ Validation ------------------------------------------------------------- }

{ The wire form of a topic is UTF-8, and every character this unit cares about
  ('/', '+', '#', '$', #0) is a single ASCII byte, so scanning the UTF-8 bytes
  is exactly the same as scanning characters and has no code page dependency. }

function ByteAt(const B: TBytes; const Index: Integer): Byte; inline;
begin
  if (Index >= 0) and (Index < Length(B)) then
      Result := B[Index]
  else
      Result := 0;
end;

function SliceText(const B: TBytes; const Start, Count: Integer): TMqttText;
var
  Part: TBytes;
begin
  Result.Len := 0;
  if Count <= 0 then
      Exit;
  SetLength(Part, Count);
  CopyPtr(@B[Start], @Part[0], Count);
  Result := MqttTextFromBytes(Part);
end;

function HasByte(const B: TBytes; const Value: Byte): Boolean;
var
  i: Integer;
begin
  for i := 0 to High(B) do
      if B[i] = Value then
          Exit(True);
  Result := False;
end;

function HasSharePrefix(const B: TBytes): Boolean;
const
  SharePrefix: array [0 .. 6] of Byte = (Ord('$'), Ord('s'), Ord('h'),
    Ord('a'), Ord('r'), Ord('e'), Ord('/'));
var
  i: Integer;
begin
  if Length(B) < Length(SharePrefix) then
      Exit(False);
  for i := 0 to High(SharePrefix) do
      if B[i] <> SharePrefix[i] then
          Exit(False);
  Result := True;
end;

function MqttSplitTopic(const S: TMqttText): TMqttStringArray;
var
  B: TBytes;
  i, n, start: Integer;
begin
  Result := nil;
  SetLength(Result, 0);
  B := MqttTextBytes(S);
  if Length(B) = 0 then
  begin
    SetLength(Result, 1);
    Result[0].Len := 0;
    Exit;
  end;
  n := 0;
  start := 0;
  for i := 0 to High(B) do
    if B[i] = Ord('/') then
    begin
      SetLength(Result, n + 1);
      Result[n] := SliceText(B, start, i - start);
      Inc(n);
      start := i + 1;
    end;
  SetLength(Result, n + 1);
  Result[n] := SliceText(B, start, Length(B) - start);
end;

function ContainsWildcard(const S: TMqttText): Boolean;
var
  B: TBytes;
begin
  B := MqttTextBytes(S);
  Result := HasByte(B, Ord('+')) or HasByte(B, Ord('#'));
end;

function MqttValidateTopicName(const Topic: TMqttText): Boolean;
var
  B: TBytes;
begin
  Result := False;
  B := MqttTextBytes(Topic);
  if Length(B) = 0 then
      Exit;
  if Length(B) > 65535 then
      Exit;
  if HasByte(B, Ord('+')) or HasByte(B, Ord('#')) then
      Exit;
  if HasByte(B, 0) then
      Exit;
  Result := True;
end;

function MqttValidateTopicFilter(const Filter: TMqttText): Boolean;
var
  levels: TMqttStringArray;
  i: Integer;
  B, L: TBytes;
  hasHash: Boolean;
begin
  Result := False;
  B := MqttTextBytes(Filter);
  if Length(B) = 0 then
      Exit;
  if Length(B) > 65535 then
      Exit;
  if HasByte(B, 0) then
      Exit;

  levels := MqttSplitTopic(Filter);
  // "$share/<group>/<filter>" needs a group and at least one filter level.
  if HasSharePrefix(B) then
  begin
    if Length(levels) < 3 then
        Exit;
    if (levels[1] = '') or ContainsWildcard(levels[1]) then
        Exit;
  end;
  hasHash := False;
  for i := 0 to High(levels) do
  begin
    if hasHash then
        Exit; // '#' must be the last level
    L := MqttTextBytes(levels[i]);
    if HasByte(L, Ord('+')) and (Length(L) <> 1) then
        Exit;
    if HasByte(L, Ord('#')) and (Length(L) <> 1) then
        Exit;
    if levels[i] = '#' then
        hasHash := True;
  end;
  Result := True;
end;

function MqttParseSharedFilter(const Filter: TMqttText; out Group, RealFilter: TMqttText): Boolean;
var
  levels: TMqttStringArray;
  i: Integer;
  B: TBytes;
  rest: TMqttText;
begin
  Group.Len := 0;
  RealFilter := Filter;
  B := MqttTextBytes(Filter);
  if not HasSharePrefix(B) then
      Exit(MqttValidateTopicFilter(Filter)); // normal filter
  levels := MqttSplitTopic(Filter);
  if Length(levels) < 3 then
      Exit(False);
  Group := levels[1];
  if (Group = '') or ContainsWildcard(Group) then
      Exit(False);
  rest.Len := 0;
  for i := 2 to High(levels) do
  begin
    if i > 2 then
        rest := rest + '/';
    rest := rest + levels[i];
  end;
  if rest = '' then
      Exit(False);
  RealFilter := rest;
  Result := MqttValidateTopicFilter(rest);
end;

function MqttTopicMatches(const Filter, Topic: TMqttText): Boolean;
var
  f, t: TMqttStringArray;
  fi, ti, fLen, tLen: Integer;
  TB, FB: TBytes;
begin
  if (Filter = '') or (Topic = '') then
      Exit(False);
  TB := MqttTextBytes(Topic);
  FB := MqttTextBytes(Filter);
  if (ByteAt(TB, 0) = Ord('$')) and ((ByteAt(FB, 0) = Ord('+')) or (ByteAt(FB, 0) = Ord('#'))) then
      Exit(False);

  f := MqttSplitTopic(Filter);
  t := MqttSplitTopic(Topic);
  fLen := Length(f);
  tLen := Length(t);
  fi := 0;
  ti := 0;
  while fi < fLen do
  begin
    if f[fi] = '#' then
        Exit(True); // '#' also matches the parent level
    if ti >= tLen then
        Exit(False);
    if f[fi] = '+' then
    begin
      Inc(fi);
      Inc(ti);
      Continue;
    end;
    if f[fi] <> t[ti] then
        Exit(False);
    Inc(fi);
    Inc(ti);
  end;
  Result := ti = tLen;
end;

{ TMqttTrieNode ---------------------------------------------------------- }

constructor TMqttTrieNode.Create(const ALevel: TMqttText);
begin
  inherited Create;
  Level := ALevel;
  FChildren := TMqttStrMap.Create(8);
  FEntries := TCore_List.Create;
  FRetained := nil;
end;

destructor TMqttTrieNode.Destroy;
var
  i: Integer;
  nm: TMqttText;
  node: TMqttTrieNode;
  v: Pointer;
begin
  for i := 0 to FChildren.Capacity - 1 do
    if FChildren.GetAt(i, nm, v) then
    begin
      node := TMqttTrieNode(v);
      node.Free;
    end;
  FChildren.Free;
  while FEntries.Count > 0 do
  begin
    TMqttTopicEntry(FEntries[0]).Free;
    FEntries.Delete(0);
  end;
  FEntries.Free;
  FRetained.Free;
  inherited Destroy;
end;

function TMqttTrieNode.GetChild(const Level: TMqttText; const CreateIt: Boolean): TMqttTrieNode;
begin
  Result := TMqttTrieNode(FChildren.Get(Level));
  if (Result = nil) and CreateIt then
  begin
    Result := TMqttTrieNode.Create(Level);
    FChildren.Put(Level, Result);
  end;
end;

function TMqttTrieNode.ChildByName(const Level: TMqttText): TMqttTrieNode;
begin
  Result := TMqttTrieNode(FChildren.Get(Level));
end;

function TMqttTrieNode.ChildByIndex(const Index: Integer; out Name: TMqttText): TMqttTrieNode;
var
  v: Pointer;
begin
  if FChildren.GetAt(Index, Name, v) then
      Result := TMqttTrieNode(v)
  else
  begin
    Name.Clear;
    Result := nil;
  end;
end;

function TMqttTrieNode.ChildCount: Integer;
begin
  Result := FChildren.Count;
end;

{ TMqttTopicTree --------------------------------------------------------- }

constructor TMqttTopicTree.Create;
begin
  inherited Create;
  FRoot := TMqttTrieNode.Create('');
  FByOwner := TMqttPtrMap.Create(1024);
end;

destructor TMqttTopicTree.Destroy;
begin
  FreeOwnerLists;
  FByOwner.Free;
  FRoot.Free;
  inherited Destroy;
end;

procedure TMqttTopicTree.Clear;
begin
  FreeOwnerLists;
  FByOwner.Clear;
  FRoot.Free;
  FRoot := TMqttTrieNode.Create('');
  FRetainedCount := 0;
  FSubCount := 0;
end;

procedure TMqttTopicTree.FreeOwnerLists;
var
  i: Integer;
  k, v: Pointer;
begin
  for i := 0 to FByOwner.Capacity - 1 do
      if FByOwner.GetAt(i, k, v) and (v <> nil) then
          TCore_List(v).Free;
end;

function TMqttTopicTree.OwnerList(const Owner: TCore_Object; const CreateIt: Boolean): TCore_List;
var
  v: Pointer;
begin
  Result := nil;
  if FByOwner.Get(Pointer(Owner), v) then
      Result := TCore_List(v);
  if (Result = nil) and CreateIt then
  begin
    Result := TCore_List.Create;
    FByOwner.Put(Pointer(Owner), Result);
  end;
end;

procedure TMqttTopicTree.DetachEntry(const Entry: TMqttTopicEntry);
var
  node: TMqttTrieNode;
  i, last: Integer;
  moved: TMqttTopicEntry;
begin
  // Swap-remove from the owning node: O(1) whatever the node holds.
  node := Entry.Node;
  if node = nil then
      Exit;
  i := Entry.Slot;
  if (i >= 0) and (i < node.Entries.Count) and (node.Entries[i] = Entry) then
  begin
    last := node.Entries.Count - 1;
    if i <> last then
    begin
      moved := TMqttTopicEntry(node.Entries[last]);
      node.Entries[i] := moved;
      moved.Slot := i;
    end;
    node.Entries.Delete(last);
  end;
  Entry.Node := nil;
  Entry.Slot := -1;
end;

procedure TMqttTopicTree.DropEntry(const Entry: TMqttTopicEntry; const Owner: TCore_Object);
var
  list: TCore_List;
  i: Integer;
begin
  DetachEntry(Entry);
  if FSubCount > 0 then
      Dec(FSubCount);
  list := OwnerList(Owner, False);
  if list <> nil then
  begin
    i := list.IndexOf(Entry);   // per-owner list is tiny; linear is fine
    if i >= 0 then
        list.Delete(i);
  end;
  Entry.Free;
end;

function TMqttTopicTree.WalkTo(const Levels: TMqttStringArray; const CreateIt: Boolean): TMqttTrieNode;
var
  i: Integer;
  node: TMqttTrieNode;
begin
  node := FRoot;
  for i := 0 to High(Levels) do
  begin
    node := node.GetChild(Levels[i], CreateIt);
    if node = nil then
        Exit(nil);
  end;
  Result := node;
end;

procedure TMqttTopicTree.AddSubscription(const Filter: TMqttText; const Entry: TMqttTopicEntry);
var
  group, real: TMqttText;
  levels: TMqttStringArray;
  node: TMqttTrieNode;
begin
  if not MqttParseSharedFilter(Filter, group, real) then
      raise EMqttException.CreateRC('invalid subscription filter: ' + Filter,
        MQTT_RC_TOPIC_FILTER_INVALID);
  levels := MqttSplitTopic(real);
  node := WalkTo(levels, True);
  Entry.Filter := Filter;
  Entry.Group := group;
  Entry.Node := node;
  Entry.Slot := node.Entries.Count;
  node.Entries.Add(Entry);
  OwnerList(Entry.Owner, True).Add(Entry);
  Inc(FSubCount);
end;

procedure TMqttTopicTree.RemoveSubscription(const Filter: TMqttText; const Owner: TCore_Object);
var
  list: TCore_List;
  i: Integer;
  e: TMqttTopicEntry;
begin
  list := OwnerList(Owner, False);
  if list = nil then
      Exit;
  for i := list.Count - 1 downto 0 do
  begin
    e := TMqttTopicEntry(list[i]);
    if e.Filter = Filter then
        DropEntry(e, Owner);
  end;
end;

procedure TMqttTopicTree.RemoveOwner(const Owner: TCore_Object);
var
  list: TCore_List;
  i: Integer;
begin
  // O(entries of this owner), not O(all subscriptions in the trie): a 100k
  // teardown used to scan 100k entries once per disconnect.
  list := OwnerList(Owner, False);
  if list = nil then
      Exit;
  for i := list.Count - 1 downto 0 do
      DropEntry(TMqttTopicEntry(list[i]), Owner);
  list.Free;
  FByOwner.Put(Pointer(Owner), nil);
end;

procedure TMqttTopicTree.AddEntries(const Node: TMqttTrieNode; const List: TCore_List);
var
  i: Integer;
begin
  for i := 0 to Node.Entries.Count - 1 do
      List.Add(Node.Entries[i]);
end;

procedure TMqttTopicTree.MatchNode(const Node: TMqttTrieNode; const Levels: TMqttStringArray;
  const Index: Integer; const List: TCore_List; const WildcardAllowed: Boolean);
var
  h, p, exact: TMqttTrieNode;
begin
  // '#' child matches any remainder, including zero levels.
  h := Node.ChildByName('#');
  if (h <> nil) and WildcardAllowed then
      AddEntries(h, List);

  if Index > High(Levels) then
  begin
    AddEntries(Node, List);
    Exit;
  end;

  // Literal level.
  if (Levels[Index] <> '+') and (Levels[Index] <> '#') then
  begin
    exact := Node.ChildByName(Levels[Index]);
    if exact <> nil then
        MatchNode(exact, Levels, Index + 1, List, True);
  end;

  // Single level wildcard.
  if WildcardAllowed then
  begin
    p := Node.ChildByName('+');
    if p <> nil then
        MatchNode(p, Levels, Index + 1, List, True);
  end;
end;

procedure TMqttTopicTree.Match(const Topic: TMqttText; const List: TCore_List);
var
  levels: TMqttStringArray;
  allowWildcard: Boolean;
begin
  levels := MqttSplitTopic(Topic);
  // Topics starting with '$' must not be matched by a leading wildcard.
  allowWildcard := not ((Length(MqttTextBytes(Topic)) > 0) and (ByteAt(MqttTextBytes(Topic), 0) = Ord('$')));
  MatchNode(FRoot, levels, 0, List, allowWildcard);
end;

procedure TMqttTopicTree.RetainedSubtree(const Node: TMqttTrieNode; const List: TCore_List;
  const IncludeSelf: Boolean; const SkipDollar: Boolean);
var
  i: Integer;
  nm: TMqttText;
  child: TMqttTrieNode;
begin
  if IncludeSelf and (Node.Retained <> nil) then
      List.Add(Node.Retained);
  // NOTE: a hash map has holes, so iterate over the capacity, not the count.
  for i := 0 to Node.Map.Capacity - 1 do
  begin
    child := Node.ChildByIndex(i, nm);
    if child = nil then
        Continue;
    // A wildcard at the first level must not expose '$SYS' style topics.
    if SkipDollar and (nm <> '') and (ByteAt(MqttTextBytes(nm), 0) = Ord('$')) then
        Continue;
    RetainedSubtree(child, List, True, False);
  end;
end;

procedure TMqttTopicTree.RetainedNode(const Node: TMqttTrieNode; const Levels: TMqttStringArray;
  const Index: Integer; const List: TCore_List);
var
  i: Integer;
  nm: TMqttText;
  child: TMqttTrieNode;
  atTop: Boolean;
begin
  atTop := Index = 0;
  if Index > High(Levels) then
  begin
    if Node.Retained <> nil then
        List.Add(Node.Retained);
    child := Node.ChildByName('#');
    if child <> nil then
        RetainedSubtree(child, List, True, False);
    Exit;
  end;

  if Levels[Index] = '#' then
  begin
    // "a/#" matches "a" itself and every descendant; at the root '#' must
    // skip '$' topics.
    RetainedSubtree(Node, List, True, atTop);
    Exit;
  end;

  if Levels[Index] = '+' then
  begin
    for i := 0 to Node.Map.Capacity - 1 do
    begin
      child := Node.ChildByIndex(i, nm);
      if (child = nil) or (nm = '#') then
          Continue;
      if atTop and (nm <> '') and (ByteAt(MqttTextBytes(nm), 0) = Ord('$')) then
          Continue;
      RetainedNode(child, Levels, Index + 1, List);
    end;
    Exit;
  end;

  child := Node.ChildByName(Levels[Index]);
  if child <> nil then
      RetainedNode(child, Levels, Index + 1, List);
end;

procedure TMqttTopicTree.RetainedFor(const Filter: TMqttText; const List: TCore_List);
var
  levels: TMqttStringArray;
  group, real: TMqttText;
begin
  if not MqttParseSharedFilter(Filter, group, real) then
      Exit;
  levels := MqttSplitTopic(real);
  RetainedNode(FRoot, levels, 0, List);
end;

procedure TMqttTopicTree.SetRetained(const Topic: TMqttText; const Msg: TMqttMessage);
var
  levels: TMqttStringArray;
  node: TMqttTrieNode;
begin
  if not MqttValidateTopicName(Topic) then
      raise EMqttException.CreateRC('invalid topic name: ' + Topic, MQTT_RC_TOPIC_NAME_INVALID);
  levels := MqttSplitTopic(Topic);
  node := WalkTo(levels, Msg <> nil);
  if node = nil then
      Exit;
  if node.Retained <> nil then
  begin
    node.Retained.Free;
    node.Retained := nil;
    Dec(FRetainedCount);
  end;
  if Msg <> nil then
  begin
    node.Retained := Msg;
    Inc(FRetainedCount);
  end;
end;

function TMqttTopicTree.GetRetained(const Topic: TMqttText): TMqttMessage;
var
  levels: TMqttStringArray;
  node: TMqttTrieNode;
begin
  levels := MqttSplitTopic(Topic);
  node := WalkTo(levels, False);
  if node = nil then
      Result := nil
  else
      Result := node.Retained;
end;

function TMqttTopicTree.RetainedCount: Integer;
begin
  Result := FRetainedCount;
end;

function TMqttTopicTree.SubscriptionCount: Integer;
begin
  Result := FSubCount;
end;

end.
