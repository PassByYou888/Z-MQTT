program _1122_LampDemo;

{ MQTT 1122 - Street Lamp Zones bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1122_LampDemoForm in '_1122_LampDemoForm.pas' {TFormLamp};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1122 - Street Lamp Zones';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormLamp, FormLamp);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.