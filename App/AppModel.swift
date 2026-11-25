import AppKit
import Foundation
import Observation
import TartCore
import Virtualization

@MainActor @Observable
final class AppModel {
    var installation: TartInstallation?
    var locating = true
    var errorMessage: String?
    var menuRunningCount = 0
    @ObservationIgnored var menuScanTicket: UInt = 0
    var panelVisible = false {
        didSet { if panelVisible != oldValue { menuScanTicket &+= 1 } }
    }
    var machines: [VM] = []
    var images: [VM] = []
    var details: [String: VMDetail] = [:]
    var ips: [String: String] = [:]
    var agentVMs: Set<String> = []
    var busy: Set<String> = []
    private var expectedStops = Set<String>()
    var failures: [String: String] = [:]
    var processes: [String: TartRunProcess] = [:]
    var selected: String?
    // 面板菜单发起的重命名或删除，交给管理窗口弹出确认框。
    var pendingManagerNameEdit: ManagerNameEditRequest?

    func requestManagerNameEdit(_ name: String, renaming: Bool) -> Bool {
        guard machines.contains(where: { $0.name == name && !$0.running }), !busy.contains(name) else { return false }
        selected = name
        pendingManagerNameEdit = ManagerNameEditRequest(name: name, renaming: renaming)
        return true
    }

    var temporaryProfile = false
    var editorVM: String?
    var editorRequest = UUID()
    private(set) var editorInitialTab = "display"
    var hardwareSettingsRevision = 0
    func editProfile(_ vm: String, temporary: Bool, initialTab: String = "display") {
        editorVM = vm
        temporaryProfile = temporary
        editorInitialTab = initialTab
        editorRequest = UUID()
    }
    var transferRequest = UUID()
    var settlingTransfers = 0
    var hasPendingTransfers: Bool { settlingTransfers > 0 || jobs.jobs.contains { $0.state.isActive } }
    func openTransfer(_ kind: String, file: URL? = nil) {
        transfer = kind
        importURL = file
        transferRequest = UUID()
    }
    var transfer = "create"
    var importURL: URL?
    var snapshots: [VM] = []
    private var loadedStore: ProfileStore?
    private var stores: [URL: ProfileStore] = [:]
    private let profileFileOverride: URL?
    private var initialHomeID: String?
    private var activeHomeID: String?
    private(set) var runLogDirectory = TartLog.directory
    var store: ProfileStore? { isCurrentHome(homeGeneration) ? loadedStore : nil }
    let jobs = JobQueue()
    let updates: UpdateController
    private(set) var launcher = RunLauncher()
    private var searchID = UUID()
    private var lastIPProbe: [String: Date] = [:]
    private var ipTasks: [String: Task<Void, Never>] = [:]
    private var inventoryHome: URL?
    private var homeGeneration = UUID()
    private var refreshingHome: UUID?
    private var previousNames: Set<String>?
    private func isCurrentHome(_ generation: UUID) -> Bool {
        homeGeneration == generation && inventoryHome == home && activeHomeID != nil
            && (try? ProfileStore.storageID(for: home)) == activeHomeID
    }

