# Z-MQTT

> **Z 系开源项目导航**：本项目属于 Z 系开源生态。项目入口 [zpascal.net/capability/mqtt.html](https://zpascal.net/capability/mqtt.html) · 能力与下载总览 [zpascal.net](https://zpascal.net/) · 桌面工作台 [Z-Studio](https://zpascal.net/zstudio.html) · 开源主页 [GitHub @PassByYou888](https://github.com/PassByYou888) · 问题反馈 [Issues](https://github.com/PassByYou888/Z-MQTT/issues)


> **开发理念：以人类为中心，借助 AI 的力量。** 老张的所有项目都坚持这一原则：离开 AI 之后，人类仍然可以胜任并接手现有的开发。例如，你现在使用一个仓库的代码继续开发，可以完全脱离 AI，依靠源码、文档和常规工程流程独立完成；AI 只是加速开发的力量，不是接手项目的门槛。

> 中文版：[README.md](README.md) | English version: [README_en.md](README_en.md) | 演示工程：[demos/README.md](demos/README.md) | 技术文档：[docs/README.md](docs/README.md) | LLM 索引：[llms.txt](llms.txt)

**Z-MQTT：纯 Pascal、双编译器（Delphi / FPC）的 MQTT 3.1 / 3.1.1 / 5.0 客户端与 Broker 同库实现。Broker 单机 100,000 连接在 Windows、Linux、FreeBSD 三个平台全部实测通过——它是实测通过的 10 万连接 MQTT 服务器；同一个 Broker 同时服务 MQTT 3.1、3.1.1、5.0 三种主流协议版本的客户端并互通；同一份源码在 Windows（IOCP）、Linux / Android（epoll）、FreeBSD / macOS（kqueue）上真实验证；附带 54 个 Delphi / Lazarus 界面演示工程（27 个场景 × 双框架）与 108 张真实界面截图；MIT。**

> **作者的话**：Pascal 生态里缺一个不靠外部 DLL、不挑编译器、能直接扛生产级连接数的 MQTT 实现。Z-MQTT 用十个单元把 MQTT 3.1 / 3.1.1 / 5.0 的报文编解码、主题路由、会话与投递语义、四套操作系统网络后端、客户端状态机和多 worker Broker 全部写成纯 Pascal，Delphi 与 FPC 用同一套源码编译。它不是演示级玩具：**Broker 单机 10 万连接在 Windows 11、Debian 13.5、FreeBSD 15.1 上全部实测通过**，10 万路扇出 200 万条投递 `dropped=0`，30 分钟长稳无掉线；**同一个 Broker 同时服务 MQTT 3.1、3.1.1、5.0 客户端，3×3 互通矩阵与老新版本混装现场都有实测 demo**；43 项库级断言在十组「编译器 × 平台」组合上全过。MIT 开源，欢迎直接拿去用、改、压、集成。

---

## 你现在在哪

第一次打开这个仓库，可以按下面的顺序往下看：

1. **[这个仓库有什么用](#这个仓库有什么用)** — 三分钟了解它包含什么、能做什么、适合谁。
2. **[实测规模](#实测规模)** — 为什么说它是实测通过的 10 万连接 MQTT 服务器：三平台 10 万连接、10 万扇出、30 分钟长稳与十组编译矩阵的真实数字。
3. **协议互通** — 同一个 Broker 如何同时服务 MQTT 3.1 / 3.1.1 / 5.0 客户端并互通。
4. **[协议与能力覆盖](#协议与能力覆盖)** — 客户端、Broker、编解码、会话语义、传输后端分别做到了哪一步。
5. **[仓库结构与使用](#仓库结构与使用)** — 看目录、最小接入代码、pmmake 构建命令。
6. **[项目状态与边界](#项目状态与边界)** — 本轮做了什么、没做什么、已知缺口清单。
7. **[全部 Demo 界面截图](#全部-demo-界面截图)** — 108 张真实界面截图全部放在本文末尾（54 个工程 × 标准 / 扩展两档尺寸），读完正文可以直接滑到最后看图。

想单独看 demo 清单和构建方法，去 [demos/README.md](demos/README.md)；想读母体技术笔记，去 [docs/README.md](docs/README.md)；想让 AI 代理快速建立索引，把 [llms.txt](llms.txt) 交给它。

---

## 这个仓库有什么用

- **10 万连接，实测通过**：Broker 支持多 worker（每 worker 一个 reactor，按连接 round-robin 分片）。Windows 11、Debian 13.5、FreeBSD 15.1 三个平台各实测 **100,000 / 100,000 连接**；Windows 与 Linux 各 **2,000,000 条扇出投递 `dropped=0`**（峰值 389,657 / 548,887 msg/s）；10 万空闲连接 30 分钟长稳 `disconnects=0`。这不是纸面指标，而是同一份源码跑出来的实测记录。
- **MQTT 3.1 / 3.1.1 / 5.0 兼容互通**：同一个 `TMqttBroker` 同时服务三种主流协议版本的客户端，互相收发无需分服或升级旧设备。14 种报文完整编解码、5.0 属性表与原因码、主题别名、`TMqttText` 跨代码页文本、`+` / `#` 通配符与 `$share` 共享订阅、QoS 0/1/2、保留消息、遗嘱、持久会话与离线队列、包号池。1106 互通矩阵（一个 Broker × 九对 3.1 / 3.1.1 / 5.0 客户端）与 1123 混装现场 demo 均有实测。
- **客户端 + Broker 同库，一份源码双编译器**：`src/` 只有 10 个单元、约 1.1 万行纯 Pascal。同一个 `Z.MQTT` 库既能内嵌到业务程序里当 Broker（`TMqttBroker`），也能作为客户端连接任意标准 MQTT 服务器（`TMqttClient`）；Delphi 37 与 FPC 3.2.2 / 3.2.3 都能直接编译，不需要外部 DLL 或 C 绑定。
- **四套原生网络后端，按平台自动选择**：Windows 用 IOCP，Linux / Android 用 epoll（含 `data` 偏移与事件 stride 的运行时自校准），FreeBSD / macOS 用 kqueue，其余平台回退 poll。没有跨平台抽象层中间件，直接对着系统 API 写。
- **保留 Z 体系强依赖风格**：核心只依赖 RTL + `Z.Core`；仓库把所需的 Z 基础库依赖闭包完整放在 `dep/`（83 个文件 = 33 个 `.pas` + 47 个 `.inc` + 2 个 `.obj` + 清洗后的 `Z.Define.inc`），不剥离、不改写依赖架构，单元名保持原来的 `Z.MQTT.*`。
- **54 个界面 demo 与 108 张真实截图**：27 个场景（协议/引擎演示 7 台、业务收尾 5 台、行业演示台 15 台）各有 Delphi / VCL 与 Lazarus / LCL 两个版本，统一由 `demos/pmmake.pms` 生成工程；每个 demo 有标准尺寸（1101–1107 为 1280×800，1108–1127 为 1180×760）与扩展 1440×900 两张截图，全部在 `demos/screenshots/` 并直接展示在本文末尾。
- **文档齐备、方便二次开发和 AI 接手**：母体知识库 16 篇（`docs/kb/`）加 5 篇冻结工程记录（`docs/doc/`）全部随仓库提供；`llms.txt` 提供面向大语言模型与自动化代理的结构化索引。

### 适用场景

- 在 Delphi 或 Lazarus / FPC 的桌面软件、服务程序、网关固件或测试工具里内嵌 MQTT Broker，或连接 EMQX / Mosquitto 等标准服务器。
- 工业物联网、能源、冷链、楼宇、水务、医疗、交通等现场协议采集与指令下发：QoS 1 补传、QoS 2 恰好一次、遗嘱离线、保留状态、`$share` 负载分摊。
- 需要阅读、裁剪或验证纯 Pascal 的 MQTT 报文编解码、主题树、会话状态机、IOCP / epoll / kqueue 反应堆实现的工程。
- 需要一台能扛 10 万级连接、又允许直接内嵌进 Pascal 程序的 MQTT 服务器。
- 作为学习 MQTT 协议细节、多 worker 网络服务架构与 pmmake 多工程构建的参考仓库。

### 界面截图

108 张真实 demo 界面截图已经统一放在本文末尾的 [全部 Demo 界面截图](#全部-demo-界面截图)。正文只保留说明，不影响阅读；看完功能后直接滑到文末，就能看到每一项能力对应的实际界面。

---

## 实测规模

> **先看结论：Z-MQTT 的 Broker 不是“设计上支持 10 万连接”，而是在三套操作系统上各跑满 100,000 个真实 TCP 连接并留下数据——它是一个实测通过的 10 万连接 MQTT 服务器。**

以下数字均来自母体工程记录（`docs/kb/09`、`docs/kb/13`、`docs/doc/03`、`docs/doc/05`），是同一份源码的实测结果。

### 10 万连接：三个平台全部实测通过

- **Windows 11**（16 逻辑核 / 16 GB，IOCP，16 workers）：**100,000 / 100,000 连接**，耗时 32.6 s，峰值 RSS 1.48 GB。
- **Debian 13.5**（8 核 / 8 GB，epoll，8 workers）：**100,000 / 100,000 连接**，耗时 11.8 s（8,457 conn/s），RSS 1.21 GB。
- **FreeBSD 15.1**（8 核 / 8 GB，kqueue，8 workers）：**100,000 / 100,000 连接**，RSS 1.24 GB。

### 10 万路扇出、断线风暴与长稳

- **10 万路扇出**：Windows 2,000,000 条送达，峰值 **389,657 msg/s**；Linux 2,000,000 条送达，峰值 **548,887 msg/s**；两边均 `dropped=0`。
- **10 万断线风暴**：进程被杀后 **≤5 s** 清空全部 10 万连接（三平台一致）。
- **30 分钟长稳**：Windows 上 10 万条空闲连接连续 30 分钟，180 次打点全部 `alive=100000 disconnects=0`；RSS 1.02–1.41 GB 无增长趋势，累计 CPU 64 s。

### 库级自检与界面 demo 自检

- **库级自检**：43 项断言；十组「编译器 × 目标」全部 **43/43** 通过——Delphi 37 Win64 / Win32、FPC 3.2.2 Win64 / Win32、Linux x86_64、Debian 13.5、FreeBSD 15.1、macOS 10.13.6、Debian aarch64、Loongnix loongarch64。
- **界面 demo 自检**：业务五台（1108–1112）`selftest` 各 8/8；行业十五台（1113–1127）`-selftest` 各 8/8（3.1.1 与 5.0 各四步，共 120 项断言）；`-click` 真实点击路径各 8/8。

### 传输后端对照（1 万连接，Windows）

- **IOCP**：4,924 conn/s、22,831 msg/s、PING 344 ms。
- **旧 WSAPoll**：2,601 conn/s、15,601 msg/s、PING 703 ms。

---

## 协议互通：3.1 / 3.1.1 / 5.0 同 Broker 同时服务

Z-MQTT 的一个 Broker 可以同时接受 MQTT 3.1、3.1.1、5.0 三种主流协议版本的客户端连接，并在它们之间直接收发互通——不需要按版本拆成多个服务，也不要求旧设备升级。

```mermaid
flowchart LR
    C31["MQTT 3.1 客户端"] --> B["Z-MQTT Broker<br/>TMqttBroker · 同一监听端口"]
    C311["MQTT 3.1.1 客户端"] --> B
    C50["MQTT 5.0 客户端"] --> B
    B --> R["通配符 / $share 共享订阅<br/>QoS 0 / 1 / 2 · 保留消息 · 遗嘱"]
    B --> X["跨版本消息互通<br/>1106 互通矩阵 · 1123 混装现场"]
```

- **同一监听端口、三种协议版本并存**：14 种报文完整编解码，5.0 属性表、原因码、主题别名完整支持；3.1 / 3.1.1 老客户端与 5.0 新客户端连进同一个 `TMqttBroker`。
- **3×3 互通矩阵有现成 demo**：`_1106_MqttMatrixDemo` 用一个 Broker 对九对 3.1 / 3.1.1 / 5.0 客户端做 3×3 收发矩阵，逐格显示收发结果。
- **老新版本混装有现场 demo**：`_1123_AirDemo` 让 3.1.1 老站点与 5.0 新面板混装在同一 Broker 上，中文主题双向收发、retain 与 20 帧零丢失。
- **双协议全功能套件**：`_1105_MqttSuiteDemo` 对 3.1.1 与 5.0 各跑一遍 QoS 0/1/2、通配符、保留、遗嘱、离线队列与共享订阅。
- **跨版本通用能力**：`$share/<group>/<filter>` 共享订阅在 3.1.1 下同样生效；中文主题、emoji 与跨 CP936 字节往返对所有版本一致。
- **口径说明**：以上互通实测覆盖本库客户端之间的 3.1 / 3.1.1 / 5.0 组合；仓库没有与第三方服务器（如 EMQX、Mosquitto）做互操作实测，客户端按标准协议连接它们属于常规使用场景。

---

## 协议与能力覆盖

- **MQTT 3.1 / 3.1.1 / 5.0 报文**（`Z.MQTT.Packet`、`Z.MQTT.Buffer`）：14 种报文完整编解码；5.0 属性表、原因码、主题别名；分片、粘包、超限与恶意帧防护。
- **客户端 `TMqttClient`**（`Z.MQTT.Client`）：连接 / 断线重连 / 自动重订阅（`ResubscribeOnReconnect` 默认开）、订阅 / 取消订阅、QoS 0/1/2 发布、遗嘱、保活；回调在 reactor 线程触发。
- **Broker `TMqttBroker`**（`Z.MQTT.Broker`）：多 worker 分片（`WorkerCount` 启动前设置）、同 ClientID 接管、订阅树 / 保留树、共享订阅 `$share`、离线队列（上限 1000）、`OnAuthenticate` 鉴权钩子、生命周期事件。
- **主题与路由**（`Z.MQTT.Topic`）：主题校验、`+` / `#` 通配符、`$share/<group>/<filter>`、订阅树 O(1) 摘除、保留消息树。
- **会话与投递语义**（`Z.MQTT.Session`）：订阅表、in / out inflight、包号池（8 KB 位图 / 会话）、离线队列、QoS 1/2 状态机、遗嘱、保留消息。
- **传输层**（`Z.MQTT.Net`）：IOCP（Windows）、epoll（Linux / Android）、kqueue（FreeBSD / macOS）、poll 回退；`TMqttReactor` 跨线程 `PostJob`。
- **文本与编码**（`Z.MQTT.Types`）：`TMqttText` 统一承载 UTF-8 字节；中文主题、emoji、跨 CP936 代码页字节级往返；FPC 侧库内自动 `cwstring`。
- **基础容器**（`Z.MQTT.Collections`）：开放寻址哈希表（string→ptr、ptr→ptr）。

三条最容易记错的语义（完整版见 `docs/Z.MQTT.md` 与 `docs/kb/`）：

- `Disconnect` **不发**遗嘱；要触发自己的遗嘱用 `AbortConnection`。
- `Options.Will` 只在 `Connect` 之前设置才有效。
- 5.0 保会话要 `CleanStart=False` **且** `SessionExpiryInterval>0`；3.1.1 只看 `CleanSession`。

---

## 仓库结构与使用

目录按路径平铺列出：

- `src/` — 库本体（10 个 `.pas`，约 1.1 万行，`Z.MQTT.*` 命名空间）。
- `dep/` — Z 基础库依赖闭包（83 个文件：33 `.pas` + 47 `.inc` + 2 `.obj` + `Z.Define.inc`）。
- `demos/` — 54 个界面 demo（27 场景 × Delphi / Lazarus）与构建脚本。
  - `demos/pmmake.pms` — 生成 / 重构全部 27 个 `.dproj` 与 27 个 `.lpi` 并构建。
  - `demos/README.md` / `demos/README_en.md` — demo 清单、构建说明与验证记录。
  - `demos/screenshots/` — 108 张 JPG 界面截图（`delphi/` 与 `lazarus/` 各 54 张，质量 50）。
  - `demos/delphi/_1101_ ... _1127_/` — 27 个 Delphi / VCL 工程 + `kit/MqttDemoKit.pas` 公共框架。
  - `demos/lazarus/_1101_ ... _1127_/` — 27 个 Lazarus / LCL 工程 + `Common/MqttDemoKit.pas` 公共框架。
- `docs/` — 文档索引与母体技术笔记（`kb` 16 篇 + `doc` 5 篇 + `Z.MQTT.md` 入口）。
  - `docs/README.md` / `docs/README_en.md` — 文档索引（中英）。
- `README.md` — 中文总览（本文件）。
- `README_en.md` — 英文总览。
- `source-data/` — 本次工具链的原始数据源（CodeBuilder 配置与说明）。
- `llms.txt` — 面向 LLM / 自动化代理的结构化仓库索引。
- `LICENSE` — MIT 许可证。

**最小使用方式**：把 `src/` 和 `dep/` 加入工程搜索路径（Lazarus 的 `OtherUnitFiles`，或 Delphi 全局 Library path / `DCC_UnitSearchPath`），然后按需引用单元：

```pascal
uses
  Z.MQTT;   // 一次拿全；也可以只 uses Z.MQTT.Client / Z.MQTT.Broker 等单个单元
```

```pascal
// Broker
B := TMqttBroker.Create;
B.WorkerCount := 4;                    // 必须在 Start 之前设置
if not B.Start('0.0.0.0', 1883, Err) then raise Exception.Create(Err);

// Client
C := TMqttClient.Create;
C.Options.ClientID := 'meter-1';
C.Options.Version := mvMqtt5;
C.Options.CleanStart := False;
C.Options.SessionExpiryInterval := 3600;   // 5.0 保会话必须 >0
C.OnMessage := HandleMessage;              // 在 reactor 线程触发
C.Connect('127.0.0.1', 1883);
C.Subscribe('plant/+/kwh', mqAtLeastOnce);
C.PublishText('plant/1/kwh', 'kwh=0.25', mqAtLeastOnce, False);
```

完整 API、线程边界、锁序、误用清单、排障与 12 段可抄配方见 [`docs/Z.MQTT.md`](docs/Z.MQTT.md) 与 [`docs/kb/`](docs/kb/00_索引与使用说明.md)。

**生成 / 构建演示工程**：

```bat
:: 只重新生成 27 个 .dproj + 27 个 .lpi（不编译）
pmmake demos\pmmake.pms

:: 生成并编译全部 54 个 demo（Release；只编译，不运行）
set DCC_UnitSearchPath=<仓库路径>\src;<仓库路径>\dep;<仓库路径>\demos\delphi\kit
pmmake demos\pmmake.pms --build --mode=Release
```

Lazarus 的 `.lpi` 使用相对 `OtherUnitFiles` 指向 `src/`、`dep/` 与 `lazarus/Common`；Delphi 的 `.dproj` 按约定不写库搜索路径（`emitpaths = off`），请使用 Delphi 全局 Library path 或上面的 `DCC_UnitSearchPath` 环境变量（`demos\delphi\kit` 是 Delphi demo 的共享辅助单元目录）。更多细节见 [`demos/README.md`](demos/README.md)。

---

## 项目状态与边界

- **本轮整理与编译验证（2026-12-20，Windows x64）**：
  - 第 1 步：`SourceCodeBuilderTool` 导出发布树骨架——`src/` 10 个单元、`dep/` 83 个依赖文件、`docs/` 22 篇文档、`demos/` 246 个 demo 文件（另有 `pmmake.pms` 与 108 张截图在后续步骤加入）；`dep/` 中发现并补齐 Delphi 分支所需的 `Z.Delphi.JsonDataObjects.pas` 后重建，`RESULT: SUCCESS`、`errors: 0`。
  - 第 2 步：`pmmake` 重建 54 个 demo 工程（27 DPROJ + 27 LPI，0 失败）。
  - 第 3 步：基线编译 **54/54 通过**（Lazarus 27/27，FPC 3.2.2 / Lazarus 4.8；Delphi 27/27，Delphi 13 / Studio 37.0 Win64，Release）。本轮按既有验收口径**只做编译测试，不做运行测试**；demo 的运行时行为与库级 43 项自检不在本轮结论内。
  - **未做重命名**：用户确认保持原来的 `Z.MQTT.*` 单元名与文件名不变，因此没有 PascalUnitRewriter 任务单与 `.OX2` 数据源。
- **截图与素材**：`demos/screenshots/` 收录来自原 Delphi demo 集与 Lazarus demo 集的 **108 张**已有界面截图（每个 demo 标准尺寸 + 扩展 1440×900 各一张；标准图 1101–1107 为 1280×800，1108–1127 为 1180×760），已用 MemoryRaster 光栅库自行编译的转换器转为质量 50 的 JPG 并删除原 PNG；全部按分组带逐张说明直接显示在根 `README.md` / `README_en.md` 末尾。实测体积：PNG 3,930,092 B → q50 JPG 10,050,996 B（UI 文字截图 JPG 反而更大，按要求仍全部转换）。
- **可复现数据源**：本次实际使用的 CodeBuilder 导出配置保存在 [`source-data/codebuilder/Z-MQTT.code_cfg`](source-data/codebuilder/Z-MQTT.code_cfg)，说明见 [`source-data/README.md`](source-data/README.md)。
- **文档说明**：`docs/Z.MQTT.md`、`docs/kb/` 与 `docs/doc/` 收录母体原始技术笔记，正文保持原样——其中出现的母体时期绝对路径写法在本仓库中分别对应 `src/`、`dep/` 与 `demos/`；`doc/` 为冻结的历史工程记录，数字与 `kb/` 冲突时以 `kb/` 为准。核心只依赖 RTL + `Z.Core`，不要引入 ZNet / CrossSocket 等网络库（这是同一份源码同时通过 FPC 与 Delphi 编译的前提）。
- **已知缺口（如实声明，完整版见 [`docs/kb/14_术语与FAQ.md`](docs/kb/14_术语与FAQ.md)）**：
  1. 没有 TLS / WebSocket / 集群，纯 TCP；用户名密码明文；`AllowAnonymous` 只是开关位，鉴权必须挂 `OnAuthenticate`。
  2. 会话不持久化，Broker 重启丢会话与离线队列；`SessionExpiryInterval` 只决定“断开留不留”，没有到期清扫。
  3. QoS 1 没有超时重投；QoS 2 的乱序与 Broker 重启后的 inflight 恢复未覆盖。
  4. 遗嘱延迟未调度（`WillDelayInterval` 解析但不生效）；被同 ClientID 接管时不发遗嘱（与 MQTT 5 规范不一致，是刻意取舍）。
  5. `ReceiveMaximum` 不做信用窗口流控，慢消费者靠内存顶，需要监控 `PendingWrite`。
  6. `TMqttClient.Publish` 发送失败时仍返回包号，返回值不能用来判断送达；客户端 `Publish` 没有 5.0 属性参数（`ResponseTopic` / `CorrelationData` 需用“回复主题 + 关联 id”约定，见 1121 demo）。
  7. FPC 侧回调的原生 `string` 是 CP936，装不下 emoji（payload 与库内 `TMqttText` 不受影响）。
  8. 未验证：iOS 打包运行、Android 真机（`.so` 能出、模拟器上跑过功能）、Linux ARMv7 的 10 万连接（仅 1000 连接实测）、macOS 10 万连接。
- **跨平台与依赖边界**：已完成实测的目标见上文「实测规模」；`docs/kb/10_构建与移植.md` 记录了十组编译命令行与五个移植陷阱。

---

## 算法、著作权与专利说明

> 本节不是法律意见。商业使用请结合所在法域咨询专业律师。

- **著作权与许可**：本仓库的库代码、演示采集、整理与文档按根目录 [`LICENSE`](LICENSE) 中的 MIT 许可证发布（Copyright (c) 2026 老张）；再分发时需保留版权声明与许可声明。
- **协议与标准**：仓库实现 MQTT 3.1 / 3.1.1 / 5.0（OASIS 公开标准，早期 3.1 源自 IBM）：仓库不附带规范文本，仅包含互操作所需的实现代码与常量表；对协议实现的完整性、互操作性或合规性不作任何担保，请以规范原文为准。
- **名称与标识**：`Z-MQTT`、`Z.MQTT`、`MQTT` 等名称仅用于说明来源或协议兼容性，不代表 OASIS、IBM、Eclipse、EMQX、Mosquitto 或任何组织的官方认证、赞助或背书。
- **无担保**：本项目按“现状”提供，不提供任何明示或暗示担保，使用风险由使用者自行承担，详见 [`LICENSE`](LICENSE)。

---

## 版权与授权协议

本仓库的 MQTT 协议栈源码、演示、整理与文档由老张（PassByYou888）编写，按根目录 [`LICENSE`](LICENSE) 的 **MIT License** 发布（Copyright (c) 2026 老张）；再分发时需保留版权声明与许可声明以及下述第三方归属。

`dep/` 随附的 Z 系公共依赖闭包并非全部为作者独家原创，包含以下第三方组件或历史来源，其版权与许可仍归各自权利人：`Z.Delphi.JsonDataObjects.pas`（JsonDataObjects，MIT，Copyright (c) 2015-2016 Andreas Hausladen）；`Z.MD5.pas` 及汇编（Peter Sawatzki / Maxim Masiutin 的公开工作，MPL-2.0 或 LGPL-3.0-or-later 双许可）；`Z.Cipher.imp_TBlowfish.inc`（mbed TLS 移植，Apache-2.0，ARM Limited）；`Z.Cipher.imp_TSerpent.inc`（Serpent 官方参考实现移植，上游未附明确许可文本，列为残余风险）；`Z.AES.pas`（历史来源注释：EldoS / Alexander Ionov）与 `Z.Int128.pas`（历史来源注释：eStreamSoftware/delphi-int128）。这些组件的原许可不因本仓库整体 MIT 声明而改变；再分发前请核对并保留相应许可文本。

本仓库按“现状”提供，不附带专利或权利无瑕疵担保；MQTT 协议实现仅涉及公开规范，不包含任何标准专利许可。

---

## 相关项目：Z 系 Pascal 组件

Z-MQTT 与以下同作者仓库**没有代码依赖**，可以各自单独使用，只是在技术与工具链上同属 Z 系 Pascal 体系：

- **[Z-MQTT](https://github.com/PassByYou888/Z-MQTT)**（本仓库）—— 纯 Pascal MQTT 3.1 / 3.1.1 / 5.0 客户端与 Broker，单机 10 万连接实测通过。
- **[zCore](https://github.com/PassByYou888/zCore)** —— Z 系基础库（本仓库 `dep/` 已随附所需闭包，无需单独安装）。
- **[Z-PasMake](https://github.com/PassByYou888/Z-PasMake)** —— `pmmake`：脚本驱动的 Lazarus / FPC `.lpi` 与 Delphi `.dproj` 工程生成与构建驱动，本仓库 `demos/pmmake.pms` 即使用它。
- **[Z-H264](https://github.com/PassByYou888/Z-H264)** —— 纯 Pascal H.264 编解码库，同属 Z 系独立组件仓库。
- **[MiniAudioPortPascal](https://github.com/PassByYou888/MiniAudioPortPascal)** —— 纯 Pascal MiniAudio 音频栈，同属 Z 系独立组件仓库。

---

## 技术体系构成

按项目源码文件归类：

- 协议与消息体系（S18）
- 基础库体系（S01）

---

## 代码量统计

- 代码行（非空、非注释）：150,648 行
- 物理行：190,463 行
- 代码文件：203 个
- 语言构成：Pascal 150,648 行（100.0%）
- 统计口径：代码行为非空且非注释行，不统计二进制、窗体与工程描述文件。

---

## AI 重生成成本假设估算

> 说明：本仓库代码不一定是全部由 AI 生成，很多可能由人工编写；以下仅为“如果本项目全部代码由 AI 从零重新生成”的假设性估算，不代表实际发生费用。价格按 2026 年 12 月 API 标价（1 美元 ≈ 7.1 元人民币）；假设白天工作（不使用 DeepSeek 夜间空闲折扣），按统计学估算，平均每个项目会失败 3 次以上；这里按 3 次失败保守计算（1 次成功 + 3 次失败重试，共 4 次尝试），每轮尝试按源码 token 的输入 5 倍、输出 2 倍计算，不含缓存与 Batch 折扣。
>
> 所有项目都不是凭空造出来的，而是在反反复复的失败、跌倒与重试中不断尝试做出来的，这也是 AI 智能体开发项目的常态。在智能体与 AI 时代普及之前，作者经常推翻自己的设计与架构；每一次推翻都是一次进步，每一次推翻也都是从头再来。大家可以从 ZServer4D，以及从 ZNet 到 ZNetV2 等项目的演进中看到这种蛛丝马迹。

- 源码规模：约 1,788,310 tokens（按 3.34 字符/token 抽样换算）
- 假设 token 消耗：输入约 35,766,200 tokens、输出约 14,306,480 tokens
- DeepSeek（deepseek-v4-pro 白天价）：约 ¥708（$99.74）
- Claude（Claude Sonnet 5.5/5.6）：约 ¥1,524（$215）
- GPT（GPT-6.2 Sol）：约 ¥1,524（$215）

---

## 全部 Demo 界面截图

下面 108 张截图对应全部 54 个 Delphi / Lazarus 演示工程：每个 demo 两张——标准界面（`_screen.jpg`：1101–1107 为 1280×800，1108–1127 为 1180×760）与扩展 1440×900 界面（Delphi 侧文件名带 `_large`，Lazarus 侧带 `_small`）。全部以 JPG（质量 50）保存并直接显示在首页；27 个场景分为三组：协议与引擎演示（1101–1107，7 台）、业务场景演示（1108–1112，5 台）、行业演示台（1113–1127，15 台）。

### Delphi · 协议与引擎演示（1101–1107，7 台）

**`_1101_MqttBrokerDemo` — 内嵌 MQTT Broker：启动监听、添加订阅者、发布消息并实时接收（1280×800 标准界面）**

![delphi _1101_MqttBrokerDemo 1280x800](demos/screenshots/delphi/_1101_MqttBrokerDemo_screen.jpg)

**`_1101_MqttBrokerDemo` — 内嵌 MQTT Broker：启动监听、添加订阅者、发布消息并实时接收（1440×900 扩展界面）**

![delphi _1101_MqttBrokerDemo 1440x900](demos/screenshots/delphi/_1101_MqttBrokerDemo_screen_large.jpg)

**`_1102_MqttClientDemo` — MQTT 客户端功能台：连接 / 断开、订阅、QoS 0/1/2 发布与消息表（1280×800 标准界面）**

![delphi _1102_MqttClientDemo 1280x800](demos/screenshots/delphi/_1102_MqttClientDemo_screen.jpg)

**`_1102_MqttClientDemo` — MQTT 客户端功能台：连接 / 断开、订阅、QoS 0/1/2 发布与消息表（1440×900 扩展界面）**

![delphi _1102_MqttClientDemo 1440x900](demos/screenshots/delphi/_1102_MqttClientDemo_screen_large.jpg)

**`_1103_MqttCodecDemo` — MQTT 编解码工作台：选择报文类型、编辑字段、编码成十六进制并解码回放（1280×800 标准界面）**

![delphi _1103_MqttCodecDemo 1280x800](demos/screenshots/delphi/_1103_MqttCodecDemo_screen.jpg)

**`_1103_MqttCodecDemo` — MQTT 编解码工作台：选择报文类型、编辑字段、编码成十六进制并解码回放（1440×900 扩展界面）**

![delphi _1103_MqttCodecDemo 1440x900](demos/screenshots/delphi/_1103_MqttCodecDemo_screen_large.jpg)

**`_1104_MqttScaleDemo` — 连接规模压测台：批量建连、实时曲线与一键广播扇出（1280×800 标准界面）**

![delphi _1104_MqttScaleDemo 1280x800](demos/screenshots/delphi/_1104_MqttScaleDemo_screen.jpg)

**`_1104_MqttScaleDemo` — 连接规模压测台：批量建连、实时曲线与一键广播扇出（1440×900 扩展界面）**

![delphi _1104_MqttScaleDemo 1440x900](demos/screenshots/delphi/_1104_MqttScaleDemo_screen_large.jpg)

**`_1105_MqttSuiteDemo` — MQTT 全功能套件：双协议版本、QoS 0/1/2、通配符、保留、遗嘱、离线队列与共享订阅（1280×800 标准界面）**

![delphi _1105_MqttSuiteDemo 1280x800](demos/screenshots/delphi/_1105_MqttSuiteDemo_screen.jpg)

**`_1105_MqttSuiteDemo` — MQTT 全功能套件：双协议版本、QoS 0/1/2、通配符、保留、遗嘱、离线队列与共享订阅（1440×900 扩展界面）**

![delphi _1105_MqttSuiteDemo 1440x900](demos/screenshots/delphi/_1105_MqttSuiteDemo_screen_large.jpg)

**`_1106_MqttMatrixDemo` — MQTT 互通矩阵：一个 Broker、九对 3.1 / 3.1.1 / 5.0 客户端的 3×3 收发矩阵（1280×800 标准界面）**

![delphi _1106_MqttMatrixDemo 1280x800](demos/screenshots/delphi/_1106_MqttMatrixDemo_screen.jpg)

**`_1106_MqttMatrixDemo` — MQTT 互通矩阵：一个 Broker、九对 3.1 / 3.1.1 / 5.0 客户端的 3×3 收发矩阵（1440×900 扩展界面）**

![delphi _1106_MqttMatrixDemo 1440x900](demos/screenshots/delphi/_1106_MqttMatrixDemo_screen_large.jpg)

**`_1107_MqttSessionDemo` — 会话与离线队列实验台：持久会话、离线补传、CleanStart 清空会话四步对照（1280×800 标准界面）**

![delphi _1107_MqttSessionDemo 1280x800](demos/screenshots/delphi/_1107_MqttSessionDemo_screen.jpg)

**`_1107_MqttSessionDemo` — 会话与离线队列实验台：持久会话、离线补传、CleanStart 清空会话四步对照（1440×900 扩展界面）**

![delphi _1107_MqttSessionDemo 1440x900](demos/screenshots/delphi/_1107_MqttSessionDemo_screen_large.jpg)

### Delphi · 业务场景演示（1108–1112，5 台）

**`_1108_ColdChainDemo` — 冷链温控：QoS1 断线补传、越限 retain 告警、QoS0 丢包对照（1180×760 标准界面）**

![delphi _1108_ColdChainDemo 1180x760](demos/screenshots/delphi/_1108_ColdChainDemo_screen.jpg)

**`_1108_ColdChainDemo` — 冷链温控：QoS1 断线补传、越限 retain 告警、QoS0 丢包对照（1440×900 扩展界面）**

![delphi _1108_ColdChainDemo 1440x900](demos/screenshots/delphi/_1108_ColdChainDemo_screen_large.jpg)

**`_1109_OtaDemo` — OTA 固件分发：分片下发、组包校验，5.0 与 3.1.1 各跑一遍（1180×760 标准界面）**

![delphi _1109_OtaDemo 1180x760](demos/screenshots/delphi/_1109_OtaDemo_screen.jpg)

**`_1109_OtaDemo` — OTA 固件分发：分片下发、组包校验，5.0 与 3.1.1 各跑一遍（1440×900 扩展界面）**

![delphi _1109_OtaDemo 1440x900](demos/screenshots/delphi/_1109_OtaDemo_screen_large.jpg)

**`_1110_AgvDemo` — 仓储 AGV 调度：通配符路由、遗嘱 offline、QoS2 两投一执行（1180×760 标准界面）**

![delphi _1110_AgvDemo 1180x760](demos/screenshots/delphi/_1110_AgvDemo_screen.jpg)

**`_1110_AgvDemo` — 仓储 AGV 调度：通配符路由、遗嘱 offline、QoS2 两投一执行（1440×900 扩展界面）**

![delphi _1110_AgvDemo 1440x900](demos/screenshots/delphi/_1110_AgvDemo_screen_large.jpg)

**`_1111_ChargeDemo` — 充电桩计费：30 帧电量累计、断线补传 15 帧、retain 电价（1180×760 标准界面）**

![delphi _1111_ChargeDemo 1180x760](demos/screenshots/delphi/_1111_ChargeDemo_screen.jpg)

**`_1111_ChargeDemo` — 充电桩计费：30 帧电量累计、断线补传 15 帧、retain 电价（1440×900 扩展界面）**

![delphi _1111_ChargeDemo 1440x900](demos/screenshots/delphi/_1111_ChargeDemo_screen_large.jpg)

**`_1112_BuildingDemo` — 楼宇多租户能耗：租户主题隔离、$share 共享订阅分摊与 retain 月结（1180×760 标准界面）**

![delphi _1112_BuildingDemo 1180x760](demos/screenshots/delphi/_1112_BuildingDemo_screen.jpg)

**`_1112_BuildingDemo` — 楼宇多租户能耗：租户主题隔离、$share 共享订阅分摊与 retain 月结（1440×900 扩展界面）**

![delphi _1112_BuildingDemo 1440x900](demos/screenshots/delphi/_1112_BuildingDemo_screen_large.jpg)

### Delphi · 行业演示台（1113–1127，15 台）

**`_1113_ElevatorDemo` — 电梯远程监测：QoS0 遥测、QoS2 困人告警、遗嘱与 retain 的 online / offline 状态（1180×760 标准界面）**

![delphi _1113_ElevatorDemo 1180x760](demos/screenshots/delphi/_1113_ElevatorDemo_screen.jpg)

**`_1113_ElevatorDemo` — 电梯远程监测：QoS0 遥测、QoS2 困人告警、遗嘱与 retain 的 online / offline 状态（1440×900 扩展界面）**

![delphi _1113_ElevatorDemo 1440x900](demos/screenshots/delphi/_1113_ElevatorDemo_screen_large.jpg)

**`_1114_WaterDemo` — 供水管网压力：断线期间 QoS1 压力数据入队、重连补传、越限 retain（1180×760 标准界面）**

![delphi _1114_WaterDemo 1180x760](demos/screenshots/delphi/_1114_WaterDemo_screen.jpg)

**`_1114_WaterDemo` — 供水管网压力：断线期间 QoS1 压力数据入队、重连补传、越限 retain（1440×900 扩展界面）**

![delphi _1114_WaterDemo 1440x900](demos/screenshots/delphi/_1114_WaterDemo_screen_large.jpg)

**`_1115_PowerDemo` — 配电房分闸控制：QoS2 指令、QoS1 回执、command id 幂等与超温 retain（1180×760 标准界面）**

![delphi _1115_PowerDemo 1180x760](demos/screenshots/delphi/_1115_PowerDemo_screen.jpg)

**`_1115_PowerDemo` — 配电房分闸控制：QoS2 指令、QoS1 回执、command id 幂等与超温 retain（1440×900 扩展界面）**

![delphi _1115_PowerDemo 1440x900](demos/screenshots/delphi/_1115_PowerDemo_screen_large.jpg)

**`_1116_PumpDemo` — 医院输液泵遥测：QoS1 数据、12 帧离线补传与危急值 retain（1180×760 标准界面）**

![delphi _1116_PumpDemo 1180x760](demos/screenshots/delphi/_1116_PumpDemo_screen.jpg)

**`_1116_PumpDemo` — 医院输液泵遥测：QoS1 数据、12 帧离线补传与危急值 retain（1440×900 扩展界面）**

![delphi _1116_PumpDemo 1440x900](demos/screenshots/delphi/_1116_PumpDemo_screen_large.jpg)

**`_1117_GreenDemo` — 温室阈值监管：$share 共享订阅分摊与普通扇出对照，阈值 retain 与空载荷清除（1180×760 标准界面）**

![delphi _1117_GreenDemo 1180x760](demos/screenshots/delphi/_1117_GreenDemo_screen.jpg)

**`_1117_GreenDemo` — 温室阈值监管：$share 共享订阅分摊与普通扇出对照，阈值 retain 与空载荷清除（1440×900 扩展界面）**

![delphi _1117_GreenDemo 1440x900](demos/screenshots/delphi/_1117_GreenDemo_screen_large.jpg)

**`_1118_FleetDemo` — 车队 GPS 追踪：QoS0 位置不排队（60 条丢弃）与 QoS1 车门事件补传、最新位置 retain（1180×760 标准界面）**

![delphi _1118_FleetDemo 1180x760](demos/screenshots/delphi/_1118_FleetDemo_screen.jpg)

**`_1118_FleetDemo` — 车队 GPS 追踪：QoS0 位置不排队（60 条丢弃）与 QoS1 车门事件补传、最新位置 retain（1440×900 扩展界面）**

![delphi _1118_FleetDemo 1440x900](demos/screenshots/delphi/_1118_FleetDemo_screen_large.jpg)

**`_1119_TankDemo` — 储罐泄漏监管：QoS2 告警、AbortConnection 触发遗嘱与 retain 覆盖（1180×760 标准界面）**

![delphi _1119_TankDemo 1180x760](demos/screenshots/delphi/_1119_TankDemo_screen.jpg)

**`_1119_TankDemo` — 储罐泄漏监管：QoS2 告警、AbortConnection 触发遗嘱与 retain 覆盖（1440×900 扩展界面）**

![delphi _1119_TankDemo 1440x900](demos/screenshots/delphi/_1119_TankDemo_screen_large.jpg)

**`_1120_SmokeDemo` — 烟感主机：60 帧心跳、主机重启后 2 条火警补传、retain 告警与空载荷清除（1180×760 标准界面）**

![delphi _1120_SmokeDemo 1180x760](demos/screenshots/delphi/_1120_SmokeDemo_screen.jpg)

**`_1120_SmokeDemo` — 烟感主机：60 帧心跳、主机重启后 2 条火警补传、retain 告警与空载荷清除（1440×900 扩展界面）**

![delphi _1120_SmokeDemo 1440x900](demos/screenshots/delphi/_1120_SmokeDemo_screen_large.jpg)

**`_1121_OeeDemo` — 产线 OEE 请求 / 响应：回复主题与关联 id 配对、3 并发配对、重复响应忽略（1180×760 标准界面）**

![delphi _1121_OeeDemo 1180x760](demos/screenshots/delphi/_1121_OeeDemo_screen.jpg)

**`_1121_OeeDemo` — 产线 OEE 请求 / 响应：回复主题与关联 id 配对、3 并发配对、重复响应忽略（1440×900 扩展界面）**

![delphi _1121_OeeDemo 1440x900](demos/screenshots/delphi/_1121_OeeDemo_screen_large.jpg)

**`_1122_LampDemo` — 智慧路灯：整街组主题与单灯主题、10 盏状态 retain、整组关闭（1180×760 标准界面）**

![delphi _1122_LampDemo 1180x760](demos/screenshots/delphi/_1122_LampDemo_screen.jpg)

**`_1122_LampDemo` — 智慧路灯：整街组主题与单灯主题、10 盏状态 retain、整组关闭（1440×900 扩展界面）**

![delphi _1122_LampDemo 1440x900](demos/screenshots/delphi/_1122_LampDemo_screen_large.jpg)

**`_1123_AirDemo` — 空气质量面板：3.1.1 老站点与 5.0 新面板混装、中文主题双向、retain、20 帧零丢失（1180×760 标准界面）**

![delphi _1123_AirDemo 1180x760](demos/screenshots/delphi/_1123_AirDemo_screen.jpg)

**`_1123_AirDemo` — 空气质量面板：3.1.1 老站点与 5.0 新面板混装、中文主题双向、retain、20 帧零丢失（1440×900 扩展界面）**

![delphi _1123_AirDemo 1440x900](demos/screenshots/delphi/_1123_AirDemo_screen_large.jpg)

**`_1124_ParkingDemo` — 停车计费：$share 15/15 分摊、双服务都参与、event id 幂等与出场记录 retain（1180×760 标准界面）**

![delphi _1124_ParkingDemo 1180x760](demos/screenshots/delphi/_1124_ParkingDemo_screen.jpg)

**`_1124_ParkingDemo` — 停车计费：$share 15/15 分摊、双服务都参与、event id 幂等与出场记录 retain（1440×900 扩展界面）**

![delphi _1124_ParkingDemo 1440x900](demos/screenshots/delphi/_1124_ParkingDemo_screen_large.jpg)

**`_1125_BoilerDemo` — 工业锅炉压力安全：QoS2 超压记录、遗嘱 offline、恢复后补传 3 条与 online（1180×760 标准界面）**

![delphi _1125_BoilerDemo 1180x760](demos/screenshots/delphi/_1125_BoilerDemo_screen.jpg)

**`_1125_BoilerDemo` — 工业锅炉压力安全：QoS2 超压记录、遗嘱 offline、恢复后补传 3 条与 online（1440×900 扩展界面）**

![delphi _1125_BoilerDemo 1440x900](demos/screenshots/delphi/_1125_BoilerDemo_screen_large.jpg)

**`_1126_SolarDemo` — 光伏逆变器曲线：8 片 × 500 字节组包校验、断网补传、乱序重组与功率 retain（1180×760 标准界面）**

![delphi _1126_SolarDemo 1180x760](demos/screenshots/delphi/_1126_SolarDemo_screen.jpg)

**`_1126_SolarDemo` — 光伏逆变器曲线：8 片 × 500 字节组包校验、断网补传、乱序重组与功率 retain（1440×900 扩展界面）**

![delphi _1126_SolarDemo 1440x900](demos/screenshots/delphi/_1126_SolarDemo_screen_large.jpg)

**`_1127_AccessDemo` — 访客门禁：OnAuthenticate 放行 / 拒绝、空 ClientID 分配与欢迎配置 retain（1180×760 标准界面）**

![delphi _1127_AccessDemo 1180x760](demos/screenshots/delphi/_1127_AccessDemo_screen.jpg)

**`_1127_AccessDemo` — 访客门禁：OnAuthenticate 放行 / 拒绝、空 ClientID 分配与欢迎配置 retain（1440×900 扩展界面）**

![delphi _1127_AccessDemo 1440x900](demos/screenshots/delphi/_1127_AccessDemo_screen_large.jpg)

### Lazarus · 协议与引擎演示（1101–1107，7 台）

**`_1101_MqttBrokerDemo` — 内嵌 MQTT Broker：启动监听、添加订阅者、发布消息并实时接收（1280×800 标准界面）**

![lazarus _1101_MqttBrokerDemo 1280x800](demos/screenshots/lazarus/_1101_MqttBrokerDemo_screen.jpg)

**`_1101_MqttBrokerDemo` — 内嵌 MQTT Broker：启动监听、添加订阅者、发布消息并实时接收（1440×900 扩展界面）**

![lazarus _1101_MqttBrokerDemo 1440x900](demos/screenshots/lazarus/_1101_MqttBrokerDemo_screen_small.jpg)

**`_1102_MqttClientDemo` — MQTT 客户端功能台：连接 / 断开、订阅、QoS 0/1/2 发布与消息表（1280×800 标准界面）**

![lazarus _1102_MqttClientDemo 1280x800](demos/screenshots/lazarus/_1102_MqttClientDemo_screen.jpg)

**`_1102_MqttClientDemo` — MQTT 客户端功能台：连接 / 断开、订阅、QoS 0/1/2 发布与消息表（1440×900 扩展界面）**

![lazarus _1102_MqttClientDemo 1440x900](demos/screenshots/lazarus/_1102_MqttClientDemo_screen_small.jpg)

**`_1103_MqttCodecDemo` — MQTT 编解码工作台：选择报文类型、编辑字段、编码成十六进制并解码回放（1280×800 标准界面）**

![lazarus _1103_MqttCodecDemo 1280x800](demos/screenshots/lazarus/_1103_MqttCodecDemo_screen.jpg)

**`_1103_MqttCodecDemo` — MQTT 编解码工作台：选择报文类型、编辑字段、编码成十六进制并解码回放（1440×900 扩展界面）**

![lazarus _1103_MqttCodecDemo 1440x900](demos/screenshots/lazarus/_1103_MqttCodecDemo_screen_small.jpg)

**`_1104_MqttScaleDemo` — 连接规模压测台：批量建连、实时曲线与一键广播扇出（1280×800 标准界面）**

![lazarus _1104_MqttScaleDemo 1280x800](demos/screenshots/lazarus/_1104_MqttScaleDemo_screen.jpg)

**`_1104_MqttScaleDemo` — 连接规模压测台：批量建连、实时曲线与一键广播扇出（1440×900 扩展界面）**

![lazarus _1104_MqttScaleDemo 1440x900](demos/screenshots/lazarus/_1104_MqttScaleDemo_screen_small.jpg)

**`_1105_MqttSuiteDemo` — MQTT 全功能套件：双协议版本、QoS 0/1/2、通配符、保留、遗嘱、离线队列与共享订阅（1280×800 标准界面）**

![lazarus _1105_MqttSuiteDemo 1280x800](demos/screenshots/lazarus/_1105_MqttSuiteDemo_screen.jpg)

**`_1105_MqttSuiteDemo` — MQTT 全功能套件：双协议版本、QoS 0/1/2、通配符、保留、遗嘱、离线队列与共享订阅（1440×900 扩展界面）**

![lazarus _1105_MqttSuiteDemo 1440x900](demos/screenshots/lazarus/_1105_MqttSuiteDemo_screen_small.jpg)

**`_1106_MqttMatrixDemo` — MQTT 互通矩阵：一个 Broker、九对 3.1 / 3.1.1 / 5.0 客户端的 3×3 收发矩阵（1280×800 标准界面）**

![lazarus _1106_MqttMatrixDemo 1280x800](demos/screenshots/lazarus/_1106_MqttMatrixDemo_screen.jpg)

**`_1106_MqttMatrixDemo` — MQTT 互通矩阵：一个 Broker、九对 3.1 / 3.1.1 / 5.0 客户端的 3×3 收发矩阵（1440×900 扩展界面）**

![lazarus _1106_MqttMatrixDemo 1440x900](demos/screenshots/lazarus/_1106_MqttMatrixDemo_screen_small.jpg)

**`_1107_MqttSessionDemo` — 会话与离线队列实验台：持久会话、离线补传、CleanStart 清空会话四步对照（1280×800 标准界面）**

![lazarus _1107_MqttSessionDemo 1280x800](demos/screenshots/lazarus/_1107_MqttSessionDemo_screen.jpg)

**`_1107_MqttSessionDemo` — 会话与离线队列实验台：持久会话、离线补传、CleanStart 清空会话四步对照（1440×900 扩展界面）**

![lazarus _1107_MqttSessionDemo 1440x900](demos/screenshots/lazarus/_1107_MqttSessionDemo_screen_small.jpg)

### Lazarus · 业务场景演示（1108–1112，5 台）

**`_1108_ColdChainDemo` — 冷链温控：QoS1 断线补传、越限 retain 告警、QoS0 丢包对照（1180×760 标准界面）**

![lazarus _1108_ColdChainDemo 1180x760](demos/screenshots/lazarus/_1108_ColdChainDemo_screen.jpg)

**`_1108_ColdChainDemo` — 冷链温控：QoS1 断线补传、越限 retain 告警、QoS0 丢包对照（1440×900 扩展界面）**

![lazarus _1108_ColdChainDemo 1440x900](demos/screenshots/lazarus/_1108_ColdChainDemo_screen_small.jpg)

**`_1109_OtaDemo` — OTA 固件分发：分片下发、组包校验，5.0 与 3.1.1 各跑一遍（1180×760 标准界面）**

![lazarus _1109_OtaDemo 1180x760](demos/screenshots/lazarus/_1109_OtaDemo_screen.jpg)

**`_1109_OtaDemo` — OTA 固件分发：分片下发、组包校验，5.0 与 3.1.1 各跑一遍（1440×900 扩展界面）**

![lazarus _1109_OtaDemo 1440x900](demos/screenshots/lazarus/_1109_OtaDemo_screen_small.jpg)

**`_1110_AgvDemo` — 仓储 AGV 调度：通配符路由、遗嘱 offline、QoS2 两投一执行（1180×760 标准界面）**

![lazarus _1110_AgvDemo 1180x760](demos/screenshots/lazarus/_1110_AgvDemo_screen.jpg)

**`_1110_AgvDemo` — 仓储 AGV 调度：通配符路由、遗嘱 offline、QoS2 两投一执行（1440×900 扩展界面）**

![lazarus _1110_AgvDemo 1440x900](demos/screenshots/lazarus/_1110_AgvDemo_screen_small.jpg)

**`_1111_ChargeDemo` — 充电桩计费：30 帧电量累计、断线补传 15 帧、retain 电价（1180×760 标准界面）**

![lazarus _1111_ChargeDemo 1180x760](demos/screenshots/lazarus/_1111_ChargeDemo_screen.jpg)

**`_1111_ChargeDemo` — 充电桩计费：30 帧电量累计、断线补传 15 帧、retain 电价（1440×900 扩展界面）**

![lazarus _1111_ChargeDemo 1440x900](demos/screenshots/lazarus/_1111_ChargeDemo_screen_small.jpg)

**`_1112_BuildingDemo` — 楼宇多租户能耗：租户主题隔离、$share 共享订阅分摊与 retain 月结（1180×760 标准界面）**

![lazarus _1112_BuildingDemo 1180x760](demos/screenshots/lazarus/_1112_BuildingDemo_screen.jpg)

**`_1112_BuildingDemo` — 楼宇多租户能耗：租户主题隔离、$share 共享订阅分摊与 retain 月结（1440×900 扩展界面）**

![lazarus _1112_BuildingDemo 1440x900](demos/screenshots/lazarus/_1112_BuildingDemo_screen_small.jpg)

### Lazarus · 行业演示台（1113–1127，15 台）

**`_1113_ElevatorDemo` — 电梯远程监测：QoS0 遥测、QoS2 困人告警、遗嘱与 retain 的 online / offline 状态（1180×760 标准界面）**

![lazarus _1113_ElevatorDemo 1180x760](demos/screenshots/lazarus/_1113_ElevatorDemo_screen.jpg)

**`_1113_ElevatorDemo` — 电梯远程监测：QoS0 遥测、QoS2 困人告警、遗嘱与 retain 的 online / offline 状态（1440×900 扩展界面）**

![lazarus _1113_ElevatorDemo 1440x900](demos/screenshots/lazarus/_1113_ElevatorDemo_screen_small.jpg)

**`_1114_WaterDemo` — 供水管网压力：断线期间 QoS1 压力数据入队、重连补传、越限 retain（1180×760 标准界面）**

![lazarus _1114_WaterDemo 1180x760](demos/screenshots/lazarus/_1114_WaterDemo_screen.jpg)

**`_1114_WaterDemo` — 供水管网压力：断线期间 QoS1 压力数据入队、重连补传、越限 retain（1440×900 扩展界面）**

![lazarus _1114_WaterDemo 1440x900](demos/screenshots/lazarus/_1114_WaterDemo_screen_small.jpg)

**`_1115_PowerDemo` — 配电房分闸控制：QoS2 指令、QoS1 回执、command id 幂等与超温 retain（1180×760 标准界面）**

![lazarus _1115_PowerDemo 1180x760](demos/screenshots/lazarus/_1115_PowerDemo_screen.jpg)

**`_1115_PowerDemo` — 配电房分闸控制：QoS2 指令、QoS1 回执、command id 幂等与超温 retain（1440×900 扩展界面）**

![lazarus _1115_PowerDemo 1440x900](demos/screenshots/lazarus/_1115_PowerDemo_screen_small.jpg)

**`_1116_PumpDemo` — 医院输液泵遥测：QoS1 数据、12 帧离线补传与危急值 retain（1180×760 标准界面）**

![lazarus _1116_PumpDemo 1180x760](demos/screenshots/lazarus/_1116_PumpDemo_screen.jpg)

**`_1116_PumpDemo` — 医院输液泵遥测：QoS1 数据、12 帧离线补传与危急值 retain（1440×900 扩展界面）**

![lazarus _1116_PumpDemo 1440x900](demos/screenshots/lazarus/_1116_PumpDemo_screen_small.jpg)

**`_1117_GreenDemo` — 温室阈值监管：$share 共享订阅分摊与普通扇出对照，阈值 retain 与空载荷清除（1180×760 标准界面）**

![lazarus _1117_GreenDemo 1180x760](demos/screenshots/lazarus/_1117_GreenDemo_screen.jpg)

**`_1117_GreenDemo` — 温室阈值监管：$share 共享订阅分摊与普通扇出对照，阈值 retain 与空载荷清除（1440×900 扩展界面）**

![lazarus _1117_GreenDemo 1440x900](demos/screenshots/lazarus/_1117_GreenDemo_screen_small.jpg)

**`_1118_FleetDemo` — 车队 GPS 追踪：QoS0 位置不排队（60 条丢弃）与 QoS1 车门事件补传、最新位置 retain（1180×760 标准界面）**

![lazarus _1118_FleetDemo 1180x760](demos/screenshots/lazarus/_1118_FleetDemo_screen.jpg)

**`_1118_FleetDemo` — 车队 GPS 追踪：QoS0 位置不排队（60 条丢弃）与 QoS1 车门事件补传、最新位置 retain（1440×900 扩展界面）**

![lazarus _1118_FleetDemo 1440x900](demos/screenshots/lazarus/_1118_FleetDemo_screen_small.jpg)

**`_1119_TankDemo` — 储罐泄漏监管：QoS2 告警、AbortConnection 触发遗嘱与 retain 覆盖（1180×760 标准界面）**

![lazarus _1119_TankDemo 1180x760](demos/screenshots/lazarus/_1119_TankDemo_screen.jpg)

**`_1119_TankDemo` — 储罐泄漏监管：QoS2 告警、AbortConnection 触发遗嘱与 retain 覆盖（1440×900 扩展界面）**

![lazarus _1119_TankDemo 1440x900](demos/screenshots/lazarus/_1119_TankDemo_screen_small.jpg)

**`_1120_SmokeDemo` — 烟感主机：60 帧心跳、主机重启后 2 条火警补传、retain 告警与空载荷清除（1180×760 标准界面）**

![lazarus _1120_SmokeDemo 1180x760](demos/screenshots/lazarus/_1120_SmokeDemo_screen.jpg)

**`_1120_SmokeDemo` — 烟感主机：60 帧心跳、主机重启后 2 条火警补传、retain 告警与空载荷清除（1440×900 扩展界面）**

![lazarus _1120_SmokeDemo 1440x900](demos/screenshots/lazarus/_1120_SmokeDemo_screen_small.jpg)

**`_1121_OeeDemo` — 产线 OEE 请求 / 响应：回复主题与关联 id 配对、3 并发配对、重复响应忽略（1180×760 标准界面）**

![lazarus _1121_OeeDemo 1180x760](demos/screenshots/lazarus/_1121_OeeDemo_screen.jpg)

**`_1121_OeeDemo` — 产线 OEE 请求 / 响应：回复主题与关联 id 配对、3 并发配对、重复响应忽略（1440×900 扩展界面）**

![lazarus _1121_OeeDemo 1440x900](demos/screenshots/lazarus/_1121_OeeDemo_screen_small.jpg)

**`_1122_LampDemo` — 智慧路灯：整街组主题与单灯主题、10 盏状态 retain、整组关闭（1180×760 标准界面）**

![lazarus _1122_LampDemo 1180x760](demos/screenshots/lazarus/_1122_LampDemo_screen.jpg)

**`_1122_LampDemo` — 智慧路灯：整街组主题与单灯主题、10 盏状态 retain、整组关闭（1440×900 扩展界面）**

![lazarus _1122_LampDemo 1440x900](demos/screenshots/lazarus/_1122_LampDemo_screen_small.jpg)

**`_1123_AirDemo` — 空气质量面板：3.1.1 老站点与 5.0 新面板混装、中文主题双向、retain、20 帧零丢失（1180×760 标准界面）**

![lazarus _1123_AirDemo 1180x760](demos/screenshots/lazarus/_1123_AirDemo_screen.jpg)

**`_1123_AirDemo` — 空气质量面板：3.1.1 老站点与 5.0 新面板混装、中文主题双向、retain、20 帧零丢失（1440×900 扩展界面）**

![lazarus _1123_AirDemo 1440x900](demos/screenshots/lazarus/_1123_AirDemo_screen_small.jpg)

**`_1124_ParkingDemo` — 停车计费：$share 15/15 分摊、双服务都参与、event id 幂等与出场记录 retain（1180×760 标准界面）**

![lazarus _1124_ParkingDemo 1180x760](demos/screenshots/lazarus/_1124_ParkingDemo_screen.jpg)

**`_1124_ParkingDemo` — 停车计费：$share 15/15 分摊、双服务都参与、event id 幂等与出场记录 retain（1440×900 扩展界面）**

![lazarus _1124_ParkingDemo 1440x900](demos/screenshots/lazarus/_1124_ParkingDemo_screen_small.jpg)

**`_1125_BoilerDemo` — 工业锅炉压力安全：QoS2 超压记录、遗嘱 offline、恢复后补传 3 条与 online（1180×760 标准界面）**

![lazarus _1125_BoilerDemo 1180x760](demos/screenshots/lazarus/_1125_BoilerDemo_screen.jpg)

**`_1125_BoilerDemo` — 工业锅炉压力安全：QoS2 超压记录、遗嘱 offline、恢复后补传 3 条与 online（1440×900 扩展界面）**

![lazarus _1125_BoilerDemo 1440x900](demos/screenshots/lazarus/_1125_BoilerDemo_screen_small.jpg)

**`_1126_SolarDemo` — 光伏逆变器曲线：8 片 × 500 字节组包校验、断网补传、乱序重组与功率 retain（1180×760 标准界面）**

![lazarus _1126_SolarDemo 1180x760](demos/screenshots/lazarus/_1126_SolarDemo_screen.jpg)

**`_1126_SolarDemo` — 光伏逆变器曲线：8 片 × 500 字节组包校验、断网补传、乱序重组与功率 retain（1440×900 扩展界面）**

![lazarus _1126_SolarDemo 1440x900](demos/screenshots/lazarus/_1126_SolarDemo_screen_small.jpg)

**`_1127_AccessDemo` — 访客门禁：OnAuthenticate 放行 / 拒绝、空 ClientID 分配与欢迎配置 retain（1180×760 标准界面）**

![lazarus _1127_AccessDemo 1180x760](demos/screenshots/lazarus/_1127_AccessDemo_screen.jpg)

**`_1127_AccessDemo` — 访客门禁：OnAuthenticate 放行 / 拒绝、空 ClientID 分配与欢迎配置 retain（1440×900 扩展界面）**

![lazarus _1127_AccessDemo 1440x900](demos/screenshots/lazarus/_1127_AccessDemo_screen_small.jpg)

---

## 授权与法律风险自评清单

> 本清单为工程自评，不构成法律意见，也不构成权利无瑕疵担保；使用或分发前请阅读根 `LICENSE`、`THIRD_PARTY_NOTICES.md` 与 `LICENSES/`。

- **根许可**：MIT（见根目录 `LICENSE`）；第三方组件（如有）保留其原许可。
- **源码再分发**：保留根 `LICENSE`、版权声明、源文件头归属与第三方许可提示；修改第三方文件须保留原声明并注明修改。
- **二进制与模型分发**：随包附带本仓库的许可与第三方声明；若 Release 附件包含第三方库/模型，按上游要求附带其许可全文与归属。
- **商业/闭源分发**：可保留版权与许可声明后使用原创部分；如包含 GPL/LGPL/专有第三方文件，须先逐项核对其义务并替换或取得授权。
- **专利与标准**：如涉及编解码、算法、模型或行业标准，仓库许可不授予专利许可，商业分发前自行做 FTO/专利评估。
- **无担保**：软件按“现状”提供，不附带适销性、特定用途适用性或不侵权担保，使用风险自担。
- **结论**：如不能接受上述任一残余风险，请先替换相关组件、取得授权或停止使用/分发。

## 关于作者

**老张（GitHub：PassByYou888）**

Z 系基础库与工具链的作者。做这个项目是为了给 Pascal 社区补上一套不依赖外部 DLL、Delphi 与 FPC 都能编译、真正扛得住 10 万级连接、而且多版本协议客户端能混在一个 Broker 上互通的纯 Pascal MQTT 客户端与 Broker。

欢迎提 Issue、PR 或直接拿去集成。采用前请务必自行编译并验证你的实际场景。

**2026**，按个人需要持续维护；不承诺产品级 SLA。
