# 演示工程（Demos）

> 中文版：[README.md](README.md) | English version: [README_en.md](README_en.md) | 仓库总览：[../README.md](../README.md) | 文档索引：[../docs/README.md](../docs/README.md) | LLM 索引：[../llms.txt](../llms.txt)

本目录是 Z-MQTT 的 54 个图形界面演示工程：**27 个场景 × Delphi（VCL）与 Lazarus（LCL）两套实现**。每个场景在 `delphi/` 与 `lazarus/` 下各有一个同名子目录，界面、步骤和用途一一对应；公共演示框架分别为 `delphi/kit/MqttDemoKit.pas` 与 `lazarus/Common/`。所有 `.dproj` / `.lpi` 工程文件均由同目录下的 `pmmake.pms` 生成，不含手工修改。

**所有 108 张界面截图都直接显示在仓库首页**：[`../README.md`](../README.md#全部-demo-界面截图)（中文）与 [`../README_en.md`](../README_en.md#all-demo-screenshots)（英文）的“全部 Demo 界面截图 / All demo screenshots”一节，每个 demo 两张（标准 1101–1107 为 1280×800、1108–1127 为 1180×760，扩展 1440×900）。本文件只做场景导航，不重复嵌图。

## 目录结构

目录和文件按路径平铺列出：

- `demos/pmmake.pms` — 工程生成与批量构建脚本（基于 Z-PasMake 的 pmmake）。
- `demos/README.md` / `demos/README_en.md` — 本说明（中英）。
- `demos/screenshots/delphi/` — 54 张 JPG：27 个 demo 的 `_screen.jpg`（1280×800 或 1180×760）与 `_screen_large.jpg`（1440×900）。
- `demos/screenshots/lazarus/` — 54 张 JPG：27 个 demo 的 `_screen.jpg`（1280×800 或 1180×760）与 `_screen_small.jpg`（1440×900）。
- `demos/delphi/kit/MqttDemoKit.pas` — 公共演示框架（Delphi / VCL）。
- `demos/delphi/_1101_ ... _1127_/` — 每个场景一个目录：`.dpr`、`.dproj`、`.res`、`Form.pas`、`Form.dfm`。
- `demos/lazarus/Common/` — 公共演示框架（Lazarus / LCL，2 个文件）。
- `demos/lazarus/_1101_ ... _1127_/` — 每个场景一个目录：`.lpr`、`.lpi`、`Form.pas`、`Form.lfm`。

## 场景一览（27 个场景，Delphi / Lazarus 各一套，共 54 个工程）

### 协议与引擎演示（7 台）

- `_1101_MqttBrokerDemo` — 内嵌 MQTT Broker：启动监听、添加订阅者、发布并实时接收
- `_1102_MqttClientDemo` — MQTT 客户端功能台：连接 / 断开、订阅、QoS 0/1/2 发布与消息表
- `_1103_MqttCodecDemo` — MQTT 编解码工作台：选择报文类型、编辑字段、编码成十六进制并解码回放
- `_1104_MqttScaleDemo` — 连接规模压测台：批量建连、实时曲线与一键广播扇出
- `_1105_MqttSuiteDemo` — MQTT 全功能套件：双协议版本、QoS 0/1/2、通配符、保留、遗嘱、离线队列与共享订阅
- `_1106_MqttMatrixDemo` — MQTT 互通矩阵：一个 Broker、九对 3.1 / 3.1.1 / 5.0 客户端的 3×3 收发矩阵
- `_1107_MqttSessionDemo` — 会话与离线队列实验台：持久会话、离线补传、CleanStart 清空会话四步对照

### 业务场景演示（5 台）

- `_1108_ColdChainDemo` — 冷链温控：QoS1 断线补传、越限 retain 告警、QoS0 丢包对照
- `_1109_OtaDemo` — OTA 固件分发：分片下发、组包校验，5.0 与 3.1.1 各跑一遍
- `_1110_AgvDemo` — 仓储 AGV 调度：通配符路由、遗嘱 offline、QoS2 两投一执行
- `_1111_ChargeDemo` — 充电桩计费：30 帧电量累计、断线补传 15 帧、retain 电价
- `_1112_BuildingDemo` — 楼宇多租户能耗：租户主题隔离、$share 共享订阅分摊与 retain 月结

### 行业演示台（15 台）

- `_1113_ElevatorDemo` — 电梯远程监测：QoS0 遥测、QoS2 困人告警、遗嘱与 retain 的 online / offline 状态
- `_1114_WaterDemo` — 供水管网压力：断线期间 QoS1 压力数据入队、重连补传、越限 retain
- `_1115_PowerDemo` — 配电房分闸控制：QoS2 指令、QoS1 回执、command id 幂等与超温 retain
- `_1116_PumpDemo` — 医院输液泵遥测：QoS1 数据、12 帧离线补传与危急值 retain
- `_1117_GreenDemo` — 温室阈值监管：$share 共享订阅分摊与普通扇出对照，阈值 retain 与空载荷清除
- `_1118_FleetDemo` — 车队 GPS 追踪：QoS0 位置不排队（60 条丢弃）与 QoS1 车门事件补传、最新位置 retain
- `_1119_TankDemo` — 储罐泄漏监管：QoS2 告警、AbortConnection 触发遗嘱与 retain 覆盖
- `_1120_SmokeDemo` — 烟感主机：60 帧心跳、主机重启后 2 条火警补传、retain 告警与空载荷清除
- `_1121_OeeDemo` — 产线 OEE 请求 / 响应：回复主题与关联 id 配对、3 并发配对、重复响应忽略
- `_1122_LampDemo` — 智慧路灯：整街组主题与单灯主题、10 盏状态 retain、整组关闭
- `_1123_AirDemo` — 空气质量面板：3.1.1 老站点与 5.0 新面板混装、中文主题双向、retain、20 帧零丢失
- `_1124_ParkingDemo` — 停车计费：$share 15/15 分摊、双服务都参与、event id 幂等与出场记录 retain
- `_1125_BoilerDemo` — 工业锅炉压力安全：QoS2 超压记录、遗嘱 offline、恢复后补传 3 条与 online
- `_1126_SolarDemo` — 光伏逆变器曲线：8 片 × 500 字节组包校验、断网补传、乱序重组与功率 retain
- `_1127_AccessDemo` — 访客门禁：OnAuthenticate 放行 / 拒绝、空 ClientID 分配与欢迎配置 retain

## 构建演示工程

所有工程文件由 `pmmake.pms` 生成：Delphi 侧 `dproj` 不写入单元搜索路径（`emitpaths = off`），Lazarus 侧 `lpi` 写入相对 `src/`、`dep/`、`lazarus/Common` 的 `OtherUnitFiles`。生成与批量构建命令：

```bat
:: 仅重新生成 27 个 .dproj + 27 个 .lpi（不编译）
pmmake demos\pmmake.pms

:: 生成并构建全部 54 个 demo（Release，仅编译不运行）
set DCC_UnitSearchPath=<仓库>\src;<仓库>\dep;<仓库>\demos\delphi\kit
pmmake demos\pmmake.pms --build --mode=Release
```

- **Delphi**：编译前把仓库 `src`、`dep` 与 `demos\delphi\kit` 加入 Delphi 全局 Library 路径，或在命令行设置上面的 `DCC_UnitSearchPath`（`emitpaths = off` 时 `dproj` 不自带路径，否则会出现 F2613 找不到单元）。构建产物在 `demos\bin\delphi\`，中间文件在 `demos\build\delphi\`。
- **Lazarus**：`.lpi` 自带相对 `OtherUnitFiles`，用 Lazarus IDE 打开或 `pmmake demos\pmmake.pms --build --mode=Release --target=lpi` 即可；`pmmake` 默认扫描平台为 `win64`。构建产物在 `demos\bin\lazarus\`，中间文件在 `demos\build\lazarus\`。
- `demos/bin`、`demos/build`、`demos/Temp` 与编译器中间产物已被 `.gitignore` 忽略，不入库。
- 路径不通时请用 `pmmake --help` 与本仓库 `demos/pmmake.pms` 内的 `platforms` 设置调整。

## 验证记录（2026-12-20，Windows x64）

- 工程生成：`pmmake demos\pmmake.pms` 生成 27 个 `.dproj` + 27 个 `.lpi`，0 失败。
- 基线编译：**54/54 通过** —— Lazarus 侧 27/27（FPC 3.2.2 / Lazarus 4.8，`--target=lpi --mode=Release`）；Delphi 侧 27/27（Delphi 13 / Studio 37.0 Win64，`--target=dproj --mode=Release`，带 `DCC_UnitSearchPath`）。
- 本轮按既定口径**只做编译测试、不做运行测试**；各 demo 的业务断言与自测结论属于母体工程记录，见 [`../docs/kb/13_测试与验收.md`](../docs/kb/13_测试与验收.md) 与 [`../docs/kb/15_行业演示台与实测发现.md`](../docs/kb/15_行业演示台与实测发现.md)。

## 相关入口

- 仓库总览（含 108 张截图）：[`../README.md`](../README.md)
- 文档索引：[`../docs/README.md`](../docs/README.md)
- 面向大语言模型的索引：[`../llms.txt`](../llms.txt)
- 工具依赖：`pmmake`（Z-PasMake，见 [Z-PasMake](https://github.com/PassByYou888/Z-PasMake)）；库本体与 `src/`、`dep/` 见仓库根目录。