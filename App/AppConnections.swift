import AppKit
import TartCore

enum AppConnections {
    @MainActor static func terminal(_ command: String) throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "Tartkit-\(UUID().uuidString).command")
        let script = "#!/bin/zsh\n/bin/rm -- \"$0\"\nexec " + command + "\n"
        try Data(script.utf8).write(to: url, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        guard NSWorkspace.shared.open(url) else { throw CocoaError(.executableLoad) }
    }
    @MainActor static func ssh(user: String, ip: String) throws {
        try terminal(CommandPreview.render(["--", user + "@" + ip], executable: "/usr/bin/ssh"))
    }
    @MainActor static func screenSharing(ip: String) throws {
        var url = URLComponents()
        url.scheme = "vnc"
        url.host = ip
        guard let address = url.url, NSWorkspace.shared.open(address) else { throw CocoaError(.fileReadInvalidFileName) }
    }
    @MainActor static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
