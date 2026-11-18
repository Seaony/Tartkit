import Foundation
import OSLog
import Testing
@testable import TartCore

private final class IPSWProtocol: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status = 200
        var data = Data()
        var requests: [URLRequest] = []
    }
    static let reply = OSAllocatedUnfairLock(initialState: Reply())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let stub = Self.reply.withLock {
            $0.requests.append(request)
            return ($0.status, $0.data)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.0, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.1)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized) struct IPSWCatalogTests {
    private var fixture: URL {
        URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/ipsw-virtualmac.json")
    }

    @Test func realVersionList() throws {
        let images = try IPSWCatalog.decode(Data(contentsOf: fixture))
        #expect(images.count == 61)
        let groups = IPSWCatalog.groups(Array(images.reversed()))
        #expect(groups.map(\.major) == [27, 26, 15, 14, 13, 12])
        #expect(groups.map(\.latest.version) == ["27.2.1", "26.6.2", "15.6.1", "14.6.1", "13.6", "12.6"])
        #expect(groups.flatMap(\.versions) == images)
        let newest = try #require(images.first)
        #expect(newest.build == "26B131" && newest.id == newest.build)
        #expect(newest.size == 25_595_954_706 && newest.url.host == "updates.cdn-apple.com")
        #expect(newest.date.ISO8601Format() == "2026-11-09T18:23:25Z")
    }

    @Test func compatibilityUsesTheHostMajorVersion() throws {
        let groups = try IPSWCatalog.groups(IPSWCatalog.decode(Data(contentsOf: fixture)))
        let current = try #require(groups.first { $0.major == 27 })
        let older = try #require(groups.first { $0.major == 26 })
        let host = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)
        #expect(current.latest.version == "27.2.1" && current.latest.isAvailable(on: host))
        #expect(current.versions.allSatisfy { $0.isAvailable(on: host) })
        #expect(older.latest.version == "26.6.2" && older.latest.isAvailable(on: host))

        let oldHost = OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)
        #expect(current.versions.allSatisfy { !$0.isAvailable(on: oldHost) })
        #expect(older.latest.isAvailable(on: oldHost))
    }

    @Test func numericSortingAndHostVersions() {
        func image(_ version: String, _ build: String = "26A9", day: Int = 0) -> IPSWFirmware {
            IPSWFirmware(version: version, build: build, url: URL(string: "https://updates.cdn-apple.com/test.ipsw")!,
                         size: 1, date: Date(timeIntervalSince1970: Double(day * 86_400)))
        }
        let releases = [image("26.10", "26A10", day: 1), image("26.9.12"), image("26.10", day: 1),
                        image("26.10", "26A11"), image("26.10.1")]
        let versions = IPSWCatalog.groups(releases)[0].versions
        #expect(versions.map(\.version) == ["26.10.1", "26.10", "26.10", "26.10", "26.9.12"])
        #expect(versions[1...3].map(\.build) == ["26A10", "26A9", "26A11"])
        let host = OperatingSystemVersion(majorVersion: 26, minorVersion: 10, patchVersion: 0)
        #expect(image("26").isAvailable(on: host))
        #expect(image("26.10").isAvailable(on: host))
        #expect(image("26.10.0").isAvailable(on: host))
        #expect(image("26.10.1").isAvailable(on: host))
        #expect(!image("27").isAvailable(on: host))
    }

    @Test func excludesBetaAndRejectsUnexpectedSources() throws {
        let source = try String(contentsOf: fixture, encoding: .utf8)
        let filtered = source.replacingOccurrences(of: "\"version\":\"27.2.1\"", with: "\"version\":\"27.2.1 beta\"")
        let images = try IPSWCatalog.decode(Data(filtered.utf8))
        #expect(images.count == 60 && images.first?.version == "27.2")
        let otherModel = source.replacingOccurrences(of: #""identifier":"VirtualMac2,1","version":"27.2.1""#,
                                                     with: #""identifier":"Phone","version":"27.2.1""#)
        #expect(try IPSWCatalog.decode(Data(otherModel.utf8)).first?.version == "27.2")
        for invalid in [source.replacingOccurrences(of: "VirtualMac2,1", with: "Phone"),
                        source.replacingOccurrences(of: "https://updates.", with: "http://updates."),
                        source.replacingOccurrences(of: "updates.cdn-apple.com", with: "updates.cdn-apple.com.example"),
                        source.replacingOccurrences(of: "https://updates.", with: "https://guest:pass@updates.")] {
            #expect(throws: URLError.self) { try IPSWCatalog.decode(Data(invalid.utf8)) }
        }
    }

    @Test func cacheFirstAndOneRequestPerRefresh() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "cache/ipsw.json")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [IPSWProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let catalog = IPSWCatalog(cacheURL: file, session: session, logDirectory: dir)
        let data = try Data(contentsOf: fixture)
        IPSWProtocol.reply.withLock { $0 = .init(status: 200, data: data) }
        #expect(catalog.cached().isEmpty)
        #expect(IPSWProtocol.reply.withLock { $0.requests.isEmpty })
        let fresh = try await catalog.refresh()
        #expect(fresh.count == 61)
        #expect(try Data(contentsOf: file) == data)
        #expect(catalog.cached() == fresh)
        let requests = IPSWProtocol.reply.withLock { $0.requests }
        #expect(requests.count == 1 && requests[0].url == IPSWCatalog.endpoint)
        #expect(requests[0].value(forHTTPHeaderField: "Authorization") == nil)
        IPSWProtocol.reply.withLock { $0.status = 503; $0.data = Data("upstream-private-message".utf8) }
        await #expect(throws: URLError.self) { try await catalog.refresh() }
        #expect(IPSWProtocol.reply.withLock { $0.requests.count } == 2)
        #expect(catalog.cached() == fresh)
        let log = try String(contentsOf: dir.appending(path: "tartkit.log"), encoding: .utf8)
        #expect(log.components(separatedBy: "GET " + IPSWCatalog.endpoint.absoluteString).count == 3)
        #expect(log.contains("[200,") && log.contains("[503,") && !log.contains("upstream-private-message"))
    }
}
