# Documentation index

> English version: [README_en.md](README_en.md) | 中文版: [README.md](README.md) | Repository overview: [../README_en.md](../README_en.md) | Demos and screenshots: [../demos/README_en.md](../demos/README_en.md) | LLM index: [../llms.txt](../llms.txt)

This directory contains the original technical notes of Z-MQTT, kept verbatim. The notes retain absolute path spellings from the mother environment (for example the original source directory and the old demo drive directories); in this repository the units of the mother `mqtt` directory map to `src/`, the required Z base library maps to `dep/`, and the demos map to `demos/delphi/` and `demos/lazarus/`. Unit names are unchanged and stay `Z.MQTT.*`.

| Location | Content |
| --- | --- |
| [`Z.MQTT.md`](Z.MQTT.md) | Knowledge-base entry: 30-second quick start, unit responsibilities, three concurrency rules, shortest build notes, current status and known gaps |
| [`kb/00_索引与使用说明.md`](kb/00_索引与使用说明.md) | Reading paths, chapter list, fact-labelling conventions, encoding conventions |
| [`kb/01_架构与生命周期.md`](kb/01_架构与生命周期.md) | Layering, full path of one PUBLISH, thread model and locks, ownership, start / stop and takeover |
| [`kb/02_文本与编码.md`](kb/02_文本与编码.md) | `TMqttText` dual-compiler mapping, conversion entry points, operators, encoding pitfalls |
| [`kb/03_报文与编解码.md`](kb/03_报文与编解码.md) | Fixed header, VarInt, 14 packet types, MQTT 5.0 property system, decoder contract |
| [`kb/04_主题与匹配.md`](kb/04_主题与匹配.md) | Naming rules, `+` / `#` semantics, `$share`, subscription tree and retained tree |
| [`kb/05_会话与投递语义.md`](kb/05_会话与投递语义.md) | QoS 0/1/2 state machines, offline queue, takeover, will, retained messages, shared subscriptions |
| [`kb/06_传输层与反应堆.md`](kb/06_传输层与反应堆.md) | IOCP / epoll / kqueue / poll backends, connection lifecycle, back-pressure |
| [`kb/07_Broker使用指南.md`](kb/07_Broker使用指南.md) | Options, event contract, counter semantics, deployment shapes, misuse checklist |
| [`kb/08_Client使用指南.md`](kb/08_Client使用指南.md) | State machine, reconnect and resubscribe, packet-id semantics, thread boundaries |
| [`kb/09_容量与调优.md`](kb/09_容量与调优.md) | 100k-connection measurements, per-connection memory breakdown, OS tuning, bottleneck triage, soak baseline |
| [`kb/10_构建与移植.md`](kb/10_构建与移植.md) | Ten build-matrix command lines, RTL paths, five porting pitfalls, encoding and compiler modes |
| [`kb/11_排障手册.md`](kb/11_排障手册.md) | Symptom → diagnosis → fix, including real incidents |
| [`kb/12_代码配方集.md`](kb/12_代码配方集.md) | 12 copy-ready code recipes |
| [`kb/13_测试与验收.md`](kb/13_测试与验收.md) | 43 assertions, ten-target matrix, demo acceptance criteria, acceptance order |
| [`kb/14_术语与FAQ.md`](kb/14_术语与FAQ.md) | Glossary, FAQ and gap list |
| [`kb/15_行业演示台与实测发现.md`](kb/15_行业演示台与实测发现.md) | Industry demos 1113–1127, the shared demo framework and four library-level facts |
| [`doc/01_设计说明.md`](doc/01_设计说明.md) | Frozen engineering record: goals, unit split, thread model, test matrix |
| [`doc/02_测试报告.md`](doc/02_测试报告.md) | Frozen engineering record: raw test and stress reports |
| [`doc/03_收尾总结.md`](doc/03_收尾总结.md) | Frozen engineering record: wrap-up, 29 real defects fixed, soak rerun, v1.4 string plan |
| [`doc/04_健壮性与容量边界.md`](doc/04_健壮性与容量边界.md) | Frozen engineering record: misuse protection, capacity boundary, backend ABI traps, shutdown crash and leak fixes |
| [`doc/05_多worker分片与10万并发.md`](doc/05_多worker分片与10万并发.md) | Frozen engineering record: multi-reactor sharding, lock order and outbox, fan-out hot path, Linux / Windows / FreeBSD measurements |

Note: `kb/` is the living knowledge base maintained alongside the code; `doc/` holds frozen historical engineering records, and `kb/` (especially `kb/09` and `kb/13`) wins wherever numbers conflict. Demo projects and build steps are in [`../demos/README_en.md`](../demos/README_en.md); all 108 UI screenshots are at the end of the root [`../README_en.md`](../README_en.md#all-demo-screenshots); the repository overview is [`../README_en.md`](../README_en.md); the LLM-oriented index is [`../llms.txt`](../llms.txt).