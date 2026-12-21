# Z.MQTT 知识库入口（v1.4，2026-12-03）

一句话：`<core-lib>\mqtt` 是**纯 Pascal、双编译器**的 MQTT 3.1 / 3.1.1 / 5.0 实现，客户端与 Broker 同库；Broker 单机实测 **10 万连接、10 万扇出**，Windows（IOCP）、Linux/Android（epoll）、FreeBSD/macOS（kqueue）都真跑过。

**这里是入口。深度内容在 [`kb/`](kb/00_索引与使用说明.md)，按主题分 15 篇；`doc/` 是冻结的工程记录，不要改。**

---

## 1. 三十秒上手

```pascal
// Broker
B := TMqttBroker.Create;
B.WorkerCount := 4;                    // 必须 Start 前设
if not B.Start('0.0.0.0', 1883, Err) then raise Exception.Create(Err);

// Client
C := TMqttClient.Create;
C.Options.ClientID := 'meter-1';
C.Options.Version := mvMqtt5;
C.Options.CleanStart := False;
C.Options.SessionExpiryInterval := 3600;   // 5.0 保会话必须 >0
C.OnMessage := HandleMessage;              // 在 reactor 线程
C.Connect('127.0.0.1', 1883);
C.Subscribe('plant/+/kwh', mqAtLeastOnce);
C.PublishText('plant/1/kwh', 'kwh=0.25', mqAtLeastOnce, False);
```

三条最容易记错的语义：

- `Disconnect` **不发**遗嘱；要触发自己的遗嘱用 `AbortConnection`。
- `Options.Will` 只在 `Connect` 之前设置才有效。
- 5.0 保会话要 `CleanStart=False` **且** `SessionExpiryInterval>0`；3.1.1 只看 `CleanSession`。

---

## 2. 知识库地图

| 编号 | 篇目 | 先看它的情况 |
|---|---|---|
| 00 | [索引与使用说明](kb/00_索引与使用说明.md) | 第一次来，选阅读路径 |
| 01 | [架构与生命周期](kb/01_架构与生命周期.md) | 想懂分层、所有权、一次发布的完整路径 |
| 02 | [文本与编码](kb/02_文本与编码.md) | 中文/emoji/乱码、`TMqttText`、BOM |
| 03 | [报文与编解码](kb/03_报文与编解码.md) | 抓包、手工造包、属性系统 |
| 04 | [主题与匹配](kb/04_主题与匹配.md) | 通配符、`$share`、订阅树、保留树 |
| 05 | [会话与投递语义](kb/05_会话与投递语义.md) | QoS 到底到几次、离线队列、遗嘱 |
| 06 | [传输层与反应堆](kb/06_传输层与反应堆.md) | 四套后端、连接生命周期、背压 |
| 07 | [Broker 使用指南](kb/07_Broker使用指南.md) | 配置项、事件契约、误用清单 |
| 08 | [Client 使用指南](kb/08_Client使用指南.md) | 状态机、重连、线程边界 |
| 09 | [容量与调优](kb/09_容量与调优.md) | 10 万实测、内存模型、OS 参数 |
| 10 | [构建与移植](kb/10_构建与移植.md) | 十组编译矩阵、五个移植陷阱 |
| 11 | [排障手册](kb/11_排障手册.md) | 出问题了，按症状查 |
| 12 | [代码配方集](kb/12_代码配方集.md) | 要能直接抄的代码 |
| 13 | [测试与验收](kb/13_测试与验收.md) | 43 项断言、五台 demo、验收口径 |
| 14 | [术语与 FAQ](kb/14_术语与FAQ.md) | 名词不懂、要缺口清单 |

---

## 3. 单元职责

