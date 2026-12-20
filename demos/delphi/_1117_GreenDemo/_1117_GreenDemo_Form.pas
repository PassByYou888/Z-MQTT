unit _1117_GreenDemo_Form;

{ 1117 - greenhouse threshold supervision with shared subscriptions.

  Pain point
  ----------
  Three duty attendants watch the same greenhouse. If each of them subscribes
  on its own filter, one alarm is handled three times (three phones ring) and
  the fan-out triples the traffic. A shared subscription splits the same
  stream once between the attendants, which is what a duty rota needs.

  Steps
  -----
    1  30 frames go to a $share group: the three attendants split them, total
       30 and no duplicate handling - the rota-correct pattern.
    2  the same 30 frames on a plain filter: each attendant gets all 30, so the
       group handles 90 - exactly the fan-out cost the shared filter avoids.
    3  a threshold breach is published retained; a late attendant sees it
       immediately after subscribing.
    4  clearing it with an empty retained payload removes it, so the next
       attendant receives nothing.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .dfm; this unit only supplies the
  scenario and its captions. The bench takes no parameter. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  System.SysUtils, System.Classes, Vcl.Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit;

type
  TFormGreen = class(TKitForm)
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
  FormGreen: TFormGreen;

implementation

{$R *.dfm}

function TFormGreen.Code: string;
begin
  Result := '1117';
end;

function TFormGreen.Title: string;
begin
  Result := '农业大棚阈值值守';
end;

function TFormGreen.Subtitle: string;
begin
  Result := '行业：设施农业 / 痛点：三名值班员都订阅就会重复处理同一告警，普通扇出还放大带宽';
end;

function TFormGreen.PurposeText: string;
begin
  Result :=
    '真实 Broker 上对照两种订阅：' + sLineBreak +
    '1) $share 组在三人间分摊；' + sLineBreak +
    '2) 普通订阅每人各收一份；' + sLineBreak +
    '3) 阈值 retain 留下，空载荷清除。';
end;

function TFormGreen.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 看三行计数 30/30/90；' + sLineBreak +
    '③ 切 MQTT 3.1.1 重跑；' + sLineBreak +
    '④ 停止再启动，端口自动重开。';
end;

function TFormGreen.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '$share 三人分摊 30 帧';
    2: Result := '普通订阅每人 30 帧';
    3: Result := '阈值 retain 晚到可见';
  else
    Result := '空载荷清掉 retain';
  end;
end;

function TFormGreen.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '共享总量';
    1: Result := '普通单路';
    2: Result := '扇出总量';
  else
    Result := '阈值';
  end;
end;

procedure TFormGreen.RunScenario(Ctx: TDemoCtx);
const
  CFeed = 'farm/agri/temp';
  CAlert = 'farm/agri/alert';
  CShare = '$share/duty/farm/agri/#';
  CSent = 30;
var
  Farmer, Late: TMqttClient;
  FarmerSink, LateSink: TKitSink;
  Shared: array [0 .. 2] of TMqttClient;
  SharedSink: array [0 .. 2] of TKitSink;
  Plain: array [0 .. 2] of TMqttClient;
  PlainSink: array [0 .. 2] of TKitSink;
  i, k, Total: Integer;
  Ok: Boolean;
begin
  FarmerSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Farmer := nil;
  Late := nil;
  for i := 0 to 2 do
  begin
    Shared[i] := nil;
    Plain[i] := nil;
    SharedSink[i] := TKitSink.Create;
    PlainSink[i] := TKitSink.Create;
  end;
  try
    Farmer := Ctx.NewClient(Ctx.UniqueID('farm-pub'), True, FarmerSink);
    Ok := Ctx.ConnectWait(Farmer, FarmerSink, 3000);
    if not Ok then
    begin
      Ctx.Step(1, 'FAIL', 'publisher connect failed');
      Exit;
    end;

    // ---- step 1: the $share group splits one stream ----------------------
    // Clean session is on: the point here is live splitting, not queueing for
    // an absent attendant. A failed connect leaves the client unusable, so its
    // subscribe is skipped and the split counters show the real shortfall.
    for i := 0 to 2 do
    begin
      Shared[i] := Ctx.NewClient(Ctx.UniqueID('farm-duty' + IntToStr(i)), True,
        SharedSink[i]);
      Ok := Ok and Ctx.ConnectWait(Shared[i], SharedSink[i], 3000);
      if Ok then
        Shared[i].Subscribe(CShare, mqAtLeastOnce);
    end;
    // Subscription handshakes are asynchronous; give the broker a moment so
    // the first frames are not dropped as unmatched.
    Ctx.Pump(250);
    for k := 1 to CSent do
      Farmer.PublishText(CFeed, Format('t=%.1fC', [26.0 + k * 0.1]),
        mqAtLeastOnce, False);
    Ctx.Pump(1500);
    Total := SharedSink[0].Received + SharedSink[1].Received + SharedSink[2].Received;
    Ctx.Stat(0, IntToStr(Total));
    if (Total >= CSent) and (SharedSink[0].Received > 0) and
      (SharedSink[1].Received > 0) and (SharedSink[2].Received > 0) then
      Ctx.Step(1, 'PASS', Format('group total=%d, split %d/%d/%d', [Total,
        SharedSink[0].Received, SharedSink[1].Received, SharedSink[2].Received]))
    else
      Ctx.Step(1, 'FAIL', Format('group total=%d, split %d/%d/%d', [Total,
        SharedSink[0].Received, SharedSink[1].Received, SharedSink[2].Received]));

    // ---- step 2: the same stream on a plain filter fans out -------------
    for i := 0 to 2 do
    begin
      Plain[i] := Ctx.NewClient(Ctx.UniqueID('farm-plain' + IntToStr(i)), True,
        PlainSink[i]);
      Ok := Ok and Ctx.ConnectWait(Plain[i], PlainSink[i], 3000);
      if Ok then
        Plain[i].Subscribe(CFeed, mqAtLeastOnce);
    end;
    Ctx.Pump(250);
    for k := 1 to CSent do
      Farmer.PublishText(CFeed, Format('t=%.1fC', [27.0 + k * 0.1]),
        mqAtLeastOnce, False);
    Ctx.Pump(1500);
    Total := PlainSink[0].Received + PlainSink[1].Received + PlainSink[2].Received;
    Ctx.Stat(1, IntToStr(PlainSink[0].Received));
    Ctx.Stat(2, IntToStr(Total));
    if (PlainSink[0].Received >= CSent) and (PlainSink[1].Received >= CSent) and
      (PlainSink[2].Received >= CSent) then
      Ctx.Step(2, 'PASS', Format('fan-out total=%d, %d each', [Total, CSent]))
    else
      Ctx.Step(2, 'FAIL', Format('per attendant %d/%d/%d', [PlainSink[0].Received,
        PlainSink[1].Received, PlainSink[2].Received]));

    // ---- step 3: the breach is retained for a late attendant ------------
    Farmer.PublishText(CAlert, 'T=41.5C TOO HOT', mqAtLeastOnce, True);
    Ctx.Pump(300);
    Late := Ctx.NewClient(Ctx.UniqueID('farm-late'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(CAlert, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, 1, 3000);
    end;
    Ctx.Stat(3, 'HOT');
    if Ok and LateSink.LastRetain then
      Ctx.Step(3, 'PASS', 'late attendant saw the retained breach')
    else
      Ctx.Step(3, 'FAIL', Format('late attendant got "%s"', [LateSink.LastText]));

    // ---- step 4: an empty retained payload clears the breach ------------
    // Retained publish with a nil payload deletes the stored value; a fresh
    // attendant must then stay silent, which is what proves the delete worked.
    Farmer.Publish(CAlert, nil, mqAtLeastOnce, True);
    Ctx.Pump(400);
    LateSink.Reset;
    FreeAndNil(Late);
    Late := Ctx.NewClient(Ctx.UniqueID('farm-late2'), True, LateSink);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(CAlert, mqAtLeastOnce);
      Ctx.Pump(1500);
    end;
    // Counter 3 shows the cleared state itself, which is what the attendant
    // would look at; a raw 0 next to "THRESHOLD" reads like a temperature.
    if Ok and (LateSink.Received = 0) then
    begin
      Ctx.Stat(3, 'CLEAR');
      Ctx.Step(4, 'PASS', 'empty retained payload cleared the alert');
    end
    else
    begin
      Ctx.Stat(3, IntToStr(LateSink.Received));
      Ctx.Step(4, 'FAIL', Format('new attendant still got %d', [LateSink.Received]));
    end;
  finally
    if Farmer <> nil then
    begin
      Farmer.Disconnect;
      Farmer.Free;
    end;
    if Late <> nil then
    begin
      Late.Disconnect;
      Late.Free;
    end;
    for i := 0 to 2 do
    begin
      if Shared[i] <> nil then
      begin
        Shared[i].Disconnect;
        Shared[i].Free;
      end;
      if Plain[i] <> nil then
      begin
        Plain[i].Disconnect;
        Plain[i].Free;
      end;
      SharedSink[i].Free;
      PlainSink[i].Free;
    end;
    FarmerSink.Free;
    LateSink.Free;
  end;
end;

end.
