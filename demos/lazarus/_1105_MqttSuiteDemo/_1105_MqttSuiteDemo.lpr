program _1105_MqttSuiteDemo;

{$mode objfpc}{$H+}

{ Demo 1105 - full MQTT feature suite.

  Lazarus/FPC port of demos/delphi/_1105_MqttSuiteDemo. The window is designed
  in _1105_MqttSuiteDemoForm.lfm; this unit only starts the LCL application.

  Files produced next to the executable, always named after it:
    <exe>_result.txt   PASS/FAIL list of the whole suite, written when it ends
    <exe>_run.log      written on close (verdict, counters, suite output)
    <exe>_screen.png   written on close, or after the run with -shot
    <exe>_click.txt    PASS/FAIL list of the unattended button pass with -click }

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1105_MqttSuiteDemoForm in '_1105_MqttSuiteDemoForm.pas' {FormSuite};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  Trace('app: initialize');
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1105 feature suite';
  Notifier := TAppExceptionSink.Create;
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormSuite, FormSuite);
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
