{
  Z.MQTT.Packet - control packet model plus MQTT 3.1/3.1.1/5.0 codec.

  Layout of the unit follows the wire format:
    fixed header (type/flags + variable byte remaining length)
    variable header (type specific)
    payload (type specific)

  Every decode path is bounds checked through TMqttBuf. Malformed peers raise
  EMqttProtocolError and the caller is expected to close the connection.

  The object is a "fat record" holding fields of all packet types; the encoder
  and decoder only touch the subset that belongs to PacketType. This avoids an
  inheritance tree that would force many small allocations in the hot path.
}

unit Z.MQTT.Packet;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

uses
{$IFDEF FPC}
  Z.UPascalStrings,
{$ENDIF}
  SysUtils, Z.Core, Z.MQTT.Types, Z.MQTT.Buffer;

type
  TMqttPacket = class(TCore_Object_Intermediate)
  public
    PacketType: TMqttPacketType;
    Flags: Byte;

    // CONNECT
    ProtocolName: TMqttText;
    ProtocolLevel: Byte;
    ConnectFlags: Byte;
    KeepAlive: Word;
    ClientID: TMqttText;
    WillTopic: TMqttText;
    WillPayload: TBytes;
    WillQoS: TMqttQoS;
    WillRetain: Boolean;
    WillProps: TMqttPropertyArray;
    UserName: TMqttText;
    Password: TMqttText;
    PasswordBin: TBytes;
    CleanStart: Boolean;

    // CONNACK
    SessionPresent: Boolean;
    ReasonCode: Byte;

    // PUBLISH
    Topic: TMqttText;
    PacketID: Word;
    QoS: TMqttQoS;
    Retain: Boolean;
    Dup: Boolean;
    Payload: TBytes;

    // SUBSCRIBE / UNSUBSCRIBE (unsubscribe only uses Filter)
    Subscriptions: TMqttSubscriptionArray;

    // SUBACK / UNSUBACK reason codes (0x80 style in 3.1.1)
    ReasonCodes: TBytes;

    // MQTT 5 properties of the current packet's variable header
    Props: TMqttPropertyArray;

    // Diagnostics: remaining length as read from the wire.
    RawRemainingLength: Integer;

    constructor Create(const APacketType: TMqttPacketType);
    destructor Destroy; override;

    /// Serializes the packet for the given protocol version.
    function Encode(const Version: TMqttVersion): TBytes;

    /// Appends the serialized packet to an existing byte queue.
    procedure EncodeTo(const Queue: TMqttByteQueue; const Version: TMqttVersion);

    /// Human readable one line summary, used by logs only.
    function Describe: string;

    /// True when the packet carries a reason code field (v5 short forms).
    function HasReasonCode: Boolean;
  end;

{ Framer ---------------------------------------------------------------- }

/// Examines a raw byte run and reports the total length of the first complete
/// Reads the protocol level byte out of a raw CONNECT frame. The broker needs
/// it before decoding, because property parsing depends on the version.
/// Returns False when the buffer does not hold a complete CONNECT header.
function MqttPeekConnectLevel(const Data: PByte; const Len: Integer; out Level: Byte): Boolean;

/// MQTT packet. Returns False when more bytes are needed or the header is
/// malformed (Malformed = True in the latter case).
function MqttPeekFrame(const Data: PByte; const Len: Integer;
  const MaxPacketSize: Integer; out TotalLen: Integer; out Malformed: Boolean): Boolean;

/// Decodes exactly one packet from Data[0..Len-1]. The caller must have
/// validated the frame with MqttPeekFrame first.
function MqttDecodePacket(const Data: PByte; const Len: Integer;
  const Version: TMqttVersion; const MaxPacketSize: Integer): TMqttPacket;

// Packet type helpers
function MqttFixedFlagsFor(const T: TMqttPacketType): Byte;

implementation

{ TMqttPacket ------------------------------------------------------------ }

