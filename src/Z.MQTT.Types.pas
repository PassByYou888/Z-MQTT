{
  Z.MQTT.Types - shared vocabulary for the Z.MQTT library.

  Design notes:
    * The library is built on the Z base library (the units stored in the
      repository root: Z.Core, Z.Status, ...). MQTT is a standalone subsystem:
      it must not pull in the Z server stack (Z.Net.*) or any third party
      transport, and it carries its own socket layer.
    * This unit uses Z.Core for the monotonic clock. Z.Core is the only clock
      source in the library, so timings on every platform share one definition.
    * Text on the wire is always UTF-8. The public API uses the compiler native
      string type; MqttUtf8Encode/MqttUtf8Decode are the only conversion points.
    * All diagnostics emitted by this library are in English; user facing text
      belongs to the demo layer.
}

unit Z.MQTT.Types;

{$IFDEF FPC}
  // This unit has to be parsed in objfpc mode on FPC: it declares the
  // conversion operators that keep plain-string callers working (a Delphi mode
  // unit cannot parse an assignment-operator declaration at all), and those
  // operators have to live in a unit the caller already uses. Delphi does not
  // need them, its TPascalString carries implicit operators of its own.
{$ELSE}
  {$DEFINE FPC_DELPHI_MODE}
{$ENDIF}
{$I ..\dep\Z.Define.inc}


interface

uses
{$IFDEF UNIX}
  // FPC on Linux/FreeBSD: cwstring installs the wide string manager. Without it
  // the RTL cannot convert between a UTF-8 AnsiString (what a plain FPC caller
  // has) and the UTF-16 text this library keeps internally, and comparisons
  // against literals silently produce '?'. Pulled in here so that every caller
  // gets it without adding a unit of its own.
  cwstring,
{$ENDIF}
  SysUtils, Z.Core,
{$IFDEF FPC}
  Z.UPascalStrings, Z.PascalStrings;
{$ELSE}
  Z.PascalStrings;
{$ENDIF}


const
  /// Absolute upper bound of the MQTT remaining length field (4 byte varint).
  MQTT_MAX_REMAINING_LENGTH = 268435455;
  /// Default plain TCP port.
  MQTT_DEFAULT_PORT = 1883;
  /// Default TLS port (transport not implemented yet, kept for API symmetry).
  MQTT_DEFAULT_TLS_PORT = 8883;
  /// Packet identifiers are 16 bit and zero is reserved.
  MQTT_MAX_PACKET_ID = 65535;
  /// Default maximum packet size accepted by this implementation (16 MiB).
  MQTT_DEFAULT_MAX_PACKET_SIZE = 16 * 1024 * 1024;
  /// Version string reported by statistics/demos.
  MQTT_LIB_VERSION = '0.1.0';

type
  { --------------------------------------------------------------------- }
  { Text type                                                              }
  { --------------------------------------------------------------------- }

  /// The one string type used for everything that travels on the wire: topic
  /// names, filters, client ids, user names, passwords, will topic, property
  /// strings. It maps onto the Z string library of each compiler:
  ///   * Delphi  -> TPascalString   (Z.PascalStrings,  UTF-16 buffer)
  ///   * FPC     -> TUPascalString  (Z.UPascalStrings, UTF-16 buffer)
  /// Both keep the text as UTF-16 internally and expose UTF-8 through .Bytes,
  /// so the bytes handed to the wire never depend on the system code page and
  /// the caller's own string type is untouched: a CP936 AnsiString converts
  /// correctly on assignment, and no compiler switch is needed.
  /// Public events and method parameters stay native `string`: conversion
  /// happens once, at the boundary.
  TMqttText =
{$IFDEF FPC}
    TUPascalString;
{$ELSE}
    TPascalString;
{$ENDIF}


  { --------------------------------------------------------------------- }
  { Protocol enumerations                                                  }
  { --------------------------------------------------------------------- }

  /// Wire protocol level. mvMqtt31 is accepted for decoding only.
  TMqttVersion = (mvMqtt31, mvMqtt311, mvMqtt5);

  /// Quality of service. Values match the wire encoding.
  TMqttQoS = (mqAtMostOnce, mqAtLeastOnce, mqExactlyOnce);

  /// Control packet types. Values match the high nibble of the first byte.
  TMqttPacketType = (
    mptReserved0 = 0,
    mptConnect = 1,
    mptConnAck = 2,
    mptPublish = 3,
    mptPubAck = 4,
    mptPubRec = 5,
    mptPubRel = 6,
    mptPubComp = 7,
    mptSubscribe = 8,
    mptSubAck = 9,
    mptUnsubscribe = 10,
    mptUnsubAck = 11,
    mptPingReq = 12,
    mptPingResp = 13,
    mptDisconnect = 14,
    mptAuth = 15);

  /// MQTT 5 retain handling option used on SUBSCRIBE.
  TMqttRetainHandling = (rhSendAtSubscribe = 0, rhSendAtSubscribeIfNew = 1, rhDoNotSend = 2);

  /// MQTT 5 property value kinds.
  TMqttPropertyType = (mptByte, mptTwoByte, mptFourByte, mptVarInt, mptBinary, mptUtf8, mptUtf8Pair);

