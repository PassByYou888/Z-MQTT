program _1106_MqttMatrixDemo;

{$mode objfpc}{$H+}

{ Demo 1106 - MQTT interop matrix bench.

  Lazarus/FPC port of demos/delphi/_1106_MqttMatrixDemo. The window is designed
  in _1106_MqttMatrixDemoForm.lfm; this unit only starts the LCL application.

  Files produced next to the executable, always named after it:
    <exe>_matrix.txt   the 3x3 verdict table with -selftest
    <exe>_run.log      written on close (broker, counters, grid, log)
    <exe>_screen.png   written on close, or after the run with -shot
    <exe>_click.txt    unattended button pass with -click }

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1106_MqttMatrixDemoForm in '_1106_MqttMatrixDemoForm.pas' {FormMatrix};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  Trace('app: initialize');
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1106 interop matrix';
  Notifier := TAppExceptionSink.Create;
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormMatrix, FormMatrix);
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
