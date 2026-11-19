# Tartkit 实施方案

> 这是一份边做边改的文档：每次方案调整、里程碑完成、实测发现，都直接改这里，并在文末「变更记录」记一行。实现前先读完第 2 节的调研结论。
> 依据：tart 2.41.1 的 `tart <子命令> --help`、源码 `openai/tart` 的 `Sources/tart/Commands/Run.swift`（参数互斥规则）、本机 `~/.tart` 实际结构、Diskit 的界面和工程规范，以及同类开源项目 Tart Manager、Tartellette。

## 0. 一句话定位

macOS 菜单栏 App：点菜单栏图标弹出面板，列出本机所有 Tart 虚拟机和它们的状态，点一下就按选好的启动配置把虚拟机跑起来；另有一个管理窗口，把 tart 命令行能做的事（新建、克隆、改配置、拉取推送镜像、导入导出、清理缓存、仓库登录）全部做成界面，每个操作都能看到等价的 tart 命令。

## 1. 目标与非目标

### 目标

- 菜单栏常驻，不占 Dock；面板和窗口的视觉规范跟 Diskit 一致（见第 6 节）。
- **tart 的每个子命令、每个参数都有对应的界面**（覆盖表见第 4、5 节）。少数只给程序间对接用的参数（传文件描述符的那几个）走「额外参数」输入框，原样传给 tart，并在界面上说明原因。
- 启动虚拟机时可以选「启动配置」：每台虚拟机可存多套配置（如「日常」「恢复模式」「桥接 + 共享代码目录」），每套配置覆盖 `tart run` 的全部参数，启动前按 tart 自己的规则校验冲突。
- 每个操作旁边显示将要执行的完整 tart 命令，可一键复制，方便在终端复现或写进脚本。
- 退出 Tartkit 不会停掉正在跑的虚拟机；在终端里用 `tart run` 启动的虚拟机，Tartkit 也能看到并管理。
- 快照：基于 APFS 写时复制的本地克隆，秒级创建和恢复（tart 本身没有快照命令，见 4.6）。

### 非目标（本期不做）

- 不内置 tart 二进制。用户自己装（Homebrew 或官方 App），Tartkit 只负责找到它、检查版本。理由：tart 是 FSL-1.1 许可，随包分发要另外核对许可条款；而且两份 tart 会让终端和 App 行为不一致。
- 不直接调用 Virtualization.framework 自己跑虚拟机，所有虚拟机操作都通过 tart 命令行完成。
- 不做 Orchard（tart 的集群编排）、远程主机管理、CI Runner 托管。
- 不支持 Intel Mac（tart 只支持 Apple 芯片）。

## 2. 调研结论（实现前必读）

### 2.1 tart 本身

- tart 是纯命令行工具。`/Applications/tart.app` 只是装二进制和权限的壳，双击它不会出现任何界面；`tart run` 弹出的虚拟机窗口属于那个 `tart run` 进程，进程退出窗口就关。
- 本机实测：tart 2.41.1，命令在 `~/.local/bin/tart`，是指向 `/Applications/tart.app/Contents/MacOS/tart` 的软链接。存储目录 `~/.tart/`，下有 `vms/<名字>/`（`config.json`、`disk.img`、`nvram.bin`，运行时多一个 `control.sock`）、`cache/`（OCI 和 IPSW 缓存）、`tmp/`。
- 可机读的输出只有两个：`tart list --format json`（字段 `Name`、`Source`、`State`、`Running`、`Disk`、`Size`、`Accessed`）和 `tart get <名字> --format json`（字段 `OS`、`CPU`、`Memory`、`Disk`、`DiskFormat`、`Size`、`Display`、`MACAddress`、`State`、`Running`）。其余命令只能读退出码和文本输出。
- `tart run` 的参数不会保存。每次启动想要的网络模式、共享目录等，必须由调用方自己记住再传，这就是 Tartkit「启动配置」存在的原因。
- tart 认的环境变量：`TART_HOME`（存储目录）、`TART_NO_AUTO_PRUNE`（关闭克隆/拉取时的自动清理）、`TART_CLONE_PRUNE_LIMIT`（自动清理上限）、`TART_REGISTRY_USERNAME` / `TART_REGISTRY_PASSWORD` / `TART_REGISTRY_HOSTNAME`（仓库凭据）。
- 克隆本地虚拟机时，如果本机已有同 MAC 地址的虚拟机，tart 会给新副本生成新 MAC（`Clone.swift` 里的 `hasVMsWithMACAddress`）。快照恢复要考虑这一点（见 4.6）。
- 处于挂起状态的虚拟机再次 `tart run` 时，tart 会自动按 `--suspendable` 启动并恢复现场。

