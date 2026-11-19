import AppKit
import SwiftUI

// 直接读取编译过的英文资源，使用 AppKit 的控件和系统字号测量。
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let english = Bundle(url: directory.appendingPathComponent("en.lproj"))!
let locale = Locale(identifier: "en_US")
var checks = 0
var failures: [String] = []

func require(_ condition: Bool, _ message: String) {
    if !condition { failures.append(message) }
}

func localized(_ key: String, _ values: CVarArg...) -> String {
    let format = english.localizedString(forKey: key, value: nil, table: nil)
    return withVaList(values) { NSString(format: format, locale: locale, arguments: $0) as String }
}

func widthOf(_ text: String, font: NSFont) -> CGFloat {
    (text as NSString).size(withAttributes: [.font: font]).width
}

func fits(_ text: String, font: NSFont, width: CGFloat) {
    let actual = widthOf(text, font: font)
    require(actual <= width, "\(text) 需要 \(actual) pt，可用 \(width) pt")
    checks += 1
}

func segments(_ keys: [String], width: CGFloat) {
    let labels = keys.map { localized($0) }
    let picker = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: nil, action: nil)
    picker.segmentStyle = .rounded
    let actual = picker.fittingSize.width
    require(actual <= width, "\(labels.joined(separator: " / ")) 需要 \(actual) pt，可用 \(width) pt")
    checks += 1
}

let bodyFont = NSFont.systemFont(ofSize: 13)
let buttonFont = NSFont.systemFont(ofSize: 13, weight: .medium)
let managerWidth: CGFloat = 760 - 270
segments(["概览", "快照", "共享目录", "日志"], width: managerWidth - 40)
let launchTabs = ["画面", "启动方式", "网络", "共享", "磁盘", "设备", "高级"]
let launchTabWidth: CGFloat = (576 - 2 * 28 - 2 * 3 - 6 * 2) / 7 - 2 * 4
for key in launchTabs {
    fits(localized(key), font: .systemFont(ofSize: 12.5, weight: .medium), width: launchTabWidth)
}
let vmSettingsTabWidth: CGFloat = (576 - 2 * 28 - 2 * 3 - 7 * 2) / 8 - 2 * 1
for key in ["硬件"] + launchTabs {
    fits(localized(key), font: .systemFont(ofSize: 12.5, weight: .medium), width: vmSettingsTabWidth)
}
let storageCard = managerWidth - 2 * 20 - 2 * 14
let ruleTitleWidth = widthOf(localized("清理范围"), font: bodyFont)
segments(["缓存", "不常用虚拟机"], width: storageCard - ruleTitleWidth - 2 * 12)
// 系统设置标签位于窗口工具栏。离屏布局后检查三个标签均未收入溢出菜单。
let settingsWidth: CGFloat = 560
let settingsTabs = NSTabViewController()
settingsTabs.tabStyle = .toolbar
for key in ["通用", "存储", "关于"] {
    let page = NSViewController()
    page.view = NSView()
    let tab = NSTabViewItem(viewController: page)
    tab.label = localized(key)
    tab.image = NSImage(size: NSSize(width: 24, height: 24))
    settingsTabs.addTabViewItem(tab)
}
let settingsWindow = NSWindow(contentViewController: settingsTabs)
settingsWindow.setContentSize(NSSize(width: settingsWidth, height: 240))
settingsTabs.view.layoutSubtreeIfNeeded()
let visibleTabs = settingsWindow.toolbar?.visibleItems ?? []
require(visibleTabs.map(\.label) == ["General", "Storage", "About"], "设置窗口工具栏有缺失、折叠或未翻译的标签")
require(visibleTabs.allSatisfy { $0.image != nil }, "设置窗口工具栏标签缺少图标")
require(localized("版本 %@ · 构建 %@", "0.1.0", "1") == "Version 0.1.0 · Build 1", "关于页版本和构建号格式错误")
checks += 3
let settingsRow = settingsWidth - 2 * 20 - 2 * 14
fits(localized("打开登录项设置"), font: buttonFont, width: settingsRow - 2 * 14)
fits(localized("tart 可执行文件"), font: bodyFont, width: settingsRow - 340 - 2 * 12)
fits(localized("停止超时"), font: bodyFont, width: 110)
let reopenWidth = widthOf(localized("立即重新打开"), font: buttonFont) + 2 * 14
fits(localized("重新打开 Tartkit 后生效"), font: .systemFont(ofSize: 11), width: settingsRow - reopenWidth - 8)
for key in ["跟随系统", "浅色", "深色"] {
    fits(localized(key), font: bodyFont, width: settingsRow - 110 - 12 - 22)
}
for key in ["自动检查更新", "自动下载并安装"] {
    fits(localized(key), font: bodyFont, width: settingsRow - 48)
}
let aboutActions = ["检查更新", "显示日志"].map { widthOf(localized($0), font: buttonFont) + 14 + 6 + 2 * 14 }
require(aboutActions.reduce(8, +) <= settingsWidth - 2 * 20, "关于页的检查更新和显示日志按钮无法同排")
checks += 1

