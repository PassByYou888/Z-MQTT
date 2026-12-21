# Z.MQTT 多 worker 分片与 10 万并发（v0.2，含 v0.4 FreeBSD）

本轮目标：让 Broker 在 Windows 和 Linux 上都真正扛住 10 万连接并发。授权前提：该开多线程就开多线程，内存可以多花。

结论先说：**Windows 与 Linux 两侧的 10 万连接都已实测通过**。Windows（B3，16C/16G，IOCP，16 workers）：100000/100000 建连、100000/100000 PING、60 s 保持零断连、200 万条扇出零丢弃、断连收尾 ≤5 s、峰值内存 1.48 GB。Linux（Debian 13.5，8C/8G，epoll，8 workers）：100000/100000 建连、100000/100000 PING、200 万条扇出零丢弃、断连收尾 ≤5 s、常驻 1.21 GB。两边的数据见第 6、7 节。v0.4 追加的 FreeBSD 15.1（kqueue，8 workers）同样做到 100000/100000，见第 10 节。

---

## 1. 从单反应堆到多反应堆分片

改造前是一个 `TMqttReactor` 线程吃所有 socket。单线程做 10 万连接可行，但一条连接上的解析、keepalive、扇出编码全排在同一队列里，吞吐和尾延迟都被一个核绑死。

改造后：

- `TMqttBroker` 持有 `FWorkers: array of TMqttReactor`，默认 `CPUCount` 个（clamp 1..32，最大 64）。运行中改 worker 数被忽略，避免半途迁移 socket。
- **只有一个 worker 负责 `Listen`**（worker 0）。accept 到的 socket 通过 `OnPickAcceptTarget` 轮转分给某个 worker，落定后永不迁移。
- 不是自己的 socket，就 `AttachConn` 交接：把 fd 和已读缓冲交给目标 worker，由目标 worker 在自己的循环里建 conn、注册事件。交接走 job 队列，不跨线程碰 socket。
- 每个 worker 一条线程、一个事件循环：Windows 用 IOCP，Linux 用 epoll，兜底 `WSAPoll`/`poll`。

跨线程唤醒：Windows 用 `PostQueuedCompletionStatus` 投一个 `KEY_WAKE` 完成包，POSIX 用 `eventfd` 写 8 字节。三个 loop 每轮先 `DrainPendingConns`（收交接过来的 socket）、再 `RunJobs`（跑投递等任务）、再处理事件。

## 2. 跨线程身份：只传整数，不传引用计数对象

多线程最容易死的地方是跨线程共享 `string` / `TBytes`（引用计数不是原子的，FPC 和 Delphi 都不保证）。这里的硬规则：

- `Session.ID: UInt64`（SID）和 `Context.Seq: UInt64` 是纯整数身份，跨 worker 只传这两个。
- 跨 worker 投递的任务携带 **SID 数组**，不携带 session 指针、不携带字符串。
- 字符串/字节若必须跨线程，就在投递前做一份**引用计数为 1 的私有拷贝**（`MqttUniqueString` / `Copy(TBytes)`）。

会话顶替（同一 client id 二次连接）不在原线程释放 session，而是标记 `Retired` + 从映射里摘除（`DetachSession`），由**原属主**在自己断连时释放，避免另一个线程把还在用的 session 释放掉。

## 3. 锁序与 outbox

Windows IOCP 在持有 `FLock` 的情况下回调 `OnData/OnConnected/OnDisconnected`，所以锁序被钉死为 **reactor 锁 → FState**：任何持有 `FState` 的路径都不得调用 reactor 方法（`Send`/`AbortConn` 除外），否则可能反向成环。

因此协议状态统一用 `FState`（自实现的 `TMqttNestedLock`，可重入：记录 owner thread id + 深度，不依赖平台临界区是否递归，也允许在回调里再次 Publish）。

