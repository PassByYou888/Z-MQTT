# 07 Broker 使用指南

## 7.1 最小可用

```pascal
var
  B: TMqttBroker;
  Err: string;
begin
  B := TMqttBroker.Create;
  try
    B.WorkerCount := 4;              // 必须在 Start 之前
    B.MaxConnections := 100000;      // 默认 20000，10 万场景必须调
    B.LogLevel := mllInfo;
    B.OnLog := MyLog;                // 回调在 worker 线程
    if not B.Start('0.0.0.0', 1883, Err) then
        raise Exception.Create(Err);
    Writeln('listening on ', B.Port, ' backend=', B.TransportBackend);
    // ... 运行
  finally
    B.Stop;                          // 幂等
    B.Free;
  end;
end;
```

`Start('0.0.0.0', 0, Err)` 让系统分配端口，事后读 `B.Port`——单机多实例、CI 并行跑测试都用这个，不会撞 1883。

## 7.2 配置项

| 属性 | 默认 | 何时改 | 注意 |
|---|---|---|---|
| `WorkerCount` | CPU 数，上限 32 | 连接/扇出高时按核数给 | **只能 Start 前设**；运行中改无效 |
| `MaxConnections` | 20000 | 10 万场景 | 是 broker 侧软上限，超过拒绝 |
| `MaxPacketSize` | 256 MB | 限制大包攻击面 | 调小会让大 payload 被拒 |
| `AllowAnonymous` | True | 需要鉴权时配合 `OnAuthenticate` | 单独设 False **不会**自动拒绝，必须挂回调 |
| `LogLevel` | `mllInfo` | 排查时 `mllDebug` | Debug 在 10 万连接下日志量极大 |
| `ForcePoll` | False | 只在排障时 | 强制 poll，性能掉一个量级 |
| `OnClientConnected` / `OnClientDisconnected` / `OnMessage` / `OnAuthenticate` / `OnLog` | 无 | 业务接入 | **全部在 worker 线程触发** |

## 7.3 事件契约

| 事件 | 何时触发 | 线程 | 禁忌 |
|---|---|---|---|
| `OnClientConnected(Sender, ClientID)` | CONNACK 已发之后 | 该客户端所属 worker | 不要在这里做阻塞 IO |
| `OnClientDisconnected(Sender, ClientID)` | 连接回收时（`Stop` 期间**不触发**） | 同上 | 不要假设会话还在 |
| `OnMessage(Sender, ClientID, Topic, Payload, QoS, Retain)` | 收到 PUBLISH 并完成路由后 | 同上 | 在里面 `Publish` 是合法的（`FState` 可重入），但别写 UI |
| `OnAuthenticate(Sender, ClientID, User, Pass): Boolean` | CONNECT 解析后、CONNACK 前 | 同上 | 返回 False 即拒绝；抛异常按 False 处理 |
| `OnLog(Level, Text)` | 各处 | 同上 | 必须线程安全且不阻塞 |

UI 接入的唯一正确姿势：

```pascal
procedure TForm1.BrokerMessage(Sender: TObject; const ClientID, Topic: string;
  const Payload: TBytes; const QoS: TMqttQoS; const Retain: Boolean);
begin
  TThread.Queue(nil,
    procedure
    begin
      Memo1.Lines.Add(Format('%s → %s (%d B)', [ClientID, Topic, Length(Payload)]));
    end);
end;
```

直接 `Memo1.Lines.Add` 在 worker 线程里会偶发崩（VCL 不是线程安全的），而且崩在别处，极难定位。

## 7.4 计数怎么读

| 属性 | 读法 |
|---|---|
| `ClientCount` | 当前活连接 |
| `SessionCount` | 当前会话（含离线保留的） |
| `RetainedCount` | 保留消息条数 |
| `MessagesIn/Out/Dropped` | 帧级；`Dropped` 多为 QoS0 离线，正常 |
| `PublishesDelivered` | 副本级，扇出 10 万就是 +100000 |
| `PublishBytesDelivered` | 副本 payload 字节 |
| `SessionPending(ID)` | 某会话离线队列深度 |
| `HasSession(ID)` | 会话是否保留 |
| `LastError` | 最近一次错误文本 |
| `TransportBackend` / `TransportDetail` / `TransportError` | 后端自证与降级原因 |

**`PublishesDelivered` 与订阅端 `PublishesIn` 对不上**时的判定顺序：先看 `MessagesDropped`（QoS0 丢弃是合法的），再看订阅端 `BytesIn` 是否在涨（不涨=网络/对端问题，涨=解析问题），最后才怀疑路由。

