import SwiftUI
import TartCore

struct CacheView: View {
    let model: AppModel
    @Environment(\.locale) private var locale
    var fixture = false
    var body: some View {
        VStack(spacing: 0) {
            WindowHeading(icon: .download, title: "镜像缓存", color: TartkitTheme.locationColor("blue"))
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    TartkitFormSection(title: "本机镜像") {
                        if model.images.isEmpty {
                            Text("还没有缓存的镜像。").foregroundStyle(TartkitTheme.secondaryText)
                        }
                        ForEach(model.images) { image in
                            HStack(spacing: Space.md) {
                                SolarIcon(.cube, size: 24).foregroundStyle(TartkitTheme.locationColor("blue"))
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text(verbatim: image.name).font(.headline).textSelection(.enabled)
                                    Text("上次使用 \(ManagerView.lastUsed(image.accessed,locale:locale))")
                                        .font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                                }
                                Spacer(minLength: 0)
                                Text(verbatim: "\(image.sizeGB) GB").monospacedDigit()
                            }
                        }
                    }
                    OverviewCommandLine(context: model.commandContext, arguments: ["list", "--format", "json", "--source", "oci"])
                }.padding(Space.margin)
            }
        }
        .foregroundStyle(TartkitTheme.primaryText).background(TartkitTheme.background)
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