const
  // MQTT 5 property identifiers (OASIS MQTT 5.0, table 2-4).
  MQTT_PROP_PAYLOAD_FORMAT_INDICATOR   = $01;
  MQTT_PROP_MESSAGE_EXPIRY_INTERVAL    = $02;
  MQTT_PROP_CONTENT_TYPE               = $03;
  MQTT_PROP_RESPONSE_TOPIC             = $08;
  MQTT_PROP_CORRELATION_DATA           = $09;
  MQTT_PROP_SUBSCRIPTION_IDENTIFIER    = $0B;
  MQTT_PROP_SESSION_EXPIRY_INTERVAL    = $11;
  MQTT_PROP_ASSIGNED_CLIENT_IDENTIFIER = $12;
  MQTT_PROP_SERVER_KEEP_ALIVE          = $13;
  MQTT_PROP_AUTHENTICATION_METHOD      = $15;
  MQTT_PROP_AUTHENTICATION_DATA        = $16;
  MQTT_PROP_REQUEST_PROBLEM_INFORMATION= $17;
  MQTT_PROP_WILL_DELAY_INTERVAL        = $18;
  MQTT_PROP_REQUEST_RESPONSE_INFORMATION = $19;
  MQTT_PROP_RESPONSE_INFORMATION       = $1A;
  MQTT_PROP_SERVER_REFERENCE           = $1C;
  MQTT_PROP_REASON_STRING              = $1F;
  MQTT_PROP_RECEIVE_MAXIMUM            = $21;
  MQTT_PROP_TOPIC_ALIAS_MAXIMUM        = $22;
  MQTT_PROP_TOPIC_ALIAS                = $23;
  MQTT_PROP_MAXIMUM_QOS                = $24;
  MQTT_PROP_RETAIN_AVAILABLE           = $25;
  MQTT_PROP_USER_PROPERTY              = $26;
  MQTT_PROP_MAXIMUM_PACKET_SIZE        = $27;
  MQTT_PROP_WILDCARD_SUBSCRIPTION_AVAILABLE = $28;
  MQTT_PROP_SUBSCRIPTION_IDENTIFIER_AVAILABLE = $29;
  MQTT_PROP_SHARED_SUBSCRIPTION_AVAILABLE = $2A;

  // MQTT 5 reason codes. MQTT 3.1.1 uses only 0 and the CONNACK return codes.
  MQTT_RC_SUCCESS                        = $00;
  MQTT_RC_NORMAL_DISCONNECTION           = $00;
  MQTT_RC_GRANTED_QOS0                   = $00;
  MQTT_RC_GRANTED_QOS1                   = $01;
  MQTT_RC_GRANTED_QOS2                   = $02;
  MQTT_RC_DISCONNECT_WITH_WILL           = $04;
  MQTT_RC_NO_MATCHING_SUBSCRIBERS        = $10;
  MQTT_RC_NO_SUBSCRIPTION_EXISTED        = $11;
  MQTT_RC_CONTINUE_AUTHENTICATION        = $18;
  MQTT_RC_REAUTHENTICATE                 = $19;
  MQTT_RC_UNSPECIFIED_ERROR              = $80;
  MQTT_RC_MALFORMED_PACKET               = $81;
  MQTT_RC_PROTOCOL_ERROR                 = $82;
  MQTT_RC_IMPLEMENTATION_SPECIFIC_ERROR  = $83;
  MQTT_RC_UNSUPPORTED_PROTOCOL_VERSION   = $84;
  MQTT_RC_CLIENT_IDENTIFIER_NOT_VALID    = $85;
  MQTT_RC_BAD_USER_NAME_OR_PASSWORD      = $86;
  MQTT_RC_NOT_AUTHORIZED                 = $87;
  MQTT_RC_SERVER_UNAVAILABLE             = $88;
  MQTT_RC_SERVER_BUSY                    = $89;
  MQTT_RC_BANNED                         = $8A;
  MQTT_RC_SERVER_SHUTTING_DOWN           = $8B;
  MQTT_RC_BAD_AUTHENTICATION_METHOD      = $8C;
  MQTT_RC_KEEP_ALIVE_TIMEOUT             = $8D;
  MQTT_RC_SESSION_TAKEN_OVER             = $8E;
  MQTT_RC_TOPIC_FILTER_INVALID           = $8F;
  MQTT_RC_TOPIC_NAME_INVALID             = $90;
  MQTT_RC_PACKET_IDENTIFIER_IN_USE       = $91;
  MQTT_RC_PACKET_IDENTIFIER_NOT_FOUND    = $92;
  MQTT_RC_RECEIVE_MAXIMUM_EXCEEDED       = $93;
  MQTT_RC_TOPIC_ALIAS_INVALID            = $94;
  MQTT_RC_PACKET_TOO_LARGE               = $95;
  MQTT_RC_MESSAGE_RATE_TOO_HIGH          = $96;
  MQTT_RC_QUOTA_EXCEEDED                 = $97;
  MQTT_RC_ADMINISTRATIVE_ACTION          = $98;
  MQTT_RC_PAYLOAD_FORMAT_INVALID         = $99;
  MQTT_RC_RETAIN_NOT_SUPPORTED           = $9A;
  MQTT_RC_QOS_NOT_SUPPORTED              = $9B;
  MQTT_RC_USE_ANOTHER_SERVER             = $9C;
  MQTT_RC_SERVER_MOVED                   = $9D;
  MQTT_RC_SHARED_SUBSCRIPTIONS_NOT_SUPPORTED = $9E;
  MQTT_RC_CONNECTION_RATE_EXCEEDED       = $9F;
  MQTT_RC_MAXIMUM_CONNECT_TIME           = $A0;
  MQTT_RC_SUBSCRIPTION_IDENTIFIERS_NOT_SUPPORTED = $A1;
  MQTT_RC_WILDCARD_SUBSCRIPTIONS_NOT_SUPPORTED   = $A2;

