program _1118_FleetDemo;

{ MQTT 1118 - Fleet GPS and Events bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1118_FleetDemoForm in '_1118_FleetDemoForm.pas' {TFormFleet};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1118 - Fleet GPS and Events';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormFleet, FormFleet);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.