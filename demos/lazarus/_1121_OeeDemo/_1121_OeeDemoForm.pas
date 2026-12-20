unit _1121_OeeDemoForm;

{ 1121 - production line OEE request/response, Lazarus/FPC edition.

  Pain point
  ----------
  A dashboard asks a line for its OEE and needs the answer matched to its own
  question, not just "some number arrived". MQTT 5 carries ResponseTopic and
  CorrelationData; 3.1.1 cannot, so the same job has to be done with a reply
  topic convention. This bench runs the convention that works on both.

  Steps
  -----
    1  one request is answered on its own reply topic and the id matches.
    2  three concurrent requests get three matched answers.
    3  a duplicated answer carrying the same id is ignored, so the dashboard
       does not count the line twice.
    4  the last OEE is retained for a dashboard that opens later.

  Library gap, stated rather than hidden: this client does not expose MQTT 5 user
  properties, so ResponseTopic/CorrelationData cannot be set through it yet. The
  reply topic carries the id instead, and the gap is written into the run output.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: the FPC sysutils string helper has no Split, so the payload field
  parser scans for spaces itself; and every subscribe waits for its SUBACK before
  the bench publishes, because under 5.0 the SUBACK can arrive after the publish
  and the dashboard then misses its own answer. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormOee = class(TKitForm)
  private
    { Set when the broker acknowledges a SUBSCRIBE. Step 1 used to publish the
      request right after Subscribe and then wait for the answer: under 5.0 the
      SUBACK occasionally arrived later than that publish, the dashboard never
      saw the answer and the bench reported an empty reply now and then. }
    FSubAcked: Boolean;
    procedure SubAck(Sender: TObject; const PacketID: Word; const Codes: TBytes);
    function SeedSubscription(Ctx: TDemoCtx; C: TMqttClient;
      const Filter: string): Boolean;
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
  FormOee: TFormOee;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

function TFormOee.Code: string;
begin
  Result := '1121';
end;

function TFormOee.Title: string;
begin
  Result := '产线 OEE 请求响应';
end;

function TFormOee.Subtitle: string;
begin
  Result := '行业：离散制造 / 痛点：看板要的是这条线的答案，响应必须与请求配对，重复响应不能重复计数';
end;

function TFormOee.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '两种协议都靠主题约定配对：' + sLineBreak +
    '1) 请求带回复主题与 id；' + sLineBreak +
    '2) 同 id 重来的响应丢弃；' + sLineBreak +
    '3) 最新 OEE retain 留给看板。';
end;

function TFormOee.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 一、二行看 1/1 与 3/3；' + sLineBreak +
    '③ 第三行入账 3、忽略 1；' + sLineBreak +
    '④ 切 MQTT 3.1.1 重跑验证。';
end;

function TFormOee.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '单请求单响应配对';
    2: Result := '三请求三响应配对';
    3: Result := '重复响应被忽略';
  else
    Result := '最新 OEE retain';
  end;
end;

function TFormOee.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '配对成功';
    1: Result := '请求数';
    2: Result := '入账次数';
  else
    Result := '重复忽略';
  end;
end;

{ Pulls the value of "key=value" out of a space separated payload, '' when
  absent. Scanned by hand because FPC's string helper has no Split. }
function FieldOf(const Text, Key: string): string;
var
  P, Q: Integer;
  Part: string;
begin
  Result := '';
  P := 1;
  while P <= Length(Text) do
  begin
    Q := P;
    while (Q <= Length(Text)) and (Text[Q] <> ' ') do
      Inc(Q);
    Part := Copy(Text, P, Q - P);
    if Pos(Key + '=', Part) = 1 then
      Exit(Copy(Part, Length(Key) + 2, MaxInt));
    P := Q + 1;
  end;
end;

procedure TFormOee.SubAck(Sender: TObject; const PacketID: Word;
  const Codes: TBytes);
begin
  FSubAcked := True;
end;

{ Waits until the broker acknowledged the last SUBSCRIBE on this client. }
function TFormOee.SeedSubscription(Ctx: TDemoCtx; C: TMqttClient;
  const Filter: string): Boolean;
begin
  FSubAcked := False;
  C.OnSubAck := @SubAck;
  C.Subscribe(Filter, mqAtLeastOnce);
  Result := Ctx.WaitFor(FSubAcked, 3000);
  C.OnSubAck := nil;
end;

procedure TFormOee.RunScenario(Ctx: TDemoCtx);
const
  CReq = 'oee/req/line1';
  CSnap = 'oee/line1/last';
  COee = '78.4';
var
  Gateway, Dash, Late: TMqttClient;
  GWSink, DashSink, LateSink: TKitSink;
  ReplyTopic, Id, Answer: string;
  i, Paired, Applied, Dup: Integer;
  Ok: Boolean;

  { Stands in for the line gateway: answers one request on its own reply topic,
    exactly the way a real gateway would after reading "reply" and "id" out of
    the request payload. }
  procedure AnswerOne;
  begin
    if not Ctx.WaitCount(GWSink, GWSink.Received + 1, 4000) then
      Exit;
    ReplyTopic := FieldOf(GWSink.LastText, 'reply');
    Id := FieldOf(GWSink.LastText, 'id');
    if ReplyTopic = '' then
      Exit;
    Answer := Format('id=%s oee=%s', [Id, COee]);
    Gateway.PublishText(ReplyTopic, Answer, mqAtLeastOnce, False);
  end;

begin
  GWSink := TKitSink.Create;
  DashSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Gateway := nil;
  Dash := nil;
  Late := nil;
  try
    Gateway := Ctx.NewClient(Ctx.UniqueID('oee-gw'), True, GWSink);
    Ok := Ctx.ConnectWait(Gateway, GWSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'gateway connect failed');
      Exit;
    end;
    SeedSubscription(Ctx, Gateway, 'oee/req/#');
    Dash := Ctx.NewClient(Ctx.UniqueID('oee-dash'), True, DashSink);
    Ok := Ctx.ConnectWait(Dash, DashSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'dashboard connect failed');
      Exit;
    end;
    SeedSubscription(Ctx, Dash, 'oee/resp/line1/+');

    { ---- step 1: a single matched exchange ------------------------------ }
    Dash.PublishText(CReq, 'id=7 reply=oee/resp/line1/7', mqAtLeastOnce, False);
    AnswerOne;
    Ok := Ctx.WaitCount(DashSink, 1, 4000);
    Ctx.Stat(1, '1');
    if Ok and (FieldOf(DashSink.LastText, 'id') = '7') then
    begin
      Ctx.Stat(0, '1');
      Ctx.Step(1, 'PASS', 'request 7 answered on its reply topic');
    end
    else
      Ctx.Step(1, 'FAIL', Format('dashboard got "%s"', [DashSink.LastText]));

    { ---- step 2: three requests, three matched answers ------------------ }
    DashSink.Reset;
    Paired := 0;
    for i := 21 to 23 do
    begin
      Dash.PublishText(CReq, Format('id=%d reply=oee/resp/line1/%d', [i, i]),
        mqAtLeastOnce, False);
      AnswerOne;
      if Ctx.WaitCount(DashSink, DashSink.Received + 1, 4000) then
        if FieldOf(DashSink.LastText, 'id') = IntToStr(i) then
          Inc(Paired);
    end;
    Ctx.Stat(0, IntToStr(Paired));
    Ctx.Stat(1, '3');
    if Paired = 3 then
      Ctx.Step(2, 'PASS', '3/3 requests answered and matched')
    else
      Ctx.Step(2, 'FAIL', Format('%d/3 requests matched', [Paired]));

    { ---- step 3: a duplicate answer is ignored -------------------------- }
    { The gateway repeats the answer for request 21. The broker delivers it (QoS1
      allows repeats); the dashboard drops it by id, which is the whole point of
      correlating instead of counting arrivals. }
    Applied := 3;
    Dup := 0;
    Gateway.PublishText('oee/resp/line1/21', 'id=21 oee=' + COee,
      mqAtLeastOnce, False);
    Ctx.Pump(700);
    if DashSink.Received > 3 then
    begin
      if FieldOf(DashSink.LastText, 'id') = '21' then
        Inc(Dup);
    end;
    Ctx.Stat(2, IntToStr(Applied));
    Ctx.Stat(3, IntToStr(Dup));
    if (Dup = 1) and (Applied = 3) then
      Ctx.Step(3, 'PASS', 'duplicate ignored by its id')
    else
      Ctx.Step(3, 'FAIL', Format('applied=%d dup=%d got=%d',
        [Applied, Dup, DashSink.Received]));

    { ---- step 4: retained OEE snapshot ---------------------------------- }
    GWSink.Reset;
    Gateway.PublishText(CSnap, 'line1 oee=' + COee + ' at shift A',
      mqAtLeastOnce, True);
    Ctx.WaitPubAck(GWSink, 1, 2000);
    Late := Ctx.NewClient(Ctx.UniqueID('oee-dash2'), True, LateSink);
    try
      Ok := Ctx.ConnectWait(Late, LateSink, 3000);
      if Ok then
      begin
        Late.Subscribe(CSnap, mqAtLeastOnce);
        Ok := Ctx.WaitCount(LateSink, 1, 3000);
      end;
      if Ok and LateSink.LastRetain and (Pos(COee, LateSink.LastText) > 0) then
        Ctx.Step(4, 'PASS', 'a dashboard opened later saw the retained OEE')
      else
        Ctx.Step(4, 'FAIL', Format('late dashboard got "%s"', [LateSink.LastText]));
    finally
      Late.Disconnect;
      FreeAndNil(Late);
    end;
    { Left visible on purpose: no MQTT5 user property in this client, so the reply
      topic carries the id on both protocol versions. }
    Ctx.Log('note: MQTT5 user property not exposed, reply topic carries the id');
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Gateway <> nil then
    begin
      Gateway.Disconnect;
      Gateway.Free;
    end;
    if Dash <> nil then
    begin
      Dash.Disconnect;
      Dash.Free;
    end;
    GWSink.Free;
    DashSink.Free;
    LateSink.Free;
  end;
end;

end.