type
  { --------------------------------------------------------------------- }
  { Exceptions                                                             }
  { --------------------------------------------------------------------- }

  /// Base exception; ReasonCode carries the MQTT 5 reason code when relevant.
  EMqttException = class(Core_Exception)
  private
    FReasonCode: Byte;
  public
    constructor Create(const Msg: string); overload;
    constructor CreateRC(const Msg: string; const ReasonCode: Byte); overload;
    property ReasonCode: Byte read FReasonCode write FReasonCode;
  end;

  /// Raised when a peer violates the protocol; the connection is not trusted.
  EMqttProtocolError = class(EMqttException);

  /// Raised on transport level failures (socket closed, timeout, ...).
  EMqttTransportError = class(EMqttException);

  { --------------------------------------------------------------------- }
  { Properties                                                             }
  { --------------------------------------------------------------------- }

  /// One MQTT 5 property entry. A flat record keeps FPC/Delphi layout simple
  /// and avoids variant-record pitfalls with managed fields.
  TMqttProperty = record
    ID: Byte;
    Num: UInt32;
    Bin: TBytes;
    Str1: TMqttText;
    Str2: TMqttText;
  end;

  TMqttPropertyArray = array of TMqttProperty;
  /// Named so both compilers treat every usage as the same nominal type.
  TMqttStringArray = array of TMqttText;

  { --------------------------------------------------------------------- }
  { Configuration objects                                                  }
  { --------------------------------------------------------------------- }

  TMqttWillOptions = class(TCore_Persistent)
  private
    FTopic: TMqttText;
    FPayload: TBytes;
    FQoS: TMqttQoS;
    FRetain: Boolean;
    FDelayInterval: UInt32;
    FMessageExpiry: UInt32;
    FContentType: TMqttText;
    FResponseTopic: TMqttText;
    FCorrelationData: TBytes;
    FUserProperties: TMqttPropertyArray;
  public
    constructor Create;
    procedure Assign(Source: TCore_Persistent); override;
    procedure Clear;
    function Clone: TMqttWillOptions;
    property Topic: TMqttText read FTopic write FTopic;
    property Payload: TBytes read FPayload write FPayload;
    property QoS: TMqttQoS read FQoS write FQoS;
    property Retain: Boolean read FRetain write FRetain;
    property DelayInterval: UInt32 read FDelayInterval write FDelayInterval;
    property MessageExpiry: UInt32 read FMessageExpiry write FMessageExpiry;
    property ContentType: TMqttText read FContentType write FContentType;
    property ResponseTopic: TMqttText read FResponseTopic write FResponseTopic;
    property CorrelationData: TBytes read FCorrelationData write FCorrelationData;
    property UserProperties: TMqttPropertyArray read FUserProperties write FUserProperties;
  end;

  TMqttConnectOptions = class(TCore_Persistent)
  private
    FVersion: TMqttVersion;
    FClientID: TMqttText;
    FCleanStart: Boolean;
    FKeepAlive: Word;
    FUserName: TMqttText;
    FPassword: TMqttText;
    FWill: TMqttWillOptions;
    FSessionExpiryInterval: UInt32;
    FReceiveMaximum: Word;
    FMaximumPacketSize: UInt32;
    FTopicAliasMaximum: Word;
    FRequestResponseInformation: Boolean;
    FRequestProblemInformation: Boolean;
    FUserProperties: TMqttPropertyArray;
    FAuthenticationMethod: TMqttText;
    FAuthenticationData: TBytes;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Assign(Source: TCore_Persistent); override;
    procedure Clear;
    /// Reasonable defaults: 3.1.1, clean start, 60s keepalive, 64KiB packet limit.
    procedure SetDefaults;
    property Version: TMqttVersion read FVersion write FVersion;
    property ClientID: TMqttText read FClientID write FClientID;
    property CleanStart: Boolean read FCleanStart write FCleanStart;
    property KeepAlive: Word read FKeepAlive write FKeepAlive;
    property UserName: TMqttText read FUserName write FUserName;
    property Password: TMqttText read FPassword write FPassword;
    property Will: TMqttWillOptions read FWill;
    property SessionExpiryInterval: UInt32 read FSessionExpiryInterval write FSessionExpiryInterval;
    property ReceiveMaximum: Word read FReceiveMaximum write FReceiveMaximum;
    property MaximumPacketSize: UInt32 read FMaximumPacketSize write FMaximumPacketSize;
    property TopicAliasMaximum: Word read FTopicAliasMaximum write FTopicAliasMaximum;
    property RequestResponseInformation: Boolean read FRequestResponseInformation write FRequestResponseInformation;
    property RequestProblemInformation: Boolean read FRequestProblemInformation write FRequestProblemInformation;
    property UserProperties: TMqttPropertyArray read FUserProperties write FUserProperties;
    property AuthenticationMethod: TMqttText read FAuthenticationMethod write FAuthenticationMethod;
    property AuthenticationData: TBytes read FAuthenticationData write FAuthenticationData;
  end;

  /// Subscription request entry used by both client and broker.
  TMqttSubscription = record
    Filter: TMqttText;
    QoS: TMqttQoS;
    NoLocal: Boolean;
    RetainAsPublished: Boolean;
    RetainHandling: TMqttRetainHandling;
    SubscriptionID: UInt32; // 0 = not used
  end;

  TMqttSubscriptionArray = array of TMqttSubscription;

  /// Application message exchanged between client and broker.
  TMqttMessage = class(TCore_Persistent)
  private
    FTopic: TMqttText;
    FPayload: TBytes;
    FQoS: TMqttQoS;
    FRetain: Boolean;
    FDup: Boolean;
    FPacketID: Word;
    FProperties: TMqttPropertyArray;
  public
    constructor Create;
    procedure Assign(Source: TCore_Persistent); override;
    procedure Clear;
    function Clone: TMqttMessage;
    /// Convenience: assign an ANSI/UTF-8 text payload.
    procedure SetPayloadText(const Text: string);
    /// Returns the payload decoded as native text (UTF-8 on the wire).
    function PayloadText: string;
    property Topic: TMqttText read FTopic write FTopic;
    property Payload: TBytes read FPayload write FPayload;
    property QoS: TMqttQoS read FQoS write FQoS;
    property Retain: Boolean read FRetain write FRetain;
    property Dup: Boolean read FDup write FDup;
    property PacketID: Word read FPacketID write FPacketID;
    property Properties: TMqttPropertyArray read FProperties write FProperties;
  end;

  { --------------------------------------------------------------------- }
  { Logging                                                                }
  { --------------------------------------------------------------------- }

  TMqttLogLevel = (mllDebug, mllInfo, mllWarning, mllError);

  /// Sink callback. Called from library threads; implementations must be
  /// thread safe and must not block (the demo layer marshals to the UI thread).
  TMqttLogEvent = procedure(const Level: TMqttLogLevel; const Text: string) of object;

