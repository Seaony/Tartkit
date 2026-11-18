#if DEBUG
import Foundation
import TartCore

@MainActor
enum RunAcceptance {
    private static let name = "tartkit-test-1"

    static func run() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(component: "tartkit-check-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(profileFile: directory.appending(component: "profiles.json"))
        await model.locate("")
        await model.refresh()
        guard let vm = model.machines.first(where: { $0.name == name }),
              let store = model.store, let client = model.client else {
            throw failure(model.errorMessage ?? "找不到测试克隆")
        }

        func expectState(_ state: VMState) async throws -> VM {
            let deadline = ContinuousClock.now.advanced(by: .seconds(45))
            repeat {
                await model.refresh()
                if let vm = model.machines.first(where: { $0.name == name }), vm.state == state,
                   try await client.get(name).state == state { return vm }
                try await Task.sleep(for: .seconds(3))
            } while ContinuousClock.now < deadline
            throw failure(model.failures[name] ?? model.errorMessage ?? "测试机状态与预期不符：\(state)")
        }

        var profile = model.profile(for: name)
        profile.display = .headless
        profile.suspendable = true
        try store.save(profile, for: name)
        if CommandLine.arguments.contains("--mac-profile-check") {
            guard vm.state == .stopped else { throw failure("测试机需要停止") }
            try await checkMacProfiles(model, vm: vm)
        } else if CommandLine.arguments.contains("--launch-and-exit") {
            guard vm.state == .stopped else { throw failure("测试机启动前须处于停止状态") }
            let start = ProcessInfo.processInfo.systemUptime
            await model.start(vm)
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            guard model.machines.first(where: { $0.name == name })?.running == true,
                  !model.busy.contains(name), model.failures[name] == nil,
                  let process = model.processes[name], !process.hasWindow, process.suspendable else {
                throw failure(model.failures[name] ?? model.errorMessage ?? "启动状态或进程识别错误")
            }
            print(String(format: "启动后 %.3f 秒面板模型进入运行状态，进程 %d，启动参数 %@", elapsed, process.pid, process.arguments.joined(separator: " ")))
            guard elapsed <= 3 else { throw failure("启动超过 3 秒") }
        } else if CommandLine.arguments.contains("--external-stop") {
            guard vm.running, let process = model.processes[name], !process.hasWindow else {
                throw failure("找不到外部启动的无窗口进程")
            }
            print("识别外部进程 \(process.pid)，\(process.arguments)")
            await model.stop(vm)
            _ = try await expectState(.stopped)
            print("正常停止后状态 stopped")
        } else {
            guard vm.state == .running, model.processes[name]?.suspendable == true else {
                throw failure("请先以 --launch-and-exit 启动测试机")
            }
            print("新应用进程读到运行中的测试机 PID \(model.processes[name]!.pid)")
            await model.stop(vm, suspend: true)
            let suspended = try await expectState(.suspended)
            print("挂起后状态 suspended")
            profile.suspendable = false
            try store.save(profile, for: name)

            func resume(_ vm: VM) async throws -> VM {
                await model.start(vm)
                guard let resumed = model.machines.first(where: { $0.name == name }), resumed.running,
                      !model.busy.contains(name), let process = model.processes[name], process.suspendable else {
                    throw failure("默认配置恢复后未识别为可挂起进程")
                }
                print("默认配置恢复后仍可挂起，PID \(process.pid)，\(process.arguments)")
                return resumed
            }
            let first = try await resume(suspended)
            await model.stop(first, suspend: true)
            let secondSnapshot = try await expectState(.suspended)
            print("默认配置恢复后再次挂起成功")
            let second = try await resume(secondSnapshot)
            await model.stop(second, force: true)
            let stopped = try await expectState(.stopped)
            print("强制停止后状态 stopped")

            profile.extraArguments = ["--tartkit-test-unknown-option"]
            let start = ProcessInfo.processInfo.systemUptime
            await model.start(stopped, profile: profile)
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            guard let error = model.failures[name], error.contains("--tartkit-test-unknown-option"),
                  !model.busy.contains(name) else { throw failure("未观察到启动器原始报错") }
            print(String(format: "未开启面板轮询，%.3f 秒收到启动失败，%@", elapsed, error.components(separatedBy: .newlines)[0]))
        }
    }

    private static func checkMacProfiles(_ model: AppModel, vm: VM) async throws {
        guard let executable = model.installation?.executable else { throw failure("找不到 tart") }
        var suspendable = Profile()
        suspendable.display = .headless
        suspendable.suspendable = true
        var recovery = Profile()
        recovery.display = .headless
        recovery.recovery = true
        recovery.devices.trackpad = false
        for profile in [suspendable, recovery] {
            await model.start(vm, profile: profile)
            // running 锁建立后仍可能因初始化失败而退出，留够五秒观察。
            try await Task.sleep(for: .milliseconds(5250))
            await model.refresh()
            guard let running = model.machines.first(where: { $0.name == name }), running.running,
                  let process = model.processes[name], model.failures[name] == nil else {
                throw failure(model.failures[name] ?? model.errorMessage ?? "未保持运行")
            }
            let expected = profile.runArguments(vm: name)
            let ps = ProcessTartClient(executable: URL(filePath: "/bin/ps"))
            let actual = try await ps.execute(["-ww", "-p", String(process.pid), "-o", "args="]).text
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let preview = CommandPreview.render(expected, executable: executable.path)
            print("预览  " + preview + "\n实测  " + actual)
            await model.stop(running, force: true)
            guard model.machines.first(where: { $0.name == name })?.state == .stopped,
                  process.arguments == expected,
                  actual.hasSuffix(" " + expected.joined(separator: " ")) else {
                throw failure("实测进程参数或停止状态与预期不符")
            }
        }
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "RunAcceptance", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
#endif
