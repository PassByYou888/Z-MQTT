program _1125_BoilerDemo;

{ MQTT 1125 - Boiler Pressure Interlock bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1125_BoilerDemoForm in '_1125_BoilerDemoForm.pas' {TFormBoiler};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1125 - Boiler Pressure Interlock';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormBoiler, FormBoiler);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.