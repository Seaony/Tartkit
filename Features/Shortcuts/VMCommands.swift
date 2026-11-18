import SwiftUI
import TartCore

private struct TargetVMKey: FocusedValueKey {
    typealias Value = String
}
extension FocusedValues {
    var targetVM: String? {
        get { self[TargetVMKey.self] }
        set { self[TargetVMKey.self] = newValue }
    }
}

struct VMCommands: Commands {
    let model: AppModel
    @FocusedValue(\.targetVM) private var targetVM
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建虚拟机…") { model.openTransfer("create"); openWindow(id:"transfer") }
                .keyboardShortcut("n")
            Button("打开管理窗口") { openWindow(id:"manager") }.keyboardShortcut("o")
        }
        CommandMenu("虚拟机") {
            let vm = model.machines.first { $0.name == targetVM }
            Button("启动") { if let vm { Task { await model.start(vm) } } }
                .keyboardShortcut("r").disabled(vm == nil || vm?.running == true || model.busy.contains(vm?.name ?? ""))
            Button("停止") { if let vm { Task { await model.stop(vm) } } }
                .keyboardShortcut(".").disabled(vm?.running != true || model.busy.contains(vm?.name ?? ""))
        }
    }
}

extension Profile {
    var userFacingName: String { name == "日常" ? String(localized:"日常") : name }
}