constructor TMqttPacket.Create(const APacketType: TMqttPacketType);
begin
  inherited Create;
  PacketType := APacketType;
  Flags := MqttFixedFlagsFor(APacketType);
  ProtocolName := 'MQTT';
  ProtocolLevel := 4;
  ConnectFlags := 0;
  KeepAlive := 60;
  ClientID.Clear;
  WillTopic.Clear;
  SetLength(WillPayload, 0);
  WillQoS := mqAtMostOnce;
  WillRetain := False;
  SetLength(WillProps, 0);
  UserName.Clear;
  Password.Clear;
  SetLength(PasswordBin, 0);
  CleanStart := True;
  SessionPresent := False;
  ReasonCode := MQTT_RC_SUCCESS;
  Topic.Clear;
  PacketID := 0;
  QoS := mqAtMostOnce;
  Retain := False;
  Dup := False;
  SetLength(Payload, 0);
  SetLength(Subscriptions, 0);
  SetLength(ReasonCodes, 0);
  SetLength(Props, 0);
  RawRemainingLength := 0;
end;

destructor TMqttPacket.Destroy;
begin
  inherited Destroy;
end;

function TMqttPacket.HasReasonCode: Boolean;
begin
  Result := (PacketType in [mptPubAck, mptPubRec, mptPubRel, mptPubComp,
    mptDisconnect, mptAuth]) and True;
end;

function TMqttPacket.Describe: string;
begin
  Result := MqttPacketTypeName(PacketType);
  case PacketType of
    mptConnect:
      Result := Result + Format(' client="%s" keepalive=%d clean=%s will=%s',
        [MqttNativeText(ClientID), KeepAlive, BoolToStr(CleanStart, True), BoolToStr(WillTopic <> '', True)]);
    mptConnAck:
      Result := Result + Format(' rc=0x%.2x session=%s', [ReasonCode, BoolToStr(SessionPresent, True)]);
    mptPublish:
      Result := Result + Format(' topic="%s" %s pid=%d retain=%s dup=%s bytes=%d',
        [MqttNativeText(Topic), MqttQoSName(QoS), PacketID, BoolToStr(Retain, True),
        BoolToStr(Dup, True), Length(Payload)]);
    mptPubAck, mptPubRec, mptPubRel, mptPubComp:
      Result := Result + Format(' pid=%d rc=0x%.2x', [PacketID, ReasonCode]);
    mptSubscribe, mptUnsubscribe:
      Result := Result + Format(' pid=%d filters=%d', [PacketID, Length(Subscriptions)]);
    mptSubAck, mptUnsubAck:
      Result := Result + Format(' pid=%d codes=%d', [PacketID, Length(ReasonCodes)]);
    mptDisconnect, mptAuth:
      Result := Result + Format(' rc=0x%.2x', [ReasonCode]);
  end;
end;

{ Property codec --------------------------------------------------------- }

procedure EncodeProps(const Buf: TMqttBuf; const Props: TMqttPropertyArray);
var
  i: Integer;
  body: TMqttBuf;
  p: TMqttProperty;
begin
  body := TMqttBuf.Create(64);
  try
    for i := 0 to High(Props) do
    begin
      p := Props[i];
      body.AppendByte(p.ID);
      case MqttPropertyTypeOf(p.ID) of
        mptByte: body.AppendByte(Byte(p.Num));
        mptTwoByte: body.AppendU16(Word(p.Num));
        mptFourByte: body.AppendU32(p.Num);
        mptVarInt: body.AppendVarInt(p.Num);
        mptBinary: body.AppendBin(p.Bin);
        mptUtf8: body.AppendUtf8(p.Str1);
        mptUtf8Pair:
          begin
            body.AppendUtf8(p.Str1);
            body.AppendUtf8(p.Str2);
          end;
      end;
    end;
    Buf.AppendVarInt(UInt32(body.Size));
    Buf.Append(body);
  finally
      body.Free;
  end;
end;

function DecodeProps(const Buf: TMqttBuf; var Pos: Integer;
  const Version: TMqttVersion; const PacketType: TMqttPacketType): TMqttPropertyArray;
var
  totalLen, stop: Integer;
  id: Byte;
  p: TMqttProperty;
  i: Integer;
  dup: Boolean;
