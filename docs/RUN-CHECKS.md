# M3 启动参数实测

## Linux、网络、磁盘和显示

宿主机运行 macOS 27.2、Tart 2.41.1。测试机是单独目录内的 `tartkit-test-spike-ubuntu`。每组用仓库中的 `Profile.runArguments` 生成实际进程参数，用 `CommandPreview.render` 生成预览。对启动后的 PID 读取 `ps -ww -o args=`，再用 `KERN_PROCARGS2` 对照预览还原出的参数边界，包括带空格的共享路径。下表各组预览与进程参数均一致。

成功启动的每组都从 `tart get` 读到 `Running: true`，持续运行超过 5 秒后执行 `tart stop`。表中耗时是从创建进程到首次观测到运行的时间。测试中未打开宿主机窗口。

| 实测配置 | PID | 观测结果 |
| --- | ---: | --- |
| NAT、`--no-graphics` | 41815 | 0.240 秒，正常停止 |
| `--no-audio --no-clipboard --no-usb-accessories --no-pointer --no-keyboard --nested --serial` | 41910 | 0.242 秒，Tart 输出创建了 PTY |
| `--net-host`、带名称、空格、`ro,tag=specimen` 的共享目录、`--rosetta tartkit-rosetta`、附加盘 `ro,sync=none`、系统盘 `sync=fsync,caching=cached` | 42007 | 0.241 秒，宿主机已安装 Rosetta |
| 系统盘 `ro,sync=full,caching=uncached`、`--serial-path` 使用新建的 PTY | 46101 | 0.237 秒，串口参数正确；系统盘只读保护不通过，见下文 |
| `--net-bridged en0`、系统盘 `sync=none,caching=automatic` | 42247 | 0.235 秒，网卡由 Tart 枚举 |
| 额外参数 `--net-fd 5`，父进程传入一端 Unix 数据报套接字 | 42461 | 0.238 秒，FD 可用。图形界面的额外参数输入框本身不能创建这对套接字 |
| `--vnc-experimental` | 42570 | 0.238 秒，日志给出 VNC 地址 |
| `--vnc --no-graphics` | 42767 | 0.239 秒，日志给出 VNC 地址 |
| `--disk nbd://127.0.0.1:64189/sample:ro` | 43721 | 0.238 秒，只读 8 MiB NBD 服务实际接受连接，停止后断开 |
| `--disk` 指定同一缓存磁盘的普通文件副本、只读 | 45094 | 0.678 秒，正常停止 |

两个 VNC 用例对子进程设置 `CI=1`。Tart 2.41.1 在这种环境下会打印地址，跳过打开「屏幕共享」。NBD 服务仅绑定本机回环地址，已关闭。

另用 8 MiB 临时磁盘验证附加盘只读，PID 52570 的实参包含 `--disk …/probe.img:ro`。客机 `lsblk -b -o NAME,SIZE,TYPE,RO,MOUNTPOINT` 返回 `vdb 8388608 disk 1`，`blockdev --getro /dev/vdb` 返回 1。核对设备容量后用 root 对该盘试写 512 字节，`dd` 以 1 退出，报错 `Operation not permitted`。已停止测试机并删除临时磁盘。

### 两项上游行为

- **系统盘只读不通过。** PID 46101 的实参是 `--root-disk-opts ro,sync=full,caching=uncached`。客机启动后用 `tart exec` 读取 `lsblk -o NAME,TYPE,RO,MOUNTPOINT`，系统盘 `vda` 与挂载到 `/` 的 `vda1` 均返回 `RO=0`。该版本 Run.swift 解析系统盘选项后向 VM 传了 sync 和 caching，未传 readOnly。Tartkit 已移除系统盘只读开关，只保留同步方式和缓存设置。
- **按 OCI 镜像名附加磁盘不通过。** `--disk ghcr.io/cirruslabs/ubuntu:latest:ro` 两次返回退出码 1，`VZErrorDomain Code=2: The storage device attachment is invalid.` 两次分别在启动时、启动 0.65 秒后开始轮询。使用另一个本机 registry 的已缓存镜像测试只读和读写也均报相同错误。用 APFS 复制后把该盘当作普通文件传入，可成功启动。以上测试全部复用首次拉取的缓存。

### 只核对参数和拒绝路径

| 项目 | 实际检查 | 尚待验证 |
| --- | --- | --- |
| 默认窗口、`--capture-system-keys` | PID 41805、41811 在 Tart 进入 main 前由系统暂停，`ps` 状态均为 T，进程参数核对后直接结束 | 真窗口、系统快捷键是否发送给客机，需用户操作 |
| `--net-softnet`、allow、block、expose、control-fd | PID 47437，两个允许网段、一条拦截、两组端口和 FD 7 均与预览一致 | 宿主机未安装 softnet，真实收发和权限留给用户 |
| 块设备只读 | PID 47442，在进入 main 前暂停，核对 `--disk /dev/tartkit-test-block:ro` | 真实设备、授权和挂载留给用户 |
| Linux 的 `--no-trackpad`、`--suspendable` | PID 45297、45308 均退出 64，分别提示该参数仅适用于 macOS、只有 macOS 虚拟机能挂起。本次 Ubuntu 配置无机器标识 | macOS 成功路径使用独立克隆机验证 |
