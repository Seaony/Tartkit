import Foundation

public enum VMState: String, Decodable, Equatable, Sendable {
    case running, suspended, stopped
}

public struct VM: Identifiable, Decodable, Equatable, Sendable {
    public let name: String
    public let source: String
    public let state: VMState
    public var running: Bool { state == .running }
    public let diskGB: Int?
    public let sizeGB: Int
    public let accessed: Date
    public var id: String { name }

    private enum CodingKeys: String, CodingKey {
        case name = "Name", source = "Source", state = "State", diskGB = "Disk", sizeGB = "Size", accessed = "Accessed"
    }

    public init(name: String, source: String = "local", state: VMState = .stopped,
                diskGB: Int? = nil, sizeGB: Int = 0, accessed: Date = .now) {
        self.name = name
        self.source = source.lowercased()
        self.state = state
        self.diskGB = diskGB
        self.sizeGB = sizeGB
        self.accessed = accessed
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(name: fields.decode(String.self, forKey: .name),
                      source: fields.decode(String.self, forKey: .source),
                      state: fields.decode(VMState.self, forKey: .state),
                      diskGB: fields.decodeIfPresent(Int.self, forKey: .diskGB),
                      sizeGB: fields.decode(Int.self, forKey: .sizeGB),
                      accessed: fields.decode(Date.self, forKey: .accessed))
    }

    public static func decodeList(_ data: Data) throws -> [VM] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([VM].self, from: data)
    }
}

public struct VMDetail: Decodable, Equatable, Sendable {
    public let os: String
    public let cpu: Int
    public let memoryMB: Int
    public let diskGB: Int?
    public let sizeGB: Double
    public let diskFormat: String
    public let display: String
    public let macAddress: String
    public let state: VMState
    public var running: Bool { state == .running }

    private enum CodingKeys: String, CodingKey {
        case os = "OS", cpu = "CPU", memoryMB = "Memory", diskGB = "Disk", sizeGB = "Size"
        case diskFormat = "DiskFormat", display = "Display", macAddress = "MACAddress", state = "State"
    }

    public init(os: String, cpu: Int, memoryMB: Int, diskGB: Int?, sizeGB: Double,
                diskFormat: String, display: String, macAddress: String, state: VMState) {
        self.os = os
        self.cpu = cpu
        self.memoryMB = memoryMB
        self.diskGB = diskGB
        self.sizeGB = sizeGB
        self.diskFormat = diskFormat
        self.display = display
        self.macAddress = macAddress
        self.state = state
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let size = try fields.decode(String.self, forKey: .sizeGB)
        guard let used = Double(size), used.isFinite else {
            throw DecodingError.dataCorruptedError(forKey: .sizeGB, in: fields, debugDescription: String(localized:"无效的磁盘占用值 \(size)"))
        }
        try self.init(os: fields.decode(String.self, forKey: .os), cpu: fields.decode(Int.self, forKey: .cpu),
                      memoryMB: fields.decode(Int.self, forKey: .memoryMB),
                      diskGB: fields.decodeIfPresent(Int.self, forKey: .diskGB), sizeGB: used,
                      diskFormat: fields.decode(String.self, forKey: .diskFormat),
                      display: fields.decode(String.self, forKey: .display),
                      macAddress: fields.decode(String.self, forKey: .macAddress),
                      state: fields.decode(VMState.self, forKey: .state))
    }

    public static func decode(_ data: Data) throws -> VMDetail {
        try JSONDecoder().decode(Self.self, from: data)
    }
}

public struct VMConfig: Decodable, Equatable, Sendable {
    public let minimumCPU: Int
    public let minimumMemoryMB: Int
    public let displayRefit: Bool
    public let hasMachineIdentifier: Bool

    private enum CodingKeys: String, CodingKey {
        case cpuCountMin, memorySizeMin, displayRefit, ecid, machineIdentifier, os
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        minimumCPU = try fields.decode(Int.self, forKey: .cpuCountMin)
        minimumMemoryMB = try fields.decode(Int.self, forKey: .memorySizeMin) / (1024 * 1024)
        displayRefit = try fields.decodeIfPresent(Bool.self, forKey: .displayRefit) ?? (fields.decodeIfPresent(String.self, forKey: .os) != "linux")
        hasMachineIdentifier = try fields.decodeIfPresent(String.self, forKey: .ecid) != nil ||
            fields.decodeIfPresent(String.self, forKey: .machineIdentifier) != nil
    }

    public static func read(home: URL, vm: String) throws -> VMConfig {
        let url = home.appending(component: "vms").appending(component: vm).appending(component: "config.json")
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}