begin
  SetLength(Result, 0);
  if Version <> mvMqtt5 then
      Exit;
  totalLen := Integer(Buf.ReadVarInt(Pos));
  if Pos + totalLen > Buf.Size then
      raise EMqttProtocolError.Create('property block exceeds packet');
  stop := Pos + totalLen;
  while Pos < stop do
  begin
    id := Buf.ReadByte(Pos);
    if not MqttPropertyAllowed(id, PacketType) then
        raise EMqttProtocolError.CreateFmt('property 0x%.2x not allowed in %s',
          [id, MqttPacketTypeName(PacketType)]);

    // Duplicate detection: only user properties and subscription identifiers
    // may appear more than once.
    dup := False;
    if (id <> MQTT_PROP_USER_PROPERTY) and (id <> MQTT_PROP_SUBSCRIPTION_IDENTIFIER) then
        for i := 0 to High(Result) do
          if Result[i].ID = id then
          begin
            dup := True;
            Break;
          end;
    if dup then
        raise EMqttProtocolError.CreateFmt('duplicate property 0x%.2x', [id]);

    p.ID := id;
    p.Num := 0;
    SetLength(p.Bin, 0);
    p.Str1.Clear;
    p.Str2.Clear;
    case MqttPropertyTypeOf(id) of
      mptByte: p.Num := Buf.ReadByte(Pos);
      mptTwoByte: p.Num := Buf.ReadU16(Pos);
      mptFourByte: p.Num := Buf.ReadU32(Pos);
      mptVarInt: p.Num := Buf.ReadVarInt(Pos);
      mptBinary: p.Bin := Buf.ReadBin(Pos);
      mptUtf8: p.Str1 := Buf.ReadUtf8(Pos);
      mptUtf8Pair:
        begin
          p.Str1 := Buf.ReadUtf8(Pos);
          p.Str2 := Buf.ReadUtf8(Pos);
        end;
    end;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := p;
  end;
  if Pos <> stop then
      raise EMqttProtocolError.Create('property block length mismatch');
end;

{ Fixed header ----------------------------------------------------------- }

function MqttFixedFlagsFor(const T: TMqttPacketType): Byte;
begin
  // MQTT 3.1.1 table 2.2: PUBREL, SUBSCRIBE and UNSUBSCRIBE carry 0x02, all
  // other fixed header flag bits are reserved and must be zero.
  case T of
    mptPubRel, mptSubscribe, mptUnsubscribe: Result := $02;
  else
    Result := $00;
  end;
end;

function MqttPeekConnectLevel(const Data: PByte; const Len: Integer; out Level: Byte): Boolean;
var
  value: UInt32;
  consumed, ofs, nameLen: Integer;
begin
  Result := False;
  Level := 0;
  if (Data = nil) or (Len < 4) or ((Data[0] shr 4) <> Ord(mptConnect)) then
      Exit;
  if not MqttDecodeVarInt(Data + 1, Len - 1, value, consumed) then
      Exit;
  ofs := 1 + consumed;
  if ofs + 2 > Len then
      Exit;
  nameLen := (Data[ofs] shl 8) or Data[ofs + 1];
  if (nameLen < 4) or (nameLen > 16) or (ofs + 2 + nameLen + 1 > Len) then
      Exit;
  Level := Data[ofs + 2 + nameLen];
  Result := True;
end;

function MqttPeekFrame(const Data: PByte; const Len: Integer;
  const MaxPacketSize: Integer; out TotalLen: Integer; out Malformed: Boolean): Boolean;
var
  value: UInt32;
  consumed, headerLen: Integer;
begin
  TotalLen := 0;
  Malformed := False;
  if Len < 2 then
      Exit(False);
  if not MqttDecodeVarInt(PByte(Data) + 1, Len - 1, value, consumed) then
  begin
    // Truncated varint is not malformed until 4 bytes are present.
    if Len - 1 >= 4 then
        Malformed := True;
    Exit(False);
  end;
  headerLen := 1 + consumed;
  if (MaxPacketSize > 0) and (Int64(value) + headerLen > MaxPacketSize) then
  begin
    Malformed := True;
    Exit(False);
  end;
  TotalLen := headerLen + Integer(value);
  Result := Len >= TotalLen;
