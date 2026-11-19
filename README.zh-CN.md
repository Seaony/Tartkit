<div align="center">

<!-- source-only -->
<img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="112" alt="Tartkit">
<!-- /source-only -->
<!-- public-only <img src="docs/assets/icon-512.png" width="112" alt="Tartkit"> -->

# Tartkit

在 Mac 菜单栏管理本机的 macOS 和 Linux 虚拟机。Tartkit 用 Tart 命令行工具运行虚拟机，也能读取 Tart 存储目录里已有的虚拟机。

**Apple 芯片 · macOS 26 或更高版本**

[发布页](https://github.com/Seaony/Tartkit/releases) · [English](README.md) · **简体中文**

</div>

## 快速开始

1. 首个 DMG 发布后，从发布页下载安装包，打开后把 Tartkit 拖进「应用程序」。[发布页](https://github.com/Seaony/Tartkit/releases)
2. 如果还没安装 Tart，按官方指引安装。如果 Tartkit 找不到已安装的 Tart，可以在「设置 › 通用」中指定可执行文件。[Tart 安装指引](https://tart.run/quick-start/)
3. 打开 Tartkit，点击菜单栏图标。可以选一台已有的虚拟机，也可以点 **＋**，选好系统后设置新虚拟机。

## 虚拟机来源

| 来源 | 可选项 |
| --- | --- |
| 预装 macOS | Golden Gate、Tahoe、Sequoia、Sonoma |
| 全新安装 macOS | 官方安装镜像、本地 IPSW 文件或 IPSW 下载地址 |
| Linux | Ubuntu 24.04 和 22.04、Debian、Fedora，也可以建空白虚拟机并挂载 ARM64 安装 ISO |
| 自定义镜像 | 从 OCI 仓库克隆镜像 |

需要升级宿主机才能用的 macOS 版本会在系统选择页禁用。

## 管理虚拟机

- 在菜单栏看虚拟机状态、启动或停止虚拟机。虚拟机开启相应服务后，可以从面板打开 SSH 或屏幕共享连接。
- 从管理窗口打开虚拟机的「设置」，可修改 CPU、内存、显示、网络、共享目录和附加磁盘。修改硬件前请先停止虚拟机。「用临时设置启动…」的修改只对这次启动生效。
- 改动虚拟机前先建快照，需要时再恢复。支持导入和导出 `.tvm` 归档，也可以用 OCI 仓库拉取和推送镜像。
- 查看镜像缓存、选择存储位置，或查看单台虚拟机的启动日志。

支持浅色和深色外观、简体中文和英文，也可以设为开机自动启动。

在「设置 › 通用」管理自动更新。在「设置 › 关于」检查更新，或在 Finder 中打开诊断日志目录。

## 本地数据

虚拟机设置和诊断日志保存在这台 Mac 上。选择保存的首次启动密码存入 macOS 钥匙串。

<!-- source-only -->
## 从源码构建

用带 Swift 6.2 或更新版本的 Xcode，并安装 XcodeGen。下面两条命令在 Tartkit 源码目录里运行。

```sh
make build
make test
```
<!-- /source-only -->

## 致谢

Tartkit 用 Tart 创建和运行虚拟机。界面功能图标使用 480 Design 的 Solar Linear。[Tart](https://tart.run/) · [第三方许可](docs/THIRD_PARTY_NOTICES.md)
