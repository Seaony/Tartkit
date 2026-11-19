# 新建虚拟机验收

## 当前窗口

新建页顶部是搜索框，下面分为预装 macOS、官方 IPSW、Linux、自定义四排，没有底栏。卡片宽 120 pt、高 92 pt、间距 8 pt。528 pt 的可见区能露出第五张卡片 16 pt；官方镜像的 61 个版本从新到旧共用一排。搜索框与四排自然高度为 620 pt，排间距 24 pt，无外层竖向滚动。

- 初开没有预选，焦点在搜索框，Return 不会进入。搜索按分组名、标题、说明和代号过滤，Return 进入第一个匹配项。下键从搜索框进入卡片，方向键移动，Return 进入；单击卡片直接进入表单。焦点框只在键盘移动后显示。移到第 17 张官方卡片后，横向偏移为 1,640 pt；返回后选择和偏移均保留。模型测试覆盖同排、换排、短行、禁用项和空选择。
- 中文真实窗口截图为每种外观各 6 张。`/tmp/tartkit-ui-preview/create-v3/` 中的 picker、selected-official、macos、official、clone、profile 依次是未选、官方镜像横滚选中、预装 macOS 表单、官方 IPSW 表单、克隆、启动配置。`compare-smb.png` 并排展示从当前源码离线渲染的 Diskit SMB 表单与 Tartkit。
- 两侧表单都采用 576 pt 窗宽、44 pt 类型图标、14 pt semibold 标题、11 pt 说明。内容两侧各 28 pt，分区标题 12 pt，圆角 10 pt、边线 0.5 pt；行内侧 14 pt、上下 8 pt、内容至少 28 pt。左标签固定 110 pt、13 pt 字，输入框 28 pt。底栏分隔线左右缩进 28 pt、按钮区边距 20 pt。新的窗口隐藏可见标题，读屏保留窗口名称。
- 六种传输表单（新建、克隆、拉取、推送、导入、导出）和启动配置的画面、启动方式、网络、共享、磁盘、设备、高级七页均已对齐。其他覆盖项为硬件修改及其二次确认、IP 解析、客机命令、仓库登录、清理确认、快照新建/备注/恢复/删除、虚拟机改名/删除。
- 预装 macOS 表单内容约 360 pt、官方 IPSW 471 pt、克隆 627 pt。自定义镜像、高级启动参数及多行推送封顶 680 pt；标题和操作栏固定，正文可滚。90 项清理与删除确认的实测高度也均为 680 pt。替换磁盘、重置序列号、清理和删除保留各自原有确认条件，合法后 Return 可执行。

看图后再调整了三处。种类说明与分段控件右缘对齐；启动配置和修改硬件按虚拟机系统显示类型图标，其他操作沿用 44 pt 的 Phosphor 图标。七个启动配置页中，画面、启动方式和网络删去了与标签同名的分区标题。最终画面页内容高 508 pt，本轮仅更新 macos-light、profile-light 和 profile-dark 三张。

## 前两版的来源与表单验收

- 实测的 VirtualMac2,1 清单含 61 条记录。测试覆盖按大版本取最新、宿主与来宾的大版本比较、请求失败、Application Support 缓存复用和读写日志。缓存刷新失败时「官方安装镜像」只留最新版本，预装与自定义入口仍可用。
- 所有来源均核对了任务参数。名称遇到本地虚拟机、快照或排队中的同名任务时自动加序号。清空名称后预览仅显示 `<名称>`，无法新建或复制执行命令。自定义镜像与普通克隆均拒绝以连字符开头的来源，防止把帮助输出误认为创建成功。
- 预装 macOS 的种类说明按 Cirrus Labs 模板核对；四套 Xcode 镜像均有 latest 标签。本次按要求只实际下载预装 Ubuntu。官方 IPSW 与空盘保留创建后改名流程。[macOS 镜像模板](https://github.com/cirruslabs/macos-image-templates) · [Linux 镜像模板](https://github.com/cirruslabs/linux-image-templates)
- 中文浅色和深色各 6 张真实窗口图。目录为 `/tmp/tartkit-ui-preview/create-redesign/`，文件名分别是 picker、all-versions、macos、official、custom-url、empty-name。四列卡片高 92 pt，展开后按大版本分组。定向键盘测试在模拟宿主 macOS 26 时跳过禁用版本，回车选到 26.6.2（25G83），离线时回车选到最新版本。

## 第二版看图后调整（3284d52）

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
