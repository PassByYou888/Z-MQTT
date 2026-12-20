{
  Z.MQTT.Buffer - growable byte buffer and ring byte queue.

  The buffer is the single place where MQTT wire encoding primitives live:
  big endian integers, the MQTT variable byte integer, UTF-8 strings and
  length prefixed binary data. Keeping them here makes the packet codec short
  and the edge cases testable in isolation.

  All read routines validate bounds and raise EMqttProtocolError, so a
  malformed peer packet can never walk past the buffer.
}

unit Z.MQTT.Buffer;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  SysUtils, Z.Core, Z.MQTT.Types;

type
  /// Growable byte buffer with a read cursor supplied by the caller.
  TMqttBuf = class(TCore_Object_Intermediate)
  private
    FData: TBytes;
    FSize: Integer;
    procedure Ensure(const Needed: Integer);
  public
    constructor Create(const InitialCapacity: Integer = 256);
    procedure Clear;
    /// Releases the internal array (useful before handing data to a queue).
    procedure Reset;

    procedure Append(const Buf: Pointer; const Len: Integer); overload;
    procedure Append(const Other: TMqttBuf); overload;
    procedure AppendByte(const B: Byte);
    procedure AppendU16(const V: Word);
    procedure AppendU32(const V: UInt32);
    procedure AppendVarInt(const V: UInt32);
    procedure AppendUtf8(const S: TMqttText);
    procedure AppendUtf8Raw(const B: TBytes);
    procedure AppendBin(const B: TBytes);
    procedure AppendZeros(const Count: Integer);

    function ReadByte(var Pos: Integer): Byte;
    function ReadU16(var Pos: Integer): Word;
    function ReadU32(var Pos: Integer): UInt32;
    function ReadVarInt(var Pos: Integer): UInt32;
    function ReadUtf8(var Pos: Integer): TMqttText;
    function ReadBin(var Pos: Integer): TBytes;
    procedure ReadRaw(var Pos: Integer; const Dest: Pointer; const Len: Integer);
    function Remaining(const Pos: Integer): Integer;

    function ToBytes: TBytes;
    function ToHex(const MaxBytes: Integer = 64): string;

    property Data: TBytes read FData;
    property Size: Integer read FSize;
  end;

  /// FIFO byte queue used for socket output and input accumulation.
  /// Storage is a single ring; growth doubles capacity.
  TMqttByteQueue = class(TCore_Object_Intermediate)
  private
    FData: TBytes;
    FCap: Integer;
    FHead: Integer;
    FCount: Integer;
    procedure Grow(const Needed: Integer);
  public
    constructor Create(const InitialCapacity: Integer = 4096);
    procedure Clear;
    procedure Write(const Buf: Pointer; const Len: Integer); overload;
    procedure WriteByte(const B: Byte); overload;
    /// Copies up to MaxLen bytes into Dest; returns bytes copied.
    function Read(const Dest: Pointer; const MaxLen: Integer): Integer;
    /// Returns a pointer to the first contiguous run without consuming it.
    function Peek(out Len: Integer): PByte;
procedure Compact;
    procedure Skip(const Len: Integer);
    function ToBytes: TBytes;
    property Count: Integer read FCount;
  end;

{ Standalone helpers ------------------------------------------------------ }

/// Number of bytes the MQTT variable byte integer occupies (1..4).
function MqttVarIntSize(const V: UInt32): Integer;
/// Encodes V into Dest, returns bytes written (1..4). Dest must have 4 bytes.
function MqttEncodeVarInt(const V: UInt32; const Dest: PByte): Integer;
/// Decodes a varint from Buf. Returns False when truncated or malformed.
function MqttDecodeVarInt(const Buf: PByte; const Len: Integer;
  out Value: UInt32; out Consumed: Integer): Boolean;

implementation

{ TMqttBuf --------------------------------------------------------------- }

constructor TMqttBuf.Create(const InitialCapacity: Integer);
begin
  inherited Create;
  SetLength(FData, InitialCapacity);
  FSize := 0;
end;

procedure TMqttBuf.Ensure(const Needed: Integer);
var
  newCap: Integer;
begin
  if Needed <= Length(FData) then
      Exit;
  newCap := Length(FData);
  if newCap < 64 then
      newCap := 64;
  while newCap < Needed do
      newCap := newCap * 2;
  SetLength(FData, newCap);