源码**平铺**在 `<core-lib>\mqtt\`（没有 `src` 子目录；旧文档里的 `<core-lib>\mqtt\src` 是 2026-11-28 重构前的路径）。

| 单元 | 职责 | 什么时候直接用 |
|---|---|---|
| `Z.MQTT.Types` | 常量、枚举、`TMqttText`、选项/消息/订阅记录、编码边界函数 | 永远 |
| `Z.MQTT.Buffer` | `TMqttBuf`、`TMqttByteQueue`、VarInt | 手工编解码 |
| `Z.MQTT.Packet` | 14 种报文编解码、属性表 | 协议实验 |
| `Z.MQTT.Topic` | 校验、通配符匹配、`$share`、订阅树/保留树 | 路由实验 |
| `Z.MQTT.Session` | 订阅表、inflight、离线队列、包号池、别名表 | 会话实验 |
| `Z.MQTT.Net` | `TMqttReactor` + `TMqttNetConn`，四套后端 | 压测工具、移植 |
| `Z.MQTT.Client` | `TMqttClient` | 业务端 |
| `Z.MQTT.Broker` | `TMqttBroker` | 服务端 |
| `Z.MQTT.Collections` | 开放寻址哈希（string→ptr / ptr→ptr） | 基本不用 |
| `Z.MQTT.pas` | `uses Z.MQTT` 一次拿全 | 想省事 |

**依赖边界（硬规矩）**：核心只依赖 RTL + `Z.Core`。不要把 `<core-lib>\server` 的 ZNet / CrossSocket 拉进来——这是同一份源码能同时在 FPC 3.2.2 与 Delphi 37 上编译的前提。

---

## 4. 三条并发铁律

1. **回调都在 reactor 线程。** UI 必须 `TThread.Queue`，统计用定时器轮询，不在回调里改控件。
2. **一条连接只有一个主人。** 只有拥有 socket 的 reactor 线程能改它的状态；跨 worker 一律 `PostJob`，不要直接调对方对象。
3. **停止时上下文由 Broker 自己收。** `Stop` 静音 `OnDisconnected`，随后自己释放剩余上下文；不变量是 `TMqttBrokerClient.LiveCount = 0`。

锁序只有一条合法方向：`reactor 锁 → FState → FErrLock`。持 `FState` 时**不要**写 socket。

---

## 5. 构建（最短版）

```powershell
# Delphi Win64
msbuild X.dproj /t:Rebuild /p:Platform=Win64 /p:Config=Release /p:DCC_UnitSearchPath=<core-lib>\mqtt%3BX:\.
# Delphi 单文件
dcc64 -B -UX:\mqtt;<core-lib> -NU.\dcu -TX.exe demo.dpr
# FPC（Windows，快照目录，避免读到 <core-lib>\ 根上的旧 ppu）
powershell -File <workspace>\fpc_build2.ps1 -Program <core-lib>\mqtt\temp\probe\MqttFinishProbe.dpr
```

```bash
# Linux（裸解包编译器，必须 -n 且拼全 RTL 子目录）
$UP/ppcx64 -n -Tlinux -Px86_64 -Fu./stage -Fu./stage/mqtt "-Fu$(find $UP/units/x86_64-linux -maxdepth 2 -type d | paste -sd';')" -FU./out -FE./out probe.dpr
# FreeBSD / macOS（不能加 -n）
fpc -Tfreebsd -Px86_64 -Fu$PWD/stage -Fu$PWD/stage/mqtt -FU./out -FE./out probe.dpr
```

十组目标（Delphi 64/32、FPC 64/32、Linux x64、Debian、FreeBSD、macOS、aarch64、loongarch64）的完整命令行与移植陷阱见 [kb/10](kb/10_构建与移植.md)。

---

## 6. 当前状态

| 项 | 值 |
|---|---|
| 自检 | 十组编译组合 **43/43**（Delphi 43、FPC 43，FPC 侧不带任何 modeswitch） |
| Demo | 五台业务 demo（1108–1112）`selftest` 各 8/8，图形界面四步全 PASS |
| 容量 | Windows / Linux / FreeBSD 各 100 000/100 000 连接，扇出 200 万条 `dropped=0`，断连 ≤5 s 清空 |
| 长稳 | 10 万空闲连接 30 分钟，`disconnects=0`，RSS 无增长趋势 |
| 未验证 | iOS、Android 真机、Linux ARMv7 的 10 万连接 |

代码哈希（SHA256 前 16 位）：

```
Broker 5C67DBCB3255E6E6   Net 2EA0BA78182E6980   Client 1CABCC09F82C6A60
Packet 56B21A589AAA9004   Topic B9A05CE22F1224A3   Session 866B95A82A245CB8
Types C464104C6864A592    Buffer 7CFEF3313EA03A1A  Collections 82248201CF3C11B5
```

---

## 7. 已知缺口（不掩饰，完整版见 [kb/14 §14.3](kb/14_术语与FAQ.md)）

1. **没有 TLS / WebSocket / 集群**，纯 TCP；用户名密码明文。`AllowAnonymous` 只是开关位，鉴权必须挂 `OnAuthenticate`。
2. **会话不持久化**，broker 重启丢会话与离线队列；`SessionExpiryInterval` 只决定“断开留不留”，没有到期清扫。
3. **QoS1 无超时重投**；QoS2 的乱序与重启恢复未覆盖。
4. **遗嘱延迟未调度**（`WillDelayInterval` 解析但不生效）；被同 ID 接管时**不发**遗嘱（与 MQTT5 规范不一致，是刻意取舍）。
5. **ReceiveMaximum 不做信用窗口流控**，慢消费者靠内存顶，需监控 `PendingWrite`。
6. `TMqttClient.Publish` 发送失败时仍返回包号，返回值不能用来判断送达。
7. FPC 侧回调的原生 `string` 是 CP936，装不下 emoji（payload 与库内 `TMqttText` 不受影响）。

---

## 8. 文档分层

| 位置 | 定位 | 会不会改 |
|---|---|---|
| `Z.MQTT.md` | 本入口 | 跟版本走 |
| `kb/00`–`kb/14` | 知识库正文：原理、契约、配方、排障 | 随代码演进 |
| `doc/01`–`doc/05` | 工程记录：设计过程、压测日志、缺陷复盘 | **冻结**，历史证据 |
| `temp/shutdown_crash_notes.md` | 收尾崩溃的英文技术记录（给代码审查） | 冻结 |

数字冲突时以 `kb/` 为准。`.md` 一律 UTF-8 **无 BOM** + CRLF；`.pas`/`.dpr` 一律 UTF-8 **带 BOM** + CRLF。
