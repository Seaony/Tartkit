import Foundation

public enum TransferKind: String, Sendable, CaseIterable {
    case create, clone, pull, push, `import`, export
}

public struct TransferDraft: Sendable {
    public let kind: TransferKind
    public var name = ""
    public var source = ""
    public var linux = false
    public enum IPSW: String, CaseIterable, Sendable { case latest, file, url }
    public var ipsw = IPSW.latest
    public var ipswLocation = ""
    public var diskSize = "50"
    public var diskFormat = "raw"
    public var insecure = false
    public var concurrency = "4"
    public var stacked = false
    public var overwrite = false
    public var pruneLimit = ""
    public var remoteNames = ""
    public var chunkSize = "0"
    public var labels = ""
    public var populateCache = false
    public var file: URL?
    private let stagingID = UUID()

    public init(kind: TransferKind, vm: String? = nil, file: URL? = nil) {
        self.kind = kind
        source = vm ?? ""
        self.file = file
        if kind == .import { name = file?.deletingPathExtension().lastPathComponent ?? "" }
    }

    /// 编辑时也显示已经填好的参数，提交时再检查所有必填项。
    public var request: JobRequest {
        var arguments = [kind.rawValue]
        switch kind {
        case .create:
            arguments.append(name)
            if linux { arguments.append("--linux") }
            else { arguments += ["--from-ipsw", ipsw == .latest ? "latest" : ipswLocation] }
            arguments += ["--disk-size", diskSize, "--disk-format", diskFormat]
        case .clone:
            arguments += [source, name]
            if stacked { arguments.append("--stacked") }
            if overwrite { arguments.append("--overwrite") }
            if !pruneLimit.isEmpty { arguments += ["--prune-limit", pruneLimit] }
        case .pull:
            arguments.append(source)
        case .push:
            arguments += [source] + lines(remoteNames)
            arguments += ["--chunk-size", chunkSize]
            for label in lines(labels) { arguments += ["--label", label] }
            if populateCache { arguments.append("--populate-cache") }
        case .import:
            arguments += [file?.path ?? "", name]
        case .export:
            arguments.append(source)
            if let file { arguments.append(file.path) }
        }
        if [.pull, .push, .clone].contains(kind) {
            if insecure { arguments.append("--insecure") }
            arguments += ["--concurrency", concurrency]
        }
        return JobRequest(arguments: arguments, stagingID: stagingID)
    }

    public func request(environment: [String: String]) -> JobRequest {
        request.applying(environment: environment)
    }

    public func formCommands(in context: TartCommandContext, environment: [String: String],
                             namePlaceholder: String) -> (preview: String, copy: String) {
        let operation = request(environment: environment)
        guard [.create, .clone, .import].contains(kind),
              name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return operation.commands(in: context)
        }
        // 名称未填写时不生成中间名，也不提供可执行的复制内容。
        var arguments = operation.arguments
        arguments[kind == .create ? 1 : 2] = namePlaceholder
        let preview = context.preview(arguments).replacingOccurrences(of: CommandPreview.quote(namePlaceholder), with: namePlaceholder)
        return (preview, "")
    }

    public func issue(existingVMs: Set<String>, linuxVMs: Set<String>, reservedNames: Set<String> = []) -> String? {
        if [.create, .clone, .import].contains(kind) {
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请输入虚拟机名称" }
            if name.contains("/") || name == "." || name == ".." || name.hasPrefix("-") { return "虚拟机名称不能是路径或选项" }
            if reservedNames.contains(name) { return "该名称已被使用" }
            if existingVMs.contains(name), !(kind == .clone && overwrite) { return "该名称已被使用" }
        }
        switch kind {
        case .create:
            if !linux, ipsw == .file, ipswLocation.isEmpty { return "请选择 IPSW 文件" }
            if !linux, ipsw == .url,
               URL(string: ipswLocation).map({ !["http", "https"].contains($0.scheme) || $0.host == nil }) != false {
                return "请输入完整的 IPSW 下载地址"
            }
            if UInt16(diskSize).map({ $0 > 0 }) != true { return "磁盘大小须为正整数" }
        case .clone:
            if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || source.hasPrefix("-") { return "请选择克隆来源" }
            if source == name { return "来源与新名称不能相同" }
            if stacked && linuxVMs.contains(source) { return "堆叠磁盘仅支持 macOS 镜像" }
            if !pruneLimit.isEmpty, UInt(pruneLimit) == nil { return "清理上限须为非负整数" }
        case .pull:
            if source.isEmpty || source.hasPrefix("-") { return "请输入远程镜像名" }
        case .push:
            if source.isEmpty { return "请选择虚拟机" }
            if lines(remoteNames).isEmpty || lines(remoteNames).contains(where: { $0.hasPrefix("-") }) { return "请填写推送目标" }
            if lines(labels).contains(where: { $0.first == "=" || !$0.contains("=") }) { return "标签须使用 key=value 格式" }
            if UInt(chunkSize) == nil { return "分块大小须为非负整数" }
        case .import, .export:
            if file == nil { return kind == .import ? "请选择导入文件" : "请选择导出位置" }
            if kind == .export && source.isEmpty { return "请选择虚拟机" }
        }
        if [.clone, .pull, .push].contains(kind), UInt(concurrency).map({ $0 > 0 }) != true {
            return "并发数须为正整数"
        }
        return nil
    }

    private func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
