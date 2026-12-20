unit _1123_AirDemoForm;

{ 1123 - air quality panel across protocol versions, Lazarus/FPC edition.

  Pain point
  ----------
  Cities buy sensors in batches over the years. Half the estate speaks 3.1.1 and
  the new panels speak 5.0; a panel that only works with its own version is
  useless. The topics also carry Chinese characters, which is exactly where naive
  UTF-8 handling breaks.

  Steps
  -----
    1  a 3.1.1 station publishes 10 AQI frames on a Chinese topic and a 5.0 panel
       receives all of them.
    2  the 5.0 panel sends 10 commands back on a Chinese topic and the 3.1.1
       station receives all of them with the text intact.
    3  the latest AQI is retained, so a late 5.0 panel sees it at once.
    4  both directions are counted: 20 frames crossed the version boundary with
       nothing lost.

  The two clients are pinned to their versions on purpose; the protocol dropdown
  is ignored here because the mixed estate is the subject.

  The window, the step table, the counters, the log pane and the buttons come
  from the shared kit plus this form's .lfm; this unit only supplies the scenario
  and its captions. The bench takes no parameter.

  Port notes: the two connect results are kept apart (a folded `Ok` with
  short-circuit evaluation hides which side failed), and the retained AQI waits
  for its PUBACK from a reset sink before the late panel connects. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Classes, SysUtils, Forms,
  Z.MQTT.Types, Z.MQTT.Client,
  MqttDemoKit, _1100_Common;

type
  TFormAir = class(TKitForm)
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
  FormAir: TFormAir;

implementation

{ Binds the streamed form; without it the window is empty and zero sized. }
{$R *.lfm}

const
  { Chinese topic names are part of the test: the broker and both clients must
    agree on the UTF-8 bytes or the subscriptions simply never match. }
  CTopicData = '空气/成都/AQI';
  CTopicCmd = '空气/成都/指令';
  CFrames = 10;
  CAqiShort = 'AQI=88';

function TFormAir.Code: string;
begin
  Result := '1123';
end;

function TFormAir.Title: string;
begin
  Result := '空气质量多版本互通';
end;

function TFormAir.Subtitle: string;
begin
  Result := '行业：环境监测 / 痛点：老站点只有 3.1.1、新面板只有 5.0，混装现场必须互通，中文主题不能乱码';
end;

function TFormAir.PurposeText: string;
begin
  { Wrapped for the 272 px operator card at 12 pt. }
  Result :=
    '同台 Broker 上跑 3.1.1 与 5.0：' + sLineBreak +
    '1) 上下行都走中文主题；' + sLineBreak +
    '2) 最新 AQI 存 retain；' + sLineBreak +
    '3) 双向 20 帧零丢失。';
end;

function TFormAir.ClickPath: string;
begin
  Result :=
    '点击路径：' + sLineBreak +
    '① 点一键跑完；' + sLineBreak +
    '② 第一行 10、第二行 10；' + sLineBreak +
    '③ 第三行是最新 AQI；' + sLineBreak +
    '④ 协议下拉不影响本台。';
end;

function TFormAir.StepName(const Index: Integer): string;
begin
  case Index of
    1: Result := '3.1.1 上行 10 帧到 5.0';
    2: Result := '5.0 下行指令到 3.1.1';
    3: Result := '最新 AQI retain';
  else
    Result := '双向共 20 帧零丢失';
  end;
end;

function TFormAir.StatName(const Index: Integer): string;
begin
  case Index of
    0: Result := '上行帧';
    1: Result := '下行帧';
    2: Result := '最新 AQI';
  else
    Result := '合计帧';
  end;
end;

procedure TFormAir.RunScenario(Ctx: TDemoCtx);
var
  Site, Panel, Late: TMqttClient;
  SiteSink, PanelSink, LateSink: TKitSink;
  i, Up, Down: Integer;
  Ok, SiteOk: Boolean;
begin
  SiteSink := TKitSink.Create;
  PanelSink := TKitSink.Create;
  LateSink := TKitSink.Create;
  Site := nil;
  Panel := nil;
  Late := nil;
  try
    Site := Ctx.NewClientAs(Ctx.UniqueID('air-site311'), True, SiteSink, mvMqtt311);
    Panel := Ctx.NewClientAs(Ctx.UniqueID('air-panel5'), True, PanelSink, mvMqtt5);
    { Two separate results: with short-circuit evaluation a failed station
      connect would skip the panel connect and the log would blame nobody. }
    SiteOk := Ctx.ConnectWait(Site, SiteSink, 3000);
    Ok := Ctx.ConnectWait(Panel, PanelSink, 3000);
    if not (SiteOk and Ok) then
    begin
      Ctx.Step(1, 'FAIL',
        'connect failed: ' + Site.LastError + ' / ' + Panel.LastError);
      Exit;
    end;
    { Clear a retained AQI left by an earlier run of this same process before the
      panel subscribes: otherwise that copy arrives as the panel's first message
      and step 1 counts 11 frames for 10 publishes. }
    Site.PublishText(CTopicData, '', mqAtLeastOnce, True);
    Ctx.WaitPubAck(SiteSink, 1, 2000);
    Panel.Subscribe(CTopicData, mqAtLeastOnce);
    Site.Subscribe(CTopicCmd, mqAtLeastOnce);
    Ctx.Pump(250);

    { ---- step 1: 3.1.1 station up to 5.0 panel -------------------------- }
    for i := 1 to CFrames do
      Site.PublishText(CTopicData, Format('AQI=%d PM25=%.1f', [60 + i, 20.0 + i]),
        mqAtLeastOnce, False);
    Ok := Ctx.WaitCount(PanelSink, CFrames, 5000);
    Up := PanelSink.Received;
    Ctx.Stat(0, IntToStr(Up));
    if Ok and (Up >= CFrames) then
      Ctx.Step(1, 'PASS', Format('%d AQI frames 3.1.1 -> 5.0', [Up]))
    else
      Ctx.Step(1, 'FAIL', Format('%d/10 frames arrived', [Up]));

    { ---- step 2: 5.0 panel down to 3.1.1 station ------------------------ }
    for i := 1 to CFrames do
      Panel.PublishText(CTopicCmd, Format('校准 第%d次', [i]),
        mqAtLeastOnce, False);
    Ok := Ctx.WaitCount(SiteSink, CFrames, 5000);
    Down := SiteSink.Received;
    Ctx.Stat(1, IntToStr(Down));
    if Ok and (Down >= CFrames) and (Pos('校准', SiteSink.LastText) = 1) then
      Ctx.Step(2, 'PASS',
        Format('%d commands 5.0 -> 3.1.1, UTF-8 intact', [Down]))
    else
      Ctx.Step(2, 'FAIL', Format('%d/10 commands, text="%s"',
        [Down, SiteSink.LastText]));

    { ---- step 3: the retained AQI for a late panel ---------------------- }
    SiteSink.Reset;
    Site.PublishText(CTopicData, CAqiShort + ' PM25=32.5', mqAtLeastOnce, True);
    Ctx.WaitPubAck(SiteSink, 1, 2000);
    Late := Ctx.NewClientAs(Ctx.UniqueID('air-panel5b'), True, LateSink, mvMqtt5);
    Ok := Ctx.ConnectWait(Late, LateSink, 3000);
    if Ok then
    begin
      Late.Subscribe(CTopicData, mqAtLeastOnce);
      Ok := Ctx.WaitCount(LateSink, 1, 3000);
    end;
    { The counter shows only the AQI value; the full payload would overflow the
      last cell. }
    Ctx.Stat(2, CAqiShort);
    if Ok and LateSink.LastRetain and (Pos(CAqiShort, LateSink.LastText) = 1) then
      Ctx.Step(3, 'PASS', 'late 5.0 panel saw the retained AQI')
    else
      Ctx.Step(3, 'FAIL', Format('late panel got "%s"', [LateSink.LastText]));

    { ---- step 4: both directions add up --------------------------------- }
    Ctx.Stat(3, IntToStr(Up + Down));
    if (Up + Down) >= CFrames * 2 then
      Ctx.Step(4, 'PASS', Format('%d frames both ways, none lost', [Up + Down]))
    else
      Ctx.Step(4, 'FAIL', Format('total crossed=%d', [Up + Down]));
  finally
    { Clients before sinks: a live client would call a freed sink on close. }
    if Site <> nil then
    begin
      Site.Disconnect;
      Site.Free;
    end;
    if Panel <> nil then
    begin
      Panel.Disconnect;
      Panel.Free;
    end;
    if Late <> nil then
    begin
      Late.Disconnect;
      Late.Free;
    end;
    SiteSink.Free;
    PanelSink.Free;
    LateSink.Free;
  end;
end;

end.
