program _1121_OeeDemo;

{ MQTT 1121 - Line OEE Request Reply bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1121_OeeDemoForm in '_1121_OeeDemoForm.pas' {TFormOee};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1121 - Line OEE Request Reply';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormOee, FormOee);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.