// 四组各自横向滚动，四张完整卡片后留出第五张的边缘。
let sourceStripWidth: CGFloat = 576 - 2 * 24
let sourceTileWidth: CGFloat = 120
let sourceTileText = sourceTileWidth - 2 * 10
func fitsSourceTile(_ value: String, size: CGFloat, weight: Font.Weight) {
    let text = NSHostingView(rootView: Text(verbatim: value).font(.system(size: size, weight: weight)).fixedSize())
    let measured = text.fittingSize.width
    require(measured <= sourceTileText, "\(value) 磁贴文本宽 \(measured) pt，可用 \(sourceTileText) pt")
    checks += 1
}
let tileTitles = ["macOS 27", "macOS 26", "macOS 15", "macOS 14", "Ubuntu 24.04", "Ubuntu 22.04", "Debian", "Fedora"]
    + ["最新版本", "空白磁盘", "IPSW 下载地址", "本地 IPSW 文件", "镜像地址"].map { localized($0) }
for title in tileTitles { fitsSourceTile(title, size: 12, weight: .medium) }
let tileDetails = ["Golden Gate", "Tahoe", "Sequoia", "Sonoma", "macOS · IPSW"]
    + ["长期支持版", "最新版", "从 ISO 安装", "输入 URL", "从本机选择", "从仓库克隆"].map { localized($0) }
for detail in tileDetails { fitsSourceTile(detail, size: 10, weight: .regular) }
let linuxHeading = widthOf("Linux", font: .systemFont(ofSize: 12, weight: .semibold))
fits(localized("预装镜像的用户名和密码都是 admin。"), font: .systemFont(ofSize: 11),
     width: sourceStripWidth - 2 * 4 - linuxHeading - 8)

