import AppKit

@MainActor final class Lifecycle: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.hasPendingTransfers else { return .terminateNow }
        Task {
            while model.hasPendingTransfers { try? await Task.sleep(for: .milliseconds(250)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
