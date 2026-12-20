program _1111_ChargeDemo;

{$APPTYPE GUI}

{ Demo 1111: EV charging billing.

  An embedded broker plus real MQTT clients show why a metering path needs QoS1
  with a persistent session, and why the tariff is distributed as a retained
  message. One lost meter reading is one unbillable kWh, and a charger that
  joins after a tariff change cannot charge at yesterday's price.

  Switches: -shot / -shot:<file> (run the scenario, save a PNG, exit),
  -selftest / -selftest:<file> (run both 3.1.1 and 5.0, dump the result),
  -ver:<0..2> (run one protocol version only), -size:<W>x<H>.
  Closing the window writes <exe>_run.log next to the .exe.

  If the program cannot start, the exception goes to <exe>_startup_error.txt. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  System.SysUtils, System.Classes,
  Vcl.Forms, Vcl.Dialogs,
  _1111_ChargeDemoForm in '_1111_ChargeDemoForm.pas' {FormCharge};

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
  Application.Title := 'MQTT 1111 EV Charging Billing';
  // Lives for the whole session on purpose: Application keeps the pointer.
  Notifier := TStartupNotifier.Create;
  Application.OnException := Notifier.HandleException;
  try
    Application.CreateForm(TFormCharge, FormCharge);
  except
    on E: Exception do
    begin
      ReportStartupError('CreateForm', E.ClassName + ': ' + E.Message);
      Halt(1);
    end;
  end;
  Application.Run;
end.
