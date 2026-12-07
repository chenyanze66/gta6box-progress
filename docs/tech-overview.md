# GTA6Box 技术总览（2026-12-08）

> 面向接手开发与运维的同事：系统由什么组成、数据怎么流、关键机制的边界在哪、哪些缺陷还没修。
> 依据：GTA6Box 仓库源码与 docs、2026-12-08 02:53 指标快照、2026-12-08 02:54 实时后台数据。

## 一、一句话架构

```
Windows 托盘客户端（.NET 8）  <->  FastAPI 服务端（SQLite）  <->  Gitee（代码 / 版本信号）
        |
        +- 下载并原子切换运行环境（Larp 1.2.3，NVIDIA / AMD 双构建）
        +- 找压缩包 -> 解压游戏本体 -> 启动游戏 -> 存档备份 -> 诊断上报
```

| 组件 | 位置 | 技术栈 |
|---|---|---|
| 客户端托盘 | src/GTA6Box.Client.App | .NET 8 WinForms，单文件自包含，约 67.8MB |
| 客户端引擎 | src/GTA6Box.Client.Core | 设备身份、claim 队列、本体定位、解压、启停 |
| 更新引擎 | src/GTA6Box.Core | 增量 / 整包、断点续传、SHA-256、原子切换、回滚、看门狗 |
| 服务端 | server/app.py、server/store.py | FastAPI + SQLite（WAL），uvicorn 8767，Caddy 反代 /gta6 |
| 管理后台 | server/web/dashboard.html | 单页，管理 token / 账号鉴权 |
| 安装探针 | tools/probe | 原生 C++，约 900KB，不依赖 .NET |
| 运行环境 | 外部 payload | Larp 1.2.3，NVIDIA eb85fe36 / AMD 652b2482 |
| 发布 | tools/release.ps1 等 | 构建、打包、双包同号上传、部署、校验 |
| 进度库 | D:\Apps\Progress | 指标 json、每日 md、向量检索 |

## 二、客户端（.NET 8 托盘应用）

- 形态：Windows 托盘常驻 + 可展开面板；单文件发布（PublishSingleFile + EnableCompressionInSingleFile + SelfContained + win-x64）；当前 67,805,858 字节；全局互斥锁 Global\GTA6Box-Shell，第二实例静默退出。
- 目录：D:\GTA6Box（无 D 盘回落 %LOCALAPPDATA%\GTA6Box），versions/<版本>、data/config.json、data/device.json、data/progress.json、logs/app.log、logs/client.log（2MB 环形）。
- 状态机 StatusKind：Idle / Queued / Downloading / Updating / Ready / Failed；界面文案不再用字符串判断。进度文件每 2 秒写一次，超过 15 秒视为过期。
- 节奏：主 timer 每 5 分钟一次 TickAsync（更新检查 / 解压重试 / 客户端自更新）；心跳 timer 60 秒；启动 30 秒后先跑一次，避免和开机自启抢磁盘。
- 游戏运行时暂停更新：GameLauncher.IsRunning() 为真时只发心跳、不下载不切换（避免打断游戏）。副作用见 9.1 第 3 条。
- 启动失败只上报不自动回滚：2026-12-07 起移除「3 秒内启动失败就回滚」的看门狗判定，慢启动机器不再被反复回滚。
- 数据安全：data/ 与用户存档目录只读不写；切换前必须全量 hash 通过；旧版本目录保留，可 rollback。

## 三、服务端（FastAPI + SQLite）

