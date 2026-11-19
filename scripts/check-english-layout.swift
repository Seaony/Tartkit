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
segments(["概览", "启动配置", "快照", "共享目录", "日志"], width: managerWidth - 40)
segments(["画面", "启动方式", "网络", "共享", "磁盘", "设备", "高级"], width: 576 - 2 * 28)
let storageCard = managerWidth - 2 * 20 - 2 * 14
let ruleTitleWidth = widthOf(localized("清理范围"), font: bodyFont)
segments(["缓存", "不常用虚拟机"], width: storageCard - ruleTitleWidth - 2 * 12)
// 系统设置标签位于窗口工具栏。离屏布局后检查三个标签均未收入溢出菜单。
let settingsWidth: CGFloat = 560
let settingsTabs = NSTabViewController()
settingsTabs.tabStyle = .toolbar
for (key, symbol) in [("通用", "gearshape"), ("存储", "internaldrive"), ("关于", "info.circle")] {
    let page = NSViewController()
    page.view = NSView()
    let tab = NSTabViewItem(viewController: page)
    tab.label = localized(key)
    tab.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tab.label)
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
            "配置名称", "显示方式", "网络模式", "桥接网卡", "CIDR", "外部端口", "虚拟机端口", "宿主机目录", "挂载标签",
            "同步方式", "磁盘缓存", "镜像文件路径", "块设备路径", "NBD 地址", "串口连接", "串口路径", "全名", "用户名",
            "密码", "额外参数", "命令", "备注（可选）", "解析方式", "等待时间", "CPU", "内存", "磁盘容量", "磁盘镜像", "分辨率", "MAC", "SSH 用户名", "仓库主机"] {
    fits(localized(key), font: bodyFont, width: labelColumn)
}
let detailSection: CGFloat = 576 - 2 * 28 - 2 * 14 - labelColumn - 12
segments(["纯净", "基础", "含 Xcode"], width: detailSection)
for key in ["已设置自动登录，未预装额外软件。", "已安装 Homebrew 等工具，不含 Xcode。", "在基础系统上预装 Xcode 和 Flutter，镜像较大。"] {
    fits(localized(key), font: .systemFont(ofSize: 12), width: detailSection)
}
let editorTitleWidth: CGFloat = 576 - 2 * 28 - 44 - 2 * 12
fits("macOS 27 Golden Gate", font: .systemFont(ofSize: 14, weight: .semibold), width: editorTitleWidth)
fits(localized("预装系统 · 开箱即用"), font: .systemFont(ofSize: 11), width: editorTitleWidth)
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
    let subtitle = localized("%@ · %@", localized(key), localized("日常"))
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

let allocated = localized("已分配 %lld / %lld 核 · %@ / %@ GB 内存", 12, 16, "104", "128")
let captionSize = NSFont.preferredFont(forTextStyle: .caption1).pointSize
fits(allocated, font: .monospacedDigitSystemFont(ofSize: captionSize, weight: .regular), width: panelContent)
let stateAndProfile = localized("%@ · %@", localized("运行中"), localized("日常"))
let rowStatus = localized("%@ · %@", stateAndProfile, localized("%lld 核 %@ GB", 4, "5.5"))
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
let fractionalMachines = [5632, 5632]
let allocatedGB = (Double(fractionalMachines.reduce(0, +)) / 1024).formatted(.number.locale(locale))
let fractionalTotal = localized("已分配 %lld / %lld 核 · %@ / %@ GB 内存", 8, 16, allocatedGB, "128")
require(fractionalTotal == "Allocated 8 / 16 cores · 11 / 128 GB RAM", fractionalTotal)
checks += 1
require(localized("退出码 %d", Int32(7)) == "Exit code 7", "退出码格式错误")
require(localized("已选择 %lld 台虚拟机", 1) == "1 virtual machine selected", "单数选择数量错误")
require(localized("已选择 %lld 台虚拟机", 2) == "2 virtual machines selected", "复数选择数量错误")
require(localized("停用") == "Off" && localized("关闭") == "Close", "停用设备和关闭窗口需要不同的译文")
require(localized("天（单数）") == "day" && localized("天") == "days", "天数单位错误")
require(localized("%lld 秒", 1) == "1 second", "单数超时单位错误")
require(localized("%lld 秒", 30) == "30 seconds", "复数超时单位错误")
require(localized("%@ 启动失败", "ubuntu-dev") == "ubuntu-dev failed to start", "启动失败提示丢失虚拟机名称")
require(localized("%@ · %@", "Running", "Everyday") == "Running · Everyday", "状态与默认配置的顺序错误")
checks += 9
if !failures.isEmpty {
    FileHandle.standardError.write(Data((failures.joined(separator: "\n") + "\n").utf8))
    exit(1)
}
print("英文已通过 \(checks) 项控件宽度和运行时格式断言。")
