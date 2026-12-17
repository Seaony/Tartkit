import Foundation
import Testing
@testable import TartCore

@Suite struct TartCommandsTests {
    private actor RecordingClient: TartClient {
        struct Call: Sendable {
            let arguments: [String]
            let input: Data?
            let timeout: Duration
        }
        var calls: [Call] = []

        func execute(_ arguments: [String], input: Data?, timeout: Duration) async throws -> TartOutput {
            calls.append(Call(arguments: arguments, input: input, timeout: timeout))
            switch arguments.first {
            case "list": return TartOutput(stdout: Data("[]".utf8))
            case "get":
                let json = #"{"OS":"macOS","CPU":4,"Memory":8192,"Size":"29","Disk":50,"DiskFormat":"raw","Display":"1440x900","MACAddress":"aa","State":"stopped"}"#
                return TartOutput(stdout: Data(json.utf8))
            default: return TartOutput(stdout: Data("127.0.0.1\n".utf8))
            }
        }
    }

    @Test func sendsNamesAsSingleArguments() async throws {
        let client = RecordingClient()
        let name = "My VM"
        #expect(try await client.list(source: "local").isEmpty)
        #expect(try await client.get(name).memoryMB == 8192)
        #expect(try await client.ip(name, resolver: "arp", wait: 10) == "127.0.0.1")
        try await client.stop(name, timeout: 45)
        try await client.suspend(name)
        let calls = await client.calls
        #expect(calls.map(\.arguments) == [
            ["list", "--format", "json", "--source", "local"], ["get", name, "--format", "json"],
            ["ip", name, "--resolver", "arp", "--wait", "10"], ["stop", name, "--timeout", "45"], ["suspend", name]
        ])
        #expect(calls.map(\.timeout) == [.seconds(10), .seconds(10), .seconds(30), .seconds(50), .seconds(30)])
    }

    @Test func passwordIsOnlyOnStdin() async throws {
        let client = RecordingClient()
        try await client.login("127.0.0.1", username: "me", password: "pa ss", insecure: true, noValidate: true)
        let calls = await client.calls
        let call = try #require(calls.first)
        #expect(call.arguments == ["login", "127.0.0.1", "--username", "me", "--password-stdin", "--insecure", "--no-validate"])
        #expect(call.input == Data("pa ss\n".utf8))
    }

    @Test func managementCommandsKeepEachValueWhole() async throws {
        let client = RecordingClient()
        let name = "My VM"
        try await client.set(name, arguments: ["--cpu", "4"])
        try await client.rename(name, to: "Your VM")
        try await client.delete([name, "Your VM"])
        #expect(try await client.exec(name, command: ["uname", "-a"]).text == "127.0.0.1\n")
        try await client.logout("registry.example.test")
        try await client.prune(entries: "caches", olderThan: 7, spaceBudget: nil)
        try await client.prune(entries: "vms", olderThan: nil, spaceBudget: 20)
        try await client.prune(entries: "caches", olderThan: nil, spaceBudget: nil)
        let calls = await client.calls
        #expect(calls.map(\.arguments) == [
            ["set", name, "--cpu", "4"], ["rename", name, "Your VM"], ["delete", name, "Your VM"],
            ["exec", name, "uname", "-a"], ["logout", "registry.example.test"],
            ["prune", "--entries", "caches", "--older-than", "7"], ["prune", "--entries", "vms", "--space-budget", "20"],
            ["prune", "--entries", "caches"],
        ])
        #expect(calls.allSatisfy { $0.input == nil && $0.timeout == .seconds(30) })
    }
}
