program _1105_MqttSuiteDemo;

{$APPTYPE GUI}

{ Demo 1105: full MQTT feature suite against an in-process broker.

  Rebuilt from the Android-only FMX runner into a normal Windows window: the
  same feature checks, started by the person in front of the screen.

  Optional switches: -run (start at once), -shot / -shot:<file>,
  -size:<W>x<H>. Closing the window writes <exe>_run.log; the suite also writes
  <exe>_result.txt next to the .exe.

  If the program cannot start, the exception is written to
  <exe>_startup_error.txt instead of a bare "Application Error" dialog. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  System.SysUtils, System.Classes,
  Vcl.Forms, Vcl.Dialogs,
  _1105_MqttSuiteDemoForm in '_1105_MqttSuiteDemoForm.pas' {FormSuite};

{$R *.res}

/// Crash dump for startup failures, so a demo copied to a test machine still
/// reports why it refused to run.
procedure ReportStartupError(const Where, Text: string);
var
  L: TStringList;
  Name: string;
begin
  try
    Name := ChangeFileExt(ParamStr(0), '') + '_startup_error.txt';
    L := TStringList.Create;
    try
      L.Add('when : ' + Where);
      L.Add('time : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      L.Add('exe  : ' + ParamStr(0));
      L.Add('text : ' + Text);
      L.SaveToFile(Name);
    finally
      L.Free;
    end;
  except
    // Nothing sensible left to do if even the dump cannot be written.
  end;
end;

type
  /// Small object whose method matches TExceptionEvent, so Application can
  /// report a message-loop crash into the dump file.
  TStartupNotifier = class(TObject)
  public
    procedure HandleException(Sender: TObject; E: Exception);
  end;

procedure TStartupNotifier.HandleException(Sender: TObject; E: Exception);
begin
  ReportStartupError('message loop', E.ClassName + ': ' + E.Message);
end;

var
  Notifier: TStartupNotifier;

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  // Lives for the whole session on purpose: Application keeps the pointer.
  Notifier := TStartupNotifier.Create;
  Application.OnException := Notifier.HandleException;
  try
    Application.CreateForm(TFormSuite, FormSuite);
  except
    on E: Exception do
    begin
      ReportStartupError('CreateForm', E.ClassName + ': ' + E.Message);
      Halt(1);
    end;
  end;
  Application.Run;
end.
