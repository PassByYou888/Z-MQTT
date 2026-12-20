program _1123_AirDemo;

{$APPTYPE GUI}

{ Demo 1123: air quality panel across protocol versions.

  One embedded broker holds a 3.1.1 field station and a 5.0 panel at the same
  time. AQI frames travel up and calibration commands travel down over Chinese
  topic names, so both the version boundary and the UTF-8 topic bytes are put
  under test. The latest AQI is retained for a panel that subscribes later.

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
  _1123_AirDemo_Form in '_1123_AirDemo_Form.pas' {FormAir};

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
  Application.Title := 'MQTT 1123 Air Quality Mixed Versions';
  // Lives for the whole session on purpose: Application keeps the pointer.
  Notifier := TStartupNotifier.Create;
  Application.OnException := Notifier.HandleException;
  try
    Application.CreateForm(TFormAir, FormAir);
  except
    on E: Exception do
    begin
      ReportStartupError('CreateForm', E.ClassName + ': ' + E.Message);
      Halt(1);
    end;
  end;
  Application.Run;
end.
