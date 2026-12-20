# 08 Client 使用指南

## 8.1 最小可用

```pascal
var
  C: TMqttClient;
begin
  C := TMqttClient.Create;
  try
    C.Options.ClientID := 'meter-1';        // 默认已生成 z-xxxxxxxxxxxx
    C.Options.Version := mvMqtt5;           // 默认就是 5.0
    C.Options.CleanStart := False;
    C.Options.KeepAlive := 30;
    C.Options.SessionExpiryInterval := 3600; // 5.0 下要保会话，这条必须 > 0
    C.OnMessage := HandleMessage;           // 在 reactor 线程
    C.OnConnected := HandleConnected;
    if not C.Connect('127.0.0.1', 1883) then
        raise Exception.Create(C.LastError);
    // Connect 是异步的：这里还没连上，等 OnConnected
  finally
    C.Disconnect;                           // 幂等，发 DISCONNECT，不触发遗嘱
    C.Free;
  end;
end;
```

`TMqttClient.Create` 的默认值（改之前先知道）：

| 项 | 默认 |
|---|---|
| `Options.Version` | `mvMqtt5` |
| `Options.ClientID` | 自动生成 `z-` + 12 位十六进制 |
| `Options.CleanStart` | True |
| `Options.KeepAlive` | 60 |
| `Options.MaximumPacketSize` | **16 MiB**（`MQTT_DEFAULT_MAX_PACKET_SIZE`；接口注释里的“64 KiB”是过期注释，以常量为准） |
| `Options.ReceiveMaximum` | 65535（会写进 CONNECT） |
| `AutoReconnect` | **False** |
| `ReconnectDelay` | 2000 ms（固定延迟，不指数退避） |
| `ResubscribeOnReconnect` | **True** |
| `LogLevel` | `mllInfo` |

## 8.2 状态机

```
mccIdle ──Connect()──► mccConnecting ──CONNACK(ok)──► mccConnected
   ▲                        │                            │
   │                        └──CONNACK(拒绝)/超时──┐      │
   │                                              ▼      │
   └────────────────────────────────────── mccDisconnected
                                                  │
                                        AutoReconnect=True
                                                  │
                                                  └──► mccConnecting（延时后）
```

- `Connect` 返回 True 只表示“请求已受理”，**不代表已连上**。
- `Connected` 是 `State = mccConnected` 的派生读法，可以放心轮询。
- `Disconnect` 会发 DISCONNECT 并停 reactor，`AutoReconnect` 不会把它拉起来（`FManualClose=True`）。
- `AbortConnection` 直接关 socket，**不发 DISCONNECT**——对端会认为异常断开，遗嘱生效。这是唯一主动触发自己遗嘱的客户端手段。

## 8.3 连接选项

| 属性 | 用途 | 坑 |
|---|---|---|
| `ClientID` | 会话键 | 空 + `CleanStart=False` 会被拒（`Connect` 直接返回 False 并写 `LastError`） |
| `Version` | `mvMqtt31` / `mvMqtt311` / `mvMqtt5` | 3.1 只在解码侧完整支持；对端是 broker 时可用 |
| `CleanStart` | 是否丢弃旧会话 | 5.0 下单独 `False` 不保会话，还要 `SessionExpiryInterval>0` |
| `KeepAlive` | 秒；0 = 不心跳 | broker 侧判定是 **1.5 × KeepAlive** |
| `SessionExpiryInterval` | 5.0 会话保留秒数 | 只在 5.0 下发出 |
| `ReceiveMaximum` | 5.0 声明 | 会写进 CONNECT，但本库**不做**收端信用窗口 |
| `MaximumPacketSize` | 声明能收多大 | broker 侧按它限制发包 |
| `Will` | 遗嘱 | **必须在 `Connect` 之前设置**；之后改无效 |
| `UserName` / `Password` | 鉴权 | broker 侧明文比较 |

遗嘱示例（连接前设置）：

```pascal
C.Options.Will.Topic := 'plant/1/status';
C.Options.Will.Payload := MqttTextBytes(MqttTextOf('offline'));
C.Options.Will.QoS := mqAtLeastOnce;
C.Options.Will.Retain := True;          // 让晚订阅的人也能看到离线状态
```

## 8.4 订阅与发布

```pascal
// 订阅：返回包号，0 表示排队失败
ID := C.Subscribe('plant/+/kwh', mqAtLeastOnce);

// 批量：一次 SUBSCRIBE 带多个 filter
SetLength(Subs, 2);
Subs[0].Filter := 'plant/+/kwh';
Subs[0].QoS := mqAtLeastOnce;
Subs[1].Filter := 'plant/+/alarm';
Subs[1].QoS := mqExactlyOnce;
C.SubscribeMany(Subs);

// 发布：QoS0 返回 0，QoS1/2 返回包号
C.Publish('plant/1/kwh', Bytes, mqAtLeastOnce, False);
C.PublishText('plant/1/kwh', 'kwh=0.25', mqAtLeastOnce, False);

C.Unsubscribe('plant/+/kwh');
```