struct ReleaseList: Decodable {
    struct Release: Decodable { let version: String; let buildid: String; let filesize: Int64 }
    let firmwares: [Release]
}
let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Packages/TartCore/Tests/TartCoreTests/Fixtures/ipsw-virtualmac.json")
let releases = try JSONDecoder().decode(ReleaseList.self, from: Data(contentsOf: fixture)).firmwares
for release in releases {
    let size = (Double(release.filesize) / 1_000_000_000).formatted(.number.locale(locale).precision(.fractionLength(1)))
    fitsSourceTile("macOS " + release.version, size: 12, weight: .medium)
    fitsSourceTile(release.buildid + " · " + size + " GB", size: 10, weight: .regular)
}
let labelColumn: CGFloat = 110
for key in ["名称", "种类", "IPSW 下载地址", "IPSW 文件", "磁盘大小", "磁盘格式", "虚拟机", "来源", "新名称",
            "镜像地址", "远程镜像", "推送目标", "归档文件", "保存位置", "并发数", "自动清理上限", "标签", "分块大小",
            "显示方式", "网络模式", "桥接网卡", "CIDR", "外部端口", "虚拟机端口", "宿主机目录", "挂载标签",
            "同步方式", "磁盘缓存", "镜像文件路径", "块设备路径", "NBD 地址", "串口连接", "串口路径", "全名", "用户名",
            "密码", "额外参数", "命令", "备注（可选）", "解析方式", "等待时间", "CPU", "内存", "磁盘容量", "磁盘镜像", "分辨率", "MAC", "SSH 用户名", "仓库主机"] {
    fits(localized(key), font: bodyFont, width: labelColumn)
}
let detailSection: CGFloat = 576 - 2 * 28 - 2 * 14 - labelColumn - 12
for key in ["纯净", "基础", "含 Xcode", "不开窗口（后台运行）", "内置 VNC（实验）", "仅与本机通信",
            "远程虚拟机镜像", "使用已有串口", "关闭同步", "选择网卡"] {
    fits(localized(key), font: bodyFont, width: detailSection - 22)
}
for key in ["已设置自动登录，未预装额外软件。", "已安装 Homebrew 等工具，不含 Xcode。", "在基础系统上预装 Xcode 和 Flutter，镜像较大。"] {
    fits(localized(key), font: .systemFont(ofSize: 11), width: detailSection + labelColumn + 12)
}
for key in [
    "和 Mac 共用网络上网，局域网里的其他设备连不到这台虚拟机。",
    "直接接入所选网卡所在的局域网，拿到自己的 IP，局域网里的设备可以直接访问它。",
    "只能和这台 Mac 及上面的其他虚拟机通信，不能上网。",
    "能上网，但默认不能访问局域网里的其他设备，隔离更严。需要先安装 Softnet。",
] {
    fits(localized(key), font: .systemFont(ofSize: 11), width: detailSection + labelColumn + 12)
}
let editorTitleWidth: CGFloat = 576 - 2 * 28 - 44 - 2 * 12
fits("macOS 27 Golden Gate", font: .systemFont(ofSize: 14, weight: .semibold), width: editorTitleWidth)
fits(localized("预装系统 · 开箱即用"), font: .systemFont(ofSize: 11), width: editorTitleWidth)
fits(localized("虚拟机设置"), font: .systemFont(ofSize: 14, weight: .semibold), width: editorTitleWidth)
fits(localized("用临时设置启动"), font: .systemFont(ofSize: 14, weight: .semibold), width: editorTitleWidth)
require(localized("上一步") == "Back", "向导的返回按钮译文错误")
fits(localized("搜索系统，例如 Tahoe、Ubuntu、26.1"), font: .systemFont(ofSize: 13), width: 576 - 2 * 24 - 2 * 12 - 15 - 8 - 15 - 8)
require(localized("<名称>") == "<name>", "空名称时缺少英文命令占位符")
require(localized("需要宿主机升级到 macOS %@", "27.2.1").contains("27.2.1"), "升级说明缺少宿主机版本")
require(localized("%lld 个版本", 1) == "1 version" && localized("%lld 个版本", 61) == "61 versions", "版本数量的单复数错误")
checks += 4

// 侧栏选中时用 medium，带计数的行多一个间距和数字宽度。
let sidebarContent: CGFloat = 160 - 2 * 8 - 2 * 8 - 18 - 4
let countWidth = widthOf("1", font: .monospacedDigitSystemFont(ofSize: 13, weight: .medium))
for (key, counted) in [("镜像缓存（侧栏）", true), ("任务", true), ("存储", false), ("仓库", false)] {
    fits(localized(key), font: buttonFont, width: sidebarContent - (counted ? 3 * 8 + countWidth : 2 * 8))
}

// 三列卡片保留两行名称，按连字符或空格断行。
let panel: CGFloat = 380
let panelContent = panel - 2 * 16
let tile = (panelContent - 2 * 8) / 3
let cardText = tile - 2 * 10
for name in ["ubuntu-dev", "sonoma-build", "fedora-linux", "macOS-test", "debian-ci"] {
    fits(name, font: .systemFont(ofSize: 11.5, weight: .medium), width: cardText)
}

let nameFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
require(widthOf("codeedge-sequoia", font: nameFont) > cardText, "本机名称应覆盖两行分支")
fits("codeedge-", font: nameFont, width: cardText)
fits("sequoia", font: nameFont, width: cardText)
checks += 1

let caption = NSFont.systemFont(ofSize: 9)
let smallestCaption = NSFont.systemFont(ofSize: 9 * 0.8)
for key in ["已停止", "已挂起", "运行中", "正在启动", "启动失败", "处理中"] {
    let subtitle = localized(key)
    // 只有原字号确实放不下的状态才按卡片的最小缩放字号测量。
    let font = widthOf(subtitle, font: caption) <= cardText ? caption : smallestCaption
    fits(subtitle, font: font, width: cardText)
}
fits(localized("宽x高"), font: bodyFont, width: 92 - 2 * 10)
fits(localized("自定义"), font: bodyFont, width: 126 - 32)
fits(localized("天数"), font: bodyFont, width: 64 - 2 * 10)
fits("0", font: bodyFont, width: 64 - 2 * 10)
fits("100", font: bodyFont, width: 100 - 2 * 10)