**客户端侧还有一把不同的锁（2026-12-03 补）**：`TMqttClient.FSubLock`，保护的是“业务线程改会话”与
“reactor 线程处理 PUBACK/SUBACK 改同一会话”之间的竞争。它的锁序是**单层**的：
持 `FSubLock` 时只能做纯内存的会话操作，**不许调 `SendPacket`**（那会取反应堆 `FLock`）。
一旦破例成 `FSubLock → FLock`，就会和 `HandlePubAck` 里的 `FLock → FSubLock` 反向成环。
细节和事故经过见 `04` 第 8 节。

## 4. 扇出热路径：两阶段投递

第一版多 worker 改造犯了一个真实的性能错误：**在 `FState` 里逐目标编码并发送**。16 个 worker 各自持锁做 6250 次编码，等于把 10 万扇出重新串行化——实测 100 万条扇出要 20 s（≈50k msg/s），比改造前单反应堆（≈100k msg/s）还慢一倍。CPU 统计可以确认：35 µs/条的 CPU 里绝大部分是锁竞争与长持有，不是协议处理。

现在的做法分两个阶段：

**阶段一（持 `FState`，只做快照）**

- 发布端：遍历主题树匹配 → 去重（`TMqttPtrMap`）→ 共享订阅按组轮转选一个 → 按 `ctx.Reactor` 归并成"每个 worker 一个 batch"，batch 里只装 `(SID, SubQoS, RAP)`。
- 目标端：每个 worker 拿到自己的 batch 后，在 `FState` 里把 `(Conn, 版本, 有效 QoS, retain, PacketID, 最大包长)` 快照进一个本地数组。QoS>0 的 PacketId 分配与会话 outbox 入队也在这里做（少量流量，可接受）。

**阶段二（锁外，编码与写）**

- QoS0：按"线格式"（协议版本 × retain 标志，最多 6 种）**每种只编码一次**，同一份字节发给该 worker 的所有订阅者。
- QoS>0：每目标单独编码（PacketId 不同），保留原有 inflight 语义。
- 每个目标一次 `Reactor.Send`，不再为每条消息建 `TMqttBrokerOutPacket` 对象、不再每条消息进出一次 `FState`。

另外把"session → 连接"的解析从 `FClients.IndexOf(ClientID)`（10 万条二分查找 + 本地化字符串比较）改成 session 上的反向指针 `ClientRef`（指针读），只在 `FState` 下维护。

效果：同一台机器、同样 10 万连接，发布端从"发 20 条被反压 19.2 s"变成"4.1 s 发完不阻塞"，端到端 200 万条从 ≈35 s 降到 ≈19 s。

## 5. 本轮抓到的真实缺陷（都已修，写在这里防复发）