**包号返回值有一个已知缺陷**：发送失败时 `Publish` 仍然返回包号，调用方无法从返回值判断失败（见 [14](14_术语与FAQ.md)）。要确认送达，用 QoS1 并等 `OnPubAck`，或观察 `PacketsOut` / `LastError`。

**重订阅**：`ResubscribeOnReconnect=True`（默认）会在每次 CONNACK 后把活着的订阅重放一遍，覆盖重连路径。关掉它就得自己处理重连后的订阅恢复。

## 8.5 事件与线程边界

| 事件 | 触发点 | 线程 |
|---|---|---|
| `OnConnected` | 收到 CONNACK 且成功 | reactor |
| `OnDisconnected` | socket 断开（含重连前的断开） | reactor |
| `OnMessage` | 收到 PUBLISH（QoS2 在 PUBREL 后） | reactor |
| `OnSubAck` | SUBACK | reactor |
| `OnPubAck` | PUBACK | reactor |
| `OnError` | 内部失败（连接、协议） | reactor 或调用方线程（`Connect` 的参数错误直接回调） |
| `OnLog` | 各阶段 | 同上 |

所有回调都可能在你调用 `Connect` 的**同一线程之外**执行。UI 一律 `TThread.Queue`；回调里不要 `Sleep`、不要等锁、不要 `Free` 客户端自己。

回调里抛异常会拆掉连接（历史缺陷，已修：`HandlePublish` 里包了 try/except），但**不要依赖这个兜底**，自己把异常吃掉。

## 8.6 自动重连

```pascal
C.AutoReconnect := True;
C.ReconnectDelay := 3000;      // 固定 3 s，不指数退避
```

行为：

- 只在“非用户主动关闭”时重连（`FManualClose=False`）。
- 每次重连成功都会重放订阅（`ResubscribeOnReconnect`）。
- **没有退避倍增**，服务端长时间不可用时是每 3 s 一次稳定冲击。要退避就自己关掉内置重连，用定时器控制 `Connect`。
- 重连期间 `State=mccDisconnected`，`OnDisconnected` 已触发；别在 `OnDisconnected` 里再调 `Connect`（会和内置重连打架，`Connect` 会因 `FConn<>nil` 被忽略）。

## 8.7 生命周期与释放

```pascal
C.Disconnect;   // 发 DISCONNECT、停 reactor、等循环退出
C.Free;         // 释放会话、reactor、选项
```

- `Destroy` 内部会先 `Disconnect`（`FManualClose := True`），所以忘写 `Disconnect` 不会漏 socket，但**会多发一次 DISCONNECT 之外的行为差异**：遗嘱仍被抑制。要触发遗嘱就用 `AbortConnection`。
- 不要在 `OnMessage` 里 `C.Free`。真需要“收到某条就退出”，投递一个标志给主线程处理。

## 8.8 一个客户端能扛多少连接

**不要用 1000 个 `TMqttClient` 去模拟 1000 个设备。** 每个客户端一个 reactor 线程 + 一个会话，线程数会先炸。

| 需求 | 做法 |
|---|---|
| 几十个连接 | `TMqttClient` 直接用 |
| 上千到 10 万连接 | `TMqttReactor` + `ConnectEx` 自建 harness（`t10_scale` 的路子），或直接用 broker 侧压测工具 |
| 只是想验证协议 | `V:\_1103_MqttCodecDemo` |

这条不是性能优化建议，是架构约束：`TMqttClient` 的设计目标是“一个业务连接”，不是一个连接池。

## 8.9 常见错误与对应 `LastError`

| 现象 | `LastError` 文本 | 原因 |
|---|---|---|
| `Connect` 返回 False | `connect ignored: already connected or connecting` | 重复调 `Connect` |
| 同上 | `connect failed: empty host` | Host 为空 |
| 同上 | `connect failed: port 0 cannot be a server port` | 端口写 0 |
| 同上 | `connect failed: empty ClientID requires CleanStart=True` | 空 ID + 持久会话 |
| 连上又被断 | `LastError` 带 `not authorized`，CONNACK 码 `0x87` | 鉴权失败；3.1.1 客户端可能把 `0x87` 当畸形码（见 [14 §14.3](14_术语与FAQ.md) 第 13 条） |
| 反复断开 | `keepalive timeout` | 心跳没发出去（网络或线程被阻塞） |
| 中文主题对端乱码 | — | 见 [02](02_文本与编码.md)，通常是 `.pas` 少了 BOM |