end;

procedure TMqttBuf.Clear;
begin
  FSize := 0;
end;

procedure TMqttBuf.Reset;
begin
  FSize := 0;
  SetLength(FData, 0);
end;

procedure TMqttBuf.Append(const Buf: Pointer; const Len: Integer);
begin
  if Len <= 0 then
      Exit;
  Ensure(FSize + Len);
  CopyPtr(Buf, @FData[FSize], Len);
  Inc(FSize, Len);
end;

procedure TMqttBuf.Append(const Other: TMqttBuf);
begin
  if (Other = nil) or (Other.Size = 0) then
      Exit;
  Append(@Other.FData[0], Other.Size);
end;

procedure TMqttBuf.AppendByte(const B: Byte);
begin
  Ensure(FSize + 1);
  FData[FSize] := B;
  Inc(FSize);
end;

procedure TMqttBuf.AppendU16(const V: Word);
begin
  Ensure(FSize + 2);
  FData[FSize] := Byte(V shr 8);
  FData[FSize + 1] := Byte(V and $FF);
  Inc(FSize, 2);
end;

procedure TMqttBuf.AppendU32(const V: UInt32);
begin
  Ensure(FSize + 4);
  FData[FSize] := Byte(V shr 24);
  FData[FSize + 1] := Byte((V shr 16) and $FF);
  FData[FSize + 2] := Byte((V shr 8) and $FF);
  FData[FSize + 3] := Byte(V and $FF);
  Inc(FSize, 4);
end;

procedure TMqttBuf.AppendVarInt(const V: UInt32);
var
  tmp: array [0 .. 3] of Byte;
  n: Integer;
begin
  n := MqttEncodeVarInt(V, @tmp[0]);
  Append(@tmp[0], n);
end;

procedure TMqttBuf.AppendUtf8(const S: TMqttText);
var
  B: TBytes;
begin
  // .Bytes is the UTF-8 form of the Z string type, so this is the only place
  // where the characters of a topic become wire bytes.
  B := MqttTextBytes(S);
  AppendUtf8Raw(B);
end;

procedure TMqttBuf.AppendUtf8Raw(const B: TBytes);
var
  n: Integer;
begin
  n := Length(B);
  if n > 65535 then
      raise EMqttProtocolError.Create('UTF-8 string exceeds 65535 bytes');
  AppendU16(Word(n));
  if n > 0 then
      Append(@B[0], n);
end;

procedure TMqttBuf.AppendBin(const B: TBytes);
begin
  if Length(B) > 65535 then
      raise EMqttProtocolError.Create('Binary data exceeds 65535 bytes');
  AppendU16(Word(Length(B)));
  if Length(B) > 0 then
      Append(@B[0], Length(B));
end;

procedure TMqttBuf.AppendZeros(const Count: Integer);
begin
  if Count <= 0 then
      Exit;
  Ensure(FSize + Count);
  FillPtr(@FData[FSize], Count, 0);
  Inc(FSize, Count);
end;

function TMqttBuf.ReadByte(var Pos: Integer): Byte;
begin
  if Pos < 0 then
      raise EMqttProtocolError.Create('negative read position');
  if Pos + 1 > FSize then
      raise EMqttProtocolError.Create('packet truncated while reading byte');
  Result := FData[Pos];
  Inc(Pos);
end;

function TMqttBuf.ReadU16(var Pos: Integer): Word;
begin
  if (Pos < 0) or (Pos + 2 > FSize) then
      raise EMqttProtocolError.Create('packet truncated while reading u16');
  Result := Word(FData[Pos]) shl 8 or Word(FData[Pos + 1]);
  Inc(Pos, 2);
end;

function TMqttBuf.ReadU32(var Pos: Integer): UInt32;
begin
  if (Pos < 0) or (Pos + 4 > FSize) then
      raise EMqttProtocolError.Create('packet truncated while reading u32');
  Result := UInt32(FData[Pos]) shl 24 or UInt32(FData[Pos + 1]) shl 16 or
    UInt32(FData[Pos + 2]) shl 8 or UInt32(FData[Pos + 3]);
  Inc(Pos, 4);
end;

