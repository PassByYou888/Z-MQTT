program _1108_ColdChainDemo;

{ Cold chain monitoring bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1108_ColdChainDemoForm in '_1108_ColdChainDemoForm.pas' {FormCold};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1108 - Cold Chain Monitor';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormCold, FormCold);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.
