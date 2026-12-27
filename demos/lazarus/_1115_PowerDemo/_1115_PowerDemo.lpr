program _1115_PowerDemo;

{ MQTT 1115 - Power Cabinet Control bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1115_PowerDemoForm in '_1115_PowerDemoForm.pas' {TFormPower};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1115 - Power Cabinet Control';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormPower, FormPower);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.