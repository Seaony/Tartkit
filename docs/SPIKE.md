# Tart 2.41.1 实测

2026-11-18 在 macOS 27.2、APFS 上实测，全部写入独立的 `TART_HOME`，关闭自动清理。原始 stdout 和 stderr 合并保存在 `Packages/TartCore/Tests/TartCoreTests/Fixtures/`，进度样例保留控制字符。

## 网卡、IP 和快照

- `tart run tartkit-test-spike-empty --net-bridged=list --no-graphics` 以 64 退出，stderr 给出 `available interfaces: ["en0 (or \"Wi-Fi\")"]`。`net-bridged.txt` 保留完整报错。省略虚拟机名时只报缺少 `<name>`。
- 单次拉取 `ghcr.io/cirruslabs/ubuntu:latest` 显示压缩数据 3.1 GB。本地克隆以 NAT、无窗口启动，磁盘容量 20 GB、实际占用 5.231 GB。`tart ip <名字> --wait 15 --resolver dhcp|arp|agent` 均返回 `192.168.64.3`，分别耗时 0.01、0.03、0.34 秒。此 Ubuntu 镜像已具备客户端代理。正常停止后 `get` 返回 `stopped`。
- `tart clone tartkit-test-spike-empty tartkit-test-spike-empty.snap-20261118-070000` 成功，`list` 可见完整点号名。把原机 CPU 从 4 改成 2 后用快照覆盖，CPU 恢复为 4，MAC 从 `3a:c1:ff:b5:d7:e1` 变为 `ce:71:b5:fb:9b:55`。执行 `set --mac` 恢复原地址，已删除快照和此测试机。
- `get` 的 `Size` 是以 GB 表示的字符串，`list` 的 `Size` 是整数。样例在 `spike-get.json`、`spike-list.json`。

## 任务输出与取消

在子进程已创建临时目录、写入目标或打印传输阶段后发送 SIGTERM，等待退出，再查看临时目录、虚拟机列表和仓库内容。六项均以信号 15 退出。表中「临时」指 `TART_HOME/tmp`。

| 命令 | 成功时的实际文本 | 收到 SIGTERM 后的状态 |
| --- | --- | --- |
| create --linux | 空输出 | 临时目录多一个 UUID，虚拟机列表无新目标 |
| clone | 本地源、已缓存的 Ubuntu 源均为空输出 | 临时目录多一个 UUID，目标名未创建 |
| import | 只有 `importing...` | 留下 UUID 临时目录，目标名未创建 |
| export | 只有 `exporting...` | 目标文件已创建，中断时为 0 字节。成功导出的同一空盘归档为 740006 字节 |
| pull | manifest、压缩大小、百分比、NVRAM | 留下 32 位十六进制名的临时目录，缓存没有新标签 |
| push | config、disk、百分比、NVRAM、manifest | 本机无新文件；本机仓库留下上传目录和配置层，未生成 manifest 或标签 |

SIGINT 单独实测时，新建、克隆、导入和拉取退出 1，新临时目录均已清走。导出、推送收到 SIGINT 后仍继续，分别在 0.33、0.44 秒内以 0 退出，产生完整归档和 manifest。取消请求可能赶上任务完成，应等待实际退出结果。最终实现直接写保存面板选定的位置。取消时清除本任务新建的不完整归档；用户已确认覆盖的旧文件可能已被部分写入，任务会提示这一后果。不同 Tart 进程共享临时目录，队列清理只能针对本任务拥有的文件。

拉取与推送的百分比使用 ANSI 光标上移、回车、清行后重写。Linux 新建、本地克隆、导入、导出的样例没有百分比，适合显示不定进度。上述新建样例使用 Linux 空盘；IPSW 的创建记录见最终验收。

## 镜像仓库与清理

`registry:2` 容器只监听回环地址的临时端口，使用 bcrypt htpasswd 校验。用标准输入提供密码完成 `tart login --insecure`，推送 1 GB 稀疏 Linux 测试机并拉回同一标签，`list --source oci` 同时列出标签行和摘要行。`logout` 成功，再次推送在配置层返回 HTTP 401。测试后删除了容器和它的匿名卷。

在单独的空目录新建 1 GB Linux 测试机，`prune --entries vms --older-than 1` 保留当日访问的机器，`--older-than 0` 将它清除，`list --format json` 返回空数组。

## 系统盘与附加盘的只读行为

在 Ubuntu 客机内用 `lsblk -o NAME,TYPE,RO,MOUNTPOINT` 检查，传入 `--root-disk-opts ro,sync=full,caching=uncached` 的系统盘 `vda` 和根分区 `vda1` 均为 `RO=0`。Tart 2.41.1 的 `Run.swift` 解析了系统盘选项，只把同步方式和缓存模式传给虚拟机。Tartkit 因此移除了系统盘只读开关。

另一次用 `--disk probe.img:ro` 挂入新建的 8 MiB 测试盘。客机列出 `vdb 8388608 disk 1`，`blockdev --getro /dev/vdb` 返回 1。用 root 写入这个测试盘的首个 512 字节，内核拒绝了写入，`dd` 输出 `Operation not permitted` 并以 1 退出。附加盘只读开关保留。