function TMqttBuf.ReadVarInt(var Pos: Integer): UInt32;
var
  consumed: Integer;
begin
  if Pos < 0 then
      raise EMqttProtocolError.Create('negative read position');
  if not MqttDecodeVarInt(@FData[Pos], FSize - Pos, Result, consumed) then
      raise EMqttProtocolError.Create('malformed variable byte integer');
  Inc(Pos, consumed);
end;

function TMqttBuf.ReadUtf8(var Pos: Integer): TMqttText;
var
  n: Integer;
  B: TBytes;
begin
  n := ReadU16(Pos);
  if Pos + n > FSize then
      raise EMqttProtocolError.Create('packet truncated while reading string');
  if n > 0 then
  begin
    if not MqttIsValidUtf8(@FData[Pos], n) then
        raise EMqttProtocolError.Create('invalid UTF-8 in string field');
    SetLength(B, n);
    CopyPtr(@FData[Pos], @B[0], n);
    Result := MqttTextFromBytes(B);
  end
  else
      Result.Len := 0;
  Inc(Pos, n);
end;

function TMqttBuf.ReadBin(var Pos: Integer): TBytes;
var
  n: Integer;
begin
  n := ReadU16(Pos);
  if Pos + n > FSize then
      raise EMqttProtocolError.Create('packet truncated while reading binary');
  SetLength(Result, n);
  if n > 0 then
  begin
    CopyPtr(@FData[Pos], @Result[0], n);
    Inc(Pos, n);
  end;
end;

procedure TMqttBuf.ReadRaw(var Pos: Integer; const Dest: Pointer; const Len: Integer);
begin
  if (Len < 0) or (Pos + Len > FSize) then
      raise EMqttProtocolError.Create('packet truncated while reading raw bytes');
  if Len > 0 then
  begin
    CopyPtr(@FData[Pos], Dest, Len);
    Inc(Pos, Len);
  end;
end;

function TMqttBuf.Remaining(const Pos: Integer): Integer;
begin
  Result := FSize - Pos;
end;

function TMqttBuf.ToBytes: TBytes;
begin
  SetLength(Result, FSize);
  if FSize > 0 then
      CopyPtr(@FData[0], @Result[0], FSize);
end;

function TMqttBuf.ToHex(const MaxBytes: Integer): string;
begin
  if FSize = 0 then
      Result := ''
  else
      Result := MqttHex(@FData[0], FSize, MaxBytes);
end;

{ TMqttByteQueue --------------------------------------------------------- }

constructor TMqttByteQueue.Create(const InitialCapacity: Integer);
begin
  inherited Create;
  FCap := InitialCapacity;
  if FCap < 64 then
      FCap := 64;
  SetLength(FData, FCap);
  FHead := 0;
  FCount := 0;
end;

procedure TMqttByteQueue.Clear;
begin
  FHead := 0;
  FCount := 0;
end;

procedure TMqttByteQueue.Grow(const Needed: Integer);
var
  newCap, firstLen: Integer;
  tmp: TBytes;
begin
  if Needed <= FCap then
      Exit;
  newCap := FCap;
  while newCap < Needed do
      newCap := newCap * 2;
  SetLength(tmp, newCap);
  if FCount > 0 then
  begin
    firstLen := FCap - FHead;
    if firstLen > FCount then
        firstLen := FCount;
    CopyPtr(@FData[FHead], @tmp[0], firstLen);
    if FCount > firstLen then
        CopyPtr(@FData[0], @tmp[firstLen], FCount - firstLen);
  end;
  FData := tmp;
  FCap := newCap;
  FHead := 0;
end;

procedure TMqttByteQueue.Write(const Buf: Pointer; const Len: Integer);
var
  tail, firstLen: Integer;
begin
  if Len <= 0 then
      Exit;
  Grow(FCount + Len);
  tail := (FHead + FCount) mod FCap;
  firstLen := FCap - tail;
  if firstLen > Len then
      firstLen := Len;
  CopyPtr(Buf, @FData[tail], firstLen);
  if Len > firstLen then
      CopyPtr(Pointer(PByte(Buf) + firstLen), @FData[0], Len - firstLen);
  Inc(FCount, Len);
end;

procedure TMqttByteQueue.WriteByte(const B: Byte);
begin
  Write(@B, 1);
