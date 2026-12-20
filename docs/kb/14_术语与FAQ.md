# 14 术语与 FAQ

## 14.1 术语表

| 术语 | 含义 |
|---|---|
| **reactor（反应堆）** | 一个线程 + 一个事件循环 + 一组 socket。`TMqttReactor`。 |
| **worker** | Broker 里的一个 reactor。`WorkerCount` 就是 worker 数。 |
| **后端（backend）** | 事件循环底层实现：iocp / epoll / kqueue / poll。 |
| **会话（session）** | 一个 ClientID 的协议状态（订阅、inflight、离线队列、包号）。不含 socket。 |
| **上下文（context）** | `TMqttBrokerClient`，一条连接的运行时状态；会话可以比它活得久。 |
| **接管（takeover）** | 同 ClientID 的新连接顶掉旧连接，会话交给新上下文。 |
| **inflight** | 已发未确认的消息（QoS1/2）。分 outbound / inbound。 |
| **离线队列（pending）** | 会话保留期间，QoS>0 的消息积压。默认上限 1000。 |
| **保留消息（retained）** | 按主题存一份“最新值”，新订阅立即收到。 |
| **遗嘱（will）** | 异常断开时由 broker 代发的最后一条消息。 |
| **共享订阅（$share）** | `$share/group/filter`，同组内轮转分摊，每组一份。 |
| **NoLocal（NL）** | 不接收自己发布的消息。 |
| **RAP** | RetainAsPublished，转发时保留原 RETAIN 标志。 |
| **RetainHandling（RH）** | 订阅时是否补发保留消息：总是 / 仅新订阅 / 不发。 |
| **订阅标识（SubscriptionID）** | 5.0 属性，投递时回带，便于客户端知道是哪个订阅命中的。 |
| **主题别名（Topic Alias）** | 5.0 用整数代替长主题。本库仅 Broker 入站解析。 |
| **包号（PacketID）** | 16 位，0 保留；用于 QoS1/2 与订阅/取消订阅。 |
| **VarInt** | MQTT 变长整数，1–4 字节，上限 268435455。 |
| **keepalive** | 心跳间隔；broker 判定超时是 **1.5 × keepalive**。 |
| **CONNACK 0x01** | 3.x 的“协议版本不接受”。本库在还不知道对端版本时用它。 |
| **EMFILE** | 文件描述符耗尽（`socket() failed: error 24`）。 |
| **somaxconn** | 内核 listen backlog 上限。 |
| **TCG** | QEMU 的纯软件指令翻译模式（无硬件加速，慢但可用）。 |

## 14.2 FAQ

**Q：这套库能当生产 broker 用吗？**
A：单机 10 万连接、10 万扇出、30 分钟长稳都实测过，作为内网/边缘 broker 可用。但缺 TLS、缺持久化、缺集群，公网暴露和“重启不丢会话”这两类需求满足不了。

**Q：支持 TLS / WebSocket / 集群吗？**
A：都不支持。当前是**纯 TCP**。`MQTT_DEFAULT_TLS_PORT = 8883` 只是保留常量，`AllowAnonymous` 也只是开关位。要上 TLS 得自己在 `TMqttNetConn` 外面包一层（工作量大，且会破坏“只依赖 RTL + Z.Core”的边界）。

**Q：Delphi 和 FPC 能互通吗？**
A：同一份源码、同一套协议，两个编译器编出来的 broker/client 可以互连。中文主题也能互通（v1.4 之后），因为库内统一走 Z 系字符串再出 UTF-8。

**Q：调用方需要改代码吗？需要加编译开关吗？**
A：不需要。`TMqttText` 的映射与五个操作符都在 `Z.MQTT.Types` 里，`Topic := 'a/b'`、`if Topic = '' then` 在 FPC 下照旧能编。**不要**加 `{$modeswitch unicodestrings}`。

**Q：FPC 下中文主题乱码怎么办？**
A：三查：`.pas` 有没有 BOM；单元里有没有 `{$codepage utf8}`；是不是自己在调用前把 CP936 字节当 UTF-8 传进来了。逐层验证见 [02 §2.7](02_文本与编码.md)。

**Q：为什么 `MessagesDropped` 一直在涨？**
A：先确认是不是 QoS0 订阅者离线（这是**合法的丢弃**，规范语义），再看离线队列是不是到 1000 上限。这两者都会计 dropped。

**Q：QoS2 真的“恰好一次”吗？**
A：单次连接内是的（入站去重 + PUBREL 前不投递）。跨重连/ broker 重启不保证：inflight 没持久化。

