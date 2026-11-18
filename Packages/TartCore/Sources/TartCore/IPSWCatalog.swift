import Foundation

public struct IPSWFirmware: Hashable, Identifiable, Sendable {
    public let version: String
    public let build: String
    public let url: URL
    public let size: Int64
    public let date: Date
    public var id: String { build }
    public var major: Int { components[0] }
    fileprivate let components: [Int]

    public init(version: String, build: String, url: URL, size: Int64, date: Date) {
        guard let parts = Self.releaseComponents(version) else {
            preconditionFailure("IPSWFirmware 需要正式版系统版本号")
        }
        self.init(version: version, build: build, url: url, size: size, date: date, components: parts)
    }

    fileprivate init(version: String, build: String, url: URL, size: Int64, date: Date, components: [Int]) {
        self.version = version
        self.build = build
        self.url = url
        self.size = size
        self.date = date
        self.components = components
    }

    fileprivate static func releaseComponents(_ version: String) -> [Int]? {
        let fields = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count) else { return nil }
        var numbers: [Int] = []
        for field in fields {
            guard !field.isEmpty, field.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(field) else { return nil }
            numbers.append(number)
        }
        return numbers + Array(repeating: 0, count: 3 - numbers.count)
    }

    public func isAvailable(on host: OperatingSystemVersion) -> Bool {
        ![host.majorVersion, host.minorVersion, host.patchVersion].lexicographicallyPrecedes(components)
    }

    fileprivate static func newestFirst(_ left: Self, _ right: Self) -> Bool {
        if left.components != right.components { return right.components.lexicographicallyPrecedes(left.components) }
        if left.date != right.date { return left.date > right.date }
        return left.build.compare(right.build, options: .numeric) == .orderedDescending
    }
}

public struct IPSWGroup: Identifiable, Sendable {
    public let major: Int
    public let latest: IPSWFirmware
    public let versions: [IPSWFirmware]
    public var id: Int { major }
}

public struct IPSWCatalog: Sendable {
    public static let endpoint = URL(string: "https://api.ipsw.me/v4/device/VirtualMac2,1?type=ipsw")!
    public static let defaultCacheURL = URL.applicationSupportDirectory.appending(path: "Tartkit/ipsw-virtualmac.json")

    private static let publicSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    private let cacheURL: URL
    private let session: URLSession
    private let logDirectory: URL

    public init(cacheURL: URL = Self.defaultCacheURL, session: URLSession? = nil, logDirectory: URL = TartLog.directory) {
        self.cacheURL = cacheURL
        self.logDirectory = logDirectory
        self.session = session ?? Self.publicSession
    }

    public static func groups(_ firmware: [IPSWFirmware]) -> [IPSWGroup] {
        Dictionary(grouping: firmware, by: \.major).map { major, releases in
            let sorted = releases.sorted(by: IPSWFirmware.newestFirst)
            return IPSWGroup(major: major, latest: sorted[0], versions: sorted)
        }.sorted { $0.major > $1.major }
    }

    public static func decode(_ data: Data) throws -> [IPSWFirmware] {
        struct Device: Decodable {
            struct Image: Decodable {
                let identifier: String
                let version: String
                let buildid: String
                let url: URL
                let filesize: Int64
                let releasedate: Date
            }
            let identifier: String
            let firmwares: [Image]
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let device = try decoder.decode(Device.self, from: data)
        guard device.identifier == "VirtualMac2,1" else { throw URLError(.cannotParseResponse) }
        let releases: [IPSWFirmware] = try device.firmwares.compactMap { image in
            // 版本选择器只列正式版；旧版的 signed 字段不决定能否在此宿主机创建。
            guard image.identifier == device.identifier, let components = IPSWFirmware.releaseComponents(image.version) else { return nil }
            let url = image.url
            guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
                  host.hasSuffix(".apple.com") || host.hasSuffix(".cdn-apple.com"),
                  url.user == nil, url.password == nil, url.pathExtension.lowercased() == "ipsw",
                  !image.buildid.isEmpty, image.filesize > 0 else { throw URLError(.cannotParseResponse) }
            return IPSWFirmware(version: image.version, build: image.buildid, url: url, size: image.filesize,
                                date: image.releasedate, components: components)
        }
        guard !releases.isEmpty else { throw URLError(.cannotParseResponse) }
        return releases.sorted(by: IPSWFirmware.newestFirst)
    }

    public func cached() -> [IPSWFirmware] {
        do { return try Self.decode(Data(contentsOf: cacheURL)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return [] }
        catch {
            TartLog.error(.client, message: String(localized: "IPSW 缓存读取失败：\(error.localizedDescription)"), directory: logDirectory)
            return []
        }
    }

    public func refresh() async throws -> [IPSWFirmware] {
        let started = ProcessInfo.processInfo.systemUptime
        var status: Int?
        func log(_ result: String, failed: Bool = false) {
            let elapsed = String(format: "%.3f", ProcessInfo.processInfo.systemUptime - started)
            let code = status.map(String.init) ?? "—"
            let message = "GET \(Self.endpoint.absoluteString) [\(code), \(elapsed)s] \(result)"
            if failed { TartLog.error(.client, message: message, directory: logDirectory) }
            else { TartLog.info(.client, message: message, directory: logDirectory) }
        }

        do {
            var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.httpShouldHandleCookies = false
            let (data, response) = try await session.data(for: request)
            status = (response as? HTTPURLResponse)?.statusCode
            guard let status, (200...299).contains(status) else { throw URLError(.badServerResponse) }
            let releases = try Self.decode(data)
            try Task.checkCancellation()
            do {
                try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: cacheURL, options: .atomic)
            } catch {
                TartLog.error(.client, message: String(localized: "IPSW 缓存写入失败：\(error.localizedDescription)"), directory: logDirectory)
            }
            log(String(localized: "\(releases.count) 个版本"))
            return releases
        } catch {
            // 固定端点之外的返回内容不进日志，避免把代理凭据或重定向参数写入文件。
            let cause = error as NSError
            log("\(cause.domain) \(cause.code)", failed: true)
            throw error
        }
    }
}