end;

{ Decoding --------------------------------------------------------------- }

function MqttDecodePacket(const Data: PByte; const Len: Integer;
  const Version: TMqttVersion; const MaxPacketSize: Integer): TMqttPacket;
var
  b0, flags: Byte;
  ptype: TMqttPacketType;
  remLen, totalLen, consumed: Integer;
  remLenU: UInt32;
  body: TMqttBuf;
  pos, i, n: Integer;
  protoLevel, cflags: Byte;
  wq: Byte;
  opt: Byte;
  sub: TMqttSubscription;
  code: Byte;
begin
  if Len < 2 then
      raise EMqttProtocolError.Create('packet too short');

  b0 := Data[0];
  ptype := TMqttPacketType(b0 shr 4);
  flags := b0 and $0F;
  if ptype = mptReserved0 then
      raise EMqttProtocolError.Create('reserved packet type 0');

  if not MqttDecodeVarInt(Data + 1, Len - 1, remLenU, consumed) then
      raise EMqttProtocolError.Create('malformed remaining length');
  remLen := Integer(remLenU);
  totalLen := 1 + consumed + remLen;
  if totalLen > Len then
      raise EMqttProtocolError.Create('packet truncated');
  if (MaxPacketSize > 0) and (totalLen > MaxPacketSize) then
      raise EMqttException.CreateRC('packet exceeds maximum packet size', MQTT_RC_PACKET_TOO_LARGE);

  // Fixed header flag validation.
  if ptype = mptPublish then
  begin
    if ((flags shr 1) and 3) = 3 then
        raise EMqttProtocolError.Create('PUBLISH with QoS 3');
    if (((flags shr 1) and 3) = 0) and ((flags and 8) <> 0) then
        raise EMqttProtocolError.Create('PUBLISH QoS0 must not set DUP');
  end
  else if flags <> MqttFixedFlagsFor(ptype) then
      raise EMqttProtocolError.CreateFmt('invalid fixed header flags for %s',
        [MqttPacketTypeName(ptype)]);

  Result := TMqttPacket.Create(ptype);
  Result.Flags := flags;
  Result.RawRemainingLength := remLen;

  body := TMqttBuf.Create(remLen + 8);
  try
    if remLen > 0 then
        body.Append(Data + 1 + consumed, remLen);
    pos := 0;

    case ptype of
      mptConnect:
        begin
          Result.ProtocolName := body.ReadUtf8(pos);
          protoLevel := body.ReadByte(pos);
          if not(protoLevel in [3, 4, 5]) then
              raise EMqttException.CreateRC('unsupported protocol level',
                MQTT_RC_UNSUPPORTED_PROTOCOL_VERSION);
          // Level 3 uses the legacy "MQIsdp" name, level 4/5 use "MQTT".
          if protoLevel = 3 then
          begin
            if Result.ProtocolName <> 'MQIsdp' then
                raise EMqttProtocolError.CreateFmt('bad protocol name "%s" for level 3',
                  [MqttNativeText(Result.ProtocolName)]);
          end
          else if Result.ProtocolName <> 'MQTT' then
              raise EMqttProtocolError.CreateFmt('unknown protocol name "%s"',
                [MqttNativeText(Result.ProtocolName)]);
          Result.ProtocolLevel := protoLevel;
          cflags := body.ReadByte(pos);
          if (cflags and $01) <> 0 then
              raise EMqttProtocolError.Create('CONNECT reserved flag is set');
          Result.ConnectFlags := cflags;
          Result.CleanStart := (cflags and $02) <> 0;
          Result.WillRetain := (cflags and $20) <> 0;
          wq := (cflags shr 3) and 3;
          if wq = 3 then
              raise EMqttProtocolError.Create('CONNECT will QoS 3');
          Result.WillQoS := TMqttQoS(wq);
          if ((cflags and $04) = 0) and ((cflags and $38) <> 0) then
              raise EMqttProtocolError.Create('will flags set without will flag');
          if (protoLevel = 4) and ((cflags and $40) <> 0) and ((cflags and $80) = 0) then
              raise EMqttProtocolError.Create('password flag without user name flag');

          Result.KeepAlive := body.ReadU16(pos);
          if protoLevel = 5 then
              Result.Props := DecodeProps(body, pos, Version, ptype);
          Result.ClientID := body.ReadUtf8(pos);
          if (cflags and $04) <> 0 then
          begin
            if protoLevel = 5 then
                Result.WillProps := DecodeProps(body, pos, Version, ptype);
            Result.WillTopic := body.ReadUtf8(pos);
            Result.WillPayload := body.ReadBin(pos);
          end;
          if (cflags and $80) <> 0 then
              Result.UserName := body.ReadUtf8(pos);
          if (cflags and $40) <> 0 then
          begin
            Result.PasswordBin := body.ReadBin(pos);
            // Convenience text form; PasswordBin remains authoritative for
            // binary passwords. The bytes are copied straight into the Z
            // string type, so a password in any script survives the trip.
            if Length(Result.PasswordBin) > 0 then
                Result.Password := MqttTextFromBytes(Result.PasswordBin);
          end;
        end;

      mptConnAck:
        begin
          if remLen < 2 then
              raise EMqttProtocolError.Create('CONNACK too short');
          Result.SessionPresent := (body.ReadByte(pos) and $01) <> 0;
          Result.ReasonCode := body.ReadByte(pos);
          if Version = mvMqtt5 then
              Result.Props := DecodeProps(body, pos, Version, ptype);
        end;

      mptPublish:
        begin
          Result.Dup := (flags and $08) <> 0;
          Result.QoS := TMqttQoS((flags shr 1) and 3);
          Result.Retain := (flags and $01) <> 0;
          Result.Topic := body.ReadUtf8(pos);
          if Result.QoS > mqAtMostOnce then
          begin
            Result.PacketID := body.ReadU16(pos);
            if Result.PacketID = 0 then
                raise EMqttProtocolError.Create('PUBLISH packet id 0');
          end;
          if Version = mvMqtt5 then
              Result.Props := DecodeProps(body, pos, Version, ptype);
          n := body.Remaining(pos);
          SetLength(Result.Payload, n);
          if n > 0 then
              body.ReadRaw(pos, @Result.Payload[0], n);
        end;

      mptPubAck, mptPubRec, mptPubRel, mptPubComp:
        begin
          if remLen < 2 then
              raise EMqttProtocolError.Create('ack packet too short');
          Result.PacketID := body.ReadU16(pos);
          if Result.PacketID = 0 then
              raise EMqttProtocolError.Create('ack packet id 0');
          if Version = mvMqtt5 then
          begin
            if body.Remaining(pos) >= 1 then
                Result.ReasonCode := body.ReadByte(pos);
            if body.Remaining(pos) > 0 then
                Result.Props := DecodeProps(body, pos, Version, ptype);
          end;
        end;

      mptSubscribe:
        begin
          Result.PacketID := body.ReadU16(pos);
          if Result.PacketID = 0 then
              raise EMqttProtocolError.Create('SUBSCRIBE packet id 0');
          if Version = mvMqtt5 then
              Result.Props := DecodeProps(body, pos, Version, ptype);
          if body.Remaining(pos) = 0 then
              raise EMqttProtocolError.Create('SUBSCRIBE without filters');
          while body.Remaining(pos) > 0 do
          begin
            sub.Filter := body.ReadUtf8(pos);
            opt := body.ReadByte(pos);
            if Version = mvMqtt5 then
            begin
              if (opt and $C0) <> 0 then
                  raise EMqttProtocolError.Create('SUBSCRIBE reserved option bits set');
              sub.QoS := TMqttQoS(opt and 3);
              sub.NoLocal := (opt and $04) <> 0;
              sub.RetainAsPublished := (opt and $08) <> 0;
              sub.RetainHandling := TMqttRetainHandling((opt shr 4) and 3);
              if Ord(sub.RetainHandling) = 3 then
                  raise EMqttProtocolError.Create('SUBSCRIBE retain handling 3');
            end
            else
            begin
              if (opt and $FC) <> 0 then
                  raise EMqttProtocolError.Create('SUBSCRIBE reserved option bits set');
              sub.QoS := TMqttQoS(opt and 3);
              sub.NoLocal := False;
              sub.RetainAsPublished := False;
              sub.RetainHandling := rhSendAtSubscribe;
            end;
            if (opt and $03) = 3 then
                raise EMqttProtocolError.Create('SUBSCRIBE QoS 3');
            sub.SubscriptionID := MqttGetDWordProperty(Result.Props, MQTT_PROP_SUBSCRIPTION_IDENTIFIER, 0);
            SetLength(Result.Subscriptions, Length(Result.Subscriptions) + 1);
            Result.Subscriptions[High(Result.Subscriptions)] := sub;
          end;
        end;

      mptSubAck:
        begin
          Result.PacketID := body.ReadU16(pos);
          if Version = mvMqtt5 then
              Result.Props := DecodeProps(body, pos, Version, ptype);
          n := body.Remaining(pos);
          SetLength(Result.ReasonCodes, n);
          for i := 0 to n - 1 do
          begin
            code := body.ReadByte(pos);
            Result.ReasonCodes[i] := code;
          end;
        end;

      mptUnsubscribe:
        begin
          Result.PacketID := body.ReadU16(pos);
          if Version = mvMqtt5 then
              Result.Props := DecodeProps(body, pos, Version, ptype);
          if body.Remaining(pos) = 0 then
              raise EMqttProtocolError.Create('UNSUBSCRIBE without filters');
          while body.Remaining(pos) > 0 do
          begin
            sub.Filter := body.ReadUtf8(pos);
            sub.QoS := mqAtMostOnce;
            sub.NoLocal := False;
            sub.RetainAsPublished := False;
            sub.RetainHandling := rhSendAtSubscribe;
            sub.SubscriptionID := 0;
            SetLength(Result.Subscriptions, Length(Result.Subscriptions) + 1);
            Result.Subscriptions[High(Result.Subscriptions)] := sub;
          end;
        end;

      mptUnsubAck:
        begin
          Result.PacketID := body.ReadU16(pos);
          if Version = mvMqtt5 then
          begin
            Result.Props := DecodeProps(body, pos, Version, ptype);
            n := body.Remaining(pos);
            SetLength(Result.ReasonCodes, n);
            for i := 0 to n - 1 do
                Result.ReasonCodes[i] := body.ReadByte(pos);
          end;
        end;

      mptPingReq, mptPingResp:
        begin
          if remLen <> 0 then
              raise EMqttProtocolError.Create('PING packet must be empty');
        end;

      mptDisconnect:
        begin
          if Version = mvMqtt5 then
          begin
            if body.Remaining(pos) > 0 then
                Result.ReasonCode := body.ReadByte(pos);
            if body.Remaining(pos) > 0 then
                Result.Props := DecodeProps(body, pos, Version, ptype);
          end
          else if remLen <> 0 then
              raise EMqttProtocolError.Create('DISCONNECT must be empty in 3.1.1');
        end;

      mptAuth:
        begin
          if Version <> mvMqtt5 then
              raise EMqttProtocolError.Create('AUTH is only valid in MQTT 5');
          if body.Remaining(pos) > 0 then
              Result.ReasonCode := body.ReadByte(pos);
          if body.Remaining(pos) > 0 then
              Result.Props := DecodeProps(body, pos, Version, ptype);
        end;
    else
      raise EMqttProtocolError.CreateFmt('unhandled packet type %d', [Ord(ptype)]);
    end;

    if body.Remaining(pos) <> 0 then
        raise EMqttProtocolError.CreateFmt('%s has %d trailing bytes',
          [MqttPacketTypeName(ptype), body.Remaining(pos)]);
  finally
      body.Free;
  end;
