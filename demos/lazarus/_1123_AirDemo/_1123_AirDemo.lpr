program _1123_AirDemo;

{ MQTT 1123 - Air Quality Mixed Versions bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1123_AirDemoForm in '_1123_AirDemoForm.pas' {TFormAir};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1123 - Air Quality Mixed Versions';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormAir, FormAir);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.