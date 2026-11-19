import SwiftUI
import TartCore

struct OverviewView: View {
    let model: AppModel
    let vm: VM
    private let previewConfig: VMConfig?
    @Environment(\.openWindow) private var openWindow
    @State private var configuration: VMConfig?
    @State private var loadError: String?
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
                TartkitFormSection(title: "计算与存储") {
                    TartkitSideRow("CPU") { Text("\(detail.cpu) 核") }
                    TartkitSideRow("内存") {
                        Text(verbatim: "\((Double(detail.memoryMB) / 1024).formatted()) GB")
                    }
                    TartkitSideRow("磁盘") {
                        if let disk = detail.diskGB {
                            Text("\(disk) GB（已用 \(detail.sizeGB.formatted(.number.precision(.fractionLength(0...1)))) GB，\(detail.diskFormat) 格式）")
                        } else { Text(verbatim: "\(detail.sizeGB.formatted()) GB · \(detail.diskFormat)") }
                    }
                }
                .monospacedDigit().textSelection(.enabled)
                TartkitFormSection(title: "显示与网络") {
                    TartkitSideRow("分辨率") {
                        HStack(spacing: Space.sm) {
                            Text(verbatim: detail.display.replacingOccurrences(of: "x", with: "×"))
                            if configuration?.displayRefit == true {
                                Text("跟随窗口缩放").font(.callout).foregroundStyle(TartkitTheme.secondaryText)
                            }
                        }
                    }
                    TartkitSideRow("MAC") { Text(verbatim: detail.macAddress) }
                    TartkitSideRow("IP") {
                        if vm.running {
                            HStack(spacing: Space.xs) {
                                if let address = resolvedIP ?? model.ips[vm.name] { Text(verbatim: address) }
                                else { Text("等待地址").foregroundStyle(TartkitTheme.secondaryText) }
                                Button { resolving = true } label: { SolarIcon(.chevron, size: 13) }
                                    .buttonStyle(FlatIconButtonStyle()).accessibilityLabel("选择解析方式").help("选择解析方式")
                            }
                        } else { Text("运行后显示").foregroundStyle(TartkitTheme.secondaryText) }
                    }
                }
                .monospacedDigit().textSelection(.enabled)
            } else if loadError == nil { ProgressView().controlSize(.small) }
            if let loadError { Text(verbatim: loadError).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("设置…") {
                    model.editProfile(vm.name, temporary: false, initialTab: "hardware")
                    openWindow(id: "profile")
                }
                .buttonStyle(FlatButtonStyle())
                .disabled(model.busy.contains(vm.name))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task(id: vm.name) {
            resolvedIP = nil
            configuration = previewConfig
            loadError = nil
            if previewConfig == nil { await refreshSelection() }
        }
        .onChange(of: vm.state) { resolvedIP = nil }
        .onChange(of: model.hardwareSettingsRevision) { readConfiguration() }
        .sheet(isPresented: $resolving) {
            ResolverView(model: model, vm: vm, resolver: $resolver, wait: $wait, address: $resolvedIP)
        }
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
