import Foundation
import Testing
@testable import TartCore

struct JobProgressTests {
    private func fixture(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/\(name).txt")
        return try Data(contentsOf: url)
    }

    @Test(arguments: ["push", "local-pull", "pull"])
    func percentageAndStages(_ name: String) throws {
        var progress = JobProgress()
        var values: [Double] = []
        for byte in try fixture(name) {
            progress.append(Data([byte]))
            if let value = progress.fraction, values.last != value { values.append(value) }
        }
        progress.finish()
        #expect(values.first == 0)
        #expect(values.last == 1)
        if name == "pull" { #expect(values.contains { $0 > 0 && $0 < 1 }) }
        #expect(progress.stage == (name == "push" ? "pushing manifest for one..." : "pulling NVRAM..."))
        #expect(progress.fraction == nil)
    }

    @Test(arguments: ["create", "clone", "import", "export"])
    func commandsWithoutPercent(_ name: String) throws {
        var progress = JobProgress()
        progress.append(try fixture(name))
        progress.finish()
        #expect(progress.fraction == nil)
        let expected = ["import": "importing...", "export": "exporting..."]
        #expect(progress.stage == expected[name, default: ""])
    }
}
