import Foundation

public struct JobRequest: Sendable {
    public let arguments: [String]
    let exportFile: URL?
    let destination: URL?
    let stagingID: UUID

    var destinationVM: String? {
        switch arguments.first {
        case "create": return arguments.dropFirst().first
        case "import", "clone": return arguments.dropFirst(2).first
        default: return nil
        }
    }

    var temporaryVM: String? {
        guard arguments.first == "create" || arguments.first == "import", let destinationVM else { return nil }
        return destinationVM + ".tartkit-" + stagingID.uuidString
    }

    var executionArguments: [String] {
        guard let temporaryVM else { return arguments }
        var actual = arguments
        actual[arguments.first == "create" ? 1 : 2] = temporaryVM
        return actual
    }

    public init(arguments: [String], stagingID: UUID = UUID()) {
        if arguments.count == 3, arguments[0] == "export" {
            self = .export(vm: arguments[1], to: URL(filePath: arguments[2]), stagingID: stagingID)
        } else {
            self.arguments = arguments
            self.stagingID = stagingID
            exportFile = nil
            destination = nil
        }
    }

    public static func export(vm: String, to destination: URL, stagingID: UUID = UUID()) -> Self {
        let folder = destination.deletingLastPathComponent().appending(path: ".tartkit-\(stagingID)")
        let file = folder.appending(path: destination.lastPathComponent)
        return Self(arguments: ["export", vm, file.path], exportFile: file, destination: destination, stagingID: stagingID)
    }

    public func replayCommand(executable: String = "tart") -> String {
        let command = CommandPreview.render(executionArguments, executable: executable)
        if let temporaryVM, let destinationVM {
            let rename = CommandPreview.render(["rename", temporaryVM, destinationVM], executable: executable)
            return """
            (
              stage=\(CommandPreview.quote(temporaryVM))
              target=\(CommandPreview.quote(destinationVM))
              store="${TART_HOME:-$HOME/.tart}/vms"
              [ ! -e "$store/$stage" ] && [ ! -e "$store/$target" ] || { echo "Destination exists" >&2; exit 1; }
              tool=\(CommandPreview.quote(executable))
              trap 'if [ -d "$store/$stage" ]; then "$tool" delete "$stage"; fi' EXIT
              \(command) && \(rename)
            )
            """
        }
        guard let exportFile, let destination else { return command }
        let folder = CommandPreview.quote(exportFile.deletingLastPathComponent().path)
        let archive = CommandPreview.quote(exportFile.path)
        let final = CommandPreview.quote(destination.path)
        // 终端重放时同样保留旧文件，只有导出成功才替换。
        return """
        (
          stage=\(folder)
          archive=\(archive)
          /bin/mkdir -m 700 "$stage" || exit 1
          trap '/bin/rm -f "$archive"; /bin/rmdir "$stage"' EXIT
          \(command) && /bin/mv -f "$archive" \(final)
        )
        """
    }

    private init(arguments: [String], exportFile: URL, destination: URL, stagingID: UUID) {
        self.stagingID = stagingID
        self.arguments = arguments
        self.exportFile = exportFile
        self.destination = destination
    }
}

public struct Job: Identifiable, Sendable, Equatable {
    public enum State: String, Sendable {
        case queued, running, cancelling, succeeded, failed, cancelled

        public var isActive: Bool { self == .queued || self == .running || self == .cancelling }
    }

    public let id: UUID
    public let arguments: [String]
    public let replayCommand: String
    public internal(set) var state: State
    public internal(set) var progress: Double?
    public internal(set) var stage: String
    public internal(set) var output: String
    public internal(set) var exitCode: Int32?

    public init(id: UUID = UUID(), arguments: [String], state: State = .queued,
                progress: Double? = nil, stage: String = "", output: String = "", exitCode: Int32? = nil,
                replayCommand: String? = nil) {
        self.id = id
        self.arguments = arguments
        self.replayCommand = replayCommand ?? CommandPreview.render(arguments)
        self.state = state
        self.progress = progress
        self.stage = stage
        self.output = output
        self.exitCode = exitCode
    }
}