1. **顶替即崩（EAccessViolation）**：先注册新 ctx、再关旧 socket，旧 ctx 的 `Session` 已被释放。改为 OwnerSeq / Retired / DetachSession，由原属主释放。探针 `probe_dup` 同 worker、跨 worker 两阶段验证通过。
2. **FPC 的 `Copy(s)` 重载歧义**：单参 `Copy(string)` 被解析到 `Copy(RawByteString; Int64; Int64)`，编译报 "Wrong number of parameters"。改成显式私有拷贝函数。
3. **`MqttUniqueString` 用字节数拷贝字符串（Delphi 下主题被截断）**：`Move(S[1], Result[1], Length(S))` 在 `UnicodeString` 下只搬了一半字节，主题 `test/a` 到对端变成 `tes`。FPC（`AnsiString`）完全正常，所以只有 Delphi 的端到端测试能抓到：`t07_delphi_e2e` 里 QoS1 内容与遗嘱 payload 两条同时失败。改成逐字符拷贝后 29/0。**教训：跨编译器共享的字符串工具函数必须与 Char 宽度无关。**
4. **锁内编码导致的吞吐回归**：见第 4 节。
5. **断连风暴的三处 O(n²)（本轮最后修掉的，代价最大）**：10 万连接同时断开时，broker 侧每秒只清 1000 个左右，全程要 90 s。逐层挖出来的三处线性扫描：
   - `TMqttBroker.ReactorDisconnected` 里 `FWorkerClients[idx].IndexOf(Ctx)` —— 每 worker 1.25 万项线性扫描。改 `TMqttBrokerClient.Slot` + swap-remove。
   - `FClients` / `FSessions` 是 **sorted `TStringList`** —— `Delete` 每次搬移 10 万个指针（800 KB）。改成已有的 `TMqttStrMap`（开放寻址哈希表），删除 O(1)。**改完速率只从 ~1100/s 提到 ~1400/s，说明它不是主因**——这是个有价值的反证，避免了在错误方向上继续优化。
   - `TMqttReactor.FConns`（Net 层所有 socket 的列表）每关一条做 `IndexOf` + `Delete`。改 `TMqttNetConn.ConnSlot` + swap-remove。这一处影响所有库用户，不只 broker。
   - **真凶：`TMqttTopicTree.RemoveOwner`**。它每次断连都递归遍历整棵主题树，在 `bench/#` 节点的 **10 万条订阅项**里线性找当前 session，再用 `TList.Delete` 搬移数组。100k × 100k 量级的指针比较 + 40 GB 内存搬移，正好是那 90 s。
     改法：树的每个 entry 记住 `Node` + `Slot`（swap-remove），树再维护 `FByOwner: TMqttPtrMap`（Owner → 该 owner 的 entry 列表）。`RemoveOwner` 变成"只处理这个 owner 自己的那几条订阅"，O(k) 而不是 O(全部订阅)。
   **结果：同一台 Linux、同样 10 万连接，断连收尾从 ~90 s 降到 ~5 s（>16000/s）；Windows 从 ~80 s 降到 ≤5 s。**

## 6. Linux 实测数据（Debian 13.5：8 核 / 8 GB，broker 与 load 同机，8 workers，epoll）

先前的远程 Linux 主机 `ulimit -Sn/-Hn` 硬上限是 2048 且没有 `CAP_SYS_RESOURCE`，10 万 fd 物理做不出来（`t05_scale 1600` 直接 `socket error 24`）。这一轮换到一台普通 Debian 13.5（内核 6.12.111+deb13-amd64，硬上限 524288），做的是**真 10 万，不是小规模冒充**：

```
sudo sysctl -w net.core.somaxconn=65535 net.ipv4.tcp_max_syn_backlog=65535 \
  "net.ipv4.ip_local_port_range=20000 64999" net.ipv4.tcp_tw_reuse=1 \
  net.core.rmem_max=16777216 net.core.wmem_max=16777216 net.ipv4.tcp_fin_timeout=15
ulimit -n 400000

# broker
./build/bin/t10_scale broker 260 19151 8
# load：10 万连接，5 个源 IP × 20000 端口，保持 60 s
./build/bin/t10_scale load 100000 127.0.0.1 19151 50 20000 20000 60
# 扇出
./build/bin/t10_scale pub 127.0.0.1 19151 20 200 bench/fan
```

| 项目 | 结果 |
|---|---|
| 后端 / worker | `READY 19151 workers=8 backend=epoll` |
| 建连 + 订阅 | **100000/100000**，11824 ms（**8457 conn/s**），`disconnects=0 parse_errors=0 setup_failures=0` |
| PING | **100000/100000，1709 ms** |
| 60 s 保持 | alive=100000，disconnects=0（全程） |
| 扇出 | **2000000 条送达**，100000/100000 连接各至少收到 1 条，`dropped=0` |
| 扇出峰值 | **548,887 msg/s**（每秒采样峰值，2 秒内打完 100 万条） |
| 发布端 | 20 条在 4005 ms 内发完，**无背压** |
| broker 内存 | 10 万连接 + 10 万会话常驻 **1.21 GB** |
| 断连收尾 | **≤5 s 清空 10 万**（统计粒度 5 s：t=75 仍 100000，t=80 已归零；>20000/s。修复前 90 s） |

