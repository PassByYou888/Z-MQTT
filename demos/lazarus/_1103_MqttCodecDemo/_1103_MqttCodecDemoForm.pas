unit _1103_MqttCodecDemoForm;

{ Demo 1103 - MQTT codec workbench, interactive LCL edition.

  What the person at the screen can do:
    - pick a packet type, edit the fields, press "编码" and read the wire bytes
      as hex
    - paste or edit hex, press "解析十六进制" and read the parsed field list
    - press "全部往返校验" to push one packet of every type through
      encode -> decode -> re-encode and see a per-type PASS/FAIL list

  The layout lives in _1103_MqttCodecDemoForm.lfm, not in code.
  Command line switches (all optional):
    -shot            write <exe>_screen.png and exit (also <exe>_suite.txt)
    -shot:<file>     write that file and exit (also <exe>_suite.txt)
    -size:<W>x<H>    open with that client size (for screenshot checks)
    -click[:<file>]  click encode, decode and the suite, write the result
  Closing the window writes <exe>_run.log next to the .exe.

  Port notes (LCL + FPC 3.2.2):
  - TGridPanel (Delphi VCL) does not exist in LCL: FBody is a plain panel and
    FormResize gives the three cards one third of the width each.
  - Text that goes ON THE WIRE is moved through .Bytes (Utf8ToMqttText /
    MqttTextToUtf8). The implicit TMqttText assignment on FPC re-reads UTF-8
    bytes with the ANSI code page and would put mojibake on the wire.
  - Payload is TBytes: Utf8BytesOf / Utf8TextOf, never TEncoding, which double
    encodes an already UTF-8 AnsiString on FPC.
  - TPngImage -> TPortableNetworkGraphic, TFile.WriteAllLines -> SaveTextFile. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, StrUtils, DateUtils, Math,
  Controls, Forms, Graphics, StdCtrls, ExtCtrls, Dialogs,
  Z.Core, Z.MQTT.Types, Z.MQTT.Packet,
  _1100_Common;

type
  TFormCodec = class(TForm)
    { Published: streamed from _1103_MqttCodecDemoForm.lfm. The form designer
      owns the layout; this unit only reads and writes the values. }
    FHead: TPanel;
    FTitle: TLabel;
    FSubtitle: TLabel;
    FParams: TPanel;
    FCapType: TLabel;
    FCapVersion: TLabel;
    FCapQoS: TLabel;
    FCbType: TComboBox;
    FCbVersion: TComboBox;
    FCbQoS: TComboBox;
    FBtnEncode: TButton;
    FBtnDecode: TButton;
    FBtnSuite: TButton;
    FBottom: TPanel;
    FBottomCap: TLabel;
    FSuiteList: TListBox;
    FSummary: TLabel;
    /// Was a TGridPanel in the VCL original; three alLeft cards in LCL.
    FBody: TPanel;
    FC1: TPanel;
    FC2: TPanel;
    FC3: TPanel;
    FCardFields: TPanel;
    FCardHex: TPanel;
    FCardParsed: TPanel;
    FFieldsTitle: TLabel;
    FHexTitle: TLabel;
    FHexHint: TLabel;
    FParsedTitle: TLabel;
    FLbClientID: TLabel;
    FLbTopic: TLabel;
    FLbPacketID: TLabel;
    FLbPayload: TLabel;
    FLbFilter: TLabel;
    FLbReason: TLabel;
    FLbKeepAlive: TLabel;
    FEdClientID: TEdit;
    FEdTopic: TEdit;
    FEdPacketID: TEdit;
    FEdPayload: TEdit;
    FEdFilter: TEdit;
    FEdReason: TEdit;
    FEdKeepAlive: TEdit;
    FHex: TMemo;
    FParsed: TMemo;
    FTimer: TTimer;
    { Event handlers bound from the .lfm; only published methods can be bound. }
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure TypeChanged(Sender: TObject);
    procedure BtnEncodeClick(Sender: TObject);
    procedure BtnDecodeClick(Sender: TObject);
    procedure BtnSuiteClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
  private
    FShotPath: string;
    FShotDone: Boolean;
    /// -size:<W>x<H> is applied in FormShow, not in the constructor: resizing a
    /// form that has no handle yet made LCL size the window to the whole desktop
    /// on this machine (measured 1840x1038 whatever was asked).
    FWantW: Integer;
    FWantH: Integer;
    FStartTick: TDateTime;
    FClosing: Boolean;
    /// -click[:<file>] presses the real encode/decode/suite buttons; the pass
    /// exists so the wiring can be checked without a person at the keyboard.
    FClickPath: string;
    FClickDone: Boolean;
    procedure RunClickPass(const FileName: string);
    function CurrentVersion: TMqttVersion;
    function CurrentQoS: TMqttQoS;
    function SelectedType: TMqttPacketType;
    procedure ApplyFields(const Pkt: TMqttPacket);
    function DescribeFields(const Pkt: TMqttPacket): string;
    procedure ShowBytes(const Data: TBytes);
    function ParseHex(const HexText: string; out Data: TBytes; out Err: string): Boolean;
    /// Three equal cards; called from FormResize so the windows never overlap
    /// when the user drags the frame.
    procedure LayoutBody;
    { Artifact / command line plumbing, same contract as the other demos:
      -shot / -shot:<file>, -size:<W>x<H>, <exe>_run.log next to the .exe. }
    procedure ParseCommandLine;
    procedure SaveArtifacts;
  public
    constructor Create(AOwner: TComponent); override;
  end;

var
  FormCodec: TFormCodec;

implementation

{$R *.lfm}

const
  CTypeNames: array[0..13] of string = (
    'CONNECT', 'CONNACK', 'PUBLISH', 'PUBACK', 'PUBREC', 'PUBREL', 'PUBCOMP',
    'SUBSCRIBE', 'SUBACK', 'UNSUBSCRIBE', 'UNSUBACK', 'PINGREQ', 'PINGRESP',
    'DISCONNECT');

function TypeOfIndex(const Index: Integer): TMqttPacketType;
begin
  case Index of
    0: Result := mptConnect;
    1: Result := mptConnAck;
    2: Result := mptPublish;
    3: Result := mptPubAck;
    4: Result := mptPubRec;
    5: Result := mptPubRel;
    6: Result := mptPubComp;
    7: Result := mptSubscribe;
    8: Result := mptSubAck;
    9: Result := mptUnsubscribe;
    10: Result := mptUnsubAck;
    11: Result := mptPingReq;
    12: Result := mptPingResp;
  else
    Result := mptDisconnect;
  end;
end;

/// Name for a packet type, with a safe fallback for a decoded reserved value.
function TypeNameOf(const T: TMqttPacketType): string;
var
  n: Integer;
begin
  n := Ord(T);
  if (n >= 1) and (n <= 14) then
    Result := CTypeNames[n - 1]
  else
    Result := Format('RESERVED(%d)', [n]);
end;

function VersionName(const V: TMqttVersion): string;
begin
  case V of
    mvMqtt311: Result := 'MQTT 3.1.1';
    mvMqtt5: Result := 'MQTT 5.0';
  else
    Result := 'MQTT 3.1';
  end;
end;

function HexDump(const Data: TBytes): string;
var
  i, j: Integer;
  Line: string;
begin
  Result := '';
  i := 0;
  while i < Length(Data) do
  begin
    Line := Format('%.4x  ', [i]);
    for j := 0 to 15 do
    begin
      if i + j < Length(Data) then
        Line := Line + Format('%.2x ', [Data[i + j]])
      else
        Line := Line + '   ';
      if j = 7 then
        Line := Line + ' ';
    end;
    Line := Line + ' |';
    for j := 0 to 15 do
      if i + j < Length(Data) then
      begin
        if (Data[i + j] >= 32) and (Data[i + j] < 127) then
          Line := Line + Chr(Data[i + j])
        else
          Line := Line + '.';
      end;
    Line := Line + '|';
    Result := Result + Line + #13#10;
    Inc(i, 16);
  end;
end;

{ TFormCodec }

constructor TFormCodec.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ParseCommandLine;
  LayoutBody;
  // Show the default packet immediately: the window never opens empty.
  BtnEncodeClick(nil);
  if not FShotPath.IsEmpty then
  begin
    BtnSuiteClick(nil);
    // Unattended runs also leave the full per-type log next to the picture:
    // the list box can only show a handful of rows, the file shows all 42.
    try
      SaveTextFile(FSuiteList.Items, ExeSideFile('_suite.txt'));
    except
      // A diagnostic dump must never break the demo run itself.
    end;
  end;
end;

procedure TFormCodec.FormShow(Sender: TObject);
begin
  // -size is honoured here so the window already has a handle; the lower bounds
  // only ever move down, never up, so a smaller check window is really smaller.
  if FWantW > 0 then
  begin
    if FWantW < Constraints.MinWidth then
      Constraints.MinWidth := FWantW;
    if FWantH < Constraints.MinHeight then
      Constraints.MinHeight := FWantH;
    ClientWidth := FWantW;
    ClientHeight := FWantH;
  end;
  Trace(Format('show: %dx%d state=%d', [ClientWidth, ClientHeight, Ord(WindowState)]));
  LayoutBody;
end;

procedure TFormCodec.LayoutBody;
var
  Third: Integer;
begin
  if (FBody = nil) or (FC1 = nil) then
    Exit;
  Third := FBody.ClientWidth div 3;
  FC1.Width := Third;
  FC2.Width := Third;
  // The last card takes the remainder so rounding never leaves a gap.
  FC3.Width := FBody.ClientWidth - Third * 2;
  // Keep the hex memo clear of the hint that sits on the card's bottom edge.
  if (FCardHex <> nil) and (FHex <> nil) then
    FHex.Height := Max(80, FCardHex.ClientHeight - 32 - 30);
end;

function TFormCodec.SelectedType: TMqttPacketType;
begin
  Result := TypeOfIndex(FCbType.ItemIndex);
end;

function TFormCodec.CurrentVersion: TMqttVersion;
begin
  case FCbVersion.ItemIndex of
    0: Result := mvMqtt31;
    2: Result := mvMqtt5;
  else
    Result := mvMqtt311;
  end;
end;

function TFormCodec.CurrentQoS: TMqttQoS;
begin
  case FCbQoS.ItemIndex of
    0: Result := mqAtMostOnce;
    2: Result := mqExactlyOnce;
  else
    Result := mqAtLeastOnce;
  end;
end;

procedure TFormCodec.TypeChanged(Sender: TObject);
var
  T: TMqttPacketType;
begin
  T := SelectedType;
  // Gray out what the chosen packet does not carry; the fields stay in place so
  // the layout never jumps around while the type is switched.
  FEdClientID.Enabled := T = mptConnect;
  FLbClientID.Enabled := FEdClientID.Enabled;
  FEdTopic.Enabled := (T = mptPublish) or (T = mptSubscribe) or (T = mptUnsubscribe);
  FLbTopic.Enabled := FEdTopic.Enabled;
  FEdPayload.Enabled := T = mptPublish;
  FLbPayload.Enabled := FEdPayload.Enabled;
  FEdFilter.Enabled := (T = mptSubscribe) or (T = mptUnsubscribe);
  FLbFilter.Enabled := FEdFilter.Enabled;
  FEdPacketID.Enabled := (T = mptPublish) or (T = mptPubAck) or (T = mptPubRec) or
    (T = mptPubRel) or (T = mptPubComp) or (T = mptSubscribe) or (T = mptSubAck) or
    (T = mptUnsubscribe) or (T = mptUnsubAck);
  FLbPacketID.Enabled := FEdPacketID.Enabled;
  FEdReason.Enabled := (T = mptConnAck) or (T = mptDisconnect);
  FLbReason.Enabled := FEdReason.Enabled;
  FEdKeepAlive.Enabled := T = mptConnect;
  FLbKeepAlive.Enabled := FEdKeepAlive.Enabled;
end;

procedure TFormCodec.ApplyFields(const Pkt: TMqttPacket);
begin
  Pkt.ClientID := Utf8ToMqttText(Trim(FEdClientID.Text));
  Pkt.CleanStart := True;
  Pkt.KeepAlive := StrToIntDef(Trim(FEdKeepAlive.Text), 60);
  // Both bytes must follow the combo, otherwise the "5.0" option would still
  // emit a 3.1.1 CONNECT and the demo would lie about what it shows.
  Pkt.ProtocolName := Utf8ToMqttText(MqttVersionProtocolName(CurrentVersion));
  Pkt.ProtocolLevel := MqttVersionLevel(CurrentVersion);
  Pkt.Topic := Utf8ToMqttText(Trim(FEdTopic.Text));
  Pkt.PacketID := StrToIntDef(Trim(FEdPacketID.Text), 1);
  Pkt.QoS := CurrentQoS;
  Pkt.Retain := False;
  Pkt.Payload := Utf8BytesOf(FEdPayload.Text);
  Pkt.ReasonCode := StrToIntDef(Trim(FEdReason.Text), 0);

  case Pkt.PacketType of
    mptSubscribe, mptUnsubscribe:
      begin
        SetLength(Pkt.Subscriptions, 1);
        Pkt.Subscriptions[0].Filter := Utf8ToMqttText(Trim(FEdFilter.Text));
        Pkt.Subscriptions[0].QoS := CurrentQoS;
      end;
    mptSubAck, mptUnsubAck:
      begin
        if CurrentVersion = mvMqtt5 then
        begin
          SetLength(Pkt.ReasonCodes, 1);
          Pkt.ReasonCodes[0] := 0;
        end;
      end;
  end;
end;

function TFormCodec.DescribeFields(const Pkt: TMqttPacket): string;
var
  S: TStringList;
  i: Integer;
  Sub: TMqttSubscription;
begin
  S := TStringList.Create;
  try
    S.Add('packet type      : ' + TypeNameOf(Pkt.PacketType) +
      Format(' (%d)', [Ord(Pkt.PacketType)]));
    S.Add('fixed flags      : 0x' + IntToHex(Pkt.Flags, 2));
    S.Add('remaining length : ' + IntToStr(Pkt.RawRemainingLength));
    case Pkt.PacketType of
      mptConnect:
        begin
          S.Add('protocol         : ' + MqttTextToUtf8(Pkt.ProtocolName) +
            ' level ' + IntToStr(Pkt.ProtocolLevel));
          S.Add('client id        : ' + MqttTextToUtf8(Pkt.ClientID));
          S.Add('clean start      : ' + BoolToStr(Pkt.CleanStart, True));
          S.Add('keep alive       : ' + IntToStr(Pkt.KeepAlive));
        end;
      mptConnAck:
        begin
          S.Add('session present  : ' + BoolToStr(Pkt.SessionPresent, True));
          S.Add('reason code      : ' + IntToStr(Pkt.ReasonCode));
        end;
      mptPublish:
        begin
          S.Add('topic            : ' + MqttTextToUtf8(Pkt.Topic));
          S.Add('packet id        : ' + IntToStr(Pkt.PacketID));
          S.Add('qos              : ' + IntToStr(Ord(Pkt.QoS)));
          S.Add('retain / dup     : ' + BoolToStr(Pkt.Retain, True) + ' / ' +
            BoolToStr(Pkt.Dup, True));
          S.Add('payload          : ' + Utf8TextOf(Pkt.Payload));
        end;
      mptSubscribe, mptUnsubscribe:
        begin
          for i := 0 to High(Pkt.Subscriptions) do
          begin
            Sub := Pkt.Subscriptions[i];
            S.Add(Format('filter[%d]        : %s  QoS%d',
              [i, MqttTextToUtf8(Sub.Filter), Ord(Sub.QoS)]));
          end;
          if Pkt.PacketType = mptSubscribe then
            S.Add('packet id        : ' + IntToStr(Pkt.PacketID));
        end;
      mptPubAck, mptPubRec, mptPubRel, mptPubComp:
        S.Add('packet id        : ' + IntToStr(Pkt.PacketID));
      mptSubAck, mptUnsubAck:
        begin
          S.Add('packet id        : ' + IntToStr(Pkt.PacketID));
          for i := 0 to High(Pkt.ReasonCodes) do
            S.Add(Format('reason code[%d]  : %d', [i, Pkt.ReasonCodes[i]]));
        end;
      mptDisconnect:
        S.Add('reason code      : ' + IntToStr(Pkt.ReasonCode));
    else
      S.Add('(no variable header)');
    end;
    S.Add('');
    S.Add('describe()       : ' + Pkt.Describe);
    Result := S.Text;
  finally
    S.Free;
  end;
end;

procedure TFormCodec.ShowBytes(const Data: TBytes);
begin
  FHex.Lines.BeginUpdate;
  try
    FHex.Lines.Text := HexDump(Data);
    FHex.Lines.Add('');
    FHex.Lines.Add('total ' + IntToStr(Length(Data)) + ' bytes');
  finally
    FHex.Lines.EndUpdate;
  end;
end;

function TFormCodec.ParseHex(const HexText: string; out Data: TBytes;
  out Err: string): Boolean;
var
  Lines: TStringList;
  Line, Part: string;
  k, i, n, q: Integer;
  Bytes: TBytes;

  function IsHexChar(const C: Char): Boolean;
  begin
    Result := CharInSet(C, ['0'..'9', 'a'..'f', 'A'..'F']);
  end;

  function IsHexRun(const S: string): Boolean;
  var
    p: Integer;
  begin
    Result := S <> '';
    for p := 1 to Length(S) do
      if not IsHexChar(S[p]) then
        Exit(False);
  end;

begin
  Result := False;
  Err := '';
  n := 0;
  SetLength(Bytes, 256);
  Lines := TStringList.Create;
  try
    Lines.Text := HexText;
    for k := 0 to Lines.Count - 1 do
    begin
      Line := Lines[k];
      // The dump closes every line with "|ascii|"; that column is decoration and
      // must never be read as payload.
      i := Pos('|', Line);
      if i > 0 then
        Line := Copy(Line, 1, i - 1);
      Line := Trim(Line);
      if Line = '' then
        Continue;
      // "total 42 bytes" is a footer, not a byte.
      if StartsText('total', LowerCase(Line)) then
        Continue;
      // Strip the 4 digit offset the dump puts in front of the pairs. Without
      // this the decode button would read "0000" as four zero bytes and every
      // packet would start with 0x00, which the parser reports as reserved.
      i := Pos(' ', Line);
      if i = 0 then
        i := Pos(#9, Line);
      if i > 0 then
      begin
        Part := Copy(Line, 1, i - 1);
        if (Length(Part) >= 4) and IsHexRun(Part) then
        begin
          Line := Trim(Copy(Line, i + 1, MaxInt));
          if Line = '' then
            Continue;
        end;
      end;
      // Everything left is payload: single pairs, "0a0b" runs, spaces, commas.
      i := 1;
      while i <= Length(Line) do
      begin
        if not IsHexChar(Line[i]) then
        begin
          Inc(i);
          Continue;
        end;
        Part := '';
        while (i <= Length(Line)) and IsHexChar(Line[i]) do
        begin
          Part := Part + Line[i];
          Inc(i);
        end;
        if Odd(Length(Part)) then
        begin
          Err := 'hex digit run "' + Part + '" has an odd length';
          Exit;
        end;
        q := 1;
        while q <= Length(Part) do
        begin
          if n >= Length(Bytes) then
            SetLength(Bytes, Length(Bytes) * 2);
          Bytes[n] := Byte(StrToInt('$' + Copy(Part, q, 2)));
          Inc(n);
          Inc(q, 2);
        end;
      end;
    end;
  finally
    Lines.Free;
  end;
  if n = 0 then
  begin
    Err := '没有读到任何十六进制字节';
    Exit;
  end;
  SetLength(Data, n);
  Move(Bytes[0], Data[0], n);
  Result := True;
end;

procedure TFormCodec.BtnEncodeClick(Sender: TObject);
var
  Pkt: TMqttPacket;
  Data: TBytes;
  V: TMqttVersion;
begin
  V := CurrentVersion;
  Data := nil;
  FParsed.Lines.Clear;
  Pkt := TMqttPacket.Create(SelectedType);
  try
    ApplyFields(Pkt);
    try
      Data := Pkt.Encode(V);
    except
      on E: Exception do
      begin
        FParsed.Lines.Add('encode failed: ' + E.ClassName + ': ' + E.Message);
        Exit;
      end;
    end;
  finally
    Pkt.Free;
  end;

  ShowBytes(Data);

  // Immediately decode our own output: the person sees both directions at once.
  if Length(Data) = 0 then
  begin
    FParsed.Lines.Add('encode produced an empty frame');
    Exit;
  end;
  try
    Pkt := MqttDecodePacket(@Data[0], Length(Data), V, 1024 * 1024);
    try
      FParsed.Lines.Text := DescribeFields(Pkt);
    finally
      Pkt.Free;
    end;
  except
    on E: Exception do
      FParsed.Lines.Add('decode of own output failed: ' + E.Message);
  end;
end;

procedure TFormCodec.BtnDecodeClick(Sender: TObject);
var
  Data: TBytes;
  Err: string;
  Pkt: TMqttPacket;
begin
  if not ParseHex(FHex.Lines.Text, Data, Err) then
  begin
    FParsed.Lines.Text := 'hex parse failed: ' + Err;
    Exit;
  end;
  try
    Pkt := MqttDecodePacket(@Data[0], Length(Data), CurrentVersion, 1024 * 1024);
    try
      FParsed.Lines.Text := DescribeFields(Pkt);
    finally
      Pkt.Free;
    end;
  except
    on E: Exception do
      FParsed.Lines.Text := 'decode failed: ' + E.ClassName + ': ' + E.Message;
  end;
end;

procedure TFormCodec.BtnSuiteClick(Sender: TObject);
var
  idx, Passed, Failed: Integer;
  V: TMqttVersion;
  Pkt, Back: TMqttPacket;
  Data1, Data2: TBytes;
  T: TMqttPacketType;
  Line: string;
begin
  Passed := 0;
  Failed := 0;
  FSuiteList.Items.BeginUpdate;
  try
    FSuiteList.Items.Clear;
    // All three wire formats in one pass: the same 14 packet types must survive
    // encode -> decode -> re-encode identically, whatever the property block
    // looks like, so a regression in one version cannot hide behind another.
    for V := Low(TMqttVersion) to High(TMqttVersion) do
    begin
      FSuiteList.Items.Add(Format('==== %s ====', [VersionName(V)]));
      for idx := 0 to High(CTypeNames) do
      begin
        T := TypeOfIndex(idx);
        Data1 := nil;
        Data2 := nil;
        Line := Format('%-12s ', [CTypeNames[idx]]);
        Pkt := TMqttPacket.Create(T);
        try
          // Fill a deterministic sample packet for this type.
          case T of
            mptConnect:
              begin
                Pkt.ClientID := Utf8ToMqttText('codec-suite');
                Pkt.CleanStart := True;
                Pkt.KeepAlive := 30;
                // The decoder only accepts "MQIsdp" at level 3, so the suite has
                // to spell the name the same way the client does.
                Pkt.ProtocolName := Utf8ToMqttText(MqttVersionProtocolName(V));
              end;
            mptConnAck:
              begin
                Pkt.SessionPresent := False;
                Pkt.ReasonCode := 0;
              end;
            mptPublish:
              begin
                Pkt.Topic := Utf8ToMqttText('suite/topic');
                Pkt.QoS := mqAtLeastOnce;
                Pkt.PacketID := 11;
                Pkt.Payload := Utf8BytesOf('suite payload');
              end;
            mptPubAck, mptPubRec, mptPubRel, mptPubComp:
              Pkt.PacketID := 22;
            mptSubscribe:
              begin
                Pkt.PacketID := 33;
                SetLength(Pkt.Subscriptions, 1);
                Pkt.Subscriptions[0].Filter := Utf8ToMqttText('suite/#');
                Pkt.Subscriptions[0].QoS := mqAtLeastOnce;
              end;
            mptUnsubscribe:
              begin
                Pkt.PacketID := 44;
                SetLength(Pkt.Subscriptions, 1);
                Pkt.Subscriptions[0].Filter := Utf8ToMqttText('suite/#');
              end;
            mptSubAck, mptUnsubAck:
              begin
                Pkt.PacketID := 55;
                if V = mvMqtt5 then
                begin
                  SetLength(Pkt.ReasonCodes, 1);
                  Pkt.ReasonCodes[0] := 0;
                end;
              end;
            mptDisconnect:
              Pkt.ReasonCode := 0;
          end;

          Data1 := Pkt.Encode(V);
          Back := MqttDecodePacket(@Data1[0], Length(Data1), V, 1024 * 1024);
          try
            Data2 := Back.Encode(V);
          finally
            Back.Free;
          end;

          if Length(Data1) <> Length(Data2) then
          begin
            Inc(Failed);
            Line := Line + Format('%3d B  FAIL (length %d -> %d)',
              [Length(Data1), Length(Data1), Length(Data2)]);
          end
          else if CompareMem(@Data1[0], @Data2[0], Length(Data1)) then
          begin
            Inc(Passed);
            Line := Line + Format('%3d B  PASS  %s', [Length(Data1), Pkt.Describe]);
          end
          else
          begin
            Inc(Failed);
            Line := Line + Format('%3d B  FAIL (bytes differ)', [Length(Data1)]);
          end;
        except
          on E: Exception do
          begin
            Inc(Failed);
            Line := Line + 'FAIL (' + E.ClassName + ': ' + E.Message + ')';
          end;
        end;
        Pkt.Free;
        FSuiteList.Items.Add(Line);
      end;
    end;
  finally
    FSuiteList.Items.EndUpdate;
  end;

  if Failed = 0 then
  begin
    FSummary.Caption := Format('%d/%d PASS   (3.1 + 3.1.1 + 5.0)',
      [Passed, Passed + Failed]);
    FSummary.Font.Color := TColor($0040A040);
  end
  else
  begin
    FSummary.Caption := Format('%d/%d PASS   %d FAILED  (3.1 + 3.1.1 + 5.0)',
      [Passed, Passed + Failed, Failed]);
    FSummary.Font.Color := TColor($002828C8);
  end;
end;

{ Clicks encode, decode and the full suite in the same order a person would,
  then records what the controls actually produced. }
procedure TFormCodec.RunClickPass(const FileName: string);
var
  SL: TStringList;
  Pass, Fail, i, SuitePass, SuiteFail: Integer;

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
    SL.Add(Format('  [%s] %-10s %s', [Verdict, Name, Detail]));
  end;

  function FirstLine(const M: TMemo): string;
  begin
    if M.Lines.Count > 0 then
      Result := M.Lines[0]
    else
      Result := '(empty)';
  end;

begin
  SL := TStringList.Create;
  try
    Pass := 0;
    Fail := 0;
    SL.Add('=== ' + ExeBaseName + ' / button pass ===');
    SL.Add(Format('wiring: encode=%s decode=%s suite=%s',
      [BoolToStr(FBtnEncode.Enabled, True), BoolToStr(FBtnDecode.Enabled, True),
       BoolToStr(FBtnSuite.Enabled, True)]));

    // Every packet type must survive the encode button followed by the decode
    // button: that pair is exactly what a visitor clicks to inspect the wire.
    for i := 0 to High(CTypeNames) do
    begin
      FCbType.ItemIndex := i;
      FBtnEncode.Click;
      PumpMessages(40);
      FBtnDecode.Click;
      PumpMessages(40);
      Check(CTypeNames[i],
        Format('hex=%d chars, parsed="%s"',
          [Length(Trim(FHex.Lines.Text)), FirstLine(FParsed)]),
        (Trim(FHex.Lines.Text) <> '') and (Trim(FParsed.Lines.Text) <> '') and
          (Pos('failed', LowerCase(FParsed.Lines.Text)) = 0));
    end;

    // One publish packet through all three wire formats proves the combo wiring.
    FCbType.ItemIndex := 2;
    for i := 0 to 2 do
    begin
      FCbVersion.ItemIndex := i;
      FBtnEncode.Click;
      PumpMessages(40);
      Check('ver ' + FCbVersion.Text,
        Format('hex=%d chars, parsed="%s"',
          [Length(Trim(FHex.Lines.Text)), FirstLine(FParsed)]),
        (Trim(FHex.Lines.Text) <> '') and (Trim(FParsed.Lines.Text) <> ''));
    end;
    FCbVersion.ItemIndex := 1;

    FBtnSuite.Click;
    PumpMessages(600);
    SuitePass := 0;
    SuiteFail := 0;
    for i := 0 to FSuiteList.Items.Count - 1 do
      if Pos('PASS', FSuiteList.Items[i]) > 0 then
        Inc(SuitePass)
      else if Pos('FAIL', FSuiteList.Items[i]) > 0 then
        Inc(SuiteFail);
    Check('suite button', Format('%d PASS / %d FAIL, summary "%s"',
      [SuitePass, SuiteFail, FSummary.Caption]),
      (SuiteFail = 0) and (SuitePass = 42));

    SL.Add(Format('clicked_pass=%d clicked_fail=%d', [Pass, Fail]));
    SaveTextFile(SL, FileName);
  finally
    SL.Free;
  end;
  Close;
end;

procedure TFormCodec.TimerTick(Sender: TObject);
begin
  if FClosing then
    Exit;

  if (not FClickDone) and (not FClickPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 1200) then
  begin
    FClickDone := True;
    RunClickPass(FClickPath);
    Exit;
  end;
  if (not FShotDone) and (not FShotPath.IsEmpty) and
     (MilliSecondsBetween(FStartTick, Now) >= 4000) then
  begin
    FShotDone := True;
    SnapshotForm(Self, FShotPath);
    Close;
  end;
end;

{ Command line and artifacts }

procedure TFormCodec.ParseCommandLine;
var
  i, Sep, W, H: Integer;
  P, S: string;
begin
  FStartTick := Now;
  for i := 1 to ParamCount do
  begin
    P := ParamStr(i);
    if StartsText('-shot', P) then
    begin
      if (Length(P) > 5) and (P[6] = ':') then
        FShotPath := Copy(P, 7, MaxInt)
      else
        FShotPath := ExeSideFile('_screen.png');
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
            // Remembered only; FormShow applies it once the window handle
            // exists. Resizing a handle-less form here made LCL open the window
            // at desktop size (measured 1840x1038 whatever was asked).
            FWantW := W;
            FWantH := H;
          end;
        except
          // A malformed -size is ignored on purpose: the .lfm size still wins.
        end;
    end
    else if StartsText('-click:', P) then
      FClickPath := Copy(P, Length('-click:') + 1, MaxInt)
    else if SameText(P, '-click') then
      FClickPath := ExeSideFile('_click.txt');
  end;
end;

/// Writes "<exe>_run.log": what was encoded, the hex dump, the parsed field
/// list and the suite verdict. Everything lands next to the .exe only.
procedure TFormCodec.SaveArtifacts;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add('exe        : ' + ParamStr(0));
    L.Add('started    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', FStartTick));
    L.Add('stopped    : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    L.Add('window     : ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight));
    L.Add('packet     : ' + FCbType.Text);
    L.Add('protocol   : ' + FCbVersion.Text);
    L.Add('qos        : ' + FCbQoS.Text);
    L.Add('summary    : ' + FSummary.Caption);
    L.Add('--- hex ---');
    L.AddStrings(FHex.Lines);
    L.Add('--- parsed ---');
    L.AddStrings(FParsed.Lines);
    L.Add('--- suite ---');
    L.AddStrings(FSuiteList.Items);
    SaveTextFile(L, ExeSideFile('_run.log'));
  finally
    L.Free;
  end;

  // The click pass clears the panes before it closes; photographing that would
  // publish an empty window as evidence. Its verdict lives in _click.txt.
  if FShotPath.IsEmpty and FClickPath.IsEmpty then
    SnapshotForm(Self, ExeSideFile('_screen.png'));
end;

procedure TFormCodec.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  if FClosing then
    Exit;
  FClosing := True;
  if FTimer <> nil then
    FTimer.Enabled := False;
  SaveArtifacts;
end;

procedure TFormCodec.FormResize(Sender: TObject);
begin
  LayoutBody;
end;

end.
