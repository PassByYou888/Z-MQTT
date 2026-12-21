# Z-MQTT 许可协议统一说明

> 适用项目：`Z-MQTT`（GitHub：`PassByYou888/Z-MQTT`）
> 规范版本：Z 系 GitHub 开源项目《许可协议统一规范》v1.0（2026-12-21）
> 整理基线：`main` 分支提交 `bc0ced2`（整理前 HEAD）；本文件只汇总许可事实，不替代根 `LICENSE` 与第三方许可原文，也不构成法律意见。

## 1. 结论速览

- 项目定位：Object Pascal MQTT 3.1 / 3.1.1 / 5.0 客户端与 Broker 同库实现
- 根许可：**MIT**
- SPDX 标识：`MIT`
- 版权归属：Copyright (c) 2026 老张（PassByYou888）；`dep/` 第三方组件版权归各权利人
- 根许可全文：`LICENSE`（MIT）
- 第三方材料登记：无独立 `THIRD_PARTY_NOTICES.md` 或 `LICENSES/`；第三方在 README 许可段列明
- 许可结构：MIT 主许可 + `dep/` 第三方组件原许可
- 商业分发关注度：**中**。MQTT 协议栈代码本身为 MIT，但 `dep/` 含多个第三方组件且只在 README 声明，无独立清单与全文目录。

## 2. 原创部分与许可范围

MQTT 协议栈源码、演示、整理与文档由老张编写，按根目录 MIT 发布；`dep/` 是随仓的 Z 系公共依赖闭包（83 个文件），并非全部作者原创。

## 3. 第三方组件与派生来源

- `dep/` 中的 `Z.Delphi.JsonDataObjects.pas`：JsonDataObjects（MIT，Copyright (c) 2015-2016 Andreas Hausladen）。
- `dep/` 中的 `Z.MD5.pas` 及汇编：Peter Sawatzki / Maxim Masiutin 的公开工作（MPL-2.0 或 LGPL-3.0-or-later 双许可）。
- `dep/` 中的 `Z.Cipher.imp_TBlowfish.inc`：mbed TLS 移植（Apache-2.0，ARM Limited）。
- README 列出的其他历史来源/第三方组件（含 Serpent、AES/Int128 等）按其原归属与许可保留，详见 README「版权与授权协议」。

## 4. 非代码资产、预编译产物与外部依赖

- 54 个界面 demo 与 108 张 JPG 截图；demo 为作者原创，使用 VCL / LCL 标准控件。
- `dep/` 含 2 个 `.obj` 目标文件；无第三方商业控件或模型。

## 5. 专利、标准与名称

- MQTT 为 OASIS 公开标准；本仓库只含互操作实现代码与常量表，不附带规范文本，不宣称 OASIS、IBM、Eclipse、EMQX、Mosquitto 的认证或背书。
- MQTT 协议实现仅涉及公开规范，作者声明不包含标准专利许可；第三方名称仅用于兼容性说明。

## 6. 分发义务与使用前自评

- 分发源码或二进制前：保留 `LICENSE`、版权声明与源文件头归属；本仓库目前没有独立 `THIRD_PARTY_NOTICES.md` 或 `LICENSES/`，正式分发前须按第 7 节补齐第三方声明与全文。如项目为 GPL 许可，须按 GPLv3 提供对应源码并沿用同一许可。
- 修改第三方文件时：保留原版权头与许可声明，并注明修改内容与日期。
- 商业分发、闭源集成、应用商店或硬件内置前：逐项核对第 3、4、5 节的第三方条款与专利状态；GPL 项目不得把衍生作品改为闭源专有许可。
- 不接受任一残余风险时：先替换相关组件或取得授权，否则不要使用或分发。

## 7. 残余风险与待办

- `dep/` 第三方组件未附独立清单与许可全文，商业分发前需按 README 列项补齐。
- 未验证：iOS 打包运行、Android 真机（`.so` 能出、模拟器跑过功能）、Linux ARMv7 的 10 万连接（仅 1000 连接实测）、macOS 10 万连接。
- FPC 侧回调的原生 `string` 为 CP936，装不下 emoji；`TMqttText` 与 payload 不受影响。

## 8. 维护规则

- 根 `LICENSE` 是根许可的唯一权威文本；本文件只做汇总，冲突时以根许可与第三方原文为准。
- 新增或升级第三方代码、资源、预编译产物时，同步更新 `THIRD_PARTY_NOTICES.md`、`LICENSES/`、源文件头与本文件。
- 第三方许可不得被根许可覆盖或重写；不得删除上游版权头与许可文本。
- 修改本文件须更新整理日期与基线提交。

## 9. 声明

本文件不构成法律意见，不提供专利 FTO 分析，也不构成权利无瑕疵担保。采用前请按自身使用场景核对全部许可原文；有商业或合规疑问时咨询专业律师。
