unit _1126_SolarDemoForm;

{ 1126 - photovoltaic inverter curve upload, Lazarus/FPC edition.

  Pain point
  ----------
  An inverter uploads a daily power curve, but the cellular link only carries
  small frames and drops often. The curve has to be cut into chunks, and the cloud
  must be able to tell a complete curve from a partial one - otherwise the yield
  report is silently wrong.

  Steps
  -----
    1  a 4000-byte curve is cut into 8 chunks and sent over QoS1; the cloud
       reassembles all 8 and the byte count matches.
    2  the cloud is offline for the next upload; the persistent session replays
       all 8 chunks and the curve is complete again.
    3  a third upload arrives in reverse order; the index header still lets the
       cloud rebuild the curve.
    4  the latest output power is retained for a dashboard.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: the curve check always runs, even when the frame count already
  failed, so the reported byte count is real instead of a stale value (FPC `and`
  short-circuits); the cloud is released before it is reopened on the same id. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormSolar = class(TKitForm)
  protected
    function Code: string; override;
    function Title: string; override;
    function Subtitle: string; override;
    function PurposeText: string; override;
    function ClickPath: string; override;
    function StepName(const Index: Integer): string; override;
    function StatName(const Index: Integer): string; override;
    procedure RunScenario(Ctx: TDemoCtx); override;
  end;

var
  FormSolar: TFormSolar;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

const
  CChunk = 'solar/INV1/curve';
  CPower = 'solar/INV1/power';
  CParts = 8;
  CPartLen = 500;
  CPowerShort = '48.6kW';

{ Builds one chunk: a two-digit index, a separator, then 500 payload bytes. }
function MakeChunk(const Index: Integer; const Marker: Char): string;
begin
  Result := Format('%.2d|', [Index]) + StringOfChar(Marker, CPartLen);
end;

{ Rebuilds the curve from the frames the cloud received. Returns False when a
  chunk is missing, out of range, duplicated, or the wrong size - the ways a
  partial upload would otherwise look complete. }
function VerifyCurve(const Frames: TStrings; out TotalBytes: Integer): Boolean;
var
  i, idx, seen: Integer;
  Data: string;
  Got: array [0 .. CParts - 1] of Boolean;
begin
  Result := False;
  TotalBytes := 0;
  if Frames.Count < CParts then
    Exit;
  for i := 0 to CParts - 1 do
    Got[i] := False;
  for i := 0 to Frames.Count - 1 do
  begin
    Data := Frames[i];
    if Length(Data) < 4 then
      Exit;
    idx := StrToIntDef(Copy(Data, 1, 2), -1);
    if (idx < 1) or (idx > CParts) then
      Exit;
    if Got[idx - 1] then
      Exit;
    Got[idx - 1] := True;
    Inc(TotalBytes, Length(Data) - 3);
  end;
  seen := 0;
  for i := 0 to CParts - 1 do
    if Got[i] then
      Inc(seen);
  Result := (seen = CParts) and (TotalBytes = CParts * CPartLen);
end;

function TFormSolar.Code: string;
begin
  Result := '1126';
end;

function TFormSolar.Title: string;
begin
  Result := '光伏逆变器曲线回传';
end;

function TFormSolar.Subtitle: string;
begin
  Result := '行业：分布式光伏 / 痛点：弱网只能传小包，曲线必须切片；缺片的曲线也有数据，会算错发电量';
end;

function TFormSolar.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '分片与校验是本台的主题：' + sLineBreak +
    '1) 4000 字节切成 8 片；' + sLineBreak +
    '2) 缺片、重片、越界都判失败；' + sLineBreak +
    '3) 断网补传、乱序仍可重组。';
end;

function TFormSolar.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 前三行都是 4000 / 8；' + sLineBreak +
    '③ 第四行是最新功率；' + sLineBreak +
    '④ 切 MQTT 3.1.1 重跑验证。';
end;

function TFormSolar.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '8 片 QoS1 组包 4000 字节';
    2: Result := '断网补传 8 片仍完整';
    3: Result := '乱序到达仍可重组';
  else
    Result := '最新功率 retain';
  end;
end;

function TFormSolar.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '组包字节';
    1: Result := '补传片数';
    2: Result := '乱序片数';
  else
    Result := '最新功率';
  end;
end;

procedure TFormSolar.RunScenario(Ctx: TDemoCtx);
var
  Edge, Cloud, Late: TMqttClient;
  EdgeSink, CloudSink, LateSink: TKitSink;
  CloudID: string;
  i, Bytes: Integer;
  Ok, Counted, Verified: Boolean;
begin
  EdgeSink := TKitSink.Create;
  CloudSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Edge := nil;
  Cloud := nil;
  Late := nil;
  try
    Edge := Ctx.NewClient(Ctx.UniqueID('solar-edge'), True, EdgeSink);
    Ok := Ctx.ConnectWait(Edge, EdgeSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'edge connect failed');
      Exit;
    end;
    { Clean session off: the second upload happens while the cloud is down and
      must be delivered on the reconnect. }
    CloudID := Ctx.UniqueID('solar-cloud');
    Cloud := Ctx.NewClient(CloudID, False, CloudSink);
    Ok := Ctx.ConnectWait(Cloud, CloudSink, 3000);
    if Ok then
    begin
      Cloud.Subscribe(CChunk, mqAtLeastOnce);
      Ctx.Pump(150);
    end;

    { ---- step 1: an in-order upload ------------------------------------- }
    for i := 1 to CParts do
      Edge.PublishText(CChunk, MakeChunk(i, Chr(Ord('A') + i - 1)),
        mqAtLeastOnce, False);
    Counted := Ctx.WaitCount(CloudSink, CParts, 6000);
    { Run the verifier unconditionally: `Ok and VerifyCurve(...)` would skip it on
      a short count and report a byte total of zero as if the curve were read. }
    Verified := VerifyCurve(CloudSink.All, Bytes);
    Ctx.Stat(0, IntToStr(Bytes));
    if Counted and Verified then
      Ctx.Step(1, 'PASS', Format('%d/8 chunks, %d bytes, intact',
        [CloudSink.Received, Bytes]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/8 chunks, bytes=%d',
        [CloudSink.Received, Bytes]));

    { ---- step 2: the same upload during an outage ----------------------- }
    Cloud.Disconnect;
    FreeAndNil(Cloud);
    Ctx.Pump(300);
    for i := 1 to CParts do
      Edge.PublishText(CChunk, MakeChunk(i, Chr(Ord('A') + i - 1)),
        mqAtLeastOnce, False);
    Ctx.Pump(500);
    CloudSink.Reset;
    Cloud := Ctx.NewClient(CloudID, False, CloudSink);
    Counted := Ctx.ConnectWait(Cloud, CloudSink, 3000);
    if Counted then
      Counted := Ctx.WaitCount(CloudSink, CParts, 6000);
    Verified := VerifyCurve(CloudSink.All, Bytes);
    Ctx.Stat(1, IntToStr(CloudSink.Received));
    if Counted and Verified then
      Ctx.Step(2, 'PASS',
        Format('%d chunks replayed, complete', [CloudSink.Received]))
    else
      Ctx.Step(2, 'FAIL', Format('replayed=%d bytes=%d',
        [CloudSink.Received, Bytes]));

    { ---- step 3: reverse-order delivery -------------------------------- }
    CloudSink.Reset;
    for i := CParts downto 1 do
      Edge.PublishText(CChunk, MakeChunk(i, Chr(Ord('A') + i - 1)),
        mqAtLeastOnce, False);
    Counted := Ctx.WaitCount(CloudSink, CParts, 6000);
    Verified := VerifyCurve(CloudSink.All, Bytes);
    Ctx.Stat(2, IntToStr(CloudSink.Received));
    if Counted and Verified then
      Ctx.Step(3, 'PASS', 'reverse-order chunks rebuilt the curve')
    else
      Ctx.Step(3, 'FAIL', Format('chunks=%d bytes=%d',
        [CloudSink.Received, Bytes]));

    { ---- step 4: the retained power ------------------------------------ }
    EdgeSink.Reset;
    Edge.PublishText(CPower, 'power=' + CPowerShort, mqAtLeastOnce, True);
    Ctx.WaitPubAck(EdgeSink, 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('solar-dash'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(CPower, mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      { Only the value goes into the counter; it is what the dashboard shows. }
      Ctx.Stat(3, CPowerShort);
      if Ok and LateSink.LastRetain and
         (Pos(CPowerShort, LateSink.LastText) > 0) then
        Ctx.Step(4, 'PASS', 'dashboard saw the retained output power')
      else
        Ctx.Step(4, 'FAIL', Format('dashboard got "%s"', [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Edge <> nil then
    begin
      Edge.Disconnect;
      Edge.Free;
    end;
    if Cloud <> nil then
    begin
      Cloud.Disconnect;
      Cloud.Free;
    end;
    EdgeSink.Free;
    CloudSink.Free;
    LateSink.Free;
  end;
end;

end.
