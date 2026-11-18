import Foundation
import Observation
import TartCore

@MainActor @Observable
final class AppModel {
    var installation: TartInstallation?
    var locating = true
    var errorMessage: String?
    private var searchID = UUID()

    func locate(_ customPath: String) async {
        let id = UUID()
        searchID = id
        locating = true
        defer { if searchID == id { locating = false } }
        do {
            let found = try await TartLocator.locate(customPath: customPath)
            guard searchID == id else { return }
            installation = found
            errorMessage = nil
        } catch {
            guard searchID == id else { return }
            installation = nil
            errorMessage = error.localizedDescription
        }
    }
}
