# Tartkit 应用图标

正式图标来自第 2 批 B14（B14-clay-status-light.png）。第 1 批 L01–L20 和第 2 批 B01–B20 均已看过，最终由用户选定 B14。

两批原图及对应提示词保存在各批目录。正式资源/AppIcon-1024.png 为不透明 sRGB 母图，保留方形画布。应用的各尺寸图标位于 App/Assets.xcassets/AppIcon.appiconset，面板顶栏和关于页都通过 NSWorkspace 读取系统为应用显示的图标。

系统显示 App 时会自动裁成圆角，网页和图片不会：README 和宣传图用的 `docs/assets/icon-512.png` 由 `scripts/dmg/render-volume-icon.swift` 按苹果模板（824 主体、185 圆角、投影）从母图导出，`scripts/product-shots.sh` 会顺带重新生成。
