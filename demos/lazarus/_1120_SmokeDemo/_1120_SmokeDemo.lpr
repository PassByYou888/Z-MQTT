program _1120_SmokeDemo;

{ MQTT 1120 - Smoke Detector Estate bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1120_SmokeDemoForm in '_1120_SmokeDemoForm.pas' {TFormSmoke};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1120 - Smoke Detector Estate';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormSmoke, FormSmoke);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.