{ ----------------------------------------------------------------------- }
{ Helper routines                                                          }
{ ----------------------------------------------------------------------- }

/// Monotonic millisecond clock (used by keepalive, retry and statistics).
function MqttTickMs: UInt64;

/// Returns the protocol level byte used on the wire (3, 4 or 5).
function MqttVersionLevel(const V: TMqttVersion): Byte;
/// Maps a wire protocol level to a version enum.
function MqttVersionFromLevel(const Level: Byte): TMqttVersion;
/// Returns the protocol name that must accompany the level byte: MQTT 3.1 is
/// the legacy "MQIsdp" spelling, 3.1.1 and 5.0 use "MQTT". Kept here so the
/// encoder callers (client, tools, tests) cannot drift apart.
function MqttVersionProtocolName(const V: TMqttVersion): string;

function MqttPacketTypeName(const T: TMqttPacketType): string;
function MqttQoSName(const Q: TMqttQoS): string;
function MqttReasonName(const ReasonCode: Byte): string;

/// Converts native text to the wire text type. One conversion, at the boundary:
/// the Z string type takes over the characters (CP936 or CP_NONE AnsiString on
/// FPC, UTF-16 on Delphi) and keeps them as UTF-16 internally.
function MqttTextOf(const S: string): TMqttText;
/// Converts wire text back to the caller's native string for events and returns.
function MqttNativeText(const S: TMqttText): string;

/// UTF-8 bytes of a wire string, exactly what goes on the wire.
function MqttTextBytes(const S: TMqttText): TBytes;
/// Builds a wire string from UTF-8 bytes, validating them first.
function MqttTextFromBytes(const B: TBytes): TMqttText;

/// Historical names kept so existing call sites and tests read the same.
function MqttUtf8Encode(const S: string): UTF8String;
function MqttUtf8Decode(const S: UTF8String): string;
/// Declares the invariant "this text is ready for the wire".
function MqttUtf8Canonical(const S: string): TMqttText;

/// Lowercase hexadecimal dump, at most MaxBytes bytes, for diagnostics.
function MqttHex(const Buf: Pointer; const Len: Integer; const MaxBytes: Integer = 64): string;
/// Best effort validation that a byte sequence is well formed UTF-8.
function MqttIsValidUtf8(const Buf: Pointer; const Len: Integer): Boolean;

/// Generates "z-" + 12 hex chars, suitable as a default client identifier.
function MqttNewClientID: string;

/// Thread safe-ish random word used for jitter in reconnect backoff.
function MqttRandomWord: Word;

{ Property helpers ------------------------------------------------------- }

function MqttPropertyTypeOf(const ID: Byte): TMqttPropertyType;
/// True when the property is allowed in the given packet type.
function MqttPropertyAllowed(const ID: Byte; const PacketType: TMqttPacketType): Boolean;

function MqttFindProperty(const Props: TMqttPropertyArray; const ID: Byte; out Prop: TMqttProperty): Boolean;
function MqttGetByteProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: Byte): Byte;
function MqttGetWordProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: Word): Word;
function MqttGetDWordProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: UInt32): UInt32;
function MqttGetStringProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: TMqttText): TMqttText;
function MqttHasProperty(const Props: TMqttPropertyArray; const ID: Byte): Boolean;

procedure MqttAddByteProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: Byte);
procedure MqttAddWordProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: Word);
procedure MqttAddDWordProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: UInt32);
procedure MqttAddVarIntProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: UInt32);
procedure MqttAddStringProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: TMqttText);
procedure MqttAddBinaryProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: TBytes);
procedure MqttAddPairProperty(var Props: TMqttPropertyArray; const Key, Value: TMqttText);

{$IFDEF FPC}
  // Plain-string interoperability, FPC only.
  //
  // TUPascalString already converts from an AnsiString, but FPC only finds
  // its operators in units that use Z.UPascalStrings directly, and it will
  // not match a bare literal against the UnicodeString overload. Callers of
  // this library are not supposed to know the Z string layer exists, so the
  // missing cases are declared here: every unit that uses Z.MQTT.Types gets
  // them, and `Topic := 'a/b'`, `if Topic = '' then` and `Topic + '/'`
  // keep working with the caller own ordinary string type.
  operator := (const S: string) R: TMqttText;
  operator = (const A: TMqttText; const B: string) Y: Boolean;
  operator <> (const A: TMqttText; const B: string) Y: Boolean;
  operator + (const A: TMqttText; const B: string) R: TMqttText;
  operator + (const A: string; const B: TMqttText) R: TMqttText;
{$ENDIF}

implementation

{$IFDEF FPC}
{ ----------------------------------------------------------------------- }
{ Plain-string operators (FPC)                                             }
{ ----------------------------------------------------------------------- }

// Every conversion goes through UnicodeString on purpose: that is the operand
// type whose code page tag the Z layer trusts, so a CP936 AnsiString and a
// UTF-8 tagged literal both arrive as the same characters.

operator := (const S: string) R: TMqttText;
var
  Tmp: TUPascalString;
begin
  // Exact match on the UnicodeString overload of the Z layer, then a plain
  // same-type copy, so no operator can be picked twice.
  Tmp := UnicodeString(S);
  R := Tmp;
end;

operator = (const A: TMqttText; const B: string) Y: Boolean;
begin
  // Built-in string comparison on the Unicode text; going back through an
  // operator would make the choice between this one and the Z one ambiguous,
  // which in practice turned into infinite recursion and a stack overflow.
  Y := A.Text = UnicodeString(B);
end;

operator <> (const A: TMqttText; const B: string) Y: Boolean;
begin
  Y := A.Text <> UnicodeString(B);
end;

