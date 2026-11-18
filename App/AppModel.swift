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
    var temporaryProfile = false
    var editorVM: String?
    var editorRequest = UUID()
    var editorProfile: Profile?
    func editProfile(_ vm: String, profile: Profile?, temporary: Bool) {
        editorVM = vm
        editorProfile = profile
        temporaryProfile = temporary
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
    var hostCPU = ProcessInfo.processInfo.processorCount
    var hostMemory = Int(ProcessInfo.processInfo.physicalMemory / (1024 * 1024))
    var store: ProfileStore?
    let jobs = JobQueue()
    let launcher = RunLauncher()
    private var searchID = UUID()
    private var lastIPProbe: [String: Date] = [:]
    private var ipTasks: [String: Task<Void, Never>] = [:]
    private var refreshing = false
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
        installation.map { ProcessTartClient(executable: $0.executable, environment: environment) }
    }
    var stopTimeout: Int { UserDefaults.standard.object(forKey: "stopTimeout") as? Int ?? 30 }

    init(profileFile: URL = ProfileStore.defaultURL) {
        do { store = try ProfileStore(fileURL: profileFile) }
        catch { errorMessage = error.localizedDescription; TartLog.error(.profiles, message: error.localizedDescription) }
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
        } catch {
            guard searchID == id else { return }
            installation = nil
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
        guard let client, let installation, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let all = try await client.list()
            try Task.checkCancellation()
            images = all.filter { $0.source == "oci" }
            let local = all.filter { $0.source == "local" && !$0.name.contains(".snap-") }
            snapshots = all.filter { $0.source == "local" && $0.name.contains(".snap-") }
            machines = local
            let names = Set(local.map(\.name))
            details = details.filter { names.contains($0.key) }
            for vm in local {
                if details[vm.name]?.state != vm.state {
                    details[vm.name] = try await client.get(vm.name)
                }
                if vm.running {
                    failures[vm.name] = nil
                    processes[vm.name] = TartRunProcess.find(name: vm.name, executable: installation.executable)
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
            try store?.reconcile(names: names, macAddresses: details.mapValues(\.macAddress))
        } catch is CancellationError {} catch {
            errorMessage = error.localizedDescription
            TartLog.error(.inventory, message: error.localizedDescription)
        }
    }

    private func resolveIP(_ vm: VM, client: any TartClient) {
        guard ipTasks[vm.name] == nil else { return }
        if let last = lastIPProbe[vm.name], ips[vm.name] != nil, Date().timeIntervalSince(last) < 15 { return }
        lastIPProbe[vm.name] = Date()
        let args = processes[vm.name]?.arguments ?? []
        ipTasks[vm.name] = Task {
            defer { ipTasks[vm.name] = nil }
            if let ip = try? await client.ip(vm.name, resolver: "agent"), !ip.isEmpty, !Task.isCancelled {
                agentVMs.insert(vm.name)
                ips[vm.name] = ip
                return
            }
            if !Task.isCancelled { agentVMs.remove(vm.name) }
            guard !Task.isCancelled, !args.contains(where: { $0.hasPrefix("--net-softnet") }) else { return }
            let resolver = args.contains(where: { $0.hasPrefix("--net-bridged") }) ? "arp" : "dhcp"
            if let ip = try? await client.ip(vm.name, resolver: resolver), !Task.isCancelled { ips[vm.name] = ip }
        }
    }

    func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await operation() }
            catch { errorMessage = error.localizedDescription }
        }
    }

    func profile(for name: String) -> Profile { store?.vms[name]?.defaultProfile ?? Profile() }

    @discardableResult
    func start(_ vm: VM, profile chosen: Profile? = nil, password: String? = nil) async -> Bool {
        guard let installation, !vm.running, store != nil, busy.insert(vm.name).inserted else { return false }
        var confirmed = false
        failures[vm.name] = nil
        expectedStops.remove(vm.name)
        do {
            let profile = chosen ?? profile(for: vm.name)
            let secret = try profile.provisioning == nil ? nil : password ?? ProvisioningKeychain.password(for: profile.id)
            if details[vm.name] == nil { details[vm.name] = try await client?.get(vm.name) }
            guard let context = try validationContext(for: vm) else { throw CocoaError(.fileReadUnknown) }
            do {
                let issues = ProfileValidator.validate(profile, context: context, password: secret)
                if !issues.isEmpty {
                    throw NSError(domain: "Tartkit", code: 1, userInfo: [NSLocalizedDescriptionKey: issues.map { NSLocalizedString($0.rawValue, comment: "") }.joined(separator: "\n")])
                }
            }
            let directory = home.appending(path: "vms").appending(component: vm.name)
            let socketPath = directory.appending(component: "control.sock").path
            func socketIdentity() -> String? {
                var info = stat()
                guard lstat(socketPath, &info) == 0 else { return nil }
                return "\(info.st_ino)-\(info.st_birthtimespec.tv_sec)-\(info.st_birthtimespec.tv_nsec)"
            }
            let previousSocket = vm.state == .suspended ? socketIdentity() : nil
            let args = profile.runArguments(vm: vm.name, password: secret, resuming: vm.state == .suspended)
            try await launcher.launch(name: vm.name, executable: installation.executable, arguments: args,
                environment: environment, vmDirectory: directory) { [weak self] event in
                Task { @MainActor in
                    guard let self else { return }
                    self.busy.remove(event.name)
                    let expected = self.expectedStops.remove(event.name) != nil
                    if event.startupFailed && !expected {
                        self.failures[event.name] = event.output.isEmpty ? "tart (\(event.status))" : event.output
                    }
                    if !self.watching.isEmpty { await self.refresh() }
                }
            }
            // 恢复取得运行锁后还在读取内存。新控制套接字在恢复完成后才创建。
            let deadline = ContinuousClock.now.advanced(by: .seconds(vm.state == .suspended ? 180 : 5))
            while ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(150))
                if failures[vm.name] != nil { break }
                if vm.state == .suspended {
                    guard let current = socketIdentity(), current != previousSocket else { continue }
                }
                if let current = try await client?.get(vm.name), current.running { confirmed = true; await refresh(); break }
            }
            if confirmed { FirstBootEligibility.consume(vm:vm.name,home:home) }
            if confirmed, profile.provisioning != nil, let store,
               var saved = store.vms[vm.name]?.profiles.first(where: { $0.id == profile.id && $0.provisioning != nil }) {
                saved.provisioning = nil
                do { try store.save(saved, for:vm.name,password:nil) }
                catch { errorMessage = error.localizedDescription }
            }
        } catch {
            failures[vm.name] = error.localizedDescription
            errorMessage = error.localizedDescription
        }
        busy.remove(vm.name)
        return confirmed
    }

    func validationContext(for vm: VM) throws -> ValidationContext? {
        guard let detail = details[vm.name] else { return nil }
        let config = try VMConfig.read(home: home, vm: vm.name)
        return ValidationContext(os: detail.os, hostMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
            supportsNested: VZGenericPlatformConfiguration.isNestedVirtualizationSupported,
            hasRosetta: VZLinuxRosettaDirectoryShare.availability == .installed,
            hasMachineIdentifier: config.hasMachineIdentifier,
            canProvision: FirstBootEligibility.contains(vm: vm.name, home: home),
            macAddress: detail.macAddress, runningMACs: Set(machines.filter { $0.running && $0.name != vm.name }.compactMap { details[$0.name]?.macAddress }),
            resuming: vm.state == .suspended)
    }

    func stop(_ vm: VM, force: Bool = false, suspend: Bool = false) async {
        guard let client, busy.insert(vm.name).inserted else { return }
        defer { busy.remove(vm.name) }
        do {
            expectedStops.insert(vm.name)
            if suspend { try await client.suspend(vm.name) }
            else { try await client.stop(vm.name, timeout: force ? 0 : stopTimeout) }
            let deadline = ContinuousClock.now.advanced(by: .seconds(max(30,stopTimeout)))
            while try await client.get(vm.name).running {
                guard ContinuousClock.now < deadline else { throw CocoaError(.userCancelled, userInfo:[NSLocalizedDescriptionKey:String(localized:"虚拟机仍在运行，请查看日志")]) }
                try await Task.sleep(for:.milliseconds(250))
            }
            if suspend, try await client.get(vm.name).state != .suspended {
                let url = TartLog.runFile(name:vm.name)
                errorMessage = (try? TartLog.tail(url)) ?? String(localized:"挂起失败，请查看日志")
            }
        } catch {
            expectedStops.remove(vm.name)
            if (try? await client.get(vm.name))?.running != false { errorMessage = error.localizedDescription }
        }
        await refresh()
    }

    func activate(_ vm: VM) {
        if let process = processes[vm.name], process.hasWindow,
           let app = NSRunningApplication(processIdentifier: process.pid), app.activate(options: []) { return }
        if let ip = ips[vm.name] { AppConnections.copy(ip) }
    }
}
