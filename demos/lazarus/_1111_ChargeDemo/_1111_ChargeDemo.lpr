program _1111_ChargeDemo;

{ EV charging billing bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1111_ChargeDemoForm in '_1111_ChargeDemoForm.pas' {FormCharge};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1111 - EV Charging Billing';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormCharge, FormCharge);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.