**Q：`Publish` 返回 0 是失败吗？**
A：QoS0 正常返回 0（无包号）。QoS1/2 返回 0 表示排队失败。反过来**已知缺陷**：发送失败时仍可能返回非 0 包号，不能靠返回值判断送达。

**Q：一个 `TMqttClient` 能开很多连接吗？**
A：不能。一个客户端一个 reactor 线程。上千连接请用 `TMqttReactor` 自建 harness，或直接用 broker 侧压测工具。见 [08 §8.8](08_Client使用指南.md)。

**Q：`OnMessage` 里能直接 `Publish` 吗？**
A：能（Broker 的 `FState` 可重入）。但**不能**改 UI、不能同步落库、不能阻塞。

**Q：`Stop` 之后为什么收不到 `OnDisconnected`？**
A：故意的。teardown 阶段会话正在释放，回调里访问就是 UAF。见 [01 §1.5](01_架构与生命周期.md)。

**Q：为什么被接管时不发遗嘱？**
A：刻意取舍（避免换网重连产生假告警），但**与 MQTT 5 规范不一致**。要规范行为得改 `SuppressWill` 那处。

**Q：10 万连接要多少内存？**
A：实测 broker 侧 1.2–1.5 GB（约 14 KB/连接）。其中每会话 8 KB 包号位图是最大固定成本。见 [09 §9.3](09_容量与调优.md)。

**Q：为什么 Linux 上程序一启动就 `Runtime error 232`？**
A：少了 `cthreads`，且它必须是 `uses` 第一位。这是宿主程序的义务，库替不了。

**Q：能不能在 Android 上跑？**
A：`.so` 能交叉编出来（arm64-v8a，本轮 37,918,184 字节），但**没有真机运行验证**，也没接 JNI 线程附着。属于“能编不能保证能跑”。

**Q：iOS 呢？**
A：未验证（缺打包环节）。编译链上理论可行（同属 Darwin 分支，kqueue + 自管道），但没有实测证据，不要在文档里写成“支持”。

**Q：`TransportBackend` 显示 `poll` 是不是有问题？**
A：说明 epoll/kqueue/IOCP 没启用，走了兜底。看 `TransportError` 找原因；poll 只适合排障与小规模。

**Q：能不能只用 `doc/` 不看 `kb/`？**
A：能看懂历史，但 `doc/` 的数字是当时现场的，可能与当前代码不一致。冲突时以 `kb/` 为准（[00](00_索引与使用说明.md) 有说明）。

## 14.3 缺口总表（一次看完，不掩饰）

| # | 缺口 | 影响 | 有没有绕过办法 |
|---|---|---|---|
| 1 | TLS / WebSocket / 集群 | 不能公网暴露、不能横向扩 | 前置代理终止 TLS |
| 2 | 会话不持久化 | broker 重启丢会话、丢离线队列 | 业务侧重放 |
| 3 | 会话到期不清扫 | `Expiry` 只是“留不留” | 业务侧按 `SessionCount` 定时清 |
| 4 | QoS1 无超时重投 | 断链瞬间的消息可能不重发 | 应用层 ACK |
| 5 | QoS2 乱序 / 重启恢复未覆盖 | 极端场景可能重复或丢 | 业务幂等 |
| 6 | 遗嘱延迟未调度 | `WillDelayInterval` 无效 | 应用层延迟发布 |
| 7 | ReceiveMaximum 不做流控 | 慢消费者靠内存顶 | 监控 `PendingWrite` 主动断开 |
| 8 | iOS / Android 真机未验证 | 移动端不可承诺 | — |
| 9 | Linux ARMv7 10 万未验证 | 只有 1000 连接数据 | 用 aarch64 数据参考 |
| 10 | `Publish` 返回值不可靠 | 无法判断发送失败 | 等 `OnPubAck` |
| 11 | 回调 `string` 装不下 emoji（FPC） | 主题含 emoji 会掉字 | 用 `TMqttText` / `TBytes` |
| 12 | 被接管不按规范发遗嘱 | 与 MQTT5 不一致 | 改代码或接受 |
| 13 | CONNACK 拒绝码不按版本换算 | 3.1.1 客户端收到 `0x87`（不在 0–5 内），严格客户端会当畸形 | 改 `SendConnAck` 调用点映射成 5 |

这张表是“这套库的边界”，写方案/报价/承诺时直接引用，不要凭印象说“都支持”。
