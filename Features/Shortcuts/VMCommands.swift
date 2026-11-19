import SwiftUI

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
            TartkitMenuAction("新建虚拟机…", icon: .plus) { model.openTransfer("create"); openWindow(id:"transfer") }
                .keyboardShortcut("n")
            TartkitMenuAction("打开管理窗口", icon: .appWindow) { openWindow(id:"manager") }.keyboardShortcut("o")
        }
        CommandMenu("虚拟机") {
            let vm = model.machines.first { $0.name == targetVM }
            TartkitMenuAction("启动", icon: .play) { if let vm { Task { await model.start(vm) } } }
                .keyboardShortcut("r").disabled(vm == nil || vm?.running == true || model.busy.contains(vm?.name ?? ""))
            TartkitMenuAction("停止", icon: .stop) { if let vm { Task { await model.stop(vm) } } }
                .keyboardShortcut(".").disabled(vm?.running != true || model.busy.contains(vm?.name ?? ""))
        }
    }
}