日志：`mqtt_test/t10_capacity/linux_debian/{broker_final.out, load_final.out, pub_final.out}`。

Linux 上唯一的环境依赖要写给用户：**宿主程序必须 `uses cthreads`**（且排在 uses 第一位）。FPC 在 Unix 下用 pthread 实现 `TEvent`，少了它会在第一个同步对象上抛 `ESyncObjectException`。测试程序 `t00_net` 在 Debian 上崩过一次，就是缺这一行。

## 7. Windows 实测数据（B3：16 逻辑核 / 16 GB，broker 与 load 同机，16 workers）

命令：

```
t10_scale broker 320 18894 16
t10_scale load 100000 127.0.0.1 18894 70 10000 10000 60
t10_scale pub  127.0.0.1 18894 20 200 bench/fan
```

| 项目 | 结果 |
|---|---|
| 后端 / worker | `READY 18894 workers=16 backend=iocp` |
| 建连 + 订阅 | **100000/100000**，32593 ms（3068 conn/s），`setup_failures=0 disconnects=0 parse_errors=0` |
| PING | **100000/100000，3563 ms** |
| 60 s 保持 | alive=100000，disconnects=0（全程） |
| 扇出 | **2000000 条送达**，100000/100000 各至少收到 1 条，`dropped=0` |
| 扇出峰值 | **389,657 msg/s** |
| 发布端 | 20 条在 4266 ms 内发完，**无背压** |
| broker 内存 | 峰值 **1.48 GB** |
| 断连收尾 | **≤5 s 清空 10 万**（>20000/s；修复前 ~80 s） |

日志：`mqtt_test/t10_capacity/win_final/{broker4.out, load4.out}`。

关于源端口，Windows 上有个坑值得记：load 侧源端口如果落在系统动态端口范围（49152–65535）里，会被系统自动分配撞掉，表现为 `setup_failures` 几个到几十个不等（本轮试过 5 个、35 个）。把源端口段放到 `10000–19999`（低于动态范围）后 `setup_failures=0`。这不是 broker 的缺陷，但会让"10 万"这个数字看起来不干净。

说明两点，避免误读：

- 扇出峰值 389k（Windows）与 549k（Linux）是**每秒采样峰值**，不是端到端理论值。整条链路的瓶颈仍在**测试用的单反应堆 load 客户端**（10 万 socket 的收包解析压在一个线程里）。要量 broker 的真实上限，需要多线程 load harness。
- 建连速率 Windows 3068/s 低于 Linux 8457/s，是 IOCP 每连接一次 `AcceptEx` 重投 + 完成包开销，加上本机同时还有其他进程；不代表连接容量差异。

## 8. 复现与交叉验证

- Windows FPC：`.\build.ps1 -Target fpc`，套件 6/103/51/29/36/25/89 全绿。
- Delphi 13 Win64：`.\build.ps1 -Target delphi`，0 error，`smoke ok`，`t07_delphi_e2e` 29/0。
- Android64（aarch64）：`.\build.ps1 -Target android` 交叉编译通过（10584 行，链接 `libt07_delphi_e2e.so`）。
- Linux 原生：`fpc -Mobjfpc -Sh -O2 -Fu$PWD/src -FU$PWD/build/units -o$PWD/build/bin/<t> tests/<t>/<t>.lpr`，套件 6/103/51/29/36/25/89 全绿，10 万连接实测见第 6 节。
- FreeBSD 原生（FPC 3.2.3）：同上命令，套件 6/103/51/29/36/25/89 全绿，kqueue 后端 10 万连接实测见第 10 节。
- **ARMv7 未在本轮复测**：本机没有 `ppcarm` 交叉编译器（`<Lazarus>\fpc\3.2.2\bin` 只有 `x86_64-win64`，Debian 只有 `x86_64-linux`），新代码的 ARMv7 结论只在 aarch64 上成立。