    func synchronizeHome() {
        let location = home
        let rootID: String?
        var rootError: Error?
        do { rootID = try ProfileStore.storageID(for: location) }
        catch { rootID = nil; rootError = error }
        guard inventoryHome != location || activeHomeID != rootID else { return }
        if inventoryHome != nil {
            // 新目录中同名的机器要重新读取。旧目录的运行进程继续工作。
            for task in ipTasks.values { task.cancel() }
            ipTasks.removeAll()
            lastIPProbe.removeAll()
            menuScanTicket &+= 1
            menuRunningCount = 0
            machines = []; images = []; snapshots = []
            details = [:]; ips = [:]; processes = [:]
            failures = [:]; busy = []; expectedStops = []; agentVMs = []
            selected = nil; editorVM = nil; pendingManagerNameEdit = nil
            editorRequest = UUID()
            errorMessage = nil
            previousNames = nil
        }
        inventoryHome = location
        activeHomeID = rootID
        homeGeneration = UUID()
        loadedStore = nil
        guard let rootID else {
            errorMessage = rootError?.localizedDescription
            return
        }
        if initialHomeID == nil { initialHomeID = rootID }
        let file = profileFileOverride ?? ProfileStore.defaultURL
        let direct = profileFileOverride == nil ? rootID == "default" : rootID == initialHomeID
        let scopedFile = direct ? file : file.deletingLastPathComponent()
            .appending(path: "homes").appending(component: rootID).appending(component: file.lastPathComponent)
        runLogDirectory = rootID == "default" ? TartLog.directory :
            TartLog.directory.appending(path: "homes").appending(component: rootID)
        launcher = RunLauncher(logDirectory: runLogDirectory)
        do {
            // 旧任务仍可能持有这个实例。切回来时沿用它，避免两个实例先后覆盖同一份文件。
            if let existing = stores[scopedFile] {
                try existing.reload()
                loadedStore = existing
            } else {
                let fresh = try ProfileStore(fileURL: scopedFile)
                stores[scopedFile] = fresh
                loadedStore = fresh
            }
        } catch {
            errorMessage = error.localizedDescription
            TartLog.error(.profiles, message: error.localizedDescription)
        }
    }
    private var watching: Set<UUID> = []
    private var polling: Task<Void, Never>?
    var home: URL {
        let path = UserDefaults.standard.string(forKey: "tartHome") ?? ""
        return path.isEmpty ? URL(filePath: ProcessInfo.processInfo.environment["TART_HOME"] ?? NSHomeDirectory() + "/.tart") : URL(filePath: (path as NSString).expandingTildeInPath)
    }
    var environment: [String:String] {
        TartEnvironment(home: home, autoPrune: !UserDefaults.standard.bool(forKey: "disablePrune"),
                        pruneLimit: UserDefaults.standard.object(forKey: "pruneLimit") as? Int).applying()
    }
    var client: (any TartClient)? {
        guard isCurrentHome(homeGeneration) else { return nil }
        return installation.map { ProcessTartClient(executable: $0.executable, environment: environment) }
    }
    var stopTimeout: Int { UserDefaults.standard.object(forKey: "stopTimeout") as? Int ?? 30 }

    init(profileFile: URL? = nil, offlineUpdates: Bool = false) {
        profileFileOverride = profileFile
        updates = UpdateController(offline: profileFile != nil || offlineUpdates)
        synchronizeHome()
    }

    func locate(_ customPath: String) async {
        let id = UUID()
        searchID = id
        locating = installation == nil
        defer { if searchID == id { locating = false } }
        do {
            let found = try await TartLocator.locate(customPath: customPath)
            guard searchID == id else { return }
            installation = found
            if found == nil { menuRunningCount = 0 }
        } catch {
            guard searchID == id else { return }
            installation = nil
            menuRunningCount = 0
            errorMessage = error.localizedDescription
        }
    }

