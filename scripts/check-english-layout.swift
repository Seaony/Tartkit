import AppKit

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

func measure(_ key: String, _ width: CGFloat, size: CGFloat = NSFont.systemFontSize) {
    let value = localized(key)
    let actual = (value as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width
    require(actual <= width, "\(value) 需要 \(actual) pt，可用 \(width) pt")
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

// 管理窗取最小宽度和最大侧栏宽，编辑窗扣去两侧各 20pt。
segments(["概览", "启动配置", "快照", "共享目录", "日志"], width: 760 - 270 - 40)
segments(["画面", "启动方式", "网络", "共享", "磁盘", "设备", "高级"], width: 600 - 40)
segments(["缓存", "不常用虚拟机"], width: 760 - 270 - 80)
segments(["通用", "存储", "仓库"], width: 560 - 40)
for key in ["镜像缓存", "任务", "存储", "仓库"] { measure(key, 160 - 52) }

// 面板卡片宽 178pt，两侧各留 12pt，状态旁显示默认配置名。
for key in ["已停止", "已挂起", "运行中", "正在启动", "启动失败", "处理中"] {
    let subtitle = localized(key) + "  ·  " + localized("日常")
    let font = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption1).pointSize)
    require((subtitle as NSString).size(withAttributes: [.font: font]).width <= 154, subtitle)
    checks += 1
}
measure("宽x高", 90 - 12)
measure("跟随设置", 100 - 12)
measure("自定义", 132 - 32)
measure("天数", 68 - 12)
measure("已装在别处？在设置中指定", 380 - 64)

let caption = NSFont.preferredFont(forTextStyle: .caption1)
func widthOf(_ value: String, font: NSFont) -> CGFloat {
    (value as NSString).size(withAttributes: [.font: font]).width
}
let allocated = localized("已分配 %lld / %lld 核 · %@ / %@ GB 内存", 12, 16, "104", "128")
require(widthOf(allocated, font: caption) <= 380 - 32, allocated)
let rowStatus = [localized("运行中"), localized("日常"), localized("%lld 核 %@ GB", 4, "5.5")].joined(separator: " · ")
let available = 380 - (16 + 16 + 26 + 30 + 4 + 3 * 8)
require(widthOf(rowStatus, font: caption) + widthOf("192.168.64.3", font: caption) <= CGFloat(available), rowStatus)
let emptyActions = [localized("新建…"), localized("拉取镜像…")].map { widthOf($0, font: .systemFont(ofSize: NSFont.systemFontSize)) + 24 }
require(emptyActions.reduce(8, +) <= 380 - 40, "空面板的两个按钮超出可用宽度")
checks += 3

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
checks += 5
if !failures.isEmpty {
    FileHandle.standardError.write(Data((failures.joined(separator: "\n") + "\n").utf8))
    exit(1)
}
print("英文已通过 \(checks) 项控件宽度和运行时格式断言。")