## 9. 已知未完成 / 风险

- ~~断线风暴收尾慢（60–90 s）~~ **已修**，见第 5 节缺陷 5。Windows 与 Linux 现在都是 ≤8 s 清空 10 万。
- 出现过一次不可复现的 `pub connect timeout`（10 万连接就绪后新连接 10 s 内没收到 CONNACK），其后 5 轮同场景（不同 IP 段/端口）均正常。已记录，未定位，不排除是当时的瞬时空闲端口/连接建立抖动。
- load harness 单线程，是当前吞吐测量的上限来源。
- 主题树在 owner 全部退订后会留下空节点（原实现有剪枝注释但没有实现），长时间高频建/退订阅会让树缓慢变胖。当前 10 万连接场景没有体现，记在这里待办。

## 10. FreeBSD 15.1 / kqueue 后端（本轮新增）

### 10.1 为什么必须上 kqueue

FreeBSD 上先用的是 `poll` 后端，7.4 万连接后整体停滞：`procstat -k` 显示只有一个线程在 `sopoll_generic`，其余 7 个 worker 全在 `seltdwait` 空闲。原因是 `poll()` 在 fd 集巨大时退化为线性扫描，扫描永远追不上新建连接。所以为 BSD 写了一个独立的 kqueue 后端（`MQTT_HAVE_KQUEUE`，约 250 行）：`ws_kqueue` / `ws_kevent` / `ws_pipe`，`udata` 直接携带连接对象，wake 通道用 self-pipe 取代 eventfd。

### 10.2 移植中抓到的 6 个真实缺陷

| # | 缺陷 | 现象 | 根因 |
|---|---|---|---|
| 1 | `epoll_create1` 等符号无条件声明 | 非 Linux 链接/运行失败 | 包 `{$IFDEF LINUX}`，其它平台给返回 -1 的 Pascal 桩，`BeginEpoll` 必然失败并回退 |
| 2 | errno 访问器用了 `__errno_location` | 错误码全是垃圾 | FreeBSD 是 `__error()` |
| 3 | BSD `sockaddr_in` 首字段是 `sin_len` | `connect`/`bind` 参数错位 | `sin_len` 前置 + 4 处构造点显式赋值 |
| 4 | **平台常量整套用了 Linux 值** | `accept` 二次调用永久挂死、无任何报错、`timeout` rc=124 | `O_NONBLOCK` 在 BSD 是 `$0004`、Linux 是 `$800`；「设为非阻塞」静默无效 → 监听 socket 一直阻塞 → 反应堆卡死。同批还错了 `SOL_SOCKET`/`SO_REUSEADDR`/`SO_ERROR`/`EAGAIN`/`EINPROGRESS`/`EALREADY`/`ENOTCONN` 等 |
| 5 | **`struct kevent` 按 32 字节实现，内核是 64 字节** | 第一个事件正常，第二个起读到的 `udata` 是垃圾 → `EAccessViolation`，且加/删一行日志就"自愈" | FreeBSD 12+ / macOS 10.15+ 的 `struct kevent` 末尾有 `uint64_t ext[4]`，`sizeof=64`。内核按 64 字节步长写入，用户态按 32 字节布局读 → 事件数组错位，并且**每次调用都越界写掉一半缓冲区（8 KB）**，把堆砸烂 |
| 6 | `accept` 遇 `ECONNABORTED` 直接 `return` | 卡在 81881 连接，`acked=62185`，`clients=` 不再增长，`netstat -s` 有 43283 次 `listen queue overflows` | 一个排队中的连接被对端 RST 后，`accept` 返回 `ECONNABORTED`；原实现当普通错误 return，但**队列后面还有 1.4 万个活连接**，监听 socket 又不再产生新事件（队列里有内容时 worker 去 drain、drain 到 1024 次上限才退出），系统里留下 14757 条只有客户端一侧的 `ESTABLISHED` 幽灵连接 |

