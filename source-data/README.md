# Z-MQTT 数据源

本目录保留 Z-MQTT 本次开源打包时实际使用的原始输入，便于审计和复现。

## CodeBuilder 数据源

`codebuilder/Z-MQTT.code_cfg` 是 `SourceCodeBuilderTool` 本次使用的导出配置（原样副本，未改动；SHA-256 `F3C9559E676EA9BE9F4AE8C1A36FB97C2181AAC713F60BFC237556D7C983FF4A`）。配置共 7 条规则：

- `<core-lib>\mqtt` 下的 `*.pas` 导出到 `src\`（10 个 `Z.MQTT.*` 单元）；
- 从 `<core-lib>` 顶层按显式文件名清单导出 Z 基础依赖闭包到 `dep\`（33 个 `.pas`、47 个 `.inc`、2 个 `.obj` 与清理后的 `Z.Define.inc`，共 83 个文件）；清单中包含 Delphi 分支 `Z.Json.pas` 所需的 `Z.Delphi.JsonDataObjects.pas`；
- `<core-lib>\mqtt\Z.MQTT.md` 导出到 `docs\`，`<core-lib>\mqtt\kb\*.md` 导出到 `docs\kb\`，`<core-lib>\mqtt\doc\*.md` 导出到 `docs\doc\`；
- `<demos>\MQTT_Demo` 的 Delphi 界面 demo 收集到 `demos\delphi\`，`<demos>\MQTT_Demo` 的 Lazarus 界面 demo 收集到 `demos\lazarus\`（递归扫描，排除二进制产物、日志、编译中间文件以及 `Binary`、`tools`、`Temp`、`build` 等目录）；
- 输出目录 `<repos>\Z-MQTT`，重写过滤包含 `*.pas`、`*.dpr`、`*.dpk`、`*.pp`、`*.lpr`、`*.inc`，并在文件头补入 `Z.Define.inc` 引用。

配置中的盘符和绝对路径（`<core-lib>\mqtt`、`<core-lib>`、`<demos>\MQTT_Demo`、`<demos>\MQTT_Demo`、`<repos>\Z-MQTT`）是本次构建环境的真实记录；换一台机器复现时，请按本机实际路径调整规则中的源目录与 `Output_Path`。

本次实测结果：selected 361、copied 55、patched 1、include added 1、verified 122、errors 0、`RESULT SUCCESS`。首轮导出后发现 Delphi 分支编译报 F2613（缺少 `Z.Delphi.JsonDataObjects.pas`），已回退第 1 步把该文件补入 `Rule_2` 的文件清单并重跑，`dep\` 最终为 83 个文件。

## 本次未使用的工具

- **没有 PascalUnitRewriter 数据源**：经用户确认，本仓库保持母体原来的 `Z.MQTT.*` 单元名与文件名不变，不做命名空间改名，因此没有 `job.json`、`.OX2` 之类的改写任务文件。
- **其余打包输入**：`demos/pmmake.pms`（工程生成脚本）、`demos/screenshots/`（108 张 JPG 截图，由 MemoryRaster 库对照原先的 PNG 截图转换、质量 50，转换后删除了原 PNG）和 `.gitignore` 都是本次直接在仓库中编写或生成的，不属于 CodeBuilder 配置的一部分。