end;

function TMqttByteQueue.Read(const Dest: Pointer; const MaxLen: Integer): Integer;
var
  firstLen: Integer;
begin
  Result := FCount;
  if Result > MaxLen then
      Result := MaxLen;
  if Result <= 0 then
      Exit;
  firstLen := FCap - FHead;
  if firstLen > Result then
      firstLen := Result;
  CopyPtr(@FData[FHead], Dest, firstLen);
  if Result > firstLen then
      CopyPtr(@FData[0], Pointer(PByte(Dest) + firstLen), Result - firstLen);
  Skip(Result);
end;

procedure TMqttByteQueue.Compact;
var
  tmp: TBytes;
  firstLen: Integer;
begin
  if (FCount = 0) or (FHead = 0) then
      Exit;
  SetLength(tmp, FCount);
  firstLen := FCap - FHead;
  if firstLen > FCount then
      firstLen := FCount;
  CopyPtr(@FData[FHead], @tmp[0], firstLen);
  if FCount > firstLen then
      CopyPtr(@FData[0], @tmp[firstLen], FCount - firstLen);
  CopyPtr(@tmp[0], @FData[0], FCount);
  FHead := 0;
end;

function TMqttByteQueue.Peek(out Len: Integer): PByte;
var
  firstLen: Integer;
begin
  Len := 0;
  if FCount = 0 then
  begin
    Result := nil;
    Exit;
  end;
  firstLen := FCap - FHead;
  if firstLen > FCount then
      firstLen := FCount;
  Len := firstLen;
  Result := @FData[FHead];
end;

procedure TMqttByteQueue.Skip(const Len: Integer);
begin
  if Len <= 0 then
      Exit;
  if Len >= FCount then
  begin
    FHead := 0;
    FCount := 0;
    Exit;
  end;
  FHead := (FHead + Len) mod FCap;
  Dec(FCount, Len);
end;

function TMqttByteQueue.ToBytes: TBytes;
var
  firstLen: Integer;
begin
  SetLength(Result, FCount);
  if FCount = 0 then
      Exit;
  firstLen := FCap - FHead;
  if firstLen > FCount then
      firstLen := FCount;
  CopyPtr(@FData[FHead], @Result[0], firstLen);
  if FCount > firstLen then
      CopyPtr(@FData[0], @Result[firstLen], FCount - firstLen);
end;

{ VarInt helpers --------------------------------------------------------- }

function MqttVarIntSize(const V: UInt32): Integer;
begin
  if V < 128 then
      Result := 1
  else if V < 16384 then
      Result := 2
  else if V < 2097152 then
      Result := 3
  else if V <= MQTT_MAX_REMAINING_LENGTH then
      Result := 4
  else
      raise EMqttProtocolError.CreateFmt('variable byte integer out of range: %u', [V]);
end;

function MqttEncodeVarInt(const V: UInt32; const Dest: PByte): Integer;
var
  X: UInt32;
  n: Integer;
  B: Byte;
begin
  if V > MQTT_MAX_REMAINING_LENGTH then
      raise EMqttProtocolError.CreateFmt('variable byte integer out of range: %u', [V]);
  X := V;
  n := 0;
  repeat
    B := Byte(X and $7F);
    X := X shr 7;
    if X > 0 then
        B := B or $80;
    Dest[n] := B;
    Inc(n);
  until X = 0;
  Result := n;
end;

function MqttDecodeVarInt(const Buf: PByte; const Len: Integer;
  out Value: UInt32; out Consumed: Integer): Boolean;
var
  i: Integer;
  B: Byte;
  multiplier: UInt32;
begin
  Value := 0;
  Consumed := 0;
  multiplier := 1;
  i := 0;
  while i < Len do
  begin
    if i >= 4 then
        Exit(False); // more than 4 continuation bytes
    B := Buf[i];
    Value := Value + UInt32(B and $7F) * multiplier;
    if (B and $80) = 0 then
    begin
      // MQTT forbids non-minimal encodings such as 0x80 0x00.
      if (i > 0) and (B = 0) then
          Exit(False);
      Consumed := i + 1;
      Exit(True);
    end;
    multiplier := multiplier * 128;
    Inc(i);
  end;
  Result := False; // truncated
end;

end.
