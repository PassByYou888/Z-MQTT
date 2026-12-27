program _1104_MqttScaleDemo;

{$mode objfpc}{$H+}

{ Demo 1104 - MQTT connection scale bench.

  Lazarus/FPC port of demos/delphi/_1104_MqttScaleDemo. The window is designed
  in _1104_MqttScaleDemoForm.lfm; this unit only starts the LCL application.

  Files produced next to the executable, always named after it:
    <exe>_run.log      written on close (parameters, counters, curve, load log)
    <exe>_screen.png   written on close, or 5 s after start with -shot
    <exe>_click.txt    PASS/FAIL list of the unattended button pass with -click }

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1104_MqttScaleDemoForm in '_1104_MqttScaleDemoForm.pas' {FormScale};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  Trace('app: initialize');
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1104 scale bench';
  Notifier := TAppExceptionSink.Create;
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormScale, FormScale);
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