operator + (const A: TMqttText; const B: string) R: TMqttText;
var
  Tmp: TUPascalString;
begin
  Tmp := A.Text + UnicodeString(B);
  R := Tmp;
end;

operator + (const A: string; const B: TMqttText) R: TMqttText;
var
  Tmp: TUPascalString;
begin
  Tmp := UnicodeString(A) + B.Text;
  R := Tmp;
end;
{$ENDIF}

{ ----------------------------------------------------------------------- }
{ Time helpers                                                             }
{ ----------------------------------------------------------------------- }

function MqttTickMs: UInt64;
begin
  // One clock for the whole library. Z.Core.GetTimeTick is monotonic,
  // millisecond based, and implemented for every platform Z supports, so the
  // protocol timers (keepalive, retransmit, session expiry) share a single
  // definition instead of one per compiler.
  Result := GetTimeTick;
end;

{ ----------------------------------------------------------------------- }
{ Exception                                                                }
{ ----------------------------------------------------------------------- }

constructor EMqttException.Create(const Msg: string);
begin
  inherited Create(Msg);
  FReasonCode := MQTT_RC_UNSPECIFIED_ERROR;
end;

constructor EMqttException.CreateRC(const Msg: string; const ReasonCode: Byte);
begin
  inherited Create(Msg);
  FReasonCode := ReasonCode;
end;

{ ----------------------------------------------------------------------- }
{ Will options                                                             }
{ ----------------------------------------------------------------------- }

constructor TMqttWillOptions.Create;
begin
  inherited Create;
  Clear;
end;

procedure TMqttWillOptions.Clear;
begin
  FTopic.Clear;
  SetLength(FPayload, 0);
  FQoS := mqAtMostOnce;
  FRetain := False;
  FDelayInterval := 0;
  FMessageExpiry := 0;
  FContentType.Clear;
  FResponseTopic.Clear;
  SetLength(FCorrelationData, 0);
  SetLength(FUserProperties, 0);
end;

procedure TMqttWillOptions.Assign(Source: TCore_Persistent);
var
  S: TMqttWillOptions;
begin
  if Source is TMqttWillOptions then
  begin
    S := TMqttWillOptions(Source);
    FTopic := S.FTopic;
    FPayload := Copy(S.FPayload);
    FQoS := S.FQoS;
    FRetain := S.FRetain;
    FDelayInterval := S.FDelayInterval;
    FMessageExpiry := S.FMessageExpiry;
    FContentType := S.FContentType;
    FResponseTopic := S.FResponseTopic;
    FCorrelationData := Copy(S.FCorrelationData);
    FUserProperties := Copy(S.FUserProperties);
  end
  else
      inherited Assign(Source);
end;

function TMqttWillOptions.Clone: TMqttWillOptions;
begin
  Result := TMqttWillOptions.Create;
  Result.Assign(Self);
end;

{ ----------------------------------------------------------------------- }
{ Connect options                                                          }
{ ----------------------------------------------------------------------- }

constructor TMqttConnectOptions.Create;
begin
  inherited Create;
  FWill := TMqttWillOptions.Create;
  SetDefaults;
end;

destructor TMqttConnectOptions.Destroy;
begin
  FreeAndNil(FWill);
  inherited Destroy;
end;

procedure TMqttConnectOptions.SetDefaults;
begin
  FVersion := mvMqtt311;
  FClientID.Clear;
  FCleanStart := True;
  FKeepAlive := 60;
  FUserName.Clear;
  FPassword.Clear;
  FWill.Clear;
  FSessionExpiryInterval := 0;
  FReceiveMaximum := 65535;
  FMaximumPacketSize := MQTT_DEFAULT_MAX_PACKET_SIZE;
  FTopicAliasMaximum := 0;
  FRequestResponseInformation := False;
  FRequestProblemInformation := True;
  SetLength(FUserProperties, 0);
  FAuthenticationMethod.Clear;
  SetLength(FAuthenticationData, 0);
end;

procedure TMqttConnectOptions.Clear;
begin
  SetDefaults;
end;

procedure TMqttConnectOptions.Assign(Source: TCore_Persistent);
var
  S: TMqttConnectOptions;
begin
  if Source is TMqttConnectOptions then
  begin
    S := TMqttConnectOptions(Source);
    FVersion := S.FVersion;
    FClientID := S.FClientID;
    FCleanStart := S.FCleanStart;
    FKeepAlive := S.FKeepAlive;
    FUserName := S.FUserName;
    FPassword := S.FPassword;
    FWill.Assign(S.FWill);
    FSessionExpiryInterval := S.FSessionExpiryInterval;
    FReceiveMaximum := S.FReceiveMaximum;
    FMaximumPacketSize := S.FMaximumPacketSize;
    FTopicAliasMaximum := S.FTopicAliasMaximum;
    FRequestResponseInformation := S.FRequestResponseInformation;
    FRequestProblemInformation := S.FRequestProblemInformation;
    FUserProperties := Copy(S.FUserProperties);
    FAuthenticationMethod := S.FAuthenticationMethod;
    FAuthenticationData := Copy(S.FAuthenticationData);
  end
  else
      inherited Assign(Source);
end;

{ ----------------------------------------------------------------------- }
{ Message                                                                  }
{ ----------------------------------------------------------------------- }

constructor TMqttMessage.Create;
begin
  inherited Create;
  Clear;
end;

procedure TMqttMessage.Clear;
begin
  FTopic.Clear;
  SetLength(FPayload, 0);
  FQoS := mqAtMostOnce;
  FRetain := False;
  FDup := False;
  FPacketID := 0;
  SetLength(FProperties, 0);
end;

procedure TMqttMessage.Assign(Source: TCore_Persistent);
var
  S: TMqttMessage;
