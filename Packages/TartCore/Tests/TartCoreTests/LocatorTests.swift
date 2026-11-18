import Foundation
import Testing
@testable import TartCore

@Test func explicitPathOverridesSearch() async throws {
    let missing = try await TartLocator.locate(customPath: "/missing/tartkit-test/tart")
    #expect(missing == nil)
    let old = try await TartLocator.locate(customPath: "/usr/bin/true", version: { _ in "2.9.1" })
    #expect(old?.needsUpgrade == true)
    let current = try await TartLocator.locate(customPath: "/usr/bin/true", version: { _ in "2.41.1" })
    #expect(current?.needsUpgrade == false)
}
