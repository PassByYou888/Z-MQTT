program _1101_MqttBrokerDemo;

{$APPTYPE GUI}

{ Demo 1101: embedded MQTT broker with an in-process publisher/subscriber.

  Interactive VCL edition. The window is designed in
  _1101_MqttBrokerDemoForm.dfm and the unit only carries behaviour, which is what
  a human maintainer expects from a Delphi project.

  Every file the demo produces lands next to the executable and carries the exe
  name as prefix, so a copy of the exe in any folder stays self contained:
    <exe>_run.log      written on close
    <exe>_screen.png   written on close, or 4.5 s after start with -shot }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Vcl.Forms,
  _1101_MqttBrokerDemoForm in '_1101_MqttBrokerDemoForm.pas' {FormBroker};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TFormBroker, FormBroker);
  Application.Run;
end.
