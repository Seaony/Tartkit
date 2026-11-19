import Foundation

public struct HardwareDraft: Equatable, Sendable {
    public let detail: VMDetail
    public let config: VMConfig
    public var cpu: Int
    public var memoryGB: String
    public var display: String
    public var unit: String
    public var refit: Bool
    public var mac: String
    public var randomMAC = false
    public var randomSerial = false
    public var replacement: URL?
    public var diskGB: String
    public var sshUser: String

    public init(detail: VMDetail, config: VMConfig, sshUser: String) {
        self.detail = detail
        self.config = config
        cpu = detail.cpu
        memoryGB = (Double(detail.memoryMB) / 1024).formatted(.number.grouping(.never).precision(.fractionLength(0...10)))
        let normalized = detail.display.replacingOccurrences(of: "×", with: "x")
        let hasUnit = normalized.hasSuffix("pt") || normalized.hasSuffix("px")
        display = hasUnit ? String(normalized.dropLast(2)) : normalized
        unit = hasUnit ? String(normalized.suffix(2)) : (detail.os == "linux" ? "px" : "pt")
        refit = config.displayRefit
        mac = detail.macAddress
        diskGB = detail.diskGB.map(String.init) ?? ""
        self.sshUser = sshUser
    }

    public var memoryMB: Int? {
        let number = memoryGB.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        guard let value = Double(number), value.isFinite, value > 0,
              value * 1024 < Double(Int.max) else { return nil }
        return Int((value * 1024).rounded())
    }

    public enum Field: Sendable { case memory, resolution, mac, disk, sshUser }

    public var validation: String? { validationIssue?.message }

    public var validationIssue: (field: Field, message: String)? {
        guard let memoryMB, memoryMB >= config.minimumMemoryMB else {
            return (.memory, String(localized: "内存至少需要 \(config.minimumMemoryMB) MB。"))
        }
        guard display.wholeMatch(of: /[1-9][0-9]*x[1-9][0-9]*/) != nil else {
            return (.resolution, String(localized: "请输入宽×高，例如 1440x900。"))
        }
        guard randomMAC || mac.wholeMatch(of: /([a-fA-F0-9]{2}:){5}[a-fA-F0-9]{2}/) != nil else {
            return (.mac, String(localized: "请输入六组十六进制数，用冒号分隔。"))
        }
        if let disk = detail.diskGB, (Int(diskGB) ?? -1) < disk {
            return (.disk, String(localized: "磁盘容量只能增大，当前为 \(disk) GB。"))
        }
        guard !sshUser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (.sshUser, String(localized: "请输入 SSH 用户名。"))
        }
        return nil
    }

    public func arguments(name: String) -> [String] {
        var args = ["set", name]
        if cpu != detail.cpu { args += ["--cpu", String(cpu)] }
        if let memoryMB, memoryMB != detail.memoryMB { args += ["--memory", String(memoryMB)] }
        let normalized = detail.display.replacingOccurrences(of: "×", with: "x")
        let hasUnit = normalized.hasSuffix("pt") || normalized.hasSuffix("px")
        let original = hasUnit ? normalized : normalized + (detail.os == "linux" ? "px" : "pt")
        if display + unit != original { args += ["--display", display + unit] }
        if refit != config.displayRefit { args.append(refit ? "--display-refit" : "--no-display-refit") }
        if randomMAC { args.append("--random-mac") }
        else if mac.caseInsensitiveCompare(detail.macAddress) != .orderedSame { args += ["--mac", mac] }
        if randomSerial { args.append("--random-serial") }
        if let replacement { args += ["--disk", replacement.path] }
        if let disk = Int(diskGB), disk != detail.diskGB { args += ["--disk-size", String(disk)] }
        return args
    }
}