- 部署：systemd gta6.service -> uvicorn 0.0.0.0:8767（MemoryMax 256M）；Caddy 内 handle_path /gta6/* -> 172.18.0.1:8767，8767 不对外。
- 数据：SQLite WAL（devices / reports / instructions / slot / probes / events / users 等）；单机单库，无异地备份。
- 接口分组：

| 分组 | 接口 | 说明 |
|---|---|---|
| 设备生命周期 | POST /api/register、/api/heartbeat、/api/progress、/api/extract、/api/report、/api/diag | 设备 token 鉴权 |
| 分发 | GET /api/latest、POST /api/claim、GET /f/{version}/{name}、GET /c/{name} | manifest、单槽名额、Range 流式 |
| 指令 | GET /api/pending、POST /api/ack | retry、diag、paused 等 |
| 后台只读 | /api/overview、/api/devices、/api/devices/{id}、/api/versions、/api/events、/api/health/full | 管理 token |
| 后台写 | /api/rollout、/api/versions/{v}/revoke、/api/devices/{id}/retry、/api/slot/release、/api/admin/queue、/api/admin/devices/{id}/boost | 管理 token |
| 探针 | POST /api/check-code、POST /api/probe | 激活码校验、硬件画像 |

- manifest：latest、archive、variants（nvidia / amd）、rollout {mode, percent, allowlist}、revoked[]、client {version, url, sha256, size}、files[]（含 optional）。
- 下载：/api/claim 成功返回 lease + TTL；/api/progress 续命；占用者 300 秒无进度、或 90 秒无心跳 / 已退出，名额可被抢占（stale_preempt）。

## 四、运行环境（Larp 1.2.3）

- 上游 github.com/larpcity/larp（原 gamingwithhomie/larp，GPL-3.0）；只分发二进制，带来 GPL 合规义务（未补）。
- 构建：NVIDIA eb85fe36、AMD 652b2482（上游标 [Test]）。
- 按 GPU 厂商分发 variants：payload.zip / payload-amd.zip；客户端按 GPU 型号自动选，用户无感。
- 启动：绕过上游 launch.ps1，直接 bin\larp.exe，由我们的 play.ps1 注入环境变量与参数。
- 关键环境变量：LARP_DATA_DIR、LARP_CACHE_DIR、LARP_PROMPTS、LARP_FRAME_RATE、LARP_FRAME_GENERATION、LARP_UPSCALER、LARP_PRELOAD_THREADS。
- 画质档位（quality-preset.ps1）：<=8GB -> Series S / low / 流式 2000；8-10GB -> Series S / medium / 3000；>=10GB -> Series X / high / 4096 / 光追阴影 medium。
- 缓存：全量版本变更会整体失效，首次启动重编着色器（6 核约 34 分钟）；pipelines 与 GPU/驱动绑定，跨机不可复用；单用户缓存可达 4GB。
- 帧生成：日志会打印 4x，但 dlssfg 的 dispatched() 从未被调用，实际未生效，默认关闭。

## 五、分发链路（探针 -> 客户端 -> 运行环境）

### 5.1 安装探针 -> 客户端

1. 用户双击 GTA6Box-Setup.exe（约 900KB，C++），输入激活码。
2. POST /api/check-code {code, fingerprint} -> unused / same / bound / disabled / invalid；不创建设备、不消耗码。
3. unused / same -> 下载正式客户端并带 --code 启动；bound / disabled / invalid 直接拦下。
4. POST /api/probe 静默上报硬件画像（probes 表，不建设备）。
5. 客户端首次运行：指纹注册 -> device.json（device_id + token）-> 拉 manifest -> claim -> 下载 -> 校验 -> 切换。

### 5.2 客户端更新运行环境（archive 模式）

```
GET /api/latest -> 版本不一致 -> POST /api/claim（单槽）
  -> GET /f/<ver>/payload.zip（Range 续传）
  -> 整包 SHA-256 校验
  -> 解压到 .tmp -> 逐文件校验
  -> 原子切换到 versions/<ver> -> 写 current.txt
  -> POST /api/report applied
```

- 失败路径：校验不过删包重下；解压失败保留半成品；切换失败回滚；apply_failed 上报。
- 可选文件（DLSS 组件等）在切换后后台补，不挡启动。
- 客户端版本与运行环境版本同号（BuildStamp = YYYY.MM.DD.HHmm），release.ps1 强制 manifest.latest == client.version。

### 5.3 游戏本体（用户自备，不分发）

- 定位：配置 GameDir -> 固定候选路径 -> 浅扫 -> 全盘扫描 -> 用户手动指定 ArchiveDir。
- 空间预检：目标盘需约 225GB（压缩包与解压各 1.08 倍余量）。
- 解压：unrar x -o+；进度按落盘字节每 500ms 统计；成功判定四件套 game_scarlett_master.exe / gameos.xvd / appxmanifest.xml / Microsoft.GameConfig。
- 成功后写 GameDir、清空 ArchiveDir、删除压缩包（约 193GB）；失败保留已解出文件。

## 六、关键机制

### 6.1 单槽队列（严格队列）

- 只有队头能拿名额：候选 = queued_at 非空 + last_seen 在 90 秒内 + payload_ver 不等于 latest。
- 排序：boost 顶歌优先（一次性）-> queued_at 先来先到 -> id 兜底。
- 非队头返回 granted=false + position + retry_after（10-16 秒）。
- 后台队列列表的在线口径是 900 秒（15 分钟离线），与队头 90 秒口径不一致，会出现「列表里在排队但永远轮不到」的观感。
- 顶歌后设备若仍在下载，服务端插指令 paused，客户端下一轮跳过并上报。
- 名额可被后台 /api/slot/release 收回；新版本发布时 enqueue_all 给所有设备塞 retry 指令，不必等 5 分钟轮询。

### 6.2 心跳与在线判定

- 客户端每 60 秒 POST /api/heartbeat（running=true），退出前 running=false。
- 服务端「在线」= app_running 且 now - app_seen < 360 秒；超过 6 分钟显示已退出；超过 15 分钟不进更新队列。
- 心跳同时带 client_ver / payload_ver，后台与指标都依赖它；心跳接口 500 会让设备「假离线」（2026-12-07 踩过）。
- 设备 GPU / CPU / 内存随 report 上报；platform 仍是原始 Microsoft Windows NT 10.0.x 字符串。

### 6.3 客户端自更新

- manifest.client = {version, url, sha256, size, name}；当前客户端文件为 /c/GTA6Box-2026.12.08.0221.exe（版本化文件名 + kept_files）。
- 流程：tick 比较版本 -> 下载到 data\update\GTA6Box.new.exe -> 校验 size + sha256 -> cmd 延迟 3 秒 -> move 覆盖旧 exe -> 重新拉起 -> 旧进程退出。
- 约束：Windows 不能覆盖运行中的 exe；单文件约 67.8MB，3Mbps 下约 3 分钟；每台设备每次发版都要承担这一份。
- 历史坑：固定文件名与上传名不一致会 404；发布目录不同步会让设备下到旧版。

### 6.4 灰度、撤销、回滚

- rollout：sha256(device_id) % 100 < percent 才可见；不可见返回 granted=false + retry 1800 秒。
- revoke：manifest.revoked 列表；客户端拒装并回退。
- 本机 blocked.json：看门狗回滚后标记版本不可用；现在不再自动回滚，仅保留机制。
- 回滚命令：gta6box-client rollback（自动挑 prev）。

### 6.5 观测与诊断

- 后台：/api/overview（KPI、覆盖率、版本分布、失败聚合、ETA、rollout）、设备分页过滤、事件时间线、/api/health/full（磁盘 / DB / payload / 诊断包 / 运行时长）。
- 诊断包：L1 摘要（末 20 行）随 report 上报；L2 全量（2MB 环形日志 + 环境快照，gzip 后通常小于 100KB）点「抓诊断」上传。
- 进度库：tools/collect.ps1 每 3 小时采集 /api/overview、/api/admin/queue、设备列表 -> metrics/*.json + daily/*.md；tools/vec.py build 生成 vector/index.json（CJK 二元组 + 英文词哈希到 512 维，余弦检索）。

## 七、当前状态（2026-12-08 02:53-02:54）

### 7.1 版本覆盖

| 版本 | 设备数 | 说明 |
|---|---|---|
| 2026.12.08.0221 | 2 | 最新，均为 NVIDIA |
| 2026.12.08.0155 | 1 | 落后 1 版，在线排队 |
| 2026.12.07.0808 | 2 | 落后 2 版，均离线 |
| 2026.12.07.0213 | 2 | 落后 3 版，均离线 |

- 设备 7 台，已更新 2，覆盖率 28.6%，待更新 5；在线 3 台（心跳 1 分钟内）；未处理失败 0，累计上报 7390 条。
- 最新版本目录 275 个文件 / 517MB（含多套构建与客户端）；单台设备实际下载整包约 129-135MB（0155 实测 135,430,566 字节）；客户端 67.8MB。

### 7.2 失败统计

- 指标快照 failures 为空数组，fail_total 0（当前口径只统计未处理失败）。
- 事件库（981 条）里：applied 12、rolled_back 11、boot_fail 5、game_crash 101（多为信息级日志）、upload 40、prune 10、rollout 10。
- 结论：没有「正在失败」的设备，但历史回滚 / 启动失败真实存在，指标层失败计数与事件层不一致。

### 7.3 每台设备的问题

| 设备 | 主机 | 显卡 / 显存 | 版本 | 在线 | 问题 |
|---|---|---|---|---|---|
| dev_1e8e882407 | 华 | RTX 4060 / 8GB | 2026.12.08.0221 | 是（8 秒） | 无；历史曾「浅扫 566 个目录没找到压缩包」，已恢复 |
| dev_a8972211d3 | USER-20260729JX | RTX 5070 / 12GB | 2026.12.08.0221 | 是（54 秒） | 12GB 卡曾命中档位误判（12227MB 被判 Series S），已修；事件里有大量 shader / game_crash 信息级日志，需确认是否真崩 |
| dev_c14904d689 | DESKTOP-MU3VSSM | RTX 4060 Laptop / 8GB | 2026.12.08.0155 | 是（58 秒） | 落后 1 版；排队约 32 分钟未拿名额（疑似游戏运行中客户端主动暂停更新）；01:47 启动失败：play.ps1 传 -ScreenW 给 quality-preset.ps1，后者无此参数，记录启动失败第 1 次（12-08 新发现，待确认是否已在 0155 / 0221 修复） |
| dev_102ca7e172 | 张文瑀 | RX 7800 XT / 16GB | 2026.12.07.0808 | 否（5.4 小时） | AMD 变体，上游 [Test] 构建，需灰度；离线 |
| dev_22694b40cf | FC-20231125WHWK | RTX 4060 Ti / 8GB | 2026.12.07.0808 | 否（6.8 小时） | 离线；落后 2 版 |
| dev_f26f0b9adb | WIN-9LHGRBEED95 | RTX 3050 / 8GB | 2026.12.07.0213 | 否（7.1 小时） | 离线；落后 3 版；8GB 档位阴影表现未验证 |
| dev_ac2dc16ac0 | DESKTOP-CMT01NM | GTX 1650 Ti / 4GB | 2026.12.07.0213 | 否（24.4 小时） | 离线最久；4GB 显存低于最低档位，是否可玩未定义 |

### 7.4 指标采集的两个已知问题

- collect.ps1 用 /api/admin/devices?size=100 拉设备，服务端实际路由是 /api/devices，404 后 deviceList 变成一条全 null 记录；本次设备明细改用实时 /api/devices 补全。
- daily 摘要里「失败  台」渲染为空：$overview.failures 是数组，字符串拼接得到空值；应改成 fail_total 或 join。

## 八、已修问题（摘要，详见 docs/踩坑记录.md 与 docs/待办与已知问题.md）

| 问题 | 修法 |
|---|---|
| 解压整体进度恒 0% | unrar lt 输出先 Trim；按落盘字节统计；分母用压缩包总大小乘 1.08 |
| 进度条文字被链接行压住 | 文字与进度条拆两行；窗口高度 470 -> 494 |
| 旧进度残留 25 分钟 | 超过 15 秒直接删除 progress.json |
| 心跳字段加错类 -> 在线显示已退出 | 按类名 / 行号插入；部署后 curl 校验状态码 |
| 队列语义反复（抢占 / 预留 / 顶歌 / 严格） | 定为严格队列：只有队头能拿名额 |
| 幽灵队头阻塞 | 候选只取 queued_at 非空且活跃的设备 |
| 事务内写事件 database is locked | 事务内收集，COMMIT 后统一写 |
| 后台表格列错位 | thead + 行模板 + colgroup 三处同改 |
| 每秒轮询拖垮服务导致下载 502 | 刷新降到 5 秒（最小 3 秒）；根治待做 Caddy 静态直出 |
| AMD 包覆盖 NVIDIA 包 | 按「服务端 -> 双包 -> 客户端」顺序发布，脚本校验 variants 两项 |
| InvariantGlobalization 导致输入法异常 | 客户端项目改 false |
| progress.json 读写竞争 | 临时文件 + 原子 Move；读用 FileShare.ReadWrite |
| unrar 失败子进程残留 | extract.pid + KillLeftover 杀进程树 |
| C 盘满导致打包失败 | TEMP / TMP 指到 E 盘；发布前查余量 |
| gate 后误在 test 分支提交 | 提交前 checkout dev；合并用 merge --ff-only |
| 探针编译四坑 | /utf-8 + BOM、变量避开 Windows 宏、data() 强转、.rc 单独 rc.exe |
| 探针下到旧站点文件 | 验证前先确认 files 目录版本 |
| 3 秒启动判定误杀慢机器 | 移除自动回滚，只记录并上报启动失败 |
| 12GB 卡被判 Series S | 判定改为 <=8192MB 才用 Series S |
| 非光追阴影黑框 | 10GB+ 开 rt shadows medium，同时保留光栅 high |
| 解压成功没写 GameDir | 写入 GameDir 并清空 ArchiveDir |

## 九、已知缺陷与待办

### 9.1 P0（影响可用性）

1. 启动参数不匹配：play.ps1 向 quality-preset.ps1 传 -ScreenW，后者无此参数 -> 启动失败（2026-12-08 01:47 实测；需确认修复版本）。
2. 客户端状态显示混乱（2026-12-08 记录）：同时显示「排队中，前面还有 2 台」和「下载中 14%」；position 统计含自己 / 离线设备；「启动游戏」按钮未判断更新中。
3. 游戏运行中暂停更新 + 仍占队头：UpdateClient 在游戏运行时不 claim，但服务端队列仍把它排在队头，可能挡住后面设备（当前只有 1 台在线待更新，未实际阻塞）。

### 9.2 P1

- 压缩包扫描范围窄且失败不写日志（只扫固定盘、只下探 1 层、不扫移动盘 / 网络盘；P0#8 待确认用户路径）。
- unrar 退出码 9（长路径）未定位。
- 解压没有取消按钮；空间不足只在日志里说。
- 后台看不到下载进度（后端正常，观测窗口太短；未在设备列表显示百分比）。
- AMD 构建是上游 [Test]，稳定性未知，需灰度。
- 后台「在线」口径（360 秒）与队列在线口径（900 秒）不一致，会出现列表里排队但轮不到。
- 失败计数口径：overview.failures 只保留未处理失败，与事件层 rolled_back / boot_fail 不一致。

### 9.3 P2

- SQLite 无异地备份（单机单库，机器坏即全丢）。
- GPL-3.0 合规文件未补（分发运行环境二进制）。
- 缓存无清理策略（单用户最多约 4GB）。
- 带宽 3Mbps 硬上限；/f/ 仍由 Python 流式发，未改 Caddy file_server；首装 193MB 乘 1000 台约 7 天。
- 告警只在页内 toast / 红条，未接企业微信 / 邮件。
- 客户端无代码签名（SmartScreen 警告）；单文件 67.8MB，发版成本高。
- 诊断包含 machine / user，可脱敏。
- 事件分页只取最近 500 条。
- 1000 台规模未演练（单槽 + 3Mbps 约 5-6 天）。

## 十、容量与约束（当前）

| 项 | 值 | 影响 |
|---|---|---|
| 服务器 | 2 核 / 1.6GB，MemoryMax 256M | 单进程同时做分发与后台，重查询会拖慢下载 |
| 带宽 | 约 3Mbps（实测 0.4MB/s） | 单台 198MB 约 8 分钟；7 台全量约 1 小时；1000 台约 5-6 天 |
| 队列 | 单槽串行 | 设备越多等待线性变长 |
| 数据库 | SQLite WAL 单写者 | 事务内严禁再开连接写库 |
| 客户端 | 67.8MB 自包含单文件 | 每次发版每台设备多下约 66MB |
| 运行环境 | 单变体 129-135MB | 与客户端合计约 198MB / 设备 / 次 |

## 十一、引用

- docs/踩坑记录.md、docs/待办与已知问题.md、docs/开发与运维须知.md、docs/架构与流程导图.md、docs/client-self-update.md、docs/admin-console.md、docs/DELIVERY.md
- metrics/2026-12-08-0253.json、daily/2026-12-08.md
