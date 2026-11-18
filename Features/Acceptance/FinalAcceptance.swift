#if DEBUG
import Foundation
import TartCore
import Virtualization

@MainActor
enum FinalAcceptance {
    private static let name = "tartkit-test-ipsw"
    private static let home = URL(filePath: "/tmp/tartkit-tart-home-ipsw", directoryHint: .isDirectory)

    static func run() async throws {
        let model = AppModel(profileFile: home.appending(component: "acceptance-profiles.json"))
        guard model.home.standardizedFileURL.path == home.standardizedFileURL.path,
              model.environment["TART_NO_AUTO_PRUNE"] == "1",
              FileManager.default.fileExists(atPath: home.appending(component: ".tartkit-acceptance").path) else {
            throw error("首次启动验收需要专用的临时目录")
        }
        if CommandLine.arguments.contains("--forget-test-disk") {
            FirstBootEligibility.consume(vm: name, home: home)
            return
        }
        await model.locate("")
        guard let installation = model.installation else { throw error("找不到 tart") }
        await model.refresh()
        let installRecoveredImage = CommandLine.arguments.contains("--install-recovered-ipsw")
        if CommandLine.arguments.contains("--create-test-disk") || installRecoveredImage {
            guard model.machines.isEmpty && model.images.isEmpty else { throw error("测试目录已有虚拟机或镜像") }
            var draft = TransferDraft(kind: .create)
            draft.name = name
            let localFile = home.appending(component: "acceptance-recovered.ipsw")
            if installRecoveredImage {
                guard FileManager.default.fileExists(atPath: home.appending(component: ".verified-ipsw").path),
                      FileManager.default.fileExists(atPath: home.appending(component: ".create-started").path) else {
                    throw error("续传的 IPSW 尚未完成校验")
                }
                draft.ipsw = .file
                draft.ipswLocation = localFile.path
            }
            // 首次网络新建和使用完整本地文件的恢复安装都只允许执行一次。
            let marker = installRecoveredImage ? ".local-install-started" : ".create-started"
            try Data().write(to: home.appending(component: marker), options: .withoutOverwriting)
            model.submitTransfer(draft, request: draft.request, installation: installation)
            guard let id = model.jobs.jobs.last?.id else { throw error("新建任务未入队") }
            while let job = model.jobs.jobs.first(where: { $0.id == id }), job.state.isActive {
                try await Task.sleep(for: .seconds(1))
            }
            guard let job = model.jobs.jobs.first(where: { $0.id == id }) else { throw error("找不到新建任务") }
            try Data(job.output.utf8).write(to: home.appending(component: "create-output.txt"))
            guard job.state == .succeeded else { throw error(job.output) }
            let limit = ContinuousClock.now.advanced(by: .seconds(45))
            while !FirstBootEligibility.contains(vm: name, home: home), ContinuousClock.now < limit {
                try await Task.sleep(for: .milliseconds(250))
            }
            let folder = home.appending(path: "cache/IPSWs")
            let files = installRecoveredImage ? [localFile] : try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey])
            for file in files where file.pathExtension.lowercased() == "ipsw" {
                let image = try await VZMacOSRestoreImage.image(from: file.resolvingSymlinksInPath())
                let version = image.operatingSystemVersion
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                print("IPSW \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)，\(size) 字节")
            }
            guard FirstBootEligibility.contains(vm: name, home: home) else {
                throw error(model.errorMessage ?? "安装已完成，磁盘没有取得 macOS 27 首次启动标记")
            }
            print("新建任务已结束，首次启动标记有效")
            return
        }

        guard CommandLine.arguments.contains("--provision-test-disk"),
              let vm = model.machines.first(where: { $0.name == name && $0.state == .stopped }),
              try model.validationContext(for: vm)?.canProvision == true,
              let password = readLine(), password.count >= 24 else { throw error("首次启动条件尚未满足") }

        var profile = Profile()
        profile.display = .headless
        var setup = Profile.Provisioning()
        setup.fullName = "Tartkit Acceptance"
        setup.username = "tartkitcheck"
        setup.logsInAutomatically = true
        setup.enablesRemoteLogin = true
        profile.provisioning = setup
        await model.start(vm, profile: profile, password: password)

        let vmDirectory = home.appending(path: "vms").appending(component: name)
        guard let process = TartRunProcess.find(name: name, executable: installation.executable, vmDirectory: vmDirectory) else {
            throw error((model.failures[name] ?? model.errorMessage ?? "未找到测试进程").replacingOccurrences(of: password, with: "••••"))
        }
        let args = profile.runArguments(vm: name, password: password)
        // ps 只在内存内比较，原始参数包含本次客机的密码。
        let ps = Process()
        let output = Pipe()
        ps.executableURL = URL(filePath: "/bin/ps")
        ps.arguments = ["-ww", "-p", String(process.pid), "-o", "args="]
        ps.standardOutput = output
        ps.standardError = FileHandle.nullDevice
        try ps.run()
        let actual = String(decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        ps.waitUntilExit()
        let preview = model.commandContext.preview(args)
        guard actual.hasSuffix(" " + args.joined(separator: " ")), process.arguments == TartLog.redactedArguments(args),
              ps.terminationStatus == 0, !process.hasWindow, !preview.contains(password),
              !FirstBootEligibility.contains(vm: name, home: home) else {
            throw error("首次启动后的进程参数、预览脱敏或已用标记不符合预期")
        }
        let runLog = TartLog.runFile(name: name, directory: model.runLogDirectory)
        guard FileManager.default.fileExists(atPath: runLog.path) else { throw error("当前存储目录的运行日志不存在") }
        try Data(runLog.path.utf8).write(to: home.appending(component: "acceptance-log-path"))
        print("PID \(process.pid)，ps 实参与预览一致，首次启动标记已消耗。\n\(preview)")
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "FinalAcceptance", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
#endif
