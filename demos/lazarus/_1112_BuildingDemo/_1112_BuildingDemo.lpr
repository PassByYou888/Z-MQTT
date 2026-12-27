program _1112_BuildingDemo;

{ Multi-tenant building energy bench. Every file it reads or writes lives next to
  the executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1112_BuildingDemoForm in '_1112_BuildingDemoForm.pas' {FormBldg};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1112 - Building Energy Multi-Tenant';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormBldg, FormBldg);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.