begin
  if Source is TMqttMessage then
  begin
    S := TMqttMessage(Source);
    FTopic := S.FTopic;
    FPayload := Copy(S.FPayload);
    FQoS := S.FQoS;
    FRetain := S.FRetain;
    FDup := S.FDup;
    FPacketID := S.FPacketID;
    FProperties := Copy(S.FProperties);
  end
  else
      inherited Assign(Source);
end;

function TMqttMessage.Clone: TMqttMessage;
begin
  Result := TMqttMessage.Create;
  Result.Assign(Self);
end;

procedure TMqttMessage.SetPayloadText(const Text: string);
var
  U: UTF8String;
begin
  U := MqttUtf8Encode(Text);
  SetLength(FPayload, Length(U));
  if Length(U) > 0 then
      CopyPtr(@U[1], @FPayload[0], Length(U));
end;

function TMqttMessage.PayloadText: string;
var
  U: UTF8String;
begin
  SetLength(U, Length(FPayload));
  if Length(FPayload) > 0 then
      CopyPtr(@FPayload[0], @U[1], Length(FPayload));
  Result := MqttUtf8Decode(U);
end;

{ ----------------------------------------------------------------------- }
{ Enum names                                                               }
{ ----------------------------------------------------------------------- }

function MqttVersionLevel(const V: TMqttVersion): Byte;
begin
  case V of
    mvMqtt31: Result := 3;
    mvMqtt311: Result := 4;
    mvMqtt5: Result := 5;
  else
    Result := 4;
  end;
end;

function MqttVersionProtocolName(const V: TMqttVersion): string;
begin
  if V = mvMqtt31 then
    Result := 'MQIsdp'
  else
    Result := 'MQTT';
end;

function MqttVersionFromLevel(const Level: Byte): TMqttVersion;
begin
  case Level of
    3: Result := mvMqtt31;
    5: Result := mvMqtt5;
  else
    Result := mvMqtt311;
  end;
end;

function MqttPacketTypeName(const T: TMqttPacketType): string;
begin
  case T of
    mptConnect: Result := 'CONNECT';
    mptConnAck: Result := 'CONNACK';
    mptPublish: Result := 'PUBLISH';
    mptPubAck: Result := 'PUBACK';
    mptPubRec: Result := 'PUBREC';
    mptPubRel: Result := 'PUBREL';
    mptPubComp: Result := 'PUBCOMP';
    mptSubscribe: Result := 'SUBSCRIBE';
    mptSubAck: Result := 'SUBACK';
    mptUnsubscribe: Result := 'UNSUBSCRIBE';
    mptUnsubAck: Result := 'UNSUBACK';
    mptPingReq: Result := 'PINGREQ';
    mptPingResp: Result := 'PINGRESP';
    mptDisconnect: Result := 'DISCONNECT';
    mptAuth: Result := 'AUTH';
  else
    Result := 'RESERVED';
  end;
end;

function MqttQoSName(const Q: TMqttQoS): string;
begin
  case Q of
    mqAtMostOnce: Result := 'QoS0';
    mqAtLeastOnce: Result := 'QoS1';
    mqExactlyOnce: Result := 'QoS2';
  else
    Result := 'QoS?';
  end;
end;

function MqttReasonName(const ReasonCode: Byte): string;
begin
  case ReasonCode of
    $00: Result := 'Success';
    $01: Result := 'Granted QoS 1';
    $02: Result := 'Granted QoS 2';
    $04: Result := 'Disconnect with Will';
    $10: Result := 'No matching subscribers';
    $11: Result := 'No subscription existed';
    $18: Result := 'Continue authentication';
    $19: Result := 'Re-authenticate';
    $80: Result := 'Unspecified error';
    $81: Result := 'Malformed packet';
    $82: Result := 'Protocol error';
    $83: Result := 'Implementation specific error';
    $84: Result := 'Unsupported protocol version';
    $85: Result := 'Client identifier not valid';
    $86: Result := 'Bad user name or password';
    $87: Result := 'Not authorized';
    $88: Result := 'Server unavailable';
    $89: Result := 'Server busy';
    $8A: Result := 'Banned';
    $8B: Result := 'Server shutting down';
    $8C: Result := 'Bad authentication method';
    $8D: Result := 'Keep alive timeout';
    $8E: Result := 'Session taken over';
    $8F: Result := 'Topic filter invalid';
    $90: Result := 'Topic name invalid';
    $91: Result := 'Packet identifier in use';
    $92: Result := 'Packet identifier not found';
    $93: Result := 'Receive maximum exceeded';
    $94: Result := 'Topic alias invalid';
    $95: Result := 'Packet too large';
    $96: Result := 'Message rate too high';
    $97: Result := 'Quota exceeded';
    $98: Result := 'Administrative action';
    $99: Result := 'Payload format invalid';
    $9A: Result := 'Retain not supported';
    $9B: Result := 'QoS not supported';
    $9C: Result := 'Use another server';
    $9D: Result := 'Server moved';
    $9E: Result := 'Shared subscriptions not supported';
    $9F: Result := 'Connection rate exceeded';
    $A0: Result := 'Maximum connect time';
    $A1: Result := 'Subscription identifiers not supported';
    $A2: Result := 'Wildcard subscriptions not supported';
  else
    Result := Format('Reason 0x%.2x', [ReasonCode]);
  end;
end;

{ ----------------------------------------------------------------------- }
{ Text / binary helpers                                                    }
{ ----------------------------------------------------------------------- }

function MqttTextOf(const S: string): TMqttText;
begin
  // The Z string type takes the assignment and keeps the text as UTF-16, so a
  // CP936 AnsiString on FPC and a UnicodeString on Delphi both arrive as the
  // same characters. No code page is involved on this side any more.
  Result := S;
end;

function MqttNativeText(const S: TMqttText): string;
begin
  Result := S;
end;

function MqttTextBytes(const S: TMqttText): TBytes;
begin
  Result := S.Bytes;
end;

function MqttTextFromBytes(const B: TBytes): TMqttText;
begin
  Result.Bytes := B;
end;

function MqttUtf8Encode(const S: string): UTF8String;
var
  B: TBytes;
begin
  B := MqttTextBytes(MqttTextOf(S));
  SetLength(Result, Length(B));
  if Length(B) > 0 then
      CopyPtr(@B[0], @Result[1], Length(B));
end;

function MqttUtf8Decode(const S: UTF8String): string;
var
  B: TBytes;
  T: TMqttText;
begin
  SetLength(B, Length(S));
  if Length(S) > 0 then
      CopyPtr(@S[1], @B[0], Length(S));
  T := MqttTextFromBytes(B);
  Result := MqttNativeText(T);
end;

function MqttUtf8Canonical(const S: string): TMqttText;
begin
  Result := MqttTextOf(S);
end;

function MqttHex(const Buf: Pointer; const Len: Integer; const MaxBytes: Integer): string;
const
  HexDigits: array [0 .. 15] of Char = '0123456789abcdef';
var
  i, n: Integer;
  P: PByte;
  s: string;
begin
  Result := '';
  if (Buf = nil) or (Len <= 0) then
      Exit;
  n := Len;
  if (MaxBytes > 0) and (n > MaxBytes) then
      n := MaxBytes;
  P := PByte(Buf);
  // Plain concatenation: TStringBuilder.Append is ambiguous for Char once the
  // string type is UnicodeString, and the dumps never exceed MaxBytes anyway.
  s := '';
  for i := 0 to n - 1 do
  begin
    if i > 0 then
        s := s + ' ';
    s := s + HexDigits[P[i] shr 4] + HexDigits[P[i] and $0F];
  end;
  if n < Len then
      s := s + ' ...';
  Result := s;
end;

function MqttIsValidUtf8(const Buf: Pointer; const Len: Integer): Boolean;
var
  P: PByte;
  i, remain, j: Integer;
  B, B2: Byte;
begin
  if Len <= 0 then
      Exit(True);
  P := PByte(Buf);
  i := 0;
  while i < Len do
  begin
    B := P[i];
    if B < $80 then
    begin
      // Control characters U+0000..U+001F are not allowed by MQTT except
      // none at all in topic strings; the caller decides on $00/$1F usage.
      Inc(i);
      Continue;
    end;
    if (B and $E0) = $C0 then
    begin
      remain := 1;
      if B < $C2 then
          Exit(False); // overlong
    end
    else if (B and $F0) = $E0 then
        remain := 2
    else if (B and $F8) = $F0 then
    begin
      remain := 3;
      if B > $F4 then
          Exit(False);
    end
    else
        Exit(False);

    if i + remain >= Len then
        Exit(False);
    for j := 1 to remain do
    begin
      B2 := P[i + j];
      if (B2 and $C0) <> $80 then
          Exit(False);
    end;
    Inc(i, remain + 1);
  end;
  Result := True;
end;

function MqttNewClientID: string;
var
  g: TGUID;
  s: string;
begin
  CreateGUID(g);
  s := GUIDToString(g);
  s := StringReplace(s, '{', '', [rfReplaceAll]);
  s := StringReplace(s, '}', '', [rfReplaceAll]);
  s := StringReplace(s, '-', '', [rfReplaceAll]);
  Result := 'z-' + Copy(s, 1, 12);
end;

function MqttRandomWord: Word;
begin
  Result := Word(MT19937Rand32(65536));
end;

{ ----------------------------------------------------------------------- }
{ Property helpers                                                         }
{ ----------------------------------------------------------------------- }

function MqttPropertyTypeOf(const ID: Byte): TMqttPropertyType;
begin
  case ID of
    MQTT_PROP_PAYLOAD_FORMAT_INDICATOR,
    MQTT_PROP_REQUEST_PROBLEM_INFORMATION,
    MQTT_PROP_REQUEST_RESPONSE_INFORMATION,
    MQTT_PROP_MAXIMUM_QOS,
    MQTT_PROP_RETAIN_AVAILABLE,
    MQTT_PROP_WILDCARD_SUBSCRIPTION_AVAILABLE,
    MQTT_PROP_SUBSCRIPTION_IDENTIFIER_AVAILABLE,
    MQTT_PROP_SHARED_SUBSCRIPTION_AVAILABLE: Result := mptByte;

    MQTT_PROP_SERVER_KEEP_ALIVE,
    MQTT_PROP_RECEIVE_MAXIMUM,
    MQTT_PROP_TOPIC_ALIAS_MAXIMUM,
    MQTT_PROP_TOPIC_ALIAS: Result := mptTwoByte;

    MQTT_PROP_MESSAGE_EXPIRY_INTERVAL,
    MQTT_PROP_SESSION_EXPIRY_INTERVAL,
    MQTT_PROP_WILL_DELAY_INTERVAL,
    MQTT_PROP_MAXIMUM_PACKET_SIZE: Result := mptFourByte;

    MQTT_PROP_SUBSCRIPTION_IDENTIFIER: Result := mptVarInt;

    MQTT_PROP_CORRELATION_DATA,
    MQTT_PROP_AUTHENTICATION_DATA: Result := mptBinary;

    MQTT_PROP_CONTENT_TYPE,
    MQTT_PROP_RESPONSE_TOPIC,
    MQTT_PROP_ASSIGNED_CLIENT_IDENTIFIER,
    MQTT_PROP_AUTHENTICATION_METHOD,
    MQTT_PROP_RESPONSE_INFORMATION,
    MQTT_PROP_SERVER_REFERENCE,
    MQTT_PROP_REASON_STRING: Result := mptUtf8;

    MQTT_PROP_USER_PROPERTY: Result := mptUtf8Pair;
  else
    // Unknown properties must be treated as a protocol error by the decoder;
    // returning mptByte here only keeps this function total.
    Result := mptByte;
  end;
end;

