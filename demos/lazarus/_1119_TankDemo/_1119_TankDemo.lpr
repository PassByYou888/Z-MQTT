program _1119_TankDemo;

{ MQTT 1119 - Tank Farm Leak Watch bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1119_TankDemoForm in '_1119_TankDemoForm.pas' {TFormTank};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1119 - Tank Farm Leak Watch';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormTank, FormTank);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.