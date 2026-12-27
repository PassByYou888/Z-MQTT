program _1107_MqttSessionDemo;

{$mode objfpc}{$H+}

{ Demo 1107 - session and offline queue bench.

  Lazarus/FPC port of demos/delphi/_1107_MqttSessionDemo. The window is designed
  in _1107_MqttSessionDemoForm.lfm; this unit only starts the LCL application.

  Files produced next to the executable, always named after it:
    <exe>_session.txt  both protocol versions, four steps each, with -selftest
    <exe>_run.log      written on close (layout, session state, grid, log)
    <exe>_screen.png   written on close, or after the run with -shot
    <exe>_click.txt    unattended button pass with -click }

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1107_MqttSessionDemoForm in '_1107_MqttSessionDemoForm.pas' {FormSession};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  Trace('app: initialize');
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1107 session bench';
  Notifier := TAppExceptionSink.Create;
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormSession, FormSession);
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
