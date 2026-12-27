program _1103_MqttCodecDemo;

{$mode objfpc}{$H+}

{ Demo 1103 - MQTT codec workbench.

  Lazarus/FPC port of demos/delphi/_1103_MqttCodecDemo. The window is designed
  in _1103_MqttCodecDemoForm.lfm; this unit only starts the LCL application.

  Files produced next to the executable, always named after it:
    <exe>_run.log      written on close (hex dump, parsed fields, suite list)
    <exe>_screen.png   written on close, or 4 s after start with -shot
    <exe>_suite.txt    full 42 line round-trip list, written with -shot
    <exe>_click.txt    PASS/FAIL list of the unattended button pass with -click }

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1103_MqttCodecDemoForm in '_1103_MqttCodecDemoForm.pas' {FormCodec};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  Trace('app: initialize');
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1103 codec bench';
  Notifier := TAppExceptionSink.Create;
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormCodec, FormCodec);
  except
    on E: Exception do
    begin
      ReportFatal('CreateForm', E.ClassName + ': ' + E.Message);
      Exit;
    end;
  end;
  Application.Run;
  Trace('app: run returned');
end.
