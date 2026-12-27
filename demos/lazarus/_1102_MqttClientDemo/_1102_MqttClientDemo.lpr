program _1102_MqttClientDemo;

{$mode objfpc}{$H+}

{ Demo 1102 - MQTT client feature bench.

  Lazarus/FPC port of demos/delphi/_1102_MqttClientDemo. The window is designed
  in _1102_MqttClientDemoForm.lfm; this unit wires up the LCL application loop,
  nothing else.

  Files produced next to the executable, always named after it:
    <exe>_run.log      written on close
    <exe>_screen.png   written on close, or 4.5 s after start with -shot
    <exe>_click.txt    PASS/FAIL list of the unattended button pass with -click }

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1102_MqttClientDemoForm in '_1102_MqttClientDemoForm.pas' {FormClient};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  Trace('app: initialize');
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1102 client bench';
  Notifier := TAppExceptionSink.Create;
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormClient, FormClient);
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
