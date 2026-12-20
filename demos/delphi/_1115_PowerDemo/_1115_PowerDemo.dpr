program _1115_PowerDemo;

{$APPTYPE GUI}

{ Demo 1115: distribution room breaker control.

  One embedded broker serves an operator gateway and a breaker gateway. It
  shows why QoS2 on the wire is not enough on its own - a retried command is a
  new publish - and why an application level command id is what makes a
  breaker operation happen exactly once. The over-temp alarm is retained so the
  next shift sees the hot cabinet on connect.

  Switches: -shot / -shot:<file> (run the scenario, save a PNG, exit),
  -selftest / -selftest:<file> (run both 3.1.1 and 5.0, dump the result),
  -click / -click:<file> (drive the real buttons, dump the result),
  -size:<W>x<H>. Closing the window writes <exe>_run.log next to the .exe.

  If the program cannot start, the exception goes to <exe>_startup_error.txt. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  System.SysUtils, System.Classes,
  Vcl.Forms, Vcl.Dialogs,
  MqttDemoKit in '..\kit\MqttDemoKit.pas',
  _1115_PowerDemo_Form in '_1115_PowerDemo_Form.pas' {FormPower};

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
  Application.Title := 'MQTT 1115 Breaker Command Control';
  // Lives for the whole session on purpose: Application keeps the pointer.
  Notifier := TStartupNotifier.Create;
  Application.OnException := Notifier.HandleException;
  try
    Application.CreateForm(TFormPower, FormPower);
  except
    on E: Exception do
    begin
      ReportStartupError('CreateForm', E.ClassName + ': ' + E.Message);
      Halt(1);
    end;
  end;
  Application.Run;
end.