end;

{ Encoding --------------------------------------------------------------- }

function TMqttPacket.Encode(const Version: TMqttVersion): TBytes;
var
  body: TMqttBuf;
  header: TMqttBuf;
  b0, cflags: Byte;
  i: Integer;
  opt: Byte;
begin
  body := TMqttBuf.Create(256);
  header := TMqttBuf.Create(8);
  try
    // Fixed header: type in the high nibble, mandatory flags in the low nibble
    // (PUBREL/SUBSCRIBE/UNSUBSCRIBE must carry 0x02, PUBLISH bits are set below).
    b0 := (Byte(Ord(PacketType)) shl 4) or MqttFixedFlagsFor(PacketType);

    case PacketType of
      mptConnect:
        begin
          body.AppendUtf8(ProtocolName);
          body.AppendByte(MqttVersionLevel(Version));
          cflags := 0;
          if CleanStart then
              cflags := cflags or $02;
          if WillTopic <> '' then
          begin
            cflags := cflags or $04;
            cflags := cflags or (Byte(WillQoS) shl 3);
            if WillRetain then
                cflags := cflags or $20;
          end;
          if UserName <> '' then
              cflags := cflags or $80;
          if (Password <> '') or (Length(PasswordBin) > 0) then
              cflags := cflags or $40;
          body.AppendByte(cflags);
          body.AppendU16(KeepAlive);
          if Version = mvMqtt5 then
          begin
            // Caller-supplied CONNECT properties, then the well known ones.
            EncodeProps(body, Props);
          end;
          body.AppendUtf8(ClientID);
          if WillTopic <> '' then
          begin
            if Version = mvMqtt5 then
                EncodeProps(body, WillProps);
            body.AppendUtf8(WillTopic);
            body.AppendBin(WillPayload);
          end;
          if UserName <> '' then
              body.AppendUtf8(UserName);
          if (Password <> '') or (Length(PasswordBin) > 0) then
          begin
            if Length(PasswordBin) > 0 then
                body.AppendBin(PasswordBin)
            else
            begin
              // A text password travels as its UTF-8 bytes, never as the
              // caller's code page bytes.
              body.AppendBin(MqttTextBytes(Password));
            end;
          end;
        end;

      mptConnAck:
        begin
          if SessionPresent then
              body.AppendByte($01)
          else
              body.AppendByte($00);
          body.AppendByte(ReasonCode);
          if Version = mvMqtt5 then
              EncodeProps(body, Props);
        end;

      mptPublish:
        begin
          // Ord() before Byte(): a caller that leaves QoS at some out-of-range
          // value used to get a bare ERangeError from the cast, which says
          // nothing about which field was wrong.
          if Ord(QoS) > Ord(High(TMqttQoS)) then
              raise EMqttProtocolError.CreateFmt('PUBLISH QoS %d out of range', [Ord(QoS)]);
          b0 := b0 or (Byte(QoS) shl 1);
          if Dup then
              b0 := b0 or $08;
          if Retain then
              b0 := b0 or $01;
          body.AppendUtf8(Topic);
          if QoS > mqAtMostOnce then
          begin
            if PacketID = 0 then
                raise EMqttProtocolError.Create('PUBLISH QoS>0 requires a packet id');
            body.AppendU16(PacketID);
          end;
          if Version = mvMqtt5 then
              EncodeProps(body, Props);
          if Length(Payload) > 0 then
              body.Append(@Payload[0], Length(Payload));
        end;

      mptPubAck, mptPubRec, mptPubRel, mptPubComp:
        begin
          if PacketID = 0 then
              raise EMqttProtocolError.Create('ack packet requires a packet id');
          body.AppendU16(PacketID);
          if Version = mvMqtt5 then
          begin
            // Short form (only the identifier) is used when the result is a
            // plain success and no properties are attached.
            if (ReasonCode <> MQTT_RC_SUCCESS) or (Length(Props) > 0) then
            begin
              body.AppendByte(ReasonCode);
              if Length(Props) > 0 then
                  EncodeProps(body, Props);
            end;
          end;
        end;

      mptSubscribe:
        begin
          if PacketID = 0 then
              raise EMqttProtocolError.Create('SUBSCRIBE requires a packet id');
          if Length(Subscriptions) = 0 then
              raise EMqttProtocolError.Create('SUBSCRIBE requires at least one filter');
          body.AppendU16(PacketID);
          if Version = mvMqtt5 then
              EncodeProps(body, Props);
          for i := 0 to High(Subscriptions) do
          begin
            if Ord(Subscriptions[i].QoS) > Ord(High(TMqttQoS)) then
                raise EMqttProtocolError.CreateFmt('SUBSCRIBE QoS %d out of range for "%s"',
                  [Ord(Subscriptions[i].QoS), MqttNativeText(Subscriptions[i].Filter)]);
            if Ord(Subscriptions[i].RetainHandling) > Ord(High(TMqttRetainHandling)) then
                raise EMqttProtocolError.CreateFmt('retain handling %d out of range for "%s"',
                  [Ord(Subscriptions[i].RetainHandling), MqttNativeText(Subscriptions[i].Filter)]);
            body.AppendUtf8(Subscriptions[i].Filter);
            if Version = mvMqtt5 then
            begin
              opt := Byte(Subscriptions[i].QoS);
              if Subscriptions[i].NoLocal then
                  opt := opt or $04;
              if Subscriptions[i].RetainAsPublished then
                  opt := opt or $08;
              opt := opt or (Byte(Subscriptions[i].RetainHandling) shl 4);
            end
            else
                opt := Byte(Subscriptions[i].QoS);
            body.AppendByte(opt);
          end;
        end;

      mptSubAck:
        begin
          body.AppendU16(PacketID);
          if Version = mvMqtt5 then
              EncodeProps(body, Props);
          for i := 0 to High(ReasonCodes) do
              body.AppendByte(ReasonCodes[i]);
        end;

      mptUnsubscribe:
        begin
          if PacketID = 0 then
              raise EMqttProtocolError.Create('UNSUBSCRIBE requires a packet id');
          if Length(Subscriptions) = 0 then
              raise EMqttProtocolError.Create('UNSUBSCRIBE requires at least one filter');
          body.AppendU16(PacketID);
          if Version = mvMqtt5 then
              EncodeProps(body, Props);
          for i := 0 to High(Subscriptions) do
              body.AppendUtf8(Subscriptions[i].Filter);
        end;

      mptUnsubAck:
        begin
          body.AppendU16(PacketID);
          if Version = mvMqtt5 then
          begin
            EncodeProps(body, Props);
            for i := 0 to High(ReasonCodes) do
                body.AppendByte(ReasonCodes[i]);
          end;
        end;

      mptPingReq, mptPingResp:
        begin
          // empty
        end;

      mptDisconnect:
        begin
          if Version = mvMqtt5 then
          begin
            if (ReasonCode <> MQTT_RC_NORMAL_DISCONNECTION) or (Length(Props) > 0) then
            begin
              body.AppendByte(ReasonCode);
              if Length(Props) > 0 then
                  EncodeProps(body, Props);
            end;
          end;
        end;

      mptAuth:
        begin
          if Version <> mvMqtt5 then
              raise EMqttProtocolError.Create('AUTH is only valid in MQTT 5');
          body.AppendByte(ReasonCode);
          EncodeProps(body, Props);
        end;
    else
      raise EMqttProtocolError.CreateFmt('cannot encode packet type %d', [Ord(PacketType)]);
    end;

    header.AppendByte(b0);
    header.AppendVarInt(UInt32(body.Size));
    header.Append(body);
    Result := header.ToBytes;
  finally
      header.Free;
      body.Free;
  end;
end;

procedure TMqttPacket.EncodeTo(const Queue: TMqttByteQueue; const Version: TMqttVersion);
var
  b: TBytes;
begin
  b := Encode(Version);
  if Length(b) > 0 then
      Queue.Write(@b[0], Length(b));
end;

end.