// 安装提示的两个操作可上下排列，此时单个按钮仍须容下完整标题。
let bannerActions = panelContent - 2 * 12 - 16 - 8
for key in ["复制安装命令", "已装在别处？在设置中指定"] {
    fits(localized(key), font: buttonFont, width: bannerActions - 2 * 14)
}

let rowStatus = localized("%@ · %@", localized("运行中"), localized("%lld 核 %@ GB", 4, "5.5"))
let rowTextWidth = panelContent - 2 * 4 - 2 * 8 - 34 - 2 * 10 - 30 - 4
let rowIP = widthOf("192.168.64.3", font: .monospacedDigitSystemFont(ofSize: 10, weight: .regular))
fits(rowStatus, font: .monospacedDigitSystemFont(ofSize: 9, weight: .regular), width: rowTextWidth - rowIP)
let emptyActions = [localized("新建…"), localized("拉取镜像…")].map { widthOf($0, font: buttonFont) + 2 * 14 }
require(emptyActions.reduce(8, +) <= panelContent, "空面板的两个按钮超出可用宽度")
checks += 1

// 同时检验数值顺序、SwiftUI 的 Int32 键及单数/复数资源。
for (cores, expected) in [(1, "1 core"), (8, "8 cores")] {
    require(localized("%lld 核", cores) == expected, expected)
    require(localized("%lld 核 %@ GB", cores, "5.5") == expected + ", 5.5 GB", "小数内存与核心数不匹配")
    checks += 2
}
require(localized("退出码 %d", Int32(7)) == "Exit code 7", "退出码格式错误")
require(localized("已选择 %lld 台虚拟机", 1) == "1 virtual machine selected", "单数选择数量错误")
require(localized("已选择 %lld 台虚拟机", 2) == "2 virtual machines selected", "复数选择数量错误")
require(localized("停用") == "Off" && localized("关闭") == "Close", "停用设备和关闭窗口需要不同的译文")
require(localized("天（单数）") == "day" && localized("天") == "days", "天数单位错误")
require(localized("%lld 秒", 1) == "1 second", "单数超时单位错误")
require(localized("%lld 秒", 30) == "30 seconds", "复数超时单位错误")
require(localized("%@ 启动失败", "ubuntu-dev") == "ubuntu-dev failed to start", "启动失败提示丢失虚拟机名称")
checks += 8

let settingsMenuTranslations = [
    ("设置…", "Settings…"),
    ("用临时设置启动…", "Start with Temporary Settings…"),
    ("复制 IP 地址", "Copy IP Address"),
    ("用 SSH 连接", "Connect via SSH"),
    ("用屏幕共享连接", "Connect via Screen Sharing"),
    ("在管理窗口中显示", "Show in Virtual Machine Manager"),
    ("虚拟机设置", "Virtual Machine Settings"),
    ("用临时设置启动", "Start with Temporary Settings"),
    ("启动选项", "Start Options"),
]
for (key, expected) in settingsMenuTranslations {
    require(localized(key) == expected, "\(key) 的英文应为 \(expected)")
    checks += 1
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let settingsMenus = [
    ("App/PanelView.swift", ["设置…", "用临时设置启动…", "复制 IP 地址",
                             "用 SSH 连接", "用屏幕共享连接", "在管理窗口中显示"]),
    ("Features/Management/ManagerView.swift", ["设置…", "用临时设置启动…"]),
    ("Features/Overview/OverviewConnections.swift", ["用 SSH 连接", "用屏幕共享连接"]),
]
for (path, titles) in settingsMenus {
    let source = try String(contentsOf: root.appending(path: path), encoding: .utf8)
    for title in titles {
        require(source.contains("TartkitMenuAction(\"\(title)\","), "\(path) 的菜单缺少「\(title)」")
        checks += 1
    }
}
if !failures.isEmpty {
    FileHandle.standardError.write(Data((failures.joined(separator: "\n") + "\n").utf8))
    exit(1)
}
print("英文已通过 \(checks) 项控件宽度和运行时格式断言。")