function MqttPropertyAllowed(const ID: Byte; const PacketType: TMqttPacketType): Boolean;
begin
  case ID of
    MQTT_PROP_PAYLOAD_FORMAT_INDICATOR,
    MQTT_PROP_MESSAGE_EXPIRY_INTERVAL,
    MQTT_PROP_CONTENT_TYPE,
    MQTT_PROP_RESPONSE_TOPIC,
    MQTT_PROP_CORRELATION_DATA:
      Result := PacketType in [mptPublish];
    MQTT_PROP_SUBSCRIPTION_IDENTIFIER:
      Result := PacketType in [mptPublish, mptSubscribe];
    MQTT_PROP_SESSION_EXPIRY_INTERVAL:
      Result := PacketType in [mptConnect, mptConnAck, mptDisconnect];
    MQTT_PROP_ASSIGNED_CLIENT_IDENTIFIER,
    MQTT_PROP_SERVER_KEEP_ALIVE,
    MQTT_PROP_RESPONSE_INFORMATION,
    MQTT_PROP_MAXIMUM_QOS,
    MQTT_PROP_RETAIN_AVAILABLE,
    MQTT_PROP_WILDCARD_SUBSCRIPTION_AVAILABLE,
    MQTT_PROP_SUBSCRIPTION_IDENTIFIER_AVAILABLE,
    MQTT_PROP_SHARED_SUBSCRIPTION_AVAILABLE:
      Result := PacketType in [mptConnAck];
    MQTT_PROP_AUTHENTICATION_METHOD,
    MQTT_PROP_AUTHENTICATION_DATA:
      Result := PacketType in [mptConnect, mptConnAck, mptAuth];
    MQTT_PROP_REQUEST_PROBLEM_INFORMATION,
    MQTT_PROP_REQUEST_RESPONSE_INFORMATION,
    MQTT_PROP_RECEIVE_MAXIMUM,
    MQTT_PROP_TOPIC_ALIAS_MAXIMUM,
    MQTT_PROP_MAXIMUM_PACKET_SIZE,
    MQTT_PROP_USER_PROPERTY:
      Result := True; // valid in several packet types; per-type rules are
                      // enforced by the broker where it matters.
    MQTT_PROP_WILL_DELAY_INTERVAL:
      Result := PacketType in [mptConnect]; // will properties live in CONNECT
    MQTT_PROP_TOPIC_ALIAS:
      Result := PacketType in [mptPublish];
    MQTT_PROP_SERVER_REFERENCE:
      Result := PacketType in [mptConnAck, mptDisconnect];
    MQTT_PROP_REASON_STRING:
      Result := PacketType in [mptConnAck, mptPubAck, mptPubRec, mptPubRel,
        mptPubComp, mptSubAck, mptUnsubAck, mptDisconnect, mptAuth];
  else
    Result := False; // unknown property id
  end;
end;

function MqttFindProperty(const Props: TMqttPropertyArray; const ID: Byte; out Prop: TMqttProperty): Boolean;
var
  i: Integer;
begin
  for i := 0 to High(Props) do
    if Props[i].ID = ID then
    begin
      Prop := Props[i];
      Exit(True);
    end;
  Prop.ID := 0;
  Prop.Num := 0;
  SetLength(Prop.Bin, 0);
  Prop.Str1.Clear;
  Prop.Str2.Clear;
  Result := False;
end;

function MqttGetByteProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: Byte): Byte;
var
  p: TMqttProperty;
begin
  if MqttFindProperty(Props, ID, p) then
      Result := Byte(p.Num)
  else
      Result := Default;
end;

function MqttGetWordProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: Word): Word;
var
  p: TMqttProperty;
begin
  if MqttFindProperty(Props, ID, p) then
      Result := Word(p.Num)
  else
      Result := Default;
end;

function MqttGetDWordProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: UInt32): UInt32;
var
  p: TMqttProperty;
begin
  if MqttFindProperty(Props, ID, p) then
      Result := p.Num
  else
      Result := Default;
end;

function MqttGetStringProperty(const Props: TMqttPropertyArray; const ID: Byte; const Default: TMqttText): TMqttText;
var
  p: TMqttProperty;
begin
  if MqttFindProperty(Props, ID, p) then
      Result := p.Str1
  else
      Result := Default;
end;

function MqttHasProperty(const Props: TMqttPropertyArray; const ID: Byte): Boolean;
var
  p: TMqttProperty;
begin
  Result := MqttFindProperty(Props, ID, p);
end;

procedure AddProp(var Props: TMqttPropertyArray; const ID: Byte);
var
  n: Integer;
begin
  n := Length(Props);
  SetLength(Props, n + 1);
  Props[n].ID := ID;
  Props[n].Num := 0;
  SetLength(Props[n].Bin, 0);
  Props[n].Str1.Clear;
  Props[n].Str2.Clear;
end;

procedure MqttAddByteProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: Byte);
begin
  AddProp(Props, ID);
  Props[High(Props)].Num := Value;
end;

procedure MqttAddWordProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: Word);
begin
  AddProp(Props, ID);
  Props[High(Props)].Num := Value;
end;

procedure MqttAddDWordProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: UInt32);
begin
  AddProp(Props, ID);
  Props[High(Props)].Num := Value;
end;

procedure MqttAddVarIntProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: UInt32);
begin
  AddProp(Props, ID);
  Props[High(Props)].Num := Value;
end;

procedure MqttAddStringProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: TMqttText);
begin
  AddProp(Props, ID);
  Props[High(Props)].Str1 := Value;
end;

procedure MqttAddBinaryProperty(var Props: TMqttPropertyArray; const ID: Byte; const Value: TBytes);
begin
  AddProp(Props, ID);
  Props[High(Props)].Bin := Copy(Value);
end;

procedure MqttAddPairProperty(var Props: TMqttPropertyArray; const Key, Value: TMqttText);
begin
  AddProp(Props, MQTT_PROP_USER_PROPERTY);
  Props[High(Props)].Str1 := Key;
  Props[High(Props)].Str2 := Value;
end;

initialization
  MT19937Randomize;

end.
