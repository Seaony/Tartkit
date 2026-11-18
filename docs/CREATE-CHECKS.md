# 新建虚拟机验收

## 来源与表单

- 实测的 VirtualMac2,1 清单含 61 条记录。测试覆盖按大版本取最新、宿主与来宾的大版本比较、请求失败、Application Support 缓存复用和读写日志。缓存刷新失败时「官方安装镜像」只留最新版本，预装与自定义入口仍可用。
- 所有来源均核对了任务参数。名称遇到本地虚拟机、快照或排队中的同名任务时自动加序号。清空名称后预览仅显示 `<名称>`，无法新建或复制执行命令。自定义镜像与普通克隆均拒绝以连字符开头的来源，防止把帮助输出误认为创建成功。
- 预装 macOS 的种类说明按 Cirrus Labs 模板核对；四套 Xcode 镜像均有 latest 标签。本次按要求只实际下载预装 Ubuntu。官方 IPSW 与空盘保留创建后改名流程。[macOS 镜像模板](https://github.com/cirruslabs/macos-image-templates) · [Linux 镜像模板](https://github.com/cirruslabs/linux-image-templates)
- 中文浅色和深色各 6 张真实窗口图。目录为 `/tmp/tartkit-ui-preview/create-redesign/`，文件名分别是 picker、all-versions、macos、official、custom-url、empty-name。四列卡片高 92 pt，展开后按大版本分组。定向键盘测试在模拟宿主 macOS 26 时跳过禁用版本，回车选到 26.6.2（25G83），离线时回车选到最新版本。

## 看图后调整

两步的内容宽均为 576 pt，标题和操作栏固定。首屏与展开版本的内容高均为 680 pt，预装 macOS 表单按内容高 419 pt，官方 IPSW 545 pt，自定义地址 608 pt。已覆盖首屏、展开、预装 macOS 的中文浅深色共 6 张窗口截图。Retina 截图含系统标题栏，所以分别为 1152×1424 和 1152×902 像素。在独立 SwiftUI 窗口对初开页面发回车，WindowServer 采到 25 个单调递减的窗框高度，从 712 pt 到 450 pt。返回也经过中间高度，回到首屏允许范围。

宿主 27.2 已实际安装并启动来宾 27.2.1，因此所有官方版本卡和预装卡统一按大版本判断，小版本更新仍能选择。示例数据中 26 系列宿主可选 26.6.2，27 系列卡片全部置灰。[安装实测](IPSW-CHECKS.md)

Ubuntu 24.04 与 22.04 标为长期支持版，Debian、Fedora 标为最新版。组标题注明这四种预装镜像的用户名和密码都是 admin。上游工作流为各镜像选择相应 cloud-init；两份配置都如此设置。下面的 Ubuntu 实测通过客机代理读取系统版本，未进行口令登录。[构建配置](https://github.com/cirruslabs/linux-image-templates/blob/main/.github/workflows/images.yml) · [Ubuntu 账户配置](https://github.com/cirruslabs/linux-image-templates/blob/main/cloud-init/user-data.distro-with-admin-group) · [Debian 和 Fedora 账户配置](https://github.com/cirruslabs/linux-image-templates/blob/main/cloud-init/user-data.distro-without-admin-group)

## Ubuntu 24.04 预装系统

2026-11-18 用 Tart 2.41.1 实测通过。隔离的 `TART_HOME=/tmp/tartkit-tart-home-create-ubuntu` 开始时库存为空，关闭自动清理。新建来源 `CreateSource.linux(.ubuntu2404).draft()` 给出默认名 `ubuntu-24.04`。将名称改为 `tartkit-test-ubuntu`，把表单生成的请求交给生产 `JobQueue`，只执行一次以下命令。[Cirrus Labs 官方 Ubuntu 镜像](https://github.com/cirruslabs/linux-image-templates/pkgs/container/ubuntu)

```sh
tart clone ghcr.io/cirruslabs/ubuntu:24.04 tartkit-test-ubuntu --concurrency 4 --prune-limit 0
```

- **下载与创建通过。** Tart 报告压缩数据 3.1 GB，任务进度经过 30%、50%、80% 和 91%，随后进入 NVRAM 阶段。第 212.27 秒确认队列状态为成功、退出码为 0。测试机配置为 4 核、4096 MB 内存、20 GB 磁盘，实际占用 5.253 GB。缓存摘要为 `sha256:a0f77b078f36425ab26d1be86a9a2d4523a8be5502a8357c231ff76aee6e1d08`。
- **启动及版本通过。** 以 `tart run tartkit-test-ubuntu --no-graphics` 启动，0.21 秒后读到 `running`，8.62 秒后客机代理返回地址。用 `tart exec` 读取客机的 `/etc/os-release`，得到 `PRETTY_NAME="Ubuntu 24.04.5 LTS"`、`VERSION_ID="24.04"` 和 `ID=ubuntu`，`uname -m` 返回 `aarch64`。
- **清理通过。** 使用正常停止命令后回读 `stopped`，删除测试机后确认本地列表为空。已删除整个隔离目录与下载缓存，并在进程结束后确认目录和该机的运行进程均已消失。

这次从来源模型、表单和任务队列进入真实 Tart。窗口操作沿用独立的界面验收，未模拟宿主机点击。
