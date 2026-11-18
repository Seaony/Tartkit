# 首次安装与自动配置验收

2026-11-18，在 macOS 27.2 宿主机上使用 Tart 2.41.1 和 M7 的 Debug 构建。Apple 的恢复镜像目录为这台机器返回 macOS 27.2.1（26B131）。Tartkit 具有读取恢复镜像元数据所需的 `com.apple.security.virtualization` 权限。

## 新建

表单中的最终名称为 `tartkit-test-ipsw`。队列先用独占的临时名称安装，成功后再改为最终名称，避免覆盖同名虚拟机。虚拟机和缓存都在专用临时目录，自动清理已关闭。进程实际使用的临时后缀为 `07d481`。

```sh
tart create tartkit-test-ipsw.tartkit-07d481 --from-ipsw latest --disk-size 50 --disk-format raw
# 仅在安装成功后执行，本次中断前未执行该步
tart rename tartkit-test-ipsw.tartkit-07d481 tartkit-test-ipsw
```

任务于 07:52（太平洋时间）开始，Tart 子进程 PID 为 27768。

第一次下载尚未安装。08:31:56 AppKit 记录了菜单栏选择事件，08:31:58 调试进程收到退出请求，返回 `NSTerminateNow`。该次验收使用的单独 AppModel 没有绑定到窗口的退出代理。应用退出时还没有创建最终虚拟机，原 Tart 进程随后也退出，留下 15,358,151,439 字节。临时文件缺少 ZIP 中央目录，第一次任务未执行上面的改名。

同一 Apple 镜像 `UniversalMac_27.2.1_26B131_Restore.ipsw` 的对应偏移与已有文件末尾 64 字节一致。固定服务端 ETag 后以 Range 请求剩余部分，响应为 `206 Partial Content`，范围为 `bytes 15358151439-25595954705/25595954706`。续写发生在原件的 APFS 副本上。

## 从续传好的本地文件安装

文件完整大小为 25,595,954,706 字节，SHA-256 与 Apple 响应中的镜像摘要一致，全部 1,602 个 ZIP 成员 CRC 校验通过。08:48 使用无菜单的调试入口，在应用任务队列中发起一次本地安装。该任务的 `--from-ipsw` 指向已恢复的文件，全程复用此前下载的数据。PID 97002 对应的临时名是 `tartkit-test-ipsw.tartkit-1a186c`。

```sh
tart create tartkit-test-ipsw.tartkit-1a186c --from-ipsw /tmp/tartkit-tart-home-ipsw/acceptance-recovered.ipsw --disk-size 50 --disk-format raw
```

**本地安装和改名通过。** 任务日志记录安装退出码 0、用时 205.226 秒，同一队列执行 `tart rename tartkit-test-ipsw.tartkit-1a186c tartkit-test-ipsw`，退出码 0、用时 0.016 秒。最终名称在隔离虚拟机列表中可见，系统为 Darwin，初始状态为已停止。

首次启动标记已落盘，但该次验收进程在写入标记后挂起。主线程采样显示，`UserDefaults.set` 同步发送通知时等候主队列，而命令预览的通知观察者又要求在主队列执行。改为接收通知后异步更新界面，使用新构建继续检查。只结束了没有子进程的旧验收进程，复用了同一份安装好的磁盘；磁盘标识与修改时间和持久化的标记均相符。

## 无窗口首次启动与来宾验证

**通过。** 将全名设为 `Tartkit Acceptance`、用户名设为 `tartkitcheck`，启用自动登录及远程登录。一次性密码从标准输入交给临时配置。应用调用启动器，Tart PID 为 4597，传入 `--no-graphics` 和 `--provisioning-opts`。读取该机运行锁对应 PID 的 `ps` 输出，只在内存中与启动数组比较。参数相同，应用预览中的密码已遮盖，磁盘的首次启动标记已消耗。

来宾在首次启动后开放 SSH。实际用配置的用户名和一次性密码登录后取得以下结果。

| 来宾检查 | 实际值 |
| --- | --- |
| `id -un` | `tartkitcheck` |
| `sw_vers -productVersion` | `27.2.1` |
| `dscl . -read /Users/tartkitcheck RealName` | `Tartkit Acceptance` |
| `stat -f '%Su' /dev/console` | `tartkitcheck` |

从发起首次启动，到 SSH 验证、停机并检查日志，共 21.3 秒。隔离配置和该存储目录对应的运行日志中均没有明文密码。停机后 `tart get` 返回 4 核、4096 MB 内存、50 GB 磁盘，实际占用 27.337 GB，状态为 `stopped`。已删除这台虚拟机、两个 IPSW 文件、隔离缓存、SSH 辅助文件、测试配置和专属运行日志，并核实临时存储目录已不存在。
