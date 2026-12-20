{
  Z.MQTT - umbrella unit. One uses clause gives access to the whole library:
  codec, topic tree, sessions, portable socket reactor, broker and client.
}

unit Z.MQTT;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}


interface

uses
  Z.MQTT.Types,
  Z.MQTT.Buffer,
  Z.MQTT.Collections,
  Z.MQTT.Packet,
  Z.MQTT.Topic,
  Z.MQTT.Session,
  Z.MQTT.Net,
  Z.MQTT.Broker,
  Z.MQTT.Client;

type
  /// Protocol coverage of this build, reported by demos and diagnostics.
  TMqttCapabilities = record
    Versions: string;        // supported protocol versions
    Client: Boolean;
    Broker: Boolean;
    QoS2: Boolean;
    Retain: Boolean;
    SharedSubscriptions: Boolean;
    TopicAlias: Boolean;
    Will: Boolean;
  end;

/// Fills the capability record for this build.
function MqttCapabilities: TMqttCapabilities;

implementation

function MqttCapabilities: TMqttCapabilities;
begin
  Result.Versions := '3.1 / 3.1.1 / 5.0';
  Result.Client := True;
  Result.Broker := True;
  Result.QoS2 := True;
  Result.Retain := True;
  Result.SharedSubscriptions := True;
  Result.TopicAlias := True;
  Result.Will := True;
end;

end.
