program _1124_ParkingDemo;

{ MQTT 1124 - Parking Billing Pool bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1124_ParkingDemoForm in '_1124_ParkingDemoForm.pas' {TFormParking};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1124 - Parking Billing Pool';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormParking, FormParking);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.