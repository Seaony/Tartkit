import Foundation

public struct Profile: Identifiable, Codable, Equatable, Sendable {
    public enum Display: String, Codable, CaseIterable, Sendable { case window, headless, vnc, experimental }
    public struct Network: Codable, Equatable, Sendable {
        public enum Mode: String, Codable, CaseIterable, Sendable { case nat, bridged, host, softnet }
        public var mode = Mode.nat
        public var interface = ""
        public var allow: [String] = []
        public var block: [String] = []
        public var expose: [String] = []
        public init() {}
    }
    public struct Directory: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID()
        public var name = ""
        public var path = ""
        public var readOnly = false
        public var tag = ""
        public init() {}
    }
    public struct Disk: Codable, Equatable, Identifiable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Sendable { case image, device, remote, nbd }
        public var id = UUID()
        public var kind = Kind.image
        public var path = ""
        public var readOnly = false
        public var noSync = false
        public init() {}
    }
    public struct RootDisk: Codable, Equatable, Sendable {
        public var readOnly = false
        public var sync: String?
        public var caching: String?
        public init() {}
    }
    public struct Devices: Codable, Equatable, Sendable {
        public var audio = true
        public var clipboard = true
        public var usbAccessories = true
        public var trackpad = true
        public var pointer = true
        public var keyboard = true
        public init() {}
    }
    public struct Serial: Codable, Equatable, Sendable {
        public enum Mode: String, Codable, CaseIterable, Sendable { case off, automatic, path }
        public var mode = Mode.off
        public var path = ""
        public init() {}
    }
    public struct Provisioning: Codable, Equatable, Sendable {
        public var fullName = ""
        public var username = ""
        public var logsInAutomatically = false
        public var enablesRemoteLogin = false
        public init() {}
    }

    public var id = UUID()
    public var name = "日常"
    public var display = Display.window
    public var captureSystemKeys = false
    public var recovery = false
    public var suspendable = false
    public var network = Network()
    public var dirs: [Directory] = []
    public var disks: [Disk] = []
    public var rootDisk = RootDisk()
    public var devices = Devices()
    public var nested = false
    public var serial = Serial()
    public var rosettaTag: String?
    public var provisioning: Provisioning?
    public var extraArguments: [String] = []

    public init() {}
}
