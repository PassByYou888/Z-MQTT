program _1102_MqttClientDemo;

{$APPTYPE GUI}

{ Demo 1102: MQTT client feature bench.

  Interactive VCL edition: the window holds its own broker plus one client, and
  every action is driven by the person in front of the screen.

  Optional switches (see the form unit for details): -shot, -shot:<file>,
  -size:<W>x<H>, -selftest:<file>. Closing the window writes <exe>_run.log and
  <exe>_screen.png next to the .exe.

  If the program cannot even start, the exception is written to
  <exe>_startup_error.txt next to the .exe instead of leaving the user with a
  bare "Application Error" dialog and no clue. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  System.SysUtils, System.Classes,
  Vcl.Forms, Vcl.Dialogs,
  _1102_MqttClientDemoForm in '_1102_MqttClientDemoForm.pas' {FormClient};

{$R *.res}

/// Crash dump for startup failures. Keeping it next to the .exe means a demo
/// copied to a test machine still reports why it refused to run.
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
    Application.CreateForm(TFormClient, FormClient);
  except
    on E: Exception do
    begin
      ReportStartupError('CreateForm', E.ClassName + ': ' + E.Message);
      Halt(1);
    end;
  end;
  Application.Run;
end.