### 2.2 `tart run` 参数冲突规则（来自 `Run.swift` 的 `validate()`）

Tartkit 在界面上提前拦住这些组合，不等 tart 报错：

1. `--vnc` 和 `--vnc-experimental` 只能二选一。
2. 网络四选一：`--net-bridged`、`--net-softnet`、`--net-host`、`--net-fd`。`--net-softnet-allow/-block/-expose/-control-fd` 任一出现都等于开了 `--net-softnet`。
3. `--capture-system-keys` 只能配默认窗口，不能和 `--no-graphics`、`--vnc`、`--vnc-experimental` 一起用。
4. `--nested` 要求宿主机 macOS 15+ 且 M3 及以上芯片（本机 M3 Max，满足）。
5. `--suspendable` 不能和 `--no-trackpad`、`--no-keyboard`、`--no-pointer` 一起用；Linux 虚拟机没有机器标识时不能挂起。
6. `--no-trackpad` 只能用于 macOS 虚拟机。
7. `--provisioning-opts` 要求宿主机 macOS 27+，且只对 macOS 虚拟机生效，只在新建后的第一次启动起作用（本机 macOS 27.2，满足）。
8. `--rosetta` 只对 Linux 虚拟机有意义，宿主机要装 Rosetta。
9. `--disk` 文件名以 `-amd64.iso` 结尾时 tart 直接拒绝（要 arm64 镜像）。
10. 同一 MAC 地址的虚拟机已在运行时，tart 拒绝再启动一台（克隆出来的副本常见）。

### 2.3 同类项目（看过界面和源码）

