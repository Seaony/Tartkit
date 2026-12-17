import Foundation
import Testing
@testable import TartCore

struct PruneSelectionTests {
    private func fixture() throws -> [PruneRule.Entry] {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/storage-selection.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([PruneRule.Entry].self, from: Data(contentsOf: url))
    }

    @Test func ageIncludesBoundaryAndExcludesRunning() throws {
        let date = try Date("2026-11-18T12:00:00Z", strategy: .iso8601)
        #expect(PruneRule.age.select(try fixture(), value: 7, now: date) == ["tartkit-test-large", "tartkit-test-old"])
    }

    @Test func budgetOrdersByAccessAndRetainsSmallerEntriesThatFit() throws {
        let entries = try fixture()
        #expect(PruneRule.budget.select(entries, value: 1) == ["tartkit-test-large"])
        #expect(PruneRule.budget.select(entries, value: 0) == ["tartkit-test-small", "tartkit-test-large", "tartkit-test-old"])
        #expect(PruneRule.budget.select(entries, value: 2).isEmpty)
    }

    @Test func rulesMapToTartFlags() {
        #expect(PruneRule.allCases.map(\.flag) == ["--older-than", "--space-budget"])
    }
}
