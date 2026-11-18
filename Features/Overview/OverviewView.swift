import SwiftUI
import TartCore

struct OverviewView: View {
    let model: AppModel
    let vm: VM
    private let previewConfig: VMConfig?
    @State private var configuration: VMConfig?
    @State private var loadError: String?
    @State private var editing = false
    @State private var resolving = false
    @State private var resolver = "dhcp"
    @State private var wait = 0
    @State private var resolvedIP: String?

    init(model: AppModel, vm: VM, configuration: VMConfig? = nil) {
        self.model = model
        self.vm = vm
        self.previewConfig = configuration
        self._configuration = State(initialValue: configuration)
    }

    private var detail: VMDetail? { model.details[vm.name] }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if let detail {
                Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.md) {
                    GridRow {
                        field("CPU")
                        Text("\(detail.cpu) 核")
                        field("内存")
                        Text(verbatim: "\((Double(detail.memoryMB) / 1024).formatted()) GB")
                    }
                    GridRow {
                        field("磁盘")
                        if let disk = detail.diskGB {
                            Text("\(disk) GB（已用 \(detail.sizeGB.formatted(.number.precision(.fractionLength(0...1)))) GB，\(detail.diskFormat) 格式）")
                                .gridCellColumns(3)
                        } else {
                            Text(verbatim: "\(detail.sizeGB.formatted()) GB · \(detail.diskFormat)").gridCellColumns(3)
                        }
                    }
                    GridRow {
                        field("分辨率")
                        HStack(spacing: Space.sm) {
                            Text(verbatim: detail.display.replacingOccurrences(of: "x", with: "×"))
                            if configuration?.displayRefit == true { Text("跟随窗口缩放").foregroundStyle(TartkitTheme.secondaryText) }
                        }.gridCellColumns(3)
                    }
                    GridRow {
                        field("MAC")
                        Text(verbatim: detail.macAddress).gridCellColumns(3)
                    }
                    GridRow {
                        field("IP")
                        if vm.running {
                            HStack {
                                if let address = resolvedIP ?? model.ips[vm.name] { Text(verbatim: address) }
                                else { Text("等待地址").foregroundStyle(TartkitTheme.secondaryText) }
                                Button { resolving = true } label: { PhIcon(.chevron, size: 13) }
                                    .buttonStyle(.plain).accessibilityLabel("选择解析方式").help("选择解析方式").pointerStyle(.link)
                            }.gridCellColumns(3)
                        } else { Text("运行后显示").foregroundStyle(TartkitTheme.secondaryText).gridCellColumns(3) }
                    }
                }.monospacedDigit().textSelection(.enabled)

                HStack {
                    Spacer()
                    Button("修改配置…") { editing = true }
                        .buttonStyle(FlatButtonStyle()).disabled(vm.state != .stopped || configuration == nil || loadError != nil)
                        .help("虚拟机停止后可修改配置")
                }
            } else if loadError == nil { ProgressView().controlSize(.small) }
            if let loadError { Text(verbatim: loadError).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task(id: vm.name) {
            resolvedIP = nil
            configuration = previewConfig
            loadError = nil
            if previewConfig == nil { await refreshSelection() }
        }
        .onChange(of: vm.state) { resolvedIP = nil }
        .sheet(isPresented: $editing, onDismiss: readConfiguration) {
            if let detail, let configuration {
                HardwareEditor(model: model, vm: vm, detail: detail, configuration: configuration)
            }
        }
        .sheet(isPresented: $resolving) {
            ResolverView(model: model, vm: vm, resolver: $resolver, wait: $wait, address: $resolvedIP)
        }
    }

    private func field(_ key: LocalizedStringKey) -> some View {
        Text(key).foregroundStyle(TartkitTheme.secondaryText).gridColumnAlignment(.leading)
    }

    private func refreshSelection() async {
        guard let client = model.client else {
            loadError = String(localized: "没找到 tart")
            return
        }
        do {
            let fresh = try await client.get(vm.name)
            try Task.checkCancellation()
            model.details[vm.name] = fresh
            readConfiguration()
        } catch {
            guard !Task.isCancelled else { return }
            model.details[vm.name] = nil
            loadError = error.localizedDescription
        }
    }

    private func readConfiguration() {
        if let previewConfig { configuration = previewConfig; return }
        do {
            configuration = try VMConfig.read(home: model.home, vm: vm.name)
            loadError = nil
        } catch {
            configuration = nil
            loadError = error.localizedDescription
        }
    }
}