| 项目 | 形态 | 值得学的 | 不照搬的 |
| --- | --- | --- | --- |
| [Tart Manager](https://github.com/AlexandrPkhm/TartManager)（MIT，3 星） | 主窗口 + 菜单栏，侧栏分「虚拟机 / 镜像」，详情页分「概览 / 快照 / 共享文件夹」 | `tart run` 用独立进程拉起、输出写文件不用管道，App 退出虚拟机不受影响；启动后 5 秒内退出算启动失败；每 3 秒读一次 `tart list`；后台任务统一进「任务」列表可取消；停止失败后先刷新状态再决定是否报错 | 快照用 `tart export` 导出整盘，几十 GB 要等很久；内置一份 tart；没有完整的启动参数 |
| [Tartellette](https://github.com/pbosetti/Tartellette)（Apache-2.0，1 星） | 纯菜单栏菜单 | 状态用颜色区分（运行 / 挂起 / 停止）；每台虚拟机可选「启动时显示窗口」；运行日志写到 `~/Library/Logs/<App>/<虚拟机>.log` | 只有启停和少量设置，没有安装包 |
| [Tart Oven](https://github.com/vbnin/tart-oven)（MIT） | 本地网页控制台 | 一键打开「屏幕共享」连进虚拟机 | 网页形态 |

Tartkit 的差异点：完整的启动参数配置和冲突校验、命令预览、秒级快照、Diskit 风格的菜单栏面板。

## 3. 形态与信息架构

### 3.1 三个界面

1. **菜单栏面板**（`MenuBarExtra(.window)`，和 Diskit 同一套）：日常 90% 的操作在这里完成——看状态、启动、停止、挂起、显示窗口、复制 IP。
2. **管理窗口**（普通窗口，从面板或 ⌘O 打开）：完整管理功能。打开时 App 临时出现在 Dock 和 ⌘Tab 里，关掉后恢复只在菜单栏。
3. **设置窗口**（⌘,）：系统工具栏分为通用、存储、关于。通用页设登录时启动、停止超时和 tart 位置；存储页设目录及自动清理；关于页显示 B14 图标、版本和构建号。

另有几个独立小窗口（不在面板里做长表单，同 Diskit）：新建虚拟机、编辑启动配置、拉取 / 推送镜像。

### 3.2 菜单栏面板（以本机真实数据画）

菜单栏图标按当前存储目录的运行台数切换：至少一台运行显示笑眼，其余显示睡觉。面板展开时使用列表结果，收起时每三秒只读扫描本机进程。

只有一台已停止的虚拟机时：

```
┌──────────────────────────────────────────────┐
│ Tartkit                       [▦][☰]   [ + ] │
├──────────────────────────────────────────────┤
│ ┌────────────────────┐                       │
│ │      [ macOS ]●灰   │                       │
│ │  codeedge-sequoia  │                       │
│ │  已停止 · 日常      │                       │
│ └────────────────────┘                       │
│                                              │
├──────────────────────────────────────────────┤
│ Tartkit 0.1.0                      [⚙] [⏻]  │
└──────────────────────────────────────────────┘
```

运行中、列表视图、多台时：

```
┌──────────────────────────────────────────────┐
│ Tartkit        1 台运行中     [▦][☰]   [ + ] │
├──────────────────────────────────────────────┤
│ [macOS]● codeedge-sequoia   192.168.64.3  [■]│
│          运行中 · 日常 · 4 核 8 GB            │
│ [macOS]● codeedge-test      已挂起        [▶]│
│ [Linux]● ubuntu-dev         已停止        [▶]│
├──────────────────────────────────────────────┤
│ 已分配 4 / 16 核 · 8 / 128 GB 内存            │
│ Tartkit 0.1.0                      [⚙] [⏻]  │
└──────────────────────────────────────────────┘
```

- 卡片 / 列表切换同 Diskit，380pt 宽面板每行三张卡片。macOS 使用蓝色显示器图形，Linux 使用橙色图形。卡片只放系统类型图标、名称、一行状态；状态用图标角标：绿 = 运行中、橙 = 已挂起、灰 = 已停止、转圈 = 正在启动或停止、红 = 上次启动失败。
- 点卡片执行主操作：已停止 → 按默认启动配置启动；运行中 → 把虚拟机窗口提到前面（无窗口模式则复制 IP）；已挂起 → 恢复。
- 右键菜单：用某个启动配置启动 ▸（子菜单列出全部配置）、停止、强制停止、挂起、复制 IP、SSH 连接、屏幕共享连接、在管理窗口中打开、编辑启动配置。
- 列表视图每行右侧一个主按钮（启动 / 停止）。
- 底部「已分配」一行只在有虚拟机运行时显示，内存分配超过宿主机 75% 时变橙。
- 面板关闭时停止轮询，打开时立刻刷新一次，之后每 3 秒一次。

### 3.3 管理窗口

```
┌─────────────────────────────────────────────────────────────────────┐
│ ● ● ●                                          [导入] [拉取] [+ 新建] │
├───────────────┬─────────────────────────────────────────────────────┤
│ 虚拟机      3  │ [macOS] codeedge-sequoia        [启动 ▾]  [⋯]        │
│  codeedge-se… │ ● 已停止 · macOS · 上次使用 1 小时前                   │
│  codeedge-te… │                                                     │
│  ubuntu-dev   │ 概览   启动配置   快照   共享目录   日志               │
│               │ ─────────────────────────────────────────────────── │
│ 镜像缓存    2  │ CPU      4 核          内存     8 GB                 │
│ 任务        1  │ 磁盘     50 GB（已用 29 GB，raw 格式）                │
│               │ 分辨率   1440×900 pt，跟随窗口缩放                    │
│ 存储          │ MAC      86:44:0f:12:49:26                           │
│ 仓库          │ IP       运行后显示                                   │
│               │                               [修改配置…]            │
│               │ ─────────────────────────────────────────────────── │
│ tart 2.41.1 ● │ tart run codeedge-sequoia                    [复制]  │
└───────────────┴─────────────────────────────────────────────────────┘
```

- 侧栏：虚拟机（本地）、镜像缓存（`tart list --source oci`）、任务（拉取、推送、克隆、导入导出、新建的进度）、存储（缓存占用和清理）、仓库（登录的镜像仓库）。
- 「启动 ▾」左半边按默认配置启动，右半边下拉选其他配置或「临时调整后启动…」。
- 「⋯」菜单：克隆、重命名、导出、推送、在 Finder 中显示、删除。
- 详情底部固定一条命令预览，随当前选中的配置和操作变化。

## 4. 功能清单：tart 子命令 → 界面

### 4.1 查看与状态

| tart 命令 | Tartkit 界面 |
| --- | --- |
| `list [--source local\|oci] [--format json] [-q]` | 面板和管理窗口的列表，侧栏「虚拟机」对应 local，「镜像缓存」对应 oci；每 3 秒刷新（只在可见时） |
| `get <名字> --format json` | 详情「概览」，选中时读取一次，改配置后再读 |
| `ip <名字> [--wait N] [--resolver dhcp\|arp\|agent]` | 运行中显示 IP，按网络模式自动选解析方式：NAT 和仅主机用 dhcp，桥接用 arp，软件网络用 agent；装了客户端代理时优先 agent。概览里可手动切换解析方式 |

### 4.2 运行控制

| tart 命令 | Tartkit 界面 |
| --- | --- |
| `run <名字> [参数]` | 启动按钮 + 启动配置（全部参数见第 5 节） |
| `stop <名字> [--timeout N]` | 「停止」先正常关机，默认等 30 秒；「强制停止」传 `--timeout 0`。超时秒数在设置里可改 |
| `suspend <名字>` | 「挂起」，只在虚拟机是以可挂起方式启动时可点，其余情况置灰并提示「需用可挂起配置启动」 |
| `exec [-i] [-t] <名字> <命令>` | 详情「⋯ › 在虚拟机中执行…」：输入命令，输出显示在弹窗里；另有「在终端中打开 Shell」，用终端执行 `tart exec -i -t <名字> zsh`。需要虚拟机里装了 tart-guest-agent，没装时按钮置灰并给安装说明链接 |

外加不经过 tart 的便捷操作：SSH 连接（在终端执行 `ssh admin@<IP>`，用户名可在虚拟机设置里改）、屏幕共享连接（打开 `vnc://<IP>`）、显示虚拟机窗口（激活对应 `tart run` 进程）。

### 4.3 新建与复制

新建第一步按预装 macOS、官方 IPSW、Linux 和自定义分四行。每行横向滚动，单击选中后点击「下一步」，或双击、回车进入表单。两步内容宽 576 pt，按内容决定高度，最高 680 pt。第一步直接显示卡片；第二步顶部显示所选系统和说明，底栏固定。来宾大版本高于宿主才置灰。预装 macOS 的纯净、基础和含 Xcode 三种镜像，以及预装 Linux，均交给克隆队列。官方 IPSW 从新到旧平铺在同一行；每次打开先读缓存再刷新，获取失败时可选最新版本或自定义地址。名称自动避开已有虚拟机、快照和排队目标，手动清空后预览显示 `<名称>`，填写前无法新建。

| tart 命令 | Tartkit 界面 |
| --- | --- |
| `create <名字> --from-ipsw <路径\|URL\|latest>` | 新建窗口 › 官方安装镜像选版本，或在「自定义」选本地 IPSW 文件、填下载地址 |
| `create <名字> --linux` | 新建窗口 › Linux：建空盘，提示接着用「挂载 ISO」的启动配置装系统 |
| `create --disk-size N --disk-format raw\|asif` | 新建窗口里的磁盘大小（默认 50 GB）和格式；asif 只在 macOS 26+ 可选，说明「性能更好，旧系统打不开」 |
| `clone <来源> <新名字> [--insecure] [--concurrency N] [--stacked] [--overwrite] [--prune-limit N]` | 「克隆」窗口：来源可选本地虚拟机或填远程镜像（如 `ghcr.io/cirruslabs/macos-sequoia-base:latest`）；「堆叠磁盘」（`--stacked`，只读共享底盘，仅 macOS 镜像）、「覆盖同名虚拟机」、并发数、自动清理上限放在「高级」里 |
| `pull <远程名> [--insecure] [--concurrency N]` | 「拉取」窗口，进度进「任务」列表 |
| `import <.tvm 路径> <名字>` | 「导入」按钮或把 `.tvm` 文件拖到窗口 |
| `export <名字> [<路径>]` | 「⋯ › 导出」，选保存位置 |

### 4.4 修改配置（`tart set`，只在已停止时可改）

| 参数 | 界面 |
| --- | --- |
| `--cpu N` | 步进器，上限为宿主机核数 |
| `--memory MB` | 以 GB 输入，换算成 MB 传给 tart；低于 `config.json` 里的 `memorySizeMin` 时拦住 |
| `--display WxH[pt\|px]` | 常用分辨率下拉 + 自定义，单位选 pt / px（macOS 默认 pt，Linux 默认 px） |
| `--display-refit` / `--no-display-refit` | 开关「跟随窗口自动调整分辨率」 |
| `--mac <地址>` / `--random-mac` | MAC 输入框 + 「随机生成」 |
| `--random-serial` | 「重新生成序列号」（仅 macOS），二次确认，说明「Apple ID、iCloud 可能需要重新登录」 |
| `--disk <路径>` | 「替换磁盘…」，二次确认，说明「原磁盘内容会被覆盖，无法恢复」 |
| `--disk-size N` | 磁盘大小，只能调大，输入比当前小时拦住；说明扩容后还要在虚拟机里扩分区 |

### 4.5 镜像仓库、存储与清理

| tart 命令 / 环境变量 | Tartkit 界面 |
| --- | --- |
| `login <主机> --username U --password-stdin [--insecure] [--no-validate]` | 管理窗口侧栏 › 仓库 › 添加：主机、用户名、密码（用标准输入传，不出现在进程参数里）、「HTTP 连接」「跳过校验」 |
| `logout <主机>` | 管理窗口侧栏「仓库」列表里的「退出登录」 |
| `push <本地名> <远程名…> [--insecure] [--concurrency N] [--chunk-size MB] [--label k=v …] [--populate-cache]` | 「⋯ › 推送」窗口：可填多个远程名、多条标签；分块大小给常见仓库的说明（GHCR 小于 4 MB、ECR 大于 5 MB、GCR 不支持） |
| `prune [--entries caches\|vms] [--older-than N] [--space-budget GB]` | 侧栏「存储」：显示 `~/.tart/cache` 和虚拟机占用，「清理缓存」「清理不常用虚拟机」，按天数或空间上限；清理虚拟机时先列出将被删除的名单，二次确认 |
| `rename <名字> <新名字>` | 「⋯ › 重命名」，运行中禁止 |
| `delete <名字…>` | 「⋯ › 删除」，要求输入虚拟机名字确认；支持多选批量删除，同样逐个列出 |
| `TART_HOME` | 设置 › 存储 › 存储位置（可改到外置盘）；改后所有 tart 调用都带这个环境变量 |
| `TART_NO_AUTO_PRUNE`、`TART_CLONE_PRUNE_LIMIT` | 设置 › 存储 › 「拉取和克隆时自动清理旧缓存」开关和上限 |
| `TART_REGISTRY_*` | 不提供界面，用 `tart login` 存进钥匙串就够了 |

### 4.6 快照（Tartkit 自己的功能）

- 做法：快照 = 用 `tart clone <虚拟机> <快照名>` 做一份本地克隆。APFS 写时复制，几乎不占空间、秒级完成；快照名固定格式 `<虚拟机>.snap-<yyyyMMdd-HHmmss>`，Tartkit 在列表里把它们收进所属虚拟机的「快照」页，不和普通虚拟机混在一起。名字是否允许 `.` 要在 M6 开始前用 tart 实测确认，不行就换成 `--snap-`。
- 只在已停止时能建快照和恢复。
- 恢复：`tart clone <快照名> <虚拟机> --overwrite`，然后 `tart set <虚拟机> --mac <原 MAC>`，把克隆时被换掉的 MAC 改回来，保证恢复后 IP 和 DHCP 租约不变。
- 删除快照：`tart delete <快照名>`。
- 快照可加备注，存在 Tartkit 自己的数据文件里（第 7 节）。

### 4.7 运行日志与排查

- 每次 `tart run` 的输出写到 `~/Library/Logs/Tartkit/<虚拟机>.log`，保留最近 5 次启动，详情「日志」页可看、可在 Finder 显示。
- 启动后 5 秒内进程退出算启动失败：卡片标红，点开看日志最后 20 行和 tart 的原始报错。
- Tartkit 自身日志用 `os.Logger`，错误级别另写到 `~/Library/Logs/Tartkit/tartkit.log`，保留 7 天。

## 5. 启动配置：`tart run` 全部参数

每台虚拟机至少有一套「日常」配置（全默认，等于 `tart run <名字>`），可新增、复制、重命名、设为默认。编辑窗口按下面的分组做成 Tab，顶部固定显示冲突提示，底部固定命令预览。

| 分组 | 参数 | 界面 | 限制与说明 |
| --- | --- | --- | --- |
| 画面 | （默认窗口）/ `--no-graphics` / `--vnc` / `--vnc-experimental` | 单选：虚拟机窗口、不开窗口（后台运行）、屏幕共享、内置 VNC | `--vnc` 要求虚拟机里开了「远程登录」；内置 VNC 是实验功能，可用于恢复模式和装系统阶段 |
| 画面 | `--capture-system-keys` | 开关「系统快捷键发给虚拟机」 | 只在「虚拟机窗口」时可开 |
| 启动方式 | `--recovery` | 开关「进入恢复模式」 | 建议单独存一套「恢复模式」配置 |
| 启动方式 | `--suspendable` | 开关「允许挂起」 | 开启后声音和输入设备会被精简；与下方三个「关闭输入设备」互斥 |
| 网络 | （默认 NAT）/ `--net-bridged=<网卡>` / `--net-host` / `--net-softnet` | 单选：共享网络（NAT）、桥接、仅与本机通信、软件网络 | 桥接网卡下拉由 `tart run <名字> --net-bridged=list` 列出（M3 开始前实测这个命令的确切用法）；选软件网络时检查 `softnet` 是否已安装，没装就给出 `brew install cirruslabs/cli/softnet` 和权限设置说明 |
| 网络 | `--net-softnet-allow` / `--net-softnet-block` | 两个网段列表（CIDR），逐条增删 | 只在软件网络下显示；说明「最长前缀优先，同前缀时拦截优先」 |
| 网络 | `--net-softnet-expose 外部端口:内部端口` | 端口转发表 | 说明「只能从局域网或外网访问，宿主机自己连不上」 |
| 共享 | `--dir [名称:]路径[:ro][,tag=标签]` | 共享目录表：名称、宿主机路径（选文件夹）、只读、挂载标签 | 默认标签在 macOS 虚拟机里自动挂到 `/Volumes/My Shared Files`；多个目录同标签时必须有名称；路径和名称里不能有 `:` 和 `,` |
| 共享 | `--rosetta <标签>` | 开关 + 标签 | 只对 Linux 虚拟机显示；检测宿主机是否装了 Rosetta |
| 磁盘 | `--disk 路径[:ro][,sync=none]` | 附加磁盘表：类型（镜像文件 / 块设备 / 远程虚拟机镜像 / NBD 地址）、只读、关闭同步 | 块设备需要先改权限，界面给出命令和安全说明；`-amd64.iso` 提前拦住 |
| 磁盘 | `--root-disk-opts` | 系统盘同步方式（默认 / 关闭 / fsync / full）和缓存（自动 / 开 / 关） | 「关闭同步」说明「更快，但断电或崩溃可能丢数据」 |
| 设备 | `--no-audio`、`--no-clipboard`、`--no-usb-accessories` | 三个开关：声音、共享剪贴板、USB 配件 | 共享剪贴板需要客户端代理（macOS 用 tart-guest-agent，Linux 用 spice-vdagent） |
| 设备 | `--no-trackpad`、`--no-pointer`、`--no-keyboard` | 三个开关：触控板、鼠标、键盘 | 触控板只对 macOS 显示；与「允许挂起」互斥 |
| 高级 | `--nested` | 开关「嵌套虚拟化」 | 不满足 macOS 15+ 和 M3+ 时置灰并说明 |
| 高级 | `--serial` / `--serial-path <路径>` | 单选：不开、自动创建串口（启动后显示 `/dev/ttysXXX`）、连接已有串口 | 用于调试 Linux 内核 |
| 高级 | `--provisioning-opts` | 首次启动自动设置：全名、用户名、密码、自动登录、开启 SSH | 只对 macOS 27+ 宿主机和新建后从未启动过的 macOS 27+ 虚拟机显示；密码存钥匙串，不写进配置文件 |
| 高级 | 额外参数 | 多行文本，原样追加 | 给 `--net-fd`、`--net-softnet-control-fd` 和以后 tart 新增的参数用；前两个需要父进程传文件描述符，图形界面没法提供，所以不做专门控件，界面上写明 |

另外：

- 「临时调整后启动」：从某套配置复制一份改，只用这一次，不保存，启动后可选「存为新配置」。
- 冲突校验完全按 2.2 节，校验逻辑写成纯函数并有单元测试；tart 以后改规则时以 tart 实际报错为准，Tartkit 不吞掉 tart 的错误。
- 虚拟机正在挂起时，启动等于恢复，tart 会强制按可挂起方式启动，配置里冲突的开关在这次启动中忽略并提示。

## 6. UI 规格（跟 Diskit 一致）

菜单栏使用自绘的团子模板图，醒着 M11、睡觉 S03（2026-11-18 第 2 批）。

- 不用液态玻璃：面板、窗口、弹层都是不透明背景，按钮使用实色填充，不加玻璃材质、透底模糊或高光；保留系统深浅色适配。
- 面板：`MenuBarExtra(.window)`，宽 380pt，高度随内容，最大 560pt 超出滚动；顶部 App 名 + 视图切换 + 新建，底部 Tartkit 版本号 + 设置 + 退出，不做帮助页。
- 面板与表单以底色分层，卡片和分组容器另有 0.5pt 淡边。普通按钮无边框，强调按钮使用 Accent，危险确认使用红色。焦点环只在键盘焦点时出现。
- 编辑表单按 Diskit 当前源码对齐：标签在左，固定宽 110 pt，控件在右。分组标题 12 pt，紧凑窗口标题 14 pt，操作栏分隔线左右缩进 28 pt。
- 间距用 4、8、12、16、20、24、32，窗口边距 20；圆角：控件 8、卡片和行 12，连续圆角。
- 颜色全部来自 Assets 色集，浅色、深色、增强对比度浅色、增强对比度深色四个值；状态色只用于状态，不给卡片加装饰底色。
- 文字用系统 body / subheadline / caption，数值用等宽数字；命令预览用等宽字体，可选中。
- 功能图标用 Solar Linear，全 App 一套。App 图标使用第 2 批 B14 的不透明 sRGB 方形母图，面板顶栏显示同一图形。
- 键盘：⌘N 新建、⌘O 打开管理窗口、⌘R 启动、⌘. 停止、⌘, 设置、⌘Q 退出；面板方向键选择、回车执行主操作、Esc 关闭。
- 文案中文为主，同时提供英文，用 String Catalog 管理。
- 界面说明文字只写看标题猜不到、又影响操作的信息（后果、限制、前置条件）。

## 7. 架构与数据

### 7.1 工程

- 最低 macOS 26.0（与 Diskit 一致；asif 磁盘格式也要求 26+），Swift 6 严格并发，SwiftUI 为主、AppKit 补充。
- XcodeGen 生成工程，`Makefile` 提供 `gen`、`build`、`release`、`test`、`format`，结构照 Diskit。
- Bundle ID `com.seaony.Tartkit`；`LSUIElement = true`；不开沙盒（要调用外部 tart 和读写 `~/.tart`），开 Hardened Runtime。
- 发布：Developer ID 签名、公证、Sparkle 从 GitHub Releases 自动更新，走 `mac-release` 共用脚本。
- 第三方依赖只用 Sparkle 和 Solar Linear 图标资源，新增依赖先问。

### 7.2 模块

- `TartLocator`：按顺序找 tart——设置里指定的路径、`PATH`、`~/.local/bin`、`/opt/homebrew/bin`、`/usr/local/bin`、`/Applications/tart.app/Contents/MacOS/tart`；读 `tart --version`，低于 2.41 时提示升级但不阻止使用。
- `TartClient`：每个子命令一个方法，拼参数、跑进程、解析 JSON；短命令 30 秒超时，`list` / `get` 10 秒；返回结构化错误（退出码 + 原始输出）。
- `RunLauncher`：用 `Process` 拉起 `tart run`，输出写日志文件（不用管道），工作目录设成虚拟机目录（Tart Manager 发现 tart 在某些路径下会把 `control.sock` 建到当前目录）；同一台虚拟机启动中禁止重复启动；App 退出不结束子进程。
- `Inventory`：轮询 `tart list --format json`，可见时 3 秒一次；状态以 tart 输出为准，不自己猜。
- `JobQueue`：拉取、推送、克隆、新建、导入导出等长任务，解析进度文本（解析不了就显示不确定进度），可取消（结束子进程并清理半成品，清理规则逐命令在实现时用 tart 实测）。
- `CommandPreview`：所有操作先生成参数数组，同一份数组既用来执行，也用来显示命令，保证预览和实际执行一致。
- `ProfileValidator`：第 2.2 节的冲突规则，纯函数。

### 7.3 数据

- `~/Library/Application Support/Tartkit/profiles.json`：

```json
{
  "version": 1,
  "vms": {
    "codeedge-sequoia": {
      "defaultProfileID": "UUID",
      "sshUser": "admin",
      "profiles": [
        {
          "id": "UUID",
          "name": "日常",
          "display": "window",
          "captureSystemKeys": false,
          "recovery": false,
          "suspendable": false,
          "network": { "mode": "nat" },
          "dirs": [],
          "disks": [],
          "rootDisk": { "sync": null, "caching": null },
          "devices": { "audio": true, "clipboard": true, "usbAccessories": true, "trackpad": true, "pointer": true, "keyboard": true },
          "nested": false,
          "serial": { "mode": "off" },
          "rosettaTag": null,
          "provisioning": null,
          "extraArguments": []
        }
      ],
      "snapshots": [ { "name": "codeedge-sequoia.snap-20261118-0700", "note": "装完 Xcode", "createdAt": "2026-11-18T07:00:00+08:00", "originalMAC": "86:44:0f:12:49:26" } ]
    }
  }
}
```

- 按虚拟机名字关联。在 Tartkit 里重命名时同步改键；在终端里改名的，下次刷新发现原名消失、新名出现且 MAC 相同，就把配置迁过去。
- 仓库密码由 `tart login` 自己存钥匙串；首次启动设置的密码存 Tartkit 的钥匙串条目（传统登录钥匙串，service `com.seaony.Tartkit`，不设 `kSecUseDataProtectionKeychain`）。
- 原子写；`version` 用于以后迁移。

## 8. 里程碑与验收

每个里程碑结束：`make build`、`make test` 通过，按本节逐条手动验收，结果写进 `docs/ACCEPTANCE.md`（通过 / 不通过 + 现象 + 实测数据）。

**验收安全底线**：本机的 `codeedge-sequoia` 是要一直保留的虚拟机，绝不能删除、重装、替换磁盘、重新生成序列号或用 `--overwrite` 覆盖。删除、覆盖、替换磁盘、快照恢复这类操作只在它的克隆副本（如 `codeedge-test`）上测。

- **M0 工程骨架**：XcodeGen 工程、Makefile、菜单栏图标和空面板、`TartLocator`。验收：面板显示「tart 2.41.1」；把 tart 路径改成不存在时显示安装指引。
- **M1 列表与启停**：面板卡片 / 列表、`tart list` 轮询、按默认参数启动、停止、强制停止、挂起、显示窗口、复制 IP、运行日志。验收：启动 `codeedge-sequoia` 后状态 3 秒内变绿；退出 Tartkit 虚拟机继续运行；终端里 `tart run` 起的虚拟机面板也能停掉。
- **M2 管理窗口与配置**：侧栏、概览、`tart set` 全部参数、重命名、删除、IP 解析方式、SSH 和屏幕共享入口。
- **M3 启动配置**：第 5 节全部参数、冲突校验、命令预览、多套配置、临时调整。验收：每个参数至少在一台虚拟机上实际启动一次，并核对预览命令和实际进程参数一致（`ps -o args`）。
- **M4 新建与传输**：新建（IPSW、Linux）、克隆、拉取、推送、导入、导出、任务列表与取消。
- **M5 存储与仓库**：镜像缓存列表、清理、`TART_HOME`、自动清理设置、仓库登录登出。
- **M6 快照**：创建、恢复（含 MAC 还原）、删除、备注。
- **M7 打磨与发布**：中英文、深浅色、键盘操作、App 图标、发布流程。

## 9. 测试方式

- 单元测试（Swift Testing）：参数拼装、冲突校验、JSON 解析、进度解析、配置迁移；`TartClient` 通过协议注入假实现，不依赖真 tart。
- 集成验证：用真 tart 和克隆出来的测试虚拟机手动验收，记进 `docs/ACCEPTANCE.md`。
- 不写 UI 自动化、快照、视觉回归测试；界面由用户手动验收。

## 10. 工程约束

- 一切虚拟机操作只通过 tart 命令行完成，不直接改 `~/.tart` 里的文件（只读 `config.json` 取 `memorySizeMin` 这类 tart 没输出的字段）。
- 不吞 tart 的报错：界面上的错误提示要带 tart 原始输出。
- 传给 tart 的参数一律用参数数组，不拼 shell 字符串；只有「在终端中打开」这类场景才生成 shell 命令，并做引号转义。
- 代码注释用简短中文，提交信息一句话中文。

## 11. 决定记录

已自行决定（2026-11-18）：

1. 形态：菜单栏面板 + 管理窗口。只做面板放不下完整的启动参数和镜像管理；只做窗口又丢了 Diskit 那种随手点开的轻快。
2. 不内置 tart：许可和行为一致性两方面考虑，见第 1 节。
3. 快照用本地克隆不用导出：克隆秒级、几乎不占空间，导出要拷整盘。
4. 最低 macOS 26：与 Diskit 一致，复用同一套界面规范和发布流程。
5. GitHub 仓库 `Seaony/Tartkit` 先建为私有，要公开发布时再决定是否像 Diskit 那样拆出公开的发布仓库。

## 12. 参考资料

- tart 官方仓库：https://github.com/openai/tart ，文档：https://tart.run
- tart 参数校验源码：`Sources/tart/Commands/Run.swift`、`Sources/tart/Commands/Clone.swift`
- Softnet：https://github.com/cirruslabs/softnet
- tart-guest-agent：https://github.com/cirruslabs/tart-guest-agent
- Tart Manager：https://github.com/AlexandrPkhm/TartManager
- Tartellette：https://github.com/pbosetti/Tartellette
- Tart Oven：https://github.com/vbnin/tart-oven
- Diskit 界面与工程规范：Diskit 仓库的 `PLAN.md`、`docs/DESIGN.md`、`AGENTS.md`

## 变更记录

- 2026-11-18：初版。
- 2026-11-18：M0 已构建。手动指定的 tart 路径优先，失效时就地显示安装和设置入口。逐段实测记录见 docs/ACCEPTANCE.md。
- 2026-11-18：移除系统盘只读配置。Tart 2.41.1 的系统盘传入 ro 后客机仍可写，附加盘的只读标志和拒绝写入行为已实测。
- 2026-11-18：M1 接通真实库存、启停和运行日志。独立的命令行监视器在应用退出后继续记录结果。
- 2026-11-18：M2 接通管理窗口、配置、连接和删除。运行状态以提交前重新读取的结果为准。
- 2026-11-18：M3 完成七组启动配置、校验、预览和临时启动。各参数的实机证据和上游行为记入 docs/RUN-CHECKS.md。
- 2026-11-18：M4 接通新建与传输、可取消任务和 Finder 文件拖入。经保存面板确认后直接导出到所选路径。
- 2026-11-18：M5 接通存储、清理和仓库。确认删除虚拟机后逐台按名单执行，缓存清理走原生 prune。
- 2026-11-18：M6 快照可在停止状态创建、恢复并还原 MAC，支持备注、删除和恢复失败后的单独修复。
- 2026-11-18：M7 接入中英文、键盘命令与真实后台窗口验证。语言及排版验收见 docs/LOCALIZATION-CHECKS.md。
- 2026-11-18：按实机反馈改用系统设置页签和 Diskit 的右侧小号 switch。仓库登录、占用和手动清理集中在管理窗口。面板焦点归属到单个可选行或卡片。
