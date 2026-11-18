import SwiftUI
import TartCore

struct CacheView: View {
    let model: AppModel
    @Environment(\.locale) private var locale
    var fixture = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("镜像缓存").font(.title2.bold())
            if model.images.isEmpty {
                Text("还没有缓存的镜像。").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.md) {
                        ForEach(model.images) { image in
                            HStack(spacing: Space.md) {
                                PhIcon(.cube, size: 24)
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text(verbatim: image.name).font(.headline).textSelection(.enabled)
                                    Text("上次使用 \(ManagerView.lastUsed(image.accessed,locale:locale))").foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(verbatim: "\(image.sizeGB) GB").monospacedDigit()
                            }
                            Divider()
                        }
                    }
                }
            }
            OverviewCommandLine(context: model.commandContext, arguments: ["list", "--format", "json", "--source", "oci"])
        }
        .padding(Space.margin).background(TartkitTheme.background)
        .task {
            guard !fixture, let client = model.client else { return }
            let home = model.home
            do {
                let images = try await client.list(source: "oci")
                guard !Task.isCancelled, home == model.home else { return }
                model.images = images
            } catch is CancellationError {} catch {
                if home == model.home { model.errorMessage = error.localizedDescription }
            }
        }
    }
}