缺陷 5 是最难查的一个，值得记住排查路径：

- `EAccessViolation ... at sysutils` 的 `E.UnitName` 没有定位价值（`EAccessViolation` 就定义在 RTL 的 sysutils 里）。
- 分段 trace（B1/B2/B3/C1/C2/D1/D2/D3/E1/E2/E3）显示**第一次连接回调完整通过，之后每次进入都抛**；而这种"加几行日志就消失"的行为本身就是内存被踩的特征。
- 真正的定案手段是直接问内核：在 FreeBSD 上编一个 4 行 C 程序打印 `sizeof(struct kevent)` 与各字段偏移，得到 `size=64`，当场对上。
- 现在 `TMqttKqEvent` 补齐了 `Ext: array[0..3] of UInt64`，并加了**编译期断言**：`KqEventSizeGuard: array[0..Ord(SizeOf(TMqttKqEvent) = 64) - 1] of Byte`，尺寸不对时 `0..-1` 不是合法区间，直接编不过。

顺带把 `MQTT_NET_DEFAULT_BACKLOG` 从 4096 提到 65535（由 OS 用自己的 `somaxconn` 上限截断），`accept` 对 `ECONNABORTED`/`EINTR` 改为继续 drain（带 1024 次上限防死循环）。这两条对 Linux 同样有效。

### 10.3 FreeBSD 15.1 实测（8 核 / 8 GB，broker 与 load 同机，8 workers，kqueue）

```
sysctl -w kern.ipc.somaxconn=65535
ulimit -n 400000
for i in 2..12; do ifconfig lo0 alias 127.71.$i.1/8; done   # FreeBSD 默认只有 127.0.0.1
t10_scale broker 200 1901 8
t10_scale load 100000 127.0.0.1 1901 71 20000 10000 45
```

| 项目 | 结果 |
|---|---|
| 后端 / worker | `READY 1901 workers=8 backend=kqueue` |
| 建连 + 订阅 | **100000/100000**，`setup_failures=0 disconnects=0 parse_errors=0` |
| PING | **100000/100000**（10.8 s；同机 Linux 是 1.6 s，见下） |
| 45 s 保持 | alive=100000，disconnects=0（全程） |
| broker 计数 | `clients=100000 in=300000 dropped=0 err=[]` |
| broker 内存 | **1.24 GB** |
| 回归 | t00/t01/t02/t03/t04/t08/t09 = 6/103/51/29/36/25/89，全 0 失败（kqueue 前 t04 是 24 passed / 12 failed） |

日志：`/root/mqtt/logs/kq30_{broker,load}.out`。

**FreeBSD 上 PING 相位 10.8 s 慢于 Linux 的 1.6 s，瓶颈仍在 load 客户端**：10 万个 socket 压在一个反应堆线程里，每轮 kevent 返回后要做一次全量兴趣重算（O(n)），而 kqueue 的批量返回在此场景下比 epoll 更碎。broker 侧 8 个 worker 处理 30 万报文 `dropped=0`，容量本身没有问题。要做端到端吞吐的准确比较，同样需要多线程 load harness。

### 10.4 macOS 未验证

`sin_len`、`__error`、`O_NONBLOCK=$0004`、kqueue + `EV_*` 常量这套改动对 Darwin 同样成立（`struct kevent` 也是 64 字节），但 **macOS High Sierra（10.13）上是 32 字节旧布局，没有 `ext[4]`**，所以编译期断言会在那台机器上直接报错——这是有意为之：宁可编不过，也不要带着错的 ABI 跑。真要支持 10.13，需要按 `__DARWIN_ALIAS` 区分版本，本轮未做，macOS 侧零验证。

