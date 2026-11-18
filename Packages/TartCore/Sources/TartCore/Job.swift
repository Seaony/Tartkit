import Foundation

public struct JobRequest: Sendable {
    public let arguments: [String]
    private let stagingID: UUID

    public init(arguments: [String], stagingID: UUID = UUID()) {
        self.arguments = arguments
        self.stagingID = stagingID
    }

    var destinationVM: String? {
        switch arguments.first {
        case "create": return arguments.dropFirst().first
        case "import", "clone": return arguments.dropFirst(2).first
        default: return nil
        }
    }

    var temporaryVM: String? {
        guard arguments.first == "create" || arguments.first == "import", let destinationVM else { return nil }
        return destinationVM + ".tartkit-" + stagingID.uuidString.suffix(6).lowercased()
    }

    var executionArguments: [String] {
        guard let temporaryVM else { return arguments }
        var actual = arguments
        actual[arguments.first == "create" ? 1 : 2] = temporaryVM
        return actual
    }

    var exportURL: URL? {
        guard arguments.first == "export", arguments.count == 3 else { return nil }
        return URL(filePath: arguments[2])
    }

    func applying(environment: [String: String]) -> Self {
        Self(arguments: TartEnvironment.applyingClonePruneLimit(to: arguments, environment: environment), stagingID: stagingID)
    }

    public func commands(in context: TartCommandContext) -> (preview: String, copy: String) {
        var steps = [executionArguments]
        if let temporaryVM, let destinationVM { steps.append(["rename", temporaryVM, destinationVM]) }
        return (steps.map(context.preview).joined(separator: "\n"), steps.map(context.copyCommand).joined(separator: " && "))
    }
}

public struct Job: Identifiable, Sendable, Equatable {
    public enum State: String, Sendable {
        case queued, running, cancelling, succeeded, failed, cancelled

        public var isActive: Bool { self == .queued || self == .running || self == .cancelling }
    }

    public let id: UUID
    public let arguments: [String]
    public let previewCommand: String
    public let replayCommand: String
    public internal(set) var incompleteExport = false
    public internal(set) var state: State
    public internal(set) var progress: Double?
    public internal(set) var stage: String
    public internal(set) var output: String
    public internal(set) var exitCode: Int32?

    public init(id: UUID = UUID(), arguments: [String], state: State = .queued,
                progress: Double? = nil, stage: String = "", output: String = "", exitCode: Int32? = nil,
                previewCommand: String? = nil, replayCommand: String? = nil) {
        self.id = id
        self.arguments = arguments
        self.previewCommand = previewCommand ?? CommandPreview.render(arguments)
        self.replayCommand = replayCommand ?? CommandPreview.render(arguments)
        self.state = state
        self.progress = progress
        self.stage = stage
        self.output = output
        self.exitCode = exitCode
    }
}
