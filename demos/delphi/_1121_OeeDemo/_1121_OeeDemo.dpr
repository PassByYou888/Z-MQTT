program _1121_OeeDemo;

{$APPTYPE GUI}

{ Demo 1121: production line OEE request/response.

  One embedded broker serves a line gateway and a dashboard. Requests carry a
  reply topic and a correlation id, the gateway answers on that topic, and the
  dashboard drops a repeated id instead of counting it twice. The last OEE is
  retained for a dashboard that opens later.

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
  _1121_OeeDemo_Form in '_1121_OeeDemo_Form.pas' {FormOee};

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
  Application.Title := 'MQTT 1121 Production Line OEE Request Reply';
  // Lives for the whole session on purpose: Application keeps the pointer.
  Notifier := TStartupNotifier.Create;
  Application.OnException := Notifier.HandleException;
  try
    Application.CreateForm(TFormOee, FormOee);
  except
    on E: Exception do
    begin
      ReportStartupError('CreateForm', E.ClassName + ': ' + E.Message);
      Halt(1);
    end;
  end;
  Application.Run;
end.
