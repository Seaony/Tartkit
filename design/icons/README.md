# Tartkit 系统图标

`src/icons.js` 包含系统与虚拟机来源的 15 个图形。macOS、通用 Linux 和三个 Linux 发行版共用显示器底座，Ubuntu 24.04 与 22.04 共用一份资源。通用 Linux 用青瓷色底座和企鹅剪影，供未记录发行版的虚拟机使用。`manifest.json` 记录各图形的默认色，色值和深色提亮方法沿用 Diskit。引擎和原生导出适配器沿用 Diskit 类型图标的实现，版权声明见 `LICENSE`。

## 重新导出

在仓库根目录运行：

```sh
scripts/export-icons.sh
```

需要 Node.js 18 或更新版，以及开发用的 `sharp`、`xml-js`。脚本默认使用本机已捆绑的模块，其他环境用 `TARTKIT_NODE_MODULES` 指向包含这两个模块的 `node_modules` 目录。离线导出不需要启动浏览器。

每个图形仅导出默认色的浅色与深色 SVG，保存到 `App/Assets.xcassets/SystemIcon-<名字>.imageset/`。图像集保留矢量，深色走 Xcode 的 luminosity appearance。两张总览在 `preview/`，以 2× 分辨率显示 120 × 92 pt 圆角卡片和 30 pt 图标。

按 Diskit 第五批面板预览的 SMB 图标校准占位。显示器底座含描边在 30 pt 图框中约宽 29 pt，供同一尺寸的系统卡片直接使用。

## 检查

生成额外的 24 pt 与 48 pt 深浅检查图，并用 Xcode 编译整个资产目录：

```sh
check_dir=$(mktemp -d)
scripts/export-icons.sh "$check_dir"
mkdir "$check_dir/actool"
xcrun actool --compile "$check_dir/actool" --platform macosx \
  --minimum-deployment-target 26.0 --output-format human-readable-text \
  --notices --warnings "$PWD/App/Assets.xcassets"
```
