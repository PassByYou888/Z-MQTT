# Z-MQTT

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [zpascal.net/capability/mqtt.html](https://zpascal.net/capability/mqtt.html) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/Z-MQTT/issues)

> Chinese version: [README.md](README.md) | English version: [README_en.md](README_en.md)

> **Development philosophy: human-centered, AI-assisted.** All of Lao Zhang's projects follow this principle: without AI, people can still competently take over and continue the existing development. For example, you can take a repository's code and carry on development completely independently of AI, relying on the source code, documentation and standard engineering workflows; AI is a force that accelerates development, not a barrier to taking over a project.

**Z-MQTT: a pure-Pascal, dual-compiler (Delphi / FPC) library that implements MQTT 3.1 / 3.1.1 / 5.0 with the client and broker in one place. The broker has been measured with 100,000 live connections on a single machine on three platforms — it is a 100k-connection MQTT server verified by real runs; one broker serves MQTT 3.1, 3.1.1 and 5.0 clients at the same time and lets them interoperate; one source tree is verified on Windows (IOCP), Linux / Android (epoll) and FreeBSD / macOS (kqueue); ships with 54 Delphi / Lazarus GUI demo projects (27 scenarios × 2 frameworks) and 108 real UI screenshots; MIT.**

> **A word from the author**: the Pascal ecosystem lacks an MQTT implementation that needs no external DLL, is not tied to one compiler, and can carry production-grade connection counts. Z-MQTT uses ten units to write the MQTT 3.1 / 3.1.1 / 5.0 packet codec, topic routing, session and delivery semantics, four native OS networking backends, the client state machine and the multi-worker broker in pure Pascal; Delphi and FPC compile the very same source. It is not a toy: **the broker carried 100,000 connections on each of Windows 11, Debian 13.5 and FreeBSD 15.1**, 100,000-way fan-out delivered 2,000,000 messages with `dropped=0`, and a 30-minute soak kept every connection alive; **one broker serves MQTT 3.1, 3.1.1 and 5.0 clients simultaneously, with measured demos for the 3×3 interop matrix and a mixed old/new deployment**; 43 library-level assertions pass on ten compiler × platform targets. MIT licensed — use it, modify it, stress it, integrate it.

---

## Where to start

1. **[What this repository gives you](#what-this-repository-gives-you)** — what is inside, what it does, who it is for.
2. **[Measured scale](#measured-scale)** — why this is a verified 100k-connection MQTT server: 100k connections on three platforms, 100k fan-out, a 30-minute soak and the ten-target compile matrix.
3. **Protocol interoperability** — how one broker serves MQTT 3.1 / 3.1.1 / 5.0 clients at the same time.
4. **[Protocol and capability coverage](#protocol-and-capability-coverage)** — client, broker, codec, session semantics and transport backends.
5. **[Repository layout and usage](#repository-layout-and-usage)** — directory map, minimal code, pmmake build commands.
6. **[Project status and boundaries](#project-status-and-boundaries)** — what was done in this round, what was not, and the honest gap list.
7. **[All demo screenshots](#all-demo-screenshots)** — all 108 real UI screenshots are placed at the very end of this file (54 projects × standard / extended size).

For the demo list and build steps see [demos/README_en.md](demos/README_en.md); for the original technical notes see [docs/README_en.md](docs/README_en.md); give [llms.txt](llms.txt) to an AI agent for a structured index.

---

## What this repository gives you

- **100,000 connections, verified by measurement**: the broker runs multiple workers (one reactor per worker, connections sharded round-robin). Windows 11, Debian 13.5 and FreeBSD 15.1 each measured **100,000 / 100,000 connections**; Windows and Linux each delivered **2,000,000 fan-out messages with `dropped=0`** (peaks 389,657 / 548,887 msg/s); 100,000 idle connections stayed up for 30 minutes with `disconnects=0`. These are not paper figures — they are real runs of the same source tree.
- **MQTT 3.1 / 3.1.1 / 5.0, compatible and interoperable**: one `TMqttBroker` serves clients on all three mainstream protocol versions at once and routes messages between them — no per-version servers, no forced device upgrades. Full codec for 14 packet types, the MQTT 5.0 property system and reason codes, topic aliases, `TMqttText` cross-codepage text, `+` / `#` wildcards and `$share` shared subscriptions, QoS 0/1/2, retained messages, wills, persistent sessions and offline queues, packet-id pool. Both the 1106 interop matrix (one broker × nine pairs of 3.1 / 3.1.1 / 5.0 clients) and the 1123 mixed-version demo are measured.
- **Client and broker in one library, one source for two compilers**: `src/` is only 10 units, about 11k lines of pure Pascal. The same `Z.MQTT` library embeds a broker in your application (`TMqttBroker`) or acts as a client against any standards-compliant MQTT server (`TMqttClient`). Delphi 37 and FPC 3.2.2 / 3.2.3 compile it directly — no DLLs, no C bindings.
- **Four native transport backends selected automatically**: IOCP on Windows, epoll on Linux / Android (with runtime self-calibration of the event `data` offset and stride), kqueue on FreeBSD / macOS, poll as fallback. No middleware abstraction layer — the code talks to the OS APIs directly.
- **Z-framework strong dependencies preserved**: the core depends only on the RTL + `Z.Core`. The repository bundles the required Z base-library closure in `dep/` (83 files = 33 `.pas` + 47 `.inc` + 2 `.obj` + the cleaned `Z.Define.inc`); no dependency stripping or namespace renaming — unit names stay `Z.MQTT.*`.
- **54 GUI demos and 108 real screenshots**: 27 scenarios (7 protocol/engine demos, 5 business demos, 15 industry demos), each ported to Delphi / VCL and Lazarus / LCL, all project files generated by `demos/pmmake.pms`. Every demo has a standard-size and an extended 1440×900 screenshot in `demos/screenshots/` (standard is 1280×800 for 1101–1107 and 1180×760 for 1108–1127), all embedded at the end of this file.
- **Documented and AI-friendly**: 16 knowledge-base chapters (`docs/kb/`) plus 5 frozen engineering records (`docs/doc/`) ship with the repository; `llms.txt` provides a structured index for LLMs and automation agents.

### Typical uses

- Embed an MQTT broker in — or connect to EMQX / Mosquitto from — Delphi or Lazarus / FPC desktop tools, services, gateway firmware and test rigs.
- Industrial IoT, energy, cold chain, building, water, healthcare and transport telemetry and command dispatch: QoS 1 replay, QoS 2 exactly-once flows, will offline indication, retained state, `$share` load sharing.
- Reading, trimming or verifying a pure-Pascal MQTT codec, topic tree, session state machine and IOCP / epoll / kqueue reactor implementation.
- Running an MQTT server that has to carry 100k-class connections and can still be embedded directly into a Pascal program.
- A reference repository for MQTT internals, multi-worker network service architecture and pmmake multi-project builds.

### Screenshots

All 108 real demo screenshots live at the end of this file in [All demo screenshots](#all-demo-screenshots). The body text stays clean; scroll to the bottom after reading to see the actual UI behind every capability.

---

## Measured scale

> **Bottom line first: the Z-MQTT broker is not "designed for 100,000 connections" — it carried 100,000 real TCP connections on each of three operating systems and recorded the numbers. It is a 100,000-connection MQTT server verified by measurement.**

All numbers come from the original engineering records (`docs/kb/09`, `docs/kb/13`, `docs/doc/03`, `docs/doc/05`) and were measured on the same source tree:

### 100,000 connections: verified on all three platforms

- **Windows 11** (16 logical cores / 16 GB, IOCP, 16 workers): **100,000 / 100,000 connections** in 32.6 s, peak RSS 1.48 GB.
- **Debian 13.5** (8 cores / 8 GB, epoll, 8 workers): **100,000 / 100,000 connections** in 11.8 s (8,457 conn/s), RSS 1.21 GB.
- **FreeBSD 15.1** (8 cores / 8 GB, kqueue, 8 workers): **100,000 / 100,000 connections**, RSS 1.24 GB.

### 100k fan-out, disconnect storm and soak

- **100k fan-out**: Windows delivered 2,000,000 messages, peak **389,657 msg/s**; Linux delivered 2,000,000 messages, peak **548,887 msg/s**; both with `dropped=0`.
- **100k disconnect storm**: after the process is killed, all 100,000 connections are cleared in **≤5 s** (same on all three platforms).
- **30-minute soak**: 100,000 idle connections on Windows for 30 minutes — 180 samples all `alive=100000 disconnects=0`; RSS 1.02–1.41 GB with no growth trend, 64 s cumulative CPU.

### Library and GUI demo self-tests

- **Library self-test**: 43 assertions; all ten compiler × target combinations pass **43/43** — Delphi 37 Win64 / Win32, FPC 3.2.2 Win64 / Win32, Linux x86_64, Debian 13.5, FreeBSD 15.1, macOS 10.13.6, Debian aarch64, Loongnix loongarch64.
- **GUI demo self-tests**: five business demos (1108–1112) `selftest` 8/8 each; fifteen industry demos (1113–1127) `-selftest` 8/8 each (four steps for 3.1.1 and four for 5.0, 120 assertions in total); `-click` button path 8/8 each.

### Transport backend comparison (10k connections, Windows)

- **IOCP**: 4,924 conn/s, 22,831 msg/s, PING 344 ms.
- **Old WSAPoll**: 2,601 conn/s, 15,601 msg/s, PING 703 ms.

---

## Protocol interoperability: 3.1 / 3.1.1 / 5.0 on one broker

One Z-MQTT broker accepts MQTT 3.1, 3.1.1 and 5.0 clients at the same time and passes messages between them directly — no separate servers per version, and no need to upgrade legacy devices.

```mermaid
flowchart LR
    C31["MQTT 3.1 client"] --> B["Z-MQTT Broker<br/>TMqttBroker · one listener"]
    C311["MQTT 3.1.1 client"] --> B
    C50["MQTT 5.0 client"] --> B
    B --> R["Wildcards / $share shared subscriptions<br/>QoS 0 / 1 / 2 · retained messages · wills"]
    B --> X["Cross-version messaging<br/>1106 interop matrix · 1123 mixed deployment"]
```

- **One listener, three protocol versions side by side**: complete codec for 14 packet types with the 5.0 property table, reason codes and topic aliases; legacy 3.1 / 3.1.1 clients and new 5.0 clients connect to the same `TMqttBroker`.
- **A ready-made 3×3 interop matrix demo**: `_1106_MqttMatrixDemo` runs one broker against nine pairs of 3.1 / 3.1.1 / 5.0 clients and shows the send/receive result in every cell.
- **A mixed-version live demo**: `_1123_AirDemo` runs a legacy 3.1.1 site and a new 5.0 panel on the same broker, with Chinese topics in both directions, retained messages and 20 frames with zero loss.
- **A dual-version full-feature suite**: `_1105_MqttSuiteDemo` exercises QoS 0/1/2, wildcards, retained messages, wills, offline queues and shared subscriptions on both 3.1.1 and 5.0.
- **Capabilities shared across versions**: `$share/<group>/<filter>` shared subscriptions work under 3.1.1 as well; Chinese topics, emoji and byte-exact CP936 round trips behave the same on every version.
- **Scope note**: the interoperability runs above cover 3.1 / 3.1.1 / 5.0 combinations among clients of this library; the repository has no measured interoperability runs against third-party servers (such as EMQX or Mosquitto) — connecting to them as a standards-compliant client is a normal usage scenario.

---

## Protocol and capability coverage

- **MQTT 3.1 / 3.1.1 / 5.0 packets** (`Z.MQTT.Packet`, `Z.MQTT.Buffer`): complete codec for 14 packet types; 5.0 property table, reason codes, topic aliases; protection against fragmentation, coalesced frames, overlong fields and malformed frames.
- **Client `TMqttClient`** (`Z.MQTT.Client`): connect / reconnect / resubscribe on reconnect (`ResubscribeOnReconnect` on by default), subscribe / unsubscribe, QoS 0/1/2 publish, will, keep-alive; callbacks fire on the reactor thread.
- **Broker `TMqttBroker`** (`Z.MQTT.Broker`): multi-worker sharding (`WorkerCount` set before start), same-ClientID takeover, subscription tree / retained tree, `$share` shared subscriptions, offline queue (limit 1000), `OnAuthenticate` hook, lifecycle events.
- **Topics and routing** (`Z.MQTT.Topic`): topic validation, `+` / `#` wildcards, `$share/<group>/<filter>`, O(1) removal from the subscription tree, retained-message tree.
- **Sessions and delivery semantics** (`Z.MQTT.Session`): subscription table, in / out inflight, packet-id pool (8 KB bitmap per session), offline queue, QoS 1/2 state machines, wills, retained messages.
- **Transport** (`Z.MQTT.Net`): IOCP (Windows), epoll (Linux / Android), kqueue (FreeBSD / macOS), poll fallback; `TMqttReactor` cross-thread `PostJob`.
- **Text and encoding** (`Z.MQTT.Types`): `TMqttText` carries UTF-8 bytes; Chinese topics, emoji and byte-exact round trips across CP936; the library uses `cwstring` automatically on FPC.
- **Base containers** (`Z.MQTT.Collections`): open-addressing hash maps (string→ptr, ptr→ptr).

Three semantics that are easiest to get wrong (full details in `docs/Z.MQTT.md` and `docs/kb/`):

- `Disconnect` does **not** send the will; use `AbortConnection` to trigger your own will.
- `Options.Will` is only honoured when set before `Connect`.
- MQTT 5.0 session retention needs **both** `CleanStart=False` **and** `SessionExpiryInterval>0`; 3.1.1 only looks at `CleanSession`.

---

## Repository layout and usage

The directory layout is listed path by path:

- `src/` — the library (10 `.pas` units, ~11k lines, `Z.MQTT.*` namespace).
- `dep/` — Z base dependency closure (83 files: 33 `.pas` + 47 `.inc` + 2 `.obj` + `Z.Define.inc`).
- `demos/` — 54 GUI demos (27 scenarios × Delphi / Lazarus) and the build script.
  - `demos/pmmake.pms` — generates / refreshes all 27 `.dproj` and 27 `.lpi` files and builds them.
  - `demos/README.md` / `demos/README_en.md` — demo list, build instructions, verification record.
  - `demos/screenshots/` — 108 JPG UI screenshots (54 in `delphi/` + 54 in `lazarus/`, quality 50).
  - `demos/delphi/_1101_ ... _1127_/` — 27 Delphi / VCL projects + `kit/MqttDemoKit.pas` shared framework.
  - `demos/lazarus/_1101_ ... _1127_/` — 27 Lazarus / LCL projects + `Common/MqttDemoKit.pas` shared framework.
- `docs/` — document index and original technical notes (16 `kb` chapters + 5 `doc` records + `Z.MQTT.md` entry).
  - `docs/README.md` / `docs/README_en.md` — documentation index (Chinese / English).
- `README.md` — Chinese overview.
- `README_en.md` — English overview (this file).
- `source-data/` — raw inputs of this toolchain run (CodeBuilder config and notes).
- `llms.txt` — structured repository index for LLMs / automation agents.
- `LICENSE` — MIT license.

**Minimal usage**: add `src/` and `dep/` to your unit search path (Lazarus `OtherUnitFiles`, or Delphi global Library path / `DCC_UnitSearchPath`), then use the units you need:

```pascal
uses
  Z.MQTT;   // everything at once; or use Z.MQTT.Client / Z.MQTT.Broker individually
```

```pascal
// Broker
B := TMqttBroker.Create;
B.WorkerCount := 4;                    // must be set before Start
if not B.Start('0.0.0.0', 1883, Err) then raise Exception.Create(Err);

// Client
C := TMqttClient.Create;
C.Options.ClientID := 'meter-1';
C.Options.Version := mvMqtt5;
C.Options.CleanStart := False;
C.Options.SessionExpiryInterval := 3600;   // required for MQTT 5.0 session retention
C.OnMessage := HandleMessage;              // fires on the reactor thread
C.Connect('127.0.0.1', 1883);
C.Subscribe('plant/+/kwh', mqAtLeastOnce);
C.PublishText('plant/1/kwh', 'kwh=0.25', mqAtLeastOnce, False);
```

Full API, thread boundaries, lock ordering, misuse checklist, troubleshooting and 12 copy-ready recipes are in [`docs/Z.MQTT.md`](docs/Z.MQTT.md) and [`docs/kb/`](docs/kb/00_索引与使用说明.md).

**Generate / build the demo projects**:

```bat
:: regenerate the 27 .dproj + 27 .lpi files only (no build)
pmmake demos\pmmake.pms

:: generate and build all 54 demos (Release; compile only, no run)
set DCC_UnitSearchPath=<repo>\src;<repo>\dep;<repo>\demos\delphi\kit
pmmake demos\pmmake.pms --build --mode=Release
```

Lazarus `.lpi` files embed relative `OtherUnitFiles` pointing at `src/`, `dep/` and `lazarus/Common`. Delphi `.dproj` files intentionally carry no unit search paths (`emitpaths = off`): use the Delphi global Library path or the `DCC_UnitSearchPath` environment variable above (`demos\delphi\kit` holds the shared Delphi demo helper unit). See [`demos/README_en.md`](demos/README_en.md) for more.

---

## Project status and boundaries

- **This packaging and compilation verification round (2026-12-20, Windows x64)**:
  - Step 1: `SourceCodeBuilderTool` exported the release-tree skeleton — `src/` 10 units, `dep/` 83 dependency files, `docs/` 22 documents, `demos/` 246 demo files (plus `pmmake.pms` and 108 screenshots added in later steps). A missing Delphi-branch dependency `Z.Delphi.JsonDataObjects.pas` was found and added before rebuilding: `RESULT: SUCCESS`, `errors: 0`.
  - Step 2: `pmmake` regenerated all 54 demo projects (27 DPROJ + 27 LPI, 0 failures).
  - Step 3: baseline compile **54/54 passed** (Lazarus 27/27, FPC 3.2.2 / Lazarus 4.8; Delphi 27/27, Delphi 13 / Studio 37.0 Win64, Release). Following the established acceptance rule, this round did **compile-only tests and no runtime tests**; demo runtime behaviour and the 43 library assertions are outside this round's conclusions.
  - **No rename was performed**: the user confirmed that the original `Z.MQTT.*` unit and file names stay unchanged, so there is no PascalUnitRewriter job file or `.OX2` data source.
- **Screenshots and assets**: `demos/screenshots/` holds **108** existing UI screenshots collected from the original Delphi and Lazarus demo sets (one standard UI plus one extended 1440×900 UI per demo; standard is 1280×800 for 1101–1107 and 1180×760 for 1108–1127). They were converted to quality-50 JPG by a converter compiled against the MemoryRaster raster library, then the original PNG files were deleted; all are embedded with per-image captions at the end of the root `README.md` / `README_en.md`. Measured size: PNG 3,930,092 B → q50 JPG 10,050,996 B (JPG is larger for text-heavy UI screenshots; converted as requested).
- **Reproducible source data**: the CodeBuilder export configuration actually used is stored at [`source-data/codebuilder/Z-MQTT.code_cfg`](source-data/codebuilder/Z-MQTT.code_cfg); see [`source-data/README_en.md`](source-data/README_en.md).
- **About the documentation**: `docs/Z.MQTT.md`, `docs/kb/` and `docs/doc/` are the original technical notes kept verbatim. Absolute path spellings from the mother environment that appear inside them correspond to `src/`, `dep/` and `demos/` in this repository; `doc/` holds frozen historical engineering records, and `kb/` wins wherever numbers conflict. The core depends only on the RTL + `Z.Core` — do not pull in ZNet or CrossSocket; this boundary is what lets one source tree compile under both FPC and Delphi.
- **Known gaps (stated honestly; full list in [`docs/kb/14_术语与FAQ.md`](docs/kb/14_术语与FAQ.md))**:
  1. No TLS / WebSocket / clustering — plain TCP only; username/password is cleartext; `AllowAnonymous` is just a switch bit, authentication must be attached via `OnAuthenticate`.
  2. Sessions are not persisted: a broker restart loses sessions and offline queues; `SessionExpiryInterval` only decides whether a disconnected session is kept, with no expiry sweeper.
  3. QoS 1 has no retransmission timeout; QoS 2 out-of-order and inflight recovery after broker restart are not covered.
  4. Will delay is not scheduled (`WillDelayInterval` is parsed but not honoured); a same-ClientID takeover does **not** publish the old client's will (a deliberate deviation from MQTT 5).
  5. `ReceiveMaximum` does not throttle as a credit window; slow consumers are absorbed in memory — watch `PendingWrite`.
  6. `TMqttClient.Publish` still returns a packet id when sending fails; the return value cannot be used to judge delivery. The client `Publish` has no MQTT 5 property parameters (`ResponseTopic` / `CorrelationData` use a reply-topic + correlation-id convention, see demo 1121).
  7. On FPC the native `string` in callbacks is CP936 and cannot hold emoji (the payload and the library's `TMqttText` are unaffected).
  8. Not verified: iOS packaging, real Android hardware (the `.so` builds and emulator functionality was tested), 100k connections on Linux ARMv7 (only 1,000 connections measured), 100k on macOS.
- **Cross-platform and dependency boundary**: measured targets are listed above under "Measured scale"; `docs/kb/10_构建与移植.md` records the ten build command lines and five porting pitfalls.

---

## Algorithms, copyright and patents

> This section is not legal advice. Consult a qualified lawyer for commercial use in your jurisdiction.

- **Copyright and license**: the library code, demo collection, packaging and documentation in this repository are released under the MIT license in the root [`LICENSE`](LICENSE) (Copyright (c) 2026 Lao Zhang). Redistributions must keep the copyright and license notice.
- **Protocol and standards**: the repository implements MQTT 3.1 / 3.1.1 / 5.0 (public OASIS standards; early 3.1 originated at IBM). It does not include the specification texts, only the implementation code and constant tables needed for interoperability, and gives no warranty of completeness, interoperability or compliance — refer to the specifications themselves.
- **Names and marks**: `Z-MQTT`, `Z.MQTT` and `MQTT` are used only to describe origin or protocol compatibility and do not imply endorsement, sponsorship or certification by OASIS, IBM, Eclipse, EMQX, Mosquitto or any other organization.
- **No warranty**: provided "as is", without any express or implied warranty; use at your own risk. See [`LICENSE`](LICENSE).

---

## Copyright and license

The MQTT stack source, demos, packaging and documentation in this repository were written by Lao Zhang (PassByYou888) and are released under the **MIT License** in [`LICENSE`](LICENSE) (Copyright (c) 2026 Lao Zhang). Keep the copyright and license notices together with the third-party attributions below when redistributing.

The Z foundation closure bundled in `dep/` is not entirely original to the author and includes the following third-party or historically attributed components, whose copyrights and licenses remain with their owners: `Z.Delphi.JsonDataObjects.pas` (JsonDataObjects, MIT, Copyright (c) 2015-2016 Andreas Hausladen); `Z.MD5.pas` and its assembly (public work of Peter Sawatzki / Maxim Masiutin, MPL-2.0 or LGPL-3.0-or-later dual license); `Z.Cipher.imp_TBlowfish.inc` (mbed TLS port, Apache-2.0, ARM Limited); `Z.Cipher.imp_TSerpent.inc` (Serpent reference port; no explicit upstream license text is attached, listed as a residual risk); `Z.AES.pas` (historical attribution: EldoS / Alexander Ionov) and `Z.Int128.pas` (historical attribution: eStreamSoftware/delphi-int128). Their original licenses are not replaced by the repository's overall MIT notice; verify and retain the applicable license texts before redistribution.

This project is provided "as is", without patent or title warranties; the MQTT protocol implementation covers public specifications and grants no standard-patent license.

---

## Related projects: the Z Pascal family

Z-MQTT has **no code dependency** on the following repositories by the same author; each can be used on its own and they belong to the same Z Pascal family of technology and tooling:

- **[Z-MQTT](https://github.com/PassByYou888/Z-MQTT)** (this repository) — pure-Pascal MQTT 3.1 / 3.1.1 / 5.0 client and broker, measured at 100,000 connections on a single machine.
- **[zCore](https://github.com/PassByYou888/zCore)** — the Z base library (the required closure is bundled in `dep/`, nothing to install).
- **[Z-Pas-Make](https://github.com/PassByYou888/Z-PasMake)** — `pmmake`: script-driven generator and build driver for Lazarus / FPC `.lpi` and Delphi `.dproj`; `demos/pmmake.pms` uses it.
- **[Z-H264](https://github.com/PassByYou888/Z-H264)** — pure-Pascal H.264 codec, a sibling Z-family component repository.
- **[MiniAudioPortPascal](https://github.com/PassByYou888/MiniAudioPortPascal)** — pure-Pascal MiniAudio audio stack, a sibling Z-family component repository.

---

## Technology Systems

Classified by source files:

- Protocol & Messaging (S18)
- Core Library (S01)

---

## Code Statistics

- Code lines (non-empty, non-comment): 150,648
- Physical lines: 190,463
- Code files: 203
- Language breakdown: Pascal 150,648 (100.0%)
- Counting rules: code lines are non-empty, non-comment lines; binaries and form/project descriptor files are excluded.

---

## Hypothetical AI Regeneration Cost Estimate

> Note: This repository was not necessarily written entirely by AI; much of the code may be human-written. The figures below are only a hypothetical budget for regenerating the entire codebase with AI from scratch, not actual expenses. Based on December 2026 API list prices (1 USD ≈ 7.1 CNY), assuming daytime work (no DeepSeek off-peak discount) and, based on statistical estimates, an average of 3 or more failed attempts per project; here we conservatively assume 3 failures (1 success + 3 failed retries = 4 attempts in total), with 5x source tokens for input and 2x for output per attempt, excluding caching and Batch discounts.
>
> No project is conjured out of thin air: every project is built through repeated failures, setbacks, and retries, which is the normal way an AI agent develops software. Before agents and the AI era became mainstream, the author also frequently overturned his own designs and architectures; each overturn was a step forward, and each overturn meant starting over from scratch. Traces of this evolution can be seen in projects such as ZServer4D and in the path from ZNet to ZNetV2.

- Source size: about 1,788,310 tokens (estimated at 3.34 characters/token)
- Estimated token consumption: about 35,766,200 input tokens, about 14,306,480 output tokens
- DeepSeek (deepseek-v4-pro daytime): about ¥708 ($99.74)
- Claude (Claude Sonnet 5.5/5.6): about ¥1,524 ($215)
- GPT (GPT-6.2 Sol): about ¥1,524 ($215)

---

## All demo screenshots

The 108 screenshots below cover all 54 Delphi / Lazarus demo projects: two per demo — the standard UI (`_screen.jpg`: 1280×800 for 1101–1107, 1180×760 for 1108–1127) and the extended 1440×900 UI (file suffix `_large` on Delphi, `_small` on Lazarus). All are stored as JPG (quality 50) and embedded directly in this README. The 27 scenarios fall into three groups: protocol and engine demos (1101–1107, 7), business scenario demos (1108–1112, 5), and industry demos (1113–1127, 15).

### Delphi · Protocol and engine demos (1101–1107, 7)

**`_1101_MqttBrokerDemo` — Embedded MQTT broker: start the listener, add subscribers, publish and receive live (standard 1280×800 UI)**

![delphi _1101_MqttBrokerDemo 1280x800](demos/screenshots/delphi/_1101_MqttBrokerDemo_screen.jpg)

**`_1101_MqttBrokerDemo` — Embedded MQTT broker: start the listener, add subscribers, publish and receive live (extended 1440×900 UI)**

![delphi _1101_MqttBrokerDemo 1440x900](demos/screenshots/delphi/_1101_MqttBrokerDemo_screen_large.jpg)

**`_1102_MqttClientDemo` — MQTT client feature bench: connect / disconnect, subscribe, QoS 0/1/2 publish and message table (standard 1280×800 UI)**

![delphi _1102_MqttClientDemo 1280x800](demos/screenshots/delphi/_1102_MqttClientDemo_screen.jpg)

**`_1102_MqttClientDemo` — MQTT client feature bench: connect / disconnect, subscribe, QoS 0/1/2 publish and message table (extended 1440×900 UI)**

![delphi _1102_MqttClientDemo 1440x900](demos/screenshots/delphi/_1102_MqttClientDemo_screen_large.jpg)

**`_1103_MqttCodecDemo` — MQTT codec workbench: pick a packet type, edit fields, encode to hex and decode back (standard 1280×800 UI)**

![delphi _1103_MqttCodecDemo 1280x800](demos/screenshots/delphi/_1103_MqttCodecDemo_screen.jpg)

**`_1103_MqttCodecDemo` — MQTT codec workbench: pick a packet type, edit fields, encode to hex and decode back (extended 1440×900 UI)**

![delphi _1103_MqttCodecDemo 1440x900](demos/screenshots/delphi/_1103_MqttCodecDemo_screen_large.jpg)

**`_1104_MqttScaleDemo` — Connection scale bench: bulk connect, live curve and one-click fan-out broadcast (standard 1280×800 UI)**

![delphi _1104_MqttScaleDemo 1280x800](demos/screenshots/delphi/_1104_MqttScaleDemo_screen.jpg)

**`_1104_MqttScaleDemo` — Connection scale bench: bulk connect, live curve and one-click fan-out broadcast (extended 1440×900 UI)**

![delphi _1104_MqttScaleDemo 1440x900](demos/screenshots/delphi/_1104_MqttScaleDemo_screen_large.jpg)

**`_1105_MqttSuiteDemo` — Full MQTT feature suite: both protocol versions, QoS 0/1/2, wildcards, retain, will, offline queue and shared subscriptions (standard 1280×800 UI)**

![delphi _1105_MqttSuiteDemo 1280x800](demos/screenshots/delphi/_1105_MqttSuiteDemo_screen.jpg)

**`_1105_MqttSuiteDemo` — Full MQTT feature suite: both protocol versions, QoS 0/1/2, wildcards, retain, will, offline queue and shared subscriptions (extended 1440×900 UI)**

![delphi _1105_MqttSuiteDemo 1440x900](demos/screenshots/delphi/_1105_MqttSuiteDemo_screen_large.jpg)

**`_1106_MqttMatrixDemo` — MQTT interop matrix: one broker and nine 3.1 / 3.1.1 / 5.0 client pairs in a 3×3 round-trip matrix (standard 1280×800 UI)**

![delphi _1106_MqttMatrixDemo 1280x800](demos/screenshots/delphi/_1106_MqttMatrixDemo_screen.jpg)

**`_1106_MqttMatrixDemo` — MQTT interop matrix: one broker and nine 3.1 / 3.1.1 / 5.0 client pairs in a 3×3 round-trip matrix (extended 1440×900 UI)**

![delphi _1106_MqttMatrixDemo 1440x900](demos/screenshots/delphi/_1106_MqttMatrixDemo_screen_large.jpg)

**`_1107_MqttSessionDemo` — Session and offline queue bench: persistent session, offline replay and CleanStart wipe in four steps (standard 1280×800 UI)**

![delphi _1107_MqttSessionDemo 1280x800](demos/screenshots/delphi/_1107_MqttSessionDemo_screen.jpg)

**`_1107_MqttSessionDemo` — Session and offline queue bench: persistent session, offline replay and CleanStart wipe in four steps (extended 1440×900 UI)**

![delphi _1107_MqttSessionDemo 1440x900](demos/screenshots/delphi/_1107_MqttSessionDemo_screen_large.jpg)

### Delphi · Business scenario demos (1108–1112, 5)

**`_1108_ColdChainDemo` — Cold chain monitoring: QoS1 offline replay, retained over-limit alarm and a QoS0 loss control group (standard 1180×760 UI)**

![delphi _1108_ColdChainDemo 1180x760](demos/screenshots/delphi/_1108_ColdChainDemo_screen.jpg)

**`_1108_ColdChainDemo` — Cold chain monitoring: QoS1 offline replay, retained over-limit alarm and a QoS0 loss control group (extended 1440×900 UI)**

![delphi _1108_ColdChainDemo 1440x900](demos/screenshots/delphi/_1108_ColdChainDemo_screen_large.jpg)

**`_1109_OtaDemo` — OTA firmware rollout: chunked delivery and reassembly check on both 5.0 and 3.1.1 (standard 1180×760 UI)**

![delphi _1109_OtaDemo 1180x760](demos/screenshots/delphi/_1109_OtaDemo_screen.jpg)

**`_1109_OtaDemo` — OTA firmware rollout: chunked delivery and reassembly check on both 5.0 and 3.1.1 (extended 1440×900 UI)**

![delphi _1109_OtaDemo 1440x900](demos/screenshots/delphi/_1109_OtaDemo_screen_large.jpg)

**`_1110_AgvDemo` — Warehouse AGV dispatch: wildcard routing, will offline indication and QoS2 exactly-once handling (standard 1180×760 UI)**

![delphi _1110_AgvDemo 1180x760](demos/screenshots/delphi/_1110_AgvDemo_screen.jpg)

**`_1110_AgvDemo` — Warehouse AGV dispatch: wildcard routing, will offline indication and QoS2 exactly-once handling (extended 1440×900 UI)**

![delphi _1110_AgvDemo 1440x900](demos/screenshots/delphi/_1110_AgvDemo_screen_large.jpg)

**`_1111_ChargeDemo` — EV charging billing: 30-frame energy total, 15-frame offline replay and retained tariff (standard 1180×760 UI)**

![delphi _1111_ChargeDemo 1180x760](demos/screenshots/delphi/_1111_ChargeDemo_screen.jpg)

**`_1111_ChargeDemo` — EV charging billing: 30-frame energy total, 15-frame offline replay and retained tariff (extended 1440×900 UI)**

![delphi _1111_ChargeDemo 1440x900](demos/screenshots/delphi/_1111_ChargeDemo_screen_large.jpg)

**`_1112_BuildingDemo` — Multi-tenant building energy: tenant topic isolation, $share load sharing and retained settlement (standard 1180×760 UI)**

![delphi _1112_BuildingDemo 1180x760](demos/screenshots/delphi/_1112_BuildingDemo_screen.jpg)

**`_1112_BuildingDemo` — Multi-tenant building energy: tenant topic isolation, $share load sharing and retained settlement (extended 1440×900 UI)**

![delphi _1112_BuildingDemo 1440x900](demos/screenshots/delphi/_1112_BuildingDemo_screen_large.jpg)

### Delphi · Industry scenario demos (1113–1127, 15)

**`_1113_ElevatorDemo` — Elevator remote monitoring: QoS0 telemetry, QoS2 entrapment alarm, will and retained online / offline state (standard 1180×760 UI)**

![delphi _1113_ElevatorDemo 1180x760](demos/screenshots/delphi/_1113_ElevatorDemo_screen.jpg)

**`_1113_ElevatorDemo` — Elevator remote monitoring: QoS0 telemetry, QoS2 entrapment alarm, will and retained online / offline state (extended 1440×900 UI)**

![delphi _1113_ElevatorDemo 1440x900](demos/screenshots/delphi/_1113_ElevatorDemo_screen_large.jpg)

**`_1114_WaterDemo` — Water network pressure: QoS1 readings queued during an outage, replayed on reconnect, retained alarms (standard 1180×760 UI)**

![delphi _1114_WaterDemo 1180x760](demos/screenshots/delphi/_1114_WaterDemo_screen.jpg)

**`_1114_WaterDemo` — Water network pressure: QoS1 readings queued during an outage, replayed on reconnect, retained alarms (extended 1440×900 UI)**

![delphi _1114_WaterDemo 1440x900](demos/screenshots/delphi/_1114_WaterDemo_screen_large.jpg)

**`_1115_PowerDemo` — Power cabinet control: QoS2 command, QoS1 receipt, command-id idempotency and retained overtemperature flag (standard 1180×760 UI)**

![delphi _1115_PowerDemo 1180x760](demos/screenshots/delphi/_1115_PowerDemo_screen.jpg)

**`_1115_PowerDemo` — Power cabinet control: QoS2 command, QoS1 receipt, command-id idempotency and retained overtemperature flag (extended 1440×900 UI)**

![delphi _1115_PowerDemo 1440x900](demos/screenshots/delphi/_1115_PowerDemo_screen_large.jpg)

**`_1116_PumpDemo` — Hospital infusion pump telemetry: QoS1 data, 12-frame offline replay and retained critical alarm (standard 1180×760 UI)**

![delphi _1116_PumpDemo 1180x760](demos/screenshots/delphi/_1116_PumpDemo_screen.jpg)

**`_1116_PumpDemo` — Hospital infusion pump telemetry: QoS1 data, 12-frame offline replay and retained critical alarm (extended 1440×900 UI)**

![delphi _1116_PumpDemo 1440x900](demos/screenshots/delphi/_1116_PumpDemo_screen_large.jpg)

**`_1117_GreenDemo` — Greenhouse threshold supervision: $share sharing vs plain fan-out, threshold retain and empty-payload clear (standard 1180×760 UI)**

![delphi _1117_GreenDemo 1180x760](demos/screenshots/delphi/_1117_GreenDemo_screen.jpg)

**`_1117_GreenDemo` — Greenhouse threshold supervision: $share sharing vs plain fan-out, threshold retain and empty-payload clear (extended 1440×900 UI)**

![delphi _1117_GreenDemo 1440x900](demos/screenshots/delphi/_1117_GreenDemo_screen_large.jpg)

**`_1118_FleetDemo` — Fleet GPS tracking: QoS0 positions are not queued (60 dropped), QoS1 door events replay, latest position retained (standard 1180×760 UI)**

![delphi _1118_FleetDemo 1180x760](demos/screenshots/delphi/_1118_FleetDemo_screen.jpg)

**`_1118_FleetDemo` — Fleet GPS tracking: QoS0 positions are not queued (60 dropped), QoS1 door events replay, latest position retained (extended 1440×900 UI)**

![delphi _1118_FleetDemo 1440x900](demos/screenshots/delphi/_1118_FleetDemo_screen_large.jpg)

**`_1119_TankDemo` — Tank farm leak supervision: QoS2 alarm, AbortConnection will trigger and retained overwrite (standard 1180×760 UI)**

![delphi _1119_TankDemo 1180x760](demos/screenshots/delphi/_1119_TankDemo_screen.jpg)

**`_1119_TankDemo` — Tank farm leak supervision: QoS2 alarm, AbortConnection will trigger and retained overwrite (extended 1440×900 UI)**

![delphi _1119_TankDemo 1440x900](demos/screenshots/delphi/_1119_TankDemo_screen_large.jpg)

**`_1120_SmokeDemo` — Smoke detector estate: 60-frame heartbeat, 2 alarm frames replayed after host restart, retained alarm and clear (standard 1180×760 UI)**

![delphi _1120_SmokeDemo 1180x760](demos/screenshots/delphi/_1120_SmokeDemo_screen.jpg)

**`_1120_SmokeDemo` — Smoke detector estate: 60-frame heartbeat, 2 alarm frames replayed after host restart, retained alarm and clear (extended 1440×900 UI)**

![delphi _1120_SmokeDemo 1440x900](demos/screenshots/delphi/_1120_SmokeDemo_screen_large.jpg)

**`_1121_OeeDemo` — Production line OEE request / response: reply-topic and correlation-id pairing, 3 concurrent pairs, duplicate replies ignored (standard 1180×760 UI)**

![delphi _1121_OeeDemo 1180x760](demos/screenshots/delphi/_1121_OeeDemo_screen.jpg)

**`_1121_OeeDemo` — Production line OEE request / response: reply-topic and correlation-id pairing, 3 concurrent pairs, duplicate replies ignored (extended 1440×900 UI)**

![delphi _1121_OeeDemo 1440x900](demos/screenshots/delphi/_1121_OeeDemo_screen_large.jpg)

**`_1122_LampDemo` — Smart street lighting: group topic vs single-lamp topic, 10 retained lamp states, group switch-off (standard 1180×760 UI)**

![delphi _1122_LampDemo 1180x760](demos/screenshots/delphi/_1122_LampDemo_screen.jpg)

**`_1122_LampDemo` — Smart street lighting: group topic vs single-lamp topic, 10 retained lamp states, group switch-off (extended 1440×900 UI)**

![delphi _1122_LampDemo 1440x900](demos/screenshots/delphi/_1122_LampDemo_screen_large.jpg)

**`_1123_AirDemo` — Air quality panel: 3.1.1 legacy station and 5.0 panel mixed, bidirectional Chinese topics, retain, 20 frames with zero loss (standard 1180×760 UI)**

![delphi _1123_AirDemo 1180x760](demos/screenshots/delphi/_1123_AirDemo_screen.jpg)

**`_1123_AirDemo` — Air quality panel: 3.1.1 legacy station and 5.0 panel mixed, bidirectional Chinese topics, retain, 20 frames with zero loss (extended 1440×900 UI)**

![delphi _1123_AirDemo 1440x900](demos/screenshots/delphi/_1123_AirDemo_screen_large.jpg)

**`_1124_ParkingDemo` — Parking billing: $share 15/15 split, both billing services involved, event-id idempotency and retained exit record (standard 1180×760 UI)**

![delphi _1124_ParkingDemo 1180x760](demos/screenshots/delphi/_1124_ParkingDemo_screen.jpg)

**`_1124_ParkingDemo` — Parking billing: $share 15/15 split, both billing services involved, event-id idempotency and retained exit record (extended 1440×900 UI)**

![delphi _1124_ParkingDemo 1440x900](demos/screenshots/delphi/_1124_ParkingDemo_screen_large.jpg)

**`_1125_BoilerDemo` — Industrial boiler pressure safety: QoS2 overpressure records, will offline, 3-frame replay and online after recovery (standard 1180×760 UI)**

![delphi _1125_BoilerDemo 1180x760](demos/screenshots/delphi/_1125_BoilerDemo_screen.jpg)

**`_1125_BoilerDemo` — Industrial boiler pressure safety: QoS2 overpressure records, will offline, 3-frame replay and online after recovery (extended 1440×900 UI)**

![delphi _1125_BoilerDemo 1440x900](demos/screenshots/delphi/_1125_BoilerDemo_screen_large.jpg)

**`_1126_SolarDemo` — Photovoltaic inverter curves: 8 × 500-byte chunks with checksum, offline replay, out-of-order reassembly and retained power (standard 1180×760 UI)**

![delphi _1126_SolarDemo 1180x760](demos/screenshots/delphi/_1126_SolarDemo_screen.jpg)

**`_1126_SolarDemo` — Photovoltaic inverter curves: 8 × 500-byte chunks with checksum, offline replay, out-of-order reassembly and retained power (extended 1440×900 UI)**

![delphi _1126_SolarDemo 1440x900](demos/screenshots/delphi/_1126_SolarDemo_screen_large.jpg)

**`_1127_AccessDemo` — Visitor access control: OnAuthenticate allow / deny, empty ClientID assignment and retained welcome config (standard 1180×760 UI)**

![delphi _1127_AccessDemo 1180x760](demos/screenshots/delphi/_1127_AccessDemo_screen.jpg)

**`_1127_AccessDemo` — Visitor access control: OnAuthenticate allow / deny, empty ClientID assignment and retained welcome config (extended 1440×900 UI)**

![delphi _1127_AccessDemo 1440x900](demos/screenshots/delphi/_1127_AccessDemo_screen_large.jpg)

### Lazarus · Protocol and engine demos (1101–1107, 7)

**`_1101_MqttBrokerDemo` — Embedded MQTT broker: start the listener, add subscribers, publish and receive live (standard 1280×800 UI)**

![lazarus _1101_MqttBrokerDemo 1280x800](demos/screenshots/lazarus/_1101_MqttBrokerDemo_screen.jpg)

**`_1101_MqttBrokerDemo` — Embedded MQTT broker: start the listener, add subscribers, publish and receive live (extended 1440×900 UI)**

![lazarus _1101_MqttBrokerDemo 1440x900](demos/screenshots/lazarus/_1101_MqttBrokerDemo_screen_small.jpg)

**`_1102_MqttClientDemo` — MQTT client feature bench: connect / disconnect, subscribe, QoS 0/1/2 publish and message table (standard 1280×800 UI)**

![lazarus _1102_MqttClientDemo 1280x800](demos/screenshots/lazarus/_1102_MqttClientDemo_screen.jpg)

**`_1102_MqttClientDemo` — MQTT client feature bench: connect / disconnect, subscribe, QoS 0/1/2 publish and message table (extended 1440×900 UI)**

![lazarus _1102_MqttClientDemo 1440x900](demos/screenshots/lazarus/_1102_MqttClientDemo_screen_small.jpg)

**`_1103_MqttCodecDemo` — MQTT codec workbench: pick a packet type, edit fields, encode to hex and decode back (standard 1280×800 UI)**

![lazarus _1103_MqttCodecDemo 1280x800](demos/screenshots/lazarus/_1103_MqttCodecDemo_screen.jpg)

**`_1103_MqttCodecDemo` — MQTT codec workbench: pick a packet type, edit fields, encode to hex and decode back (extended 1440×900 UI)**

![lazarus _1103_MqttCodecDemo 1440x900](demos/screenshots/lazarus/_1103_MqttCodecDemo_screen_small.jpg)

**`_1104_MqttScaleDemo` — Connection scale bench: bulk connect, live curve and one-click fan-out broadcast (standard 1280×800 UI)**

![lazarus _1104_MqttScaleDemo 1280x800](demos/screenshots/lazarus/_1104_MqttScaleDemo_screen.jpg)

**`_1104_MqttScaleDemo` — Connection scale bench: bulk connect, live curve and one-click fan-out broadcast (extended 1440×900 UI)**

![lazarus _1104_MqttScaleDemo 1440x900](demos/screenshots/lazarus/_1104_MqttScaleDemo_screen_small.jpg)

**`_1105_MqttSuiteDemo` — Full MQTT feature suite: both protocol versions, QoS 0/1/2, wildcards, retain, will, offline queue and shared subscriptions (standard 1280×800 UI)**

![lazarus _1105_MqttSuiteDemo 1280x800](demos/screenshots/lazarus/_1105_MqttSuiteDemo_screen.jpg)

**`_1105_MqttSuiteDemo` — Full MQTT feature suite: both protocol versions, QoS 0/1/2, wildcards, retain, will, offline queue and shared subscriptions (extended 1440×900 UI)**

![lazarus _1105_MqttSuiteDemo 1440x900](demos/screenshots/lazarus/_1105_MqttSuiteDemo_screen_small.jpg)

**`_1106_MqttMatrixDemo` — MQTT interop matrix: one broker and nine 3.1 / 3.1.1 / 5.0 client pairs in a 3×3 round-trip matrix (standard 1280×800 UI)**

![lazarus _1106_MqttMatrixDemo 1280x800](demos/screenshots/lazarus/_1106_MqttMatrixDemo_screen.jpg)

**`_1106_MqttMatrixDemo` — MQTT interop matrix: one broker and nine 3.1 / 3.1.1 / 5.0 client pairs in a 3×3 round-trip matrix (extended 1440×900 UI)**

![lazarus _1106_MqttMatrixDemo 1440x900](demos/screenshots/lazarus/_1106_MqttMatrixDemo_screen_small.jpg)

**`_1107_MqttSessionDemo` — Session and offline queue bench: persistent session, offline replay and CleanStart wipe in four steps (standard 1280×800 UI)**

![lazarus _1107_MqttSessionDemo 1280x800](demos/screenshots/lazarus/_1107_MqttSessionDemo_screen.jpg)

**`_1107_MqttSessionDemo` — Session and offline queue bench: persistent session, offline replay and CleanStart wipe in four steps (extended 1440×900 UI)**

![lazarus _1107_MqttSessionDemo 1440x900](demos/screenshots/lazarus/_1107_MqttSessionDemo_screen_small.jpg)

### Lazarus · Business scenario demos (1108–1112, 5)

**`_1108_ColdChainDemo` — Cold chain monitoring: QoS1 offline replay, retained over-limit alarm and a QoS0 loss control group (standard 1180×760 UI)**

![lazarus _1108_ColdChainDemo 1180x760](demos/screenshots/lazarus/_1108_ColdChainDemo_screen.jpg)

**`_1108_ColdChainDemo` — Cold chain monitoring: QoS1 offline replay, retained over-limit alarm and a QoS0 loss control group (extended 1440×900 UI)**

![lazarus _1108_ColdChainDemo 1440x900](demos/screenshots/lazarus/_1108_ColdChainDemo_screen_small.jpg)

**`_1109_OtaDemo` — OTA firmware rollout: chunked delivery and reassembly check on both 5.0 and 3.1.1 (standard 1180×760 UI)**

![lazarus _1109_OtaDemo 1180x760](demos/screenshots/lazarus/_1109_OtaDemo_screen.jpg)

**`_1109_OtaDemo` — OTA firmware rollout: chunked delivery and reassembly check on both 5.0 and 3.1.1 (extended 1440×900 UI)**

![lazarus _1109_OtaDemo 1440x900](demos/screenshots/lazarus/_1109_OtaDemo_screen_small.jpg)

**`_1110_AgvDemo` — Warehouse AGV dispatch: wildcard routing, will offline indication and QoS2 exactly-once handling (standard 1180×760 UI)**

![lazarus _1110_AgvDemo 1180x760](demos/screenshots/lazarus/_1110_AgvDemo_screen.jpg)

**`_1110_AgvDemo` — Warehouse AGV dispatch: wildcard routing, will offline indication and QoS2 exactly-once handling (extended 1440×900 UI)**

![lazarus _1110_AgvDemo 1440x900](demos/screenshots/lazarus/_1110_AgvDemo_screen_small.jpg)

**`_1111_ChargeDemo` — EV charging billing: 30-frame energy total, 15-frame offline replay and retained tariff (standard 1180×760 UI)**

![lazarus _1111_ChargeDemo 1180x760](demos/screenshots/lazarus/_1111_ChargeDemo_screen.jpg)

**`_1111_ChargeDemo` — EV charging billing: 30-frame energy total, 15-frame offline replay and retained tariff (extended 1440×900 UI)**

![lazarus _1111_ChargeDemo 1440x900](demos/screenshots/lazarus/_1111_ChargeDemo_screen_small.jpg)

**`_1112_BuildingDemo` — Multi-tenant building energy: tenant topic isolation, $share load sharing and retained settlement (standard 1180×760 UI)**

![lazarus _1112_BuildingDemo 1180x760](demos/screenshots/lazarus/_1112_BuildingDemo_screen.jpg)

**`_1112_BuildingDemo` — Multi-tenant building energy: tenant topic isolation, $share load sharing and retained settlement (extended 1440×900 UI)**

![lazarus _1112_BuildingDemo 1440x900](demos/screenshots/lazarus/_1112_BuildingDemo_screen_small.jpg)

### Lazarus · Industry scenario demos (1113–1127, 15)

**`_1113_ElevatorDemo` — Elevator remote monitoring: QoS0 telemetry, QoS2 entrapment alarm, will and retained online / offline state (standard 1180×760 UI)**

![lazarus _1113_ElevatorDemo 1180x760](demos/screenshots/lazarus/_1113_ElevatorDemo_screen.jpg)

**`_1113_ElevatorDemo` — Elevator remote monitoring: QoS0 telemetry, QoS2 entrapment alarm, will and retained online / offline state (extended 1440×900 UI)**

![lazarus _1113_ElevatorDemo 1440x900](demos/screenshots/lazarus/_1113_ElevatorDemo_screen_small.jpg)

**`_1114_WaterDemo` — Water network pressure: QoS1 readings queued during an outage, replayed on reconnect, retained alarms (standard 1180×760 UI)**

![lazarus _1114_WaterDemo 1180x760](demos/screenshots/lazarus/_1114_WaterDemo_screen.jpg)

**`_1114_WaterDemo` — Water network pressure: QoS1 readings queued during an outage, replayed on reconnect, retained alarms (extended 1440×900 UI)**

![lazarus _1114_WaterDemo 1440x900](demos/screenshots/lazarus/_1114_WaterDemo_screen_small.jpg)

**`_1115_PowerDemo` — Power cabinet control: QoS2 command, QoS1 receipt, command-id idempotency and retained overtemperature flag (standard 1180×760 UI)**

![lazarus _1115_PowerDemo 1180x760](demos/screenshots/lazarus/_1115_PowerDemo_screen.jpg)

**`_1115_PowerDemo` — Power cabinet control: QoS2 command, QoS1 receipt, command-id idempotency and retained overtemperature flag (extended 1440×900 UI)**

![lazarus _1115_PowerDemo 1440x900](demos/screenshots/lazarus/_1115_PowerDemo_screen_small.jpg)

**`_1116_PumpDemo` — Hospital infusion pump telemetry: QoS1 data, 12-frame offline replay and retained critical alarm (standard 1180×760 UI)**

![lazarus _1116_PumpDemo 1180x760](demos/screenshots/lazarus/_1116_PumpDemo_screen.jpg)

**`_1116_PumpDemo` — Hospital infusion pump telemetry: QoS1 data, 12-frame offline replay and retained critical alarm (extended 1440×900 UI)**

![lazarus _1116_PumpDemo 1440x900](demos/screenshots/lazarus/_1116_PumpDemo_screen_small.jpg)

**`_1117_GreenDemo` — Greenhouse threshold supervision: $share sharing vs plain fan-out, threshold retain and empty-payload clear (standard 1180×760 UI)**

![lazarus _1117_GreenDemo 1180x760](demos/screenshots/lazarus/_1117_GreenDemo_screen.jpg)

**`_1117_GreenDemo` — Greenhouse threshold supervision: $share sharing vs plain fan-out, threshold retain and empty-payload clear (extended 1440×900 UI)**

![lazarus _1117_GreenDemo 1440x900](demos/screenshots/lazarus/_1117_GreenDemo_screen_small.jpg)

**`_1118_FleetDemo` — Fleet GPS tracking: QoS0 positions are not queued (60 dropped), QoS1 door events replay, latest position retained (standard 1180×760 UI)**

![lazarus _1118_FleetDemo 1180x760](demos/screenshots/lazarus/_1118_FleetDemo_screen.jpg)

**`_1118_FleetDemo` — Fleet GPS tracking: QoS0 positions are not queued (60 dropped), QoS1 door events replay, latest position retained (extended 1440×900 UI)**

![lazarus _1118_FleetDemo 1440x900](demos/screenshots/lazarus/_1118_FleetDemo_screen_small.jpg)

**`_1119_TankDemo` — Tank farm leak supervision: QoS2 alarm, AbortConnection will trigger and retained overwrite (standard 1180×760 UI)**

![lazarus _1119_TankDemo 1180x760](demos/screenshots/lazarus/_1119_TankDemo_screen.jpg)

**`_1119_TankDemo` — Tank farm leak supervision: QoS2 alarm, AbortConnection will trigger and retained overwrite (extended 1440×900 UI)**

![lazarus _1119_TankDemo 1440x900](demos/screenshots/lazarus/_1119_TankDemo_screen_small.jpg)

**`_1120_SmokeDemo` — Smoke detector estate: 60-frame heartbeat, 2 alarm frames replayed after host restart, retained alarm and clear (standard 1180×760 UI)**

![lazarus _1120_SmokeDemo 1180x760](demos/screenshots/lazarus/_1120_SmokeDemo_screen.jpg)

**`_1120_SmokeDemo` — Smoke detector estate: 60-frame heartbeat, 2 alarm frames replayed after host restart, retained alarm and clear (extended 1440×900 UI)**

![lazarus _1120_SmokeDemo 1440x900](demos/screenshots/lazarus/_1120_SmokeDemo_screen_small.jpg)

**`_1121_OeeDemo` — Production line OEE request / response: reply-topic and correlation-id pairing, 3 concurrent pairs, duplicate replies ignored (standard 1180×760 UI)**

![lazarus _1121_OeeDemo 1180x760](demos/screenshots/lazarus/_1121_OeeDemo_screen.jpg)

**`_1121_OeeDemo` — Production line OEE request / response: reply-topic and correlation-id pairing, 3 concurrent pairs, duplicate replies ignored (extended 1440×900 UI)**

![lazarus _1121_OeeDemo 1440x900](demos/screenshots/lazarus/_1121_OeeDemo_screen_small.jpg)

**`_1122_LampDemo` — Smart street lighting: group topic vs single-lamp topic, 10 retained lamp states, group switch-off (standard 1180×760 UI)**

![lazarus _1122_LampDemo 1180x760](demos/screenshots/lazarus/_1122_LampDemo_screen.jpg)

**`_1122_LampDemo` — Smart street lighting: group topic vs single-lamp topic, 10 retained lamp states, group switch-off (extended 1440×900 UI)**

![lazarus _1122_LampDemo 1440x900](demos/screenshots/lazarus/_1122_LampDemo_screen_small.jpg)

**`_1123_AirDemo` — Air quality panel: 3.1.1 legacy station and 5.0 panel mixed, bidirectional Chinese topics, retain, 20 frames with zero loss (standard 1180×760 UI)**

![lazarus _1123_AirDemo 1180x760](demos/screenshots/lazarus/_1123_AirDemo_screen.jpg)

**`_1123_AirDemo` — Air quality panel: 3.1.1 legacy station and 5.0 panel mixed, bidirectional Chinese topics, retain, 20 frames with zero loss (extended 1440×900 UI)**

![lazarus _1123_AirDemo 1440x900](demos/screenshots/lazarus/_1123_AirDemo_screen_small.jpg)

**`_1124_ParkingDemo` — Parking billing: $share 15/15 split, both billing services involved, event-id idempotency and retained exit record (standard 1180×760 UI)**

![lazarus _1124_ParkingDemo 1180x760](demos/screenshots/lazarus/_1124_ParkingDemo_screen.jpg)

**`_1124_ParkingDemo` — Parking billing: $share 15/15 split, both billing services involved, event-id idempotency and retained exit record (extended 1440×900 UI)**

![lazarus _1124_ParkingDemo 1440x900](demos/screenshots/lazarus/_1124_ParkingDemo_screen_small.jpg)

**`_1125_BoilerDemo` — Industrial boiler pressure safety: QoS2 overpressure records, will offline, 3-frame replay and online after recovery (standard 1180×760 UI)**

![lazarus _1125_BoilerDemo 1180x760](demos/screenshots/lazarus/_1125_BoilerDemo_screen.jpg)

**`_1125_BoilerDemo` — Industrial boiler pressure safety: QoS2 overpressure records, will offline, 3-frame replay and online after recovery (extended 1440×900 UI)**

![lazarus _1125_BoilerDemo 1440x900](demos/screenshots/lazarus/_1125_BoilerDemo_screen_small.jpg)

**`_1126_SolarDemo` — Photovoltaic inverter curves: 8 × 500-byte chunks with checksum, offline replay, out-of-order reassembly and retained power (standard 1180×760 UI)**

![lazarus _1126_SolarDemo 1180x760](demos/screenshots/lazarus/_1126_SolarDemo_screen.jpg)

**`_1126_SolarDemo` — Photovoltaic inverter curves: 8 × 500-byte chunks with checksum, offline replay, out-of-order reassembly and retained power (extended 1440×900 UI)**

![lazarus _1126_SolarDemo 1440x900](demos/screenshots/lazarus/_1126_SolarDemo_screen_small.jpg)

**`_1127_AccessDemo` — Visitor access control: OnAuthenticate allow / deny, empty ClientID assignment and retained welcome config (standard 1180×760 UI)**

![lazarus _1127_AccessDemo 1180x760](demos/screenshots/lazarus/_1127_AccessDemo_screen.jpg)

**`_1127_AccessDemo` — Visitor access control: OnAuthenticate allow / deny, empty ClientID assignment and retained welcome config (extended 1440×900 UI)**

![lazarus _1127_AccessDemo 1440x900](demos/screenshots/lazarus/_1127_AccessDemo_screen_small.jpg)

---

## About the author

**Lao Zhang (GitHub: PassByYou888)**

Author of the Z base library and toolchain. This project brings the Pascal community a pure-Pascal MQTT client and broker that needs no external DLL, compiles under both Delphi and FPC, truly carries 100k-class connections, and lets clients on multiple protocol versions interoperate on one broker.

Issues, PRs and direct integration are welcome. Please compile and verify against your own scenario before adopting it.

**2026**, maintained as needed; no production SLA.
