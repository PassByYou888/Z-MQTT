program _1104_MqttScaleDemo;

{$APPTYPE GUI}

{ Demo 1104: connection scale bench.

  Interactive VCL edition: one reactor drives N load sockets against an embedded
  broker, with a live curve and a fan-out broadcast button. -shot:<file.png>
  stays for unattended screenshots. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Vcl.Forms,
  _1104_MqttScaleDemoForm in '_1104_MqttScaleDemoForm.pas' {FormScale};

{$R *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TFormScale, FormScale);
  Application.Run;
end.
