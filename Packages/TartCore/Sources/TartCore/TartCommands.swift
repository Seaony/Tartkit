import Foundation

public extension TartClient {
    func list(source: String? = nil) async throws -> [VM] {
        var arguments = ["list", "--format", "json"]
        if let source { arguments += ["--source", source] }
        let result = try await execute(arguments, input: nil, timeout: .seconds(10))
        return try VM.decodeList(result.stdout)
    }

    func get(_ name: String) async throws -> VMDetail {
        let result = try await execute(["get", name, "--format", "json"], input: nil, timeout: .seconds(10))
        return try VMDetail.decode(result.stdout)
    }

    func ip(_ name: String, resolver: String = "dhcp", wait: Int = 0) async throws -> String {
        let arguments = ["ip", name, "--resolver", resolver, "--wait", String(wait)]
        let result = try await execute(arguments, input: nil, timeout: .seconds(max(30, wait + 5)))
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func stop(_ name: String, timeout: Int = 30) async throws {
        // 给 tart 留出超时后强制关机和收尾的时间。
        _ = try await execute(["stop", name, "--timeout", String(timeout)], input: nil,
                              timeout: .seconds(max(30, timeout + 5)))
    }

    func suspend(_ name: String) async throws {
        _ = try await execute(["suspend", name])
    }

    func set(_ name: String, arguments: [String]) async throws {
        _ = try await execute(["set", name] + arguments)
    }

    func rename(_ name: String, to newName: String) async throws {
        _ = try await execute(["rename", name, newName])
    }

    func delete(_ names: [String]) async throws {
        _ = try await execute(["delete"] + names)
    }

    func exec(_ name: String, command: [String]) async throws -> TartOutput {
        try await execute(["exec", name] + command)
    }

    func login(_ host: String, username: String, password: String, insecure: Bool = false,
               noValidate: Bool = false) async throws {
        var arguments = ["login", host, "--username", username, "--password-stdin"]
        if insecure { arguments.append("--insecure") }
        if noValidate { arguments.append("--no-validate") }
        _ = try await execute(arguments, input: Data((password + "\n").utf8), timeout: .seconds(30))
    }

    func logout(_ host: String) async throws {
        _ = try await execute(["logout", host])
    }

    func prune(entries: String, olderThan: Int?, spaceBudget: Int?) async throws {
        var arguments = ["prune", "--entries", entries]
        if let olderThan { arguments += ["--older-than", String(olderThan)] }
        if let spaceBudget { arguments += ["--space-budget", String(spaceBudget)] }
        _ = try await execute(arguments)
    }
}
