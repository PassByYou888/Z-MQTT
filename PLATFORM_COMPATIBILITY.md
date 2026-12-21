# Z-MQTT 平台、编译器与兼容性统一规范

> 适用项目：`Z-MQTT`（GitHub：`PassByYou888/Z-MQTT`）
> 规范版本：Z 系 GitHub 开源项目《平台与编译器兼容性统一规范》v1.0（2026-12-21）
> 整理基线：`main` 分支提交 `bc0ced2`（整理前 HEAD）；证据来自仓库 README、`docs/`、`THIRD_PARTY_NOTICES.md` 与本次文件扫描。

## 1. 规范摘要

- 项目定位：Object Pascal MQTT 3.1 / 3.1.1 / 5.0 客户端与 Broker 同库实现
- 实现语言：Object Pascal（Delphi 与 FPC Delphi 模式）
- 已验证平台与编译器：见第 3 节（只列仓库有记录者）。
- 源码设计或可移植目标：2 条，见第 4 节。
- 明确不支持或未实测：2 条，见第 4 节。
- 统一结论：十组编译器×目标自检 43/43；Windows/Debian/FreeBSD 10 万连接实测；Android 真机、iOS、ARMv7 10 万、macOS 10 万未验证。

## 2. 兼容性分级图例

- L1 运行级验证：已在目标 OS/CPU 上编译并实际运行测试、演示或自测通过。
- L2 编译级验证：已在目标 OS/CPU 上编译链接通过，但未运行或仅少量运行。
- L3 源码可用、未记录实测：源码或构建脚本面向该目标，但仓库内没有可核实的构建/运行记录；对外不宣称已支持。
- L4 明确不支持/不适用：编译期拒绝、文档明确不支持或不在项目职责范围。

## 3. 已验证环境

- 库级自检 43 项，十组“编译器 × 目标”全部 43/43 通过：Delphi 37 Win64 / Win32；FPC 3.2.2 Win64 / Win32、Linux x86_64（Debian 13.5）、FreeBSD 15.1、macOS 10.13.6、Debian aarch64、Loongnix loongarch64。
- 10 万连接实测：Windows 11（IOCP，16 workers，100,000/100,000）、Debian 13.5（epoll）、FreeBSD 15.1（kqueue，8 workers，100,000/100,000）；Windows 与 Linux 各 2,000,000 条扇出投递 `dropped=0`；10 万空闲连接 30 分钟长稳 `disconnects=0`。
- 界面 demo：本仓库 54/54 基线编译通过（Lazarus 27/27，FPC 3.2.2 / Lazarus 4.8；Delphi 27/27，Delphi 13 / Studio 37.0 Win64，Release）；本轮只做编译测试，不做运行测试。
- 协议互通：1106 互通矩阵（同一 Broker × 九对 3.1 / 3.1.1 / 5.0 客户端）与 1123 混装现场 demo 有实测（限本库客户端之间的组合）。

## 4. 源码设计目标、未验证平台与不支持项

源码设计或可移植目标：

- 四套原生网络后端按平台自动选择：Windows IOCP、Linux/Android epoll、FreeBSD/macOS kqueue、其余回退 poll。
- 源码按 Delphi/FPC 双编译器维护；Android 模拟器功能跑过（`.so` 可产出），但 Android 真机与 iOS 未验证。

未验证或明确不支持：

- iOS 打包运行、Android 真机、Linux ARMv7 的 10 万连接、macOS 10 万连接：未验证。
- 与第三方服务器（EMQX、Mosquitto 等）的互操作未做实测；只验证本库客户端/Broker 之间。

## 5. 编译器、语言模式与构建链

- Delphi 37（Win64/Win32）与 FPC 3.2.2 / 3.2.3（Win64/Win32、Linux x86_64、FreeBSD、macOS、aarch64、loongarch64）；核心只依赖 RTL + `Z.Core`。
- Delphi 工程搜索路径需自行配置 `DCC_UnitSearchPath`；Lazarus `.lpi` 使用相对 `OtherUnitFiles`。
- FPC 侧 `TMqttText` 统一 UTF-8；原生 `string` 回调为 CP936。

## 6. 运行时与外部依赖

- 纯 Pascal，无外部 MQTT DLL；使用系统 socket API（IOCP/epoll/kqueue/poll）。
- 核心依赖闭包在 `dep/`（33 `.pas` + 47 `.inc` + 2 `.obj` 等）；不要引入 ZNet/CrossSocket 等网络库。

## 7. 兼容性边界与已知限制

- 若干已知协议边界（如遗嘱延迟未调度、被同 ClientID 接管时不发遗嘱、客户端 Publish 发送失败仍返回包号等）见 README 已知缺口。
- 本轮 54 台 demo 只编译未运行；10 万连接结论来自母体工程记录（`docs/kb/`、`docs/doc/`）。
- `demos/pmmake.pms` 由 Z-PasMake 驱动；需 pmmake 1.1 才能重建工程（已有工程可直接打开）。

## 8. 构建与验证入口

- Delphi：把 `src`、`dep`、`demos\delphi\kit` 加入 Library path 或设置 `DCC_UnitSearchPath`；用 Delphi 13 打开 `.dproj`。
- Lazarus：打开 `.lpi` 或 `lazbuild demos\lazarus\_1101_...\*.lpi`；`.lpi` 已含相对搜索路径。
- 重新生成/构建全部 54 台：在 `demos` 下运行 `pmmake pmmake.pms` 及 README 给出的 build 命令（只编译，不运行）。

## 9. 复核记录与维护规则

- 本文件整理日期：2026-12-21；整理前基线提交：`bc0ced2`。
- 本次整理只新增说明文档，不改动源码、工程文件或构建脚本，不把 L2/L3 结论升级为运行级验证。
- 若在目标平台完成真实运行验证，请补充：OS 与版本、CPU 架构、编译器与版本、构建命令、运行或自测结果、日期，再把相应目标从 L2/L3 上调。
- 新增目标平台、编译器版本或条件编译分支时，须同步更新本文件与 README；若只记录理论可移植性，必须明确标注 L3 而非“已支持”。
