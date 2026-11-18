import Foundation

public enum MacTemplate: String, CaseIterable, Sendable {
    case goldenGate = "golden-gate", tahoe, sequoia, sonoma
    public var slug: String { rawValue }
    public var major: Int {
        switch self { case .goldenGate: 27; case .tahoe: 26; case .sequoia: 15; case .sonoma: 14 }
    }
    public var codename: String {
        switch self { case .goldenGate: "Golden Gate"; case .tahoe: "Tahoe"; case .sequoia: "Sequoia"; case .sonoma: "Sonoma" }
    }
}

public enum TemplateFlavor: String, CaseIterable, Sendable { case vanilla, base, xcode }

public enum LinuxTemplate: String, CaseIterable, Sendable {
    case ubuntu2404, ubuntu2204, debian, fedora
    public var title: String {
        switch self { case .ubuntu2404: "Ubuntu 24.04"; case .ubuntu2204: "Ubuntu 22.04"; case .debian: "Debian"; case .fedora: "Fedora" }
    }
    public var image: String {
        let tag = switch self {
        case .ubuntu2404: "ubuntu:24.04"
        case .ubuntu2204: "ubuntu:22.04"
        case .debian: "debian:latest"
        case .fedora: "fedora:latest"
        }
        return "ghcr.io/cirruslabs/" + tag
    }
}

public enum CreateSource: Hashable, Sendable {
    case macOS(MacTemplate), official(IPSWFirmware), latest, linux(LinuxTemplate), blankLinux, customURL, localFile, customImage

    public func draft(flavor: TemplateFlavor = .base, existing: Set<String> = []) -> TransferDraft {
        let name: String
        var draft: TransferDraft
        switch self {
        case .macOS(let os):
            name = os.slug + "-" + flavor.rawValue
            draft = TransferDraft(kind: .clone, vm: "ghcr.io/cirruslabs/macos-" + name + ":latest")
        case .linux(let os):
            name = os.title.lowercased().replacingOccurrences(of: " ", with: "-")
            draft = TransferDraft(kind: .clone, vm: os.image)
        case .official(let firmware):
            name = "macos-" + firmware.version
            draft = TransferDraft(kind: .create)
            draft.ipsw = .url
            draft.ipswLocation = firmware.url.absoluteString
        case .latest:
            name = "macos-latest"
            draft = TransferDraft(kind: .create)
        case .blankLinux:
            name = "linux"
            draft = TransferDraft(kind: .create)
            draft.linux = true
        case .customURL, .localFile:
            name = "macos"
            draft = TransferDraft(kind: .create)
            draft.ipsw = self == .localFile ? .file : .url
        case .customImage:
            name = "vm"
            draft = TransferDraft(kind: .clone)
        }
        var offset = 1
        draft.name = name
        while existing.contains(draft.name) {
            offset += 1
            draft.name = name + "-" + String(offset)
        }
        return draft
    }
}