## 7.5 鉴权

```pascal
function TForm1.BrokerAuth(Sender: TObject; const ClientID, UserName, Password: string): Boolean;
begin
  Result := (UserName = 'plant') and (Password = 'secret');
end;

B.AllowAnonymous := False;
B.OnAuthenticate := BrokerAuth;
```

- **拒绝时发送的码是 `0x87`（Not authorized），不按版本换算。** 5.0 客户端看到的是标准原因码；**3.1.1 客户端会收到一个不在 0–5 范围内的 CONNACK 返回码**，严格的客户端可能当成畸形报文。这是已知小缺陷（见 [14 §14.3](14_术语与FAQ.md) 第 13 条），要兼容老客户端就得自己把码映射成 5（Not authorized）——目前需要改 Broker 的 `SendConnAck` 调用点。
- 3.1.x 下还有一个历史行为可参考：协议版本不认识时回的是 `CONNACK 0x01`（3.x 布局），不是 5.0 的 `0x84`。
- **用户名/密码是明文传输**（没有 TLS），只适合内网。见 [14](14_术语与FAQ.md) 的 TLS 缺口。
- 密码在 5.0 可以是二进制（`CONNECT.PasswordBin`），但鉴权回调给的是 `string`，二进制密码会在边界上转一次；需要严格二进制校验时读 `Pkt.PasswordBin`（要改 Broker 实现，不是配置能解决的）。

## 7.6 部署形态

| 形态 | 做法 | 备注 |
|---|---|---|
| 控制台服务 | `TMqttBroker` 直接跑，主线程等信号 | 最简单 |
| VCL/FMX 内嵌 | Broker 跑在自己的 worker 线程，UI 只读计数 | 事件必须 `TThread.Queue` |
| 与业务同进程 | `OnMessage` 里落库/转发 | 落库要异步，别阻塞 worker |
| 单机 10 万 | `WorkerCount = 核数`、`MaxConnections = 100000`、OS 参数见 [09](09_容量与调优.md) | 实测 100000/100000 |

## 7.7 误用清单（每条都真踩过）

| 误用 | 后果 | 正确做法 |
|---|---|---|
| `Start` 之后改 `WorkerCount` | 不生效，白改 | Start 前设 |
| 在 `OnMessage` 里直接改控件 | 偶发崩溃、崩点无关 | `TThread.Queue` |
| 在 `OnMessage` 里同步写数据库/HTTP | worker 卡住，全员延迟 | 投递到业务队列 |
| 自己 `Free` 一个 `TMqttNetConn` | `EInvalidPointer` | 只用 `CloseConn` / `AbortConn` |
| 以为 `Stop` 会触发 `OnDisconnected` | 停机时收不到事件 | 停机前自己清 UI 状态 |
| `Port=1883` 被占还硬起 | `Start` 返回 False | 读 `Err`；或 `Port=0` 用临时端口 |
| 只测 1 万就宣布 10 万 OK | 10 万时才暴露 O(n²) | 按 [09](09_容量与调优.md) 的规模压 |
| 依赖 `AllowAnonymous=False` 就等于鉴权 | 匿名照样能连 | 必须挂 `OnAuthenticate` |

## 7.8 启停与重启的注意点

- `Stop` 幂等，重复调无副作用；`Stop` 之后可以再 `Start`（有 30 轮启停回归）。
- `Stop` 期间静音 `OnDisconnected`，UI 不要指望收到“全断”事件。
- `Stop` 之后必须 `TMqttBrokerClient.LiveCount = 0`。自己改 Broker 时把它断言进测试：

```pascal
B.Stop;
Assert(TMqttBrokerClient.LiveCount = 0, 'broker context leak');
```

- 端口占用时 `Start` 直接失败，**不做自动换端口**；需要“1883 占了就换”的行为，得在调用方重试（五台 demo 就是这么做的，日志里会打 `port 1883 unavailable ... using an ephemeral port`）。

## 7.9 单机 10 万的启动参数

```pascal
B.WorkerCount := 16;            // 16 逻辑核
B.MaxConnections := 100000;
B.MaxPacketSize := 1024 * 1024;
B.LogLevel := mllWarning;       // 别用 Info，10 万连接日志会压死 IO
```

配置好后先跑 `<demos>\_1104_MqttScaleDemo` 或 `t10_scale` 验证吞吐，再上业务。OS 侧参数（`somaxconn`、`ulimit -n`、端口范围）见 [09](09_容量与调优.md)，缺一样都到不了 10 万。
