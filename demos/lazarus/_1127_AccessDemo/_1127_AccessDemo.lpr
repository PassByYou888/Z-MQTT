program _1127_AccessDemo;

{ MQTT 1127 - Visitor Access Badges bench. Every file it reads or writes lives next to the
  executable and carries the executable's own name as a prefix, so the binary
  folder can be copied anywhere and still runs. }

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, SysUtils,
  _1100_Common,
  _1127_AccessDemoForm in '_1127_AccessDemoForm.pas' {TFormAccess};
{$R *.res}

var
  Notifier: TAppExceptionSink;

begin
  TraceInit(ParamStr(1));
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  Application.Title := 'MQTT 1127 - Visitor Access Badges';
  Application.OnException := @Notifier.HandleException;
  try
    Application.CreateForm(TFormAccess, FormAccess);
    Application.Run;
  except
    on E: Exception do
      ReportFatal('startup', E.ClassName + ': ' + E.Message);
  end;
end.