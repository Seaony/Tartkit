import SwiftUI
import TartCore

extension AppModel {
    func scanMenuStatus() async {
        guard !panelVisible else { return }
        menuScanTicket &+= 1
        let ticket = menuScanTicket
        let directory = home
        let customPath = UserDefaults.standard.string(forKey: "tartPath") ?? ""
        let count = await Task.detached(priority: .utility) {
            guard let executable = TartLocator.executable(customPath: customPath) else { return 0 }
            return TartRunProcess.runningCount(executable: executable, home: directory)
        }.value
        guard ticket == menuScanTicket, !panelVisible, directory == home,
              customPath == (UserDefaults.standard.string(forKey: "tartPath") ?? "") else { return }
        menuRunningCount = count
    }

    func monitorMenuStatus() async {
        while !Task.isCancelled {
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            await scanMenuStatus()
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
        }
    }
}

struct LiveMenuBarStatusIcon: View {
    let model: AppModel

    var body: some View {
        MenuBarStatusIcon(status: MenuBarStatus(runningCount: model.menuRunningCount))
    }
}

struct MenuBarStatusIcon: View {
    let status: MenuBarStatus
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TARTKIT_TRACE_MENU_ICON"] == "1" {
            let message = "\(ProcessInfo.processInfo.systemUptime) \(status.assetName) \(status.runningCount)\n"
            FileHandle.standardOutput.write(Data(message.utf8))
        }
        #endif
        return Image(status.assetName)
            .renderingMode(.template)
            .contentTransition(.opacity)
            .animation(reducedMotion ? nil : .easeInOut(duration: 0.2), value: status.assetName)
            .accessibilityLabel(status.runningCount == 0 ? Text("Tartkit，没有虚拟机运行") : Text("Tartkit，\(status.runningCount) 台虚拟机运行中"))
    }
}

#if DEBUG
@MainActor enum MenuBarStatusPreview {
    static func write() throws {
        let content = VStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 24) {
                    ForEach([0, 1], id: \.self) { count in
                        MenuBarStatusIcon(status: MenuBarStatus(runningCount: count)).frame(width: 18, height: 18)
                    }
                    Image(systemName: "wifi").font(.system(size: 13, weight: .medium))
                    Image(systemName: "battery.75percent").font(.system(size: 14))
                    Text(verbatim: "09:41").font(.system(size: 13, weight: .medium)).monospacedDigit()
                }
                .foregroundStyle(dark ? .white : .black)
                .frame(width: 236, height: 24)
                .background(dark ? Color(white: 0.15) : Color(white: 0.93))
            }
        }
        let destination = URL(filePath: "/tmp/tartkit-ui-preview/M11/menu-bar-states.png")
        try DevelopmentPreview.save(content, to: destination, dark: false)
    }
}
#endif
