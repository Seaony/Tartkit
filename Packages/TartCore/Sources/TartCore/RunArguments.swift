import Foundation

extension Profile {
    public func runArguments(vm: String, password: String? = nil, resuming: Bool = false) -> [String] {
        var arguments = ["run", vm]
        switch display {
        case .window: break
        case .headless: arguments.append("--no-graphics")
        case .vnc: arguments.append("--vnc")
        case .experimental: arguments.append("--vnc-experimental")
        }
        if captureSystemKeys { arguments.append("--capture-system-keys") }
        if recovery { arguments.append("--recovery") }
        if suspendable || resuming { arguments.append("--suspendable") }

        switch network.mode {
        case .nat: break
        case .host: arguments.append("--net-host")
        case .bridged: arguments += ["--net-bridged", network.interface]
        case .softnet:
            arguments.append("--net-softnet")
            for (option, values) in [("--net-softnet-allow", network.allow), ("--net-softnet-block", network.block),
                                     ("--net-softnet-expose", network.expose)] where !values.isEmpty {
                arguments += [option, values.joined(separator: ",")]
            }
        }
        for directory in dirs {
            let path = directory.name.isEmpty ? directory.path : directory.name + ":" + directory.path
            var options: [String] = []
            if directory.readOnly { options.append("ro") }
            if !directory.tag.isEmpty { options.append("tag=" + directory.tag) }
            arguments += ["--dir", path + (options.isEmpty ? "" : ":" + options.joined(separator: ","))]
        }
        if let rosettaTag { arguments += ["--rosetta", rosettaTag] }

        for disk in disks {
            var options: [String] = []
            if disk.readOnly { options.append("ro") }
            if disk.noSync { options.append("sync=none") }
            arguments += ["--disk", disk.path + (options.isEmpty ? "" : ":" + options.joined(separator: ","))]
        }
        var rootOptions: [String] = []
        if let sync = rootDisk.sync { rootOptions.append("sync=" + sync) }
        if let caching = rootDisk.caching { rootOptions.append("caching=" + caching) }
        if !rootOptions.isEmpty { arguments += ["--root-disk-opts", rootOptions.joined(separator: ",")] }

        if !devices.audio { arguments.append("--no-audio") }
        if !devices.clipboard { arguments.append("--no-clipboard") }
        if !devices.usbAccessories { arguments.append("--no-usb-accessories") }
        if !devices.trackpad { arguments.append("--no-trackpad") }
        if !devices.pointer { arguments.append("--no-pointer") }
        if !devices.keyboard { arguments.append("--no-keyboard") }
        if nested { arguments.append("--nested") }
        switch serial.mode {
        case .off: break
        case .automatic: arguments.append("--serial")
        case .path: arguments += ["--serial-path", serial.path]
        }

        if let provisioning {
            var options: [String] = []
            if !provisioning.fullName.isEmpty { options.append("fullName=" + provisioning.fullName) }
            if !provisioning.username.isEmpty { options.append("username=" + provisioning.username) }
            if let password, !password.isEmpty { options.append("password=" + password) }
            options.append("logsInAutomatically=" + String(provisioning.logsInAutomatically))
            options.append("enablesRemoteLogin=" + String(provisioning.enablesRemoteLogin))
            arguments += ["--provisioning-opts", options.joined(separator: ",")]
        }

        arguments += extraArguments
        if resuming {
            // tart 恢复现场时强制使用可挂起设备，沿用已保存的输入设备。
            arguments.removeAll { ["--no-trackpad", "--no-pointer", "--no-keyboard"].contains($0) }
        }
        return arguments
    }
}
