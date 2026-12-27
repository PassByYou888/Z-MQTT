program _1101_MqttBrokerDemo;

{$mode objfpc}{$H+}

{ Demo 1101 - embedded MQTT broker with an in-process publisher/subscriber.

  Lazarus/FPC port of demos/delphi/_1101_MqttBrokerDemo. The window is designed
  in _1101_MqttBrokerDemoForm.lfm and the unit carries behaviour only, which is
  what a human maintainer expects from a Lazarus project.

  Every file the demo produces lands next to the executable and carries the exe
  name as prefix, so a copy of the exe in any folder stays self contained:
    <exe>_run.log      written on close
    <exe>_screen.png   written on close, or 4.5 s after start with -shot

  If the program cannot even start, the exception is written to
  <exe>_startup_error.txt next to the .exe instead of leaving the user with a
  bare "Application Error" dialog and no clue. }

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1101_MqttBrokerDemoForm in '_1101_MqttBrokerDemoForm.pas' {FormBroker};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  Trace('app: initialize');
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1101 embedded broker';
  // Lives for the whole session on purpose: Application keeps the pointer.
  Notifier := TAppExceptionSink.Create;
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormBroker, FormBroker);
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