    func watch(_ id: UUID) {
        watching.insert(id)
        guard polling == nil else { return }
        polling = Task {
            while !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(for: .seconds(3)) } catch { break }
            }
        }
    }

    func unwatch(_ id: UUID) {
        watching.remove(id)
        if watching.isEmpty {
            polling?.cancel()
            polling = nil
            for task in ipTasks.values { task.cancel() }
            ipTasks.removeAll()
        }
    }

    func refresh() async {
        synchronizeHome()
        let generation = homeGeneration, root = home
        guard let client, let installation, refreshingHome != generation else { return }
        refreshingHome = generation
        defer { if refreshingHome == generation { refreshingHome = nil } }
        do {
            let all = try await client.list()
            try Task.checkCancellation()
            guard isCurrentHome(generation) else { return }
            images = all.filter { $0.source == "oci" }
            let grouped = SnapshotName.inventory(all.filter { $0.source == "local" }, preferences: store?.vms ?? [:])
            let local = grouped.machines
            snapshots = grouped.snapshots
            machines = local
            if panelVisible { menuRunningCount = MenuBarStatus(machines: all).runningCount }
            let names = Set(local.map(\.name))
            details = details.filter { names.contains($0.key) }
            for vm in local {
                if details[vm.name]?.state != vm.state {
                    let detail = try await client.get(vm.name)
                    guard isCurrentHome(generation), !Task.isCancelled else { return }
                    details[vm.name] = detail
                }
                if vm.running {
                    failures[vm.name] = nil
                    processes[vm.name] = TartRunProcess.find(name: vm.name, executable: installation.executable,
                        vmDirectory: root.appending(path: "vms").appending(component: vm.name))
                    resolveIP(vm, client: client)
                } else {
                    processes[vm.name] = nil
                    lastIPProbe[vm.name] = nil
                    ips[vm.name] = nil
                    agentVMs.remove(vm.name)
                    ipTasks[vm.name]?.cancel()
                    ipTasks[vm.name] = nil
                }
            }
            try store?.reconcile(names: names, macAddresses: details.mapValues(\.macAddress), previousNames: previousNames)
            if let store { try SnapshotName.registerDiscovered(grouped.snapshots,in:store) }
            previousNames = names
        } catch is CancellationError {} catch {
            guard isCurrentHome(generation) else { return }
            errorMessage = error.localizedDescription
            TartLog.error(.inventory, message: error.localizedDescription)
        }
    }

    private func resolveIP(_ vm: VM, client: any TartClient) {
        guard ipTasks[vm.name] == nil else { return }
        if let last = lastIPProbe[vm.name], ips[vm.name] != nil, Date().timeIntervalSince(last) < 15 { return }
        lastIPProbe[vm.name] = Date()
        let args = processes[vm.name]?.arguments ?? []
        let generation = homeGeneration
        ipTasks[vm.name] = Task {
            defer { if isCurrentHome(generation), !Task.isCancelled { ipTasks[vm.name] = nil } }
            if let ip = try? await client.ip(vm.name, resolver: "agent"), !ip.isEmpty, !Task.isCancelled, isCurrentHome(generation) {
                agentVMs.insert(vm.name)
                ips[vm.name] = ip
                return
            }
            guard isCurrentHome(generation) else { return }
            if !Task.isCancelled { agentVMs.remove(vm.name) }
            guard !Task.isCancelled, !args.contains(where: { $0.hasPrefix("--net-softnet") }) else { return }
            let resolver = args.contains(where: { $0.hasPrefix("--net-bridged") }) ? "arp" : "dhcp"
            if let ip = try? await client.ip(vm.name, resolver: resolver), !Task.isCancelled, isCurrentHome(generation) { ips[vm.name] = ip }
        }
    }

    func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        let generation = homeGeneration
        Task {
            guard isCurrentHome(generation) else { return }
            do { try await operation() }
            catch { if isCurrentHome(generation) { errorMessage = error.localizedDescription } }
        }
    }

    func profile(for name: String) -> Profile { store?.vms[name]?.profile ?? Profile() }

    @discardableResult
    func start(_ vm: VM, profile chosen: Profile? = nil, password: String? = nil) async -> Bool {
        let generation = homeGeneration, root = home
        guard isCurrentHome(generation), let installation, let client, !vm.running, let launchStore = store,
              busy.insert(vm.name).inserted else { return false }
        let launchEnvironment = environment, scopedLauncher = launcher
        defer { if isCurrentHome(generation) { busy.remove(vm.name) } }
        var confirmed = false
        failures[vm.name] = nil
        expectedStops.remove(vm.name)
        do {
            let profile = chosen ?? launchStore.vms[vm.name]?.profile ?? Profile()
            let secret = try profile.provisioning == nil ? nil : password ?? ProvisioningKeychain.password(for: profile.id)
            if details[vm.name] == nil {
                let detail = try await client.get(vm.name)
                guard isCurrentHome(generation) else { return false }
                details[vm.name] = detail
            }
            guard let context = try validationContext(for: vm) else { throw CocoaError(.fileReadUnknown) }
            do {
                let issues = ProfileValidator.validate(profile, context: context, password: secret)
                if !issues.isEmpty {
                    throw NSError(domain: "Tartkit", code: 1, userInfo: [NSLocalizedDescriptionKey: issues.map { NSLocalizedString($0.rawValue, comment: "") }.joined(separator: "\n")])
                }
            }
            let directory = root.appending(path: "vms").appending(component: vm.name)
            let socketPath = directory.appending(component: "control.sock").path
            func socketIdentity() -> String? {
                var info = stat()
                guard lstat(socketPath, &info) == 0 else { return nil }
                return "\(info.st_ino)-\(info.st_birthtimespec.tv_sec)-\(info.st_birthtimespec.tv_nsec)"
            }
            let previousSocket = vm.state == .suspended ? socketIdentity() : nil
            let args = profile.runArguments(vm: vm.name, password: secret, resuming: vm.state == .suspended)
            try await scopedLauncher.launch(name: vm.name, executable: installation.executable, arguments: args,
                environment: launchEnvironment, vmDirectory: directory) { [weak self] event in
                Task { @MainActor in
                    guard let self, self.isCurrentHome(generation) else { return }
                    self.busy.remove(event.name)
                    let expected = self.expectedStops.remove(event.name) != nil
                    if event.startupFailed && !expected {
                        self.failures[event.name] = event.output.isEmpty ? "tart (\(event.status))" : event.output
                    }
                    if !self.watching.isEmpty { await self.refresh() }
                    if !self.panelVisible { await self.scanMenuStatus() }
                }
            }
            // 恢复取得运行锁后还在读取内存。新控制套接字在恢复完成后才创建。
            let deadline = ContinuousClock.now.advanced(by: .seconds(vm.state == .suspended ? 180 : 5))
            while ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(150))
                if isCurrentHome(generation), failures[vm.name] != nil { break }
                if vm.state == .suspended {
                    guard let current = socketIdentity(), current != previousSocket else { continue }
                }
                let current = try await client.get(vm.name)
                if current.running {
                    confirmed = true
                    if isCurrentHome(generation) { await refresh() }
                    break
                }
            }
            if confirmed { FirstBootEligibility.consume(vm:vm.name,home:root) }
            if confirmed, var saved = launchStore.vms[vm.name]?.profile,
               saved.id == profile.id, saved.provisioning != nil {
                // 首次启动设置已经失效，只清理保存配置中的这项一次性设置。
                saved.provisioning = nil
                do { try launchStore.save(saved, for: vm.name, password: nil) }
                catch {
                    if isCurrentHome(generation) { errorMessage = error.localizedDescription }
                    TartLog.error(.profiles, message: error.localizedDescription)
                }
            }
        } catch {
            guard isCurrentHome(generation) else { return false }
            failures[vm.name] = error.localizedDescription
            errorMessage = error.localizedDescription
        }
        if !panelVisible { await scanMenuStatus() }
        return confirmed && isCurrentHome(generation)
    }

    func validationContext(for vm: VM) throws -> ValidationContext? {
        guard let detail = details[vm.name] else { return nil }
        let config = try VMConfig.read(home: home, vm: vm.name)
        return launchContext(os: detail.os, hasMachineIdentifier: config.hasMachineIdentifier,
            canProvision: FirstBootEligibility.contains(vm: vm.name, home: home),
            macAddress: detail.macAddress, excludingVM: vm.name, resuming: vm.state == .suspended)
    }

    func launchContext(os: String, hasMachineIdentifier: Bool, canProvision: Bool,
                       macAddress: String = "", excludingVM: String? = nil, resuming: Bool = false) -> ValidationContext {
        ValidationContext(os: os, hostMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
            supportsNested: VZGenericPlatformConfiguration.isNestedVirtualizationSupported,
            hasRosetta: VZLinuxRosettaDirectoryShare.availability == .installed,
            hasMachineIdentifier: hasMachineIdentifier, canProvision: canProvision, macAddress: macAddress,
            runningMACs: Set(machines.filter { $0.running && $0.name != excludingVM }.compactMap { details[$0.name]?.macAddress }),
            resuming: resuming)
    }

    func stop(_ vm: VM, force: Bool = false, suspend: Bool = false) async {
        let generation = homeGeneration
        guard isCurrentHome(generation), let client, busy.insert(vm.name).inserted else { return }
        defer { if isCurrentHome(generation) { busy.remove(vm.name) } }
        do {
            expectedStops.insert(vm.name)
            if suspend { try await client.suspend(vm.name) }
            else { try await client.stop(vm.name, timeout: force ? 0 : stopTimeout) }
            let deadline = ContinuousClock.now.advanced(by: .seconds(max(30,stopTimeout)))
            while try await client.get(vm.name).running {
                guard isCurrentHome(generation) else { return }
                guard ContinuousClock.now < deadline else { throw CocoaError(.userCancelled, userInfo:[NSLocalizedDescriptionKey:String(localized:"虚拟机仍在运行，请查看日志")]) }
                try await Task.sleep(for:.milliseconds(250))
            }
            if suspend, try await client.get(vm.name).state != .suspended, isCurrentHome(generation) {
                let url = TartLog.runFile(name:vm.name, directory:runLogDirectory)
                errorMessage = (try? TartLog.tail(url)) ?? String(localized:"挂起失败，请查看日志")
            }
        } catch {
            guard isCurrentHome(generation) else { return }
            expectedStops.remove(vm.name)
            if (try? await client.get(vm.name))?.running != false, isCurrentHome(generation) { errorMessage = error.localizedDescription }
        }
        await refresh()
        if !panelVisible { await scanMenuStatus() }
    }

    func activate(_ vm: VM) {
        guard isCurrentHome(homeGeneration) else { return }
        if let process = processes[vm.name], process.hasWindow,
           let app = NSRunningApplication(processIdentifier: process.pid), app.activate(options: []) { return }
        if let ip = ips[vm.name] { AppConnections.copy(ip) }
    }
}

struct ManagerNameEditRequest: Equatable {
    let name: String
    let renaming: Bool
}
