import SwiftUI
import TartCore

extension AppModel {
    func submitTransfer(_ draft: TransferDraft, request: JobRequest, installation: TartInstallation,
                        launchProfile: Profile? = nil, launchPassword: String? = nil, catalogInstallMajor: Int? = nil,
                        systemIcon: String? = nil) {
        let submitted = Date()
        let storage = home
        let launchStore = store
        jobs.enqueue(request, executable: installation.executable, environment: environment, context: commandContext) { [weak self] job in
            guard let self else { return }
            if job.state == .succeeded {
                do {
                    if let launchProfile {
                        guard let launchStore else { throw CocoaError(.fileWriteUnknown) }
                        try launchStore.saveCreatedProfile(launchProfile, for: draft.name, password: launchPassword,
                                                           systemIcon: systemIcon)
                    } else if draft.kind == .clone {
                        try launchStore?.saveClonedIcon(from: draft.source, to: draft.name)
                    }
                } catch {
                    self.errorMessage = error.localizedDescription
                    TartLog.error(.profiles, message: error.localizedDescription)
                }
            }
            self.settlingTransfers += 1
            Task {
                defer { self.settlingTransfers -= 1 }
                if job.state == .succeeded {
                    do {
                        try await FirstBootEligibility.register(draft, home: storage, submitted: submitted,
                                                               catalogMajor: catalogInstallMajor)
                    }
                    catch {
                        self.errorMessage = error.localizedDescription
                        TartLog.error(.jobs, message: error.localizedDescription)
                    }
                }
                await self.refresh()
            }
        }
    }
}

private struct TartImportDrop: ViewModifier {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.dropDestination(for: URL.self) { items, _ in
            guard items.count == 1, let url = items.first, url.isFileURL,
                  url.pathExtension.lowercased() == "tvm" else { return }
            model.openTransfer("import", file: url)
            openWindow(id: "transfer")
        }
    }
}

extension View {
    func tartImportDrop(model: AppModel) -> some View { modifier(TartImportDrop(model: model)) }
}
