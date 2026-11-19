import Foundation

public struct ValidationContext: Equatable, Sendable {
    public var os: String
    public var hostMajor: Int
    public var supportsNested: Bool
    public var hasRosetta: Bool
    public var hasMachineIdentifier: Bool
    public var canProvision: Bool
    public var macAddress: String
    public var runningMACs: Set<String>
    public var resuming: Bool

    public init(os: String, hostMajor: Int, supportsNested: Bool, hasRosetta: Bool,
                hasMachineIdentifier: Bool, canProvision: Bool, macAddress: String,
                runningMACs: Set<String>, resuming: Bool = false) {
        self.os = os
        self.hostMajor = hostMajor
        self.supportsNested = supportsNested
        self.hasRosetta = hasRosetta
        self.hasMachineIdentifier = hasMachineIdentifier
        self.canProvision = canProvision
        self.macAddress = macAddress
        self.runningMACs = runningMACs
        self.resuming = resuming
    }
}

public enum ProfileIssue: String, CaseIterable, Sendable {
    case conflictingVNC = "两种 VNC 模式只能选一种"
    case conflictingNetwork = "桥接、软件网络、仅主机和文件描述符网络只能选一种"
    case systemKeysNeedWindow = "系统快捷键只能发送到虚拟机窗口"
    case nestedUnsupported = "嵌套虚拟化需要 macOS 15 及 M3 或更新的芯片"
    case suspendNeedsInputs = "允许挂起时需要启用触控板、鼠标和键盘"
    case missingMachineIdentifier = "这台 Linux 虚拟机没有机器标识，无法挂起"
    case trackpadNeedsMac = "关闭触控板只适用于 macOS 虚拟机"
    case provisioningUnsupported = "首次启动设置需要 macOS 27 或更新的宿主机和从未启动的 macOS 27 或更新的虚拟机"
    case rosettaNeedsLinux = "Rosetta 共享只适用于 Linux 虚拟机"
    case rosettaMissing = "请先在宿主机安装 Rosetta"
    case diskArchitecture = "请选择 arm64 版本的安装镜像"
    case duplicateMAC = "已有正在运行的虚拟机使用相同的 MAC 地址"
    case bridgeInterface = "请选择桥接网卡"
    case sharePath = "请选择共享目录"
    case shareSeparator = "共享目录的名称、路径和标签不能包含冒号或英文逗号"
    case shareName = "同一挂载标签的多个目录必须分别命名"
    case missingDisk = "请指定附加磁盘的路径或地址"
    case serialPath = "请指定已有串口的路径"
    case rosettaTag = "请填写 Rosetta 挂载标签"
    case provisioningSeparator = "首次启动的姓名、用户名和密码不能包含英文逗号"
    case inlinePassword = "请在首次启动设置中填写密码，密码将存入钥匙串"
}

public enum ProfileValidator {
    public static func validate(_ profile: Profile, context: ValidationContext, password: String? = nil) -> [ProfileIssue] {
        let arguments = profile.runArguments(vm: "", resuming: context.resuming).dropFirst(2)
        let flags = Set(arguments.lazy.filter { $0.hasPrefix("--") }.map { String($0.prefix { $0 != "=" }) })
        var issues: [ProfileIssue] = []
        if flags.contains("--vnc") && flags.contains("--vnc-experimental") { issues.append(.conflictingVNC) }

        let softwareOptions: Set<String> = ["--net-softnet", "--net-softnet-allow", "--net-softnet-block", "--net-softnet-expose", "--net-softnet-control-fd"]
        let software = !softwareOptions.isDisjoint(with: flags)
        let otherNetworks: Set<String> = ["--net-bridged", "--net-host", "--net-fd"]
        if otherNetworks.intersection(flags).count + (software ? 1 : 0) > 1 { issues.append(.conflictingNetwork) }
        if flags.contains("--capture-system-keys") && !flags.isDisjoint(with: ["--no-graphics", "--vnc", "--vnc-experimental"]) {
            issues.append(.systemKeysNeedWindow)
        }
        if flags.contains("--nested") && (context.hostMajor < 15 || !context.supportsNested) { issues.append(.nestedUnsupported) }
        if flags.contains("--suspendable") || context.resuming {
            if !flags.isDisjoint(with: ["--no-trackpad", "--no-keyboard", "--no-pointer"]) { issues.append(.suspendNeedsInputs) }
            if context.os == "linux" && !context.hasMachineIdentifier { issues.append(.missingMachineIdentifier) }
        }
        if flags.contains("--no-trackpad") && context.os != "darwin" { issues.append(.trackpadNeedsMac) }
        if flags.contains("--provisioning-opts") && (context.hostMajor < 27 || context.os != "darwin" || !context.canProvision) {
            issues.append(.provisioningUnsupported)
        }
        if flags.contains("--rosetta") {
            if context.os != "linux" { issues.append(.rosettaNeedsLinux) }
            if !context.hasRosetta { issues.append(.rosettaMissing) }
        }
        for index in arguments.indices {
            let argument = arguments[index]
            let value: Substring
            if argument.hasPrefix("--disk=") {
                value = argument.dropFirst("--disk=".count)
            } else if argument == "--disk", index + 1 < arguments.endIndex {
                value = arguments[index + 1][...]
            } else {
                continue
            }
            let path = value.components(separatedBy: ":ro").first ?? String(value)
            if path.components(separatedBy: ":sync=").first?.hasSuffix("-amd64.iso") == true {
                issues.append(.diskArchitecture)
                break
            }
        }
        if context.runningMACs.contains(where: { $0.caseInsensitiveCompare(context.macAddress) == .orderedSame }) {
            issues.append(.duplicateMAC)
        }

        if profile.network.mode == .bridged && profile.network.interface.isEmpty { issues.append(.bridgeInterface) }
        if profile.dirs.contains(where: { $0.path.isEmpty }) { issues.append(.sharePath) }
        if profile.dirs.contains(where: { entry in
            [entry.path, entry.name, entry.tag].contains { $0.contains(":") || $0.contains(",") }
        }) { issues.append(.shareSeparator) }
        let groups = Dictionary(grouping: profile.dirs) { $0.tag.isEmpty ? "com.apple.virtio-fs.automount" : $0.tag }
        if groups.values.contains(where: { $0.count > 1 && ($0.contains { $0.name.isEmpty } || Set($0.map(\.name)).count < $0.count) }) {
            issues.append(.shareName)
        }
        if profile.disks.contains(where: { $0.path.isEmpty }) { issues.append(.missingDisk) }
        if profile.serial.mode == .path && profile.serial.path.isEmpty { issues.append(.serialPath) }
        if profile.rosettaTag == "" { issues.append(.rosettaTag) }
        if let setup = profile.provisioning, [setup.username, setup.fullName, password ?? ""].contains(where: { $0.contains(",") }) {
            issues.append(.provisioningSeparator)
        }
        if profile.containsInlineProvisioningPassword { issues.append(.inlinePassword) }
        return issues
    }
}
