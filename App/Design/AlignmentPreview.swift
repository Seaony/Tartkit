#if DEBUG
import AppKit
import SwiftUI

@MainActor enum AlignmentPreview {
    static let directory = URL(filePath: "/tmp/tartkit-ui-preview/align", directoryHint: .isDirectory)
    static func save(_ view: some View, name: String, dark: Bool) throws {
        try DevelopmentPreview.saveNative(view, to: directory.appending(path: name + (dark ? "-dark.png" : "-light.png")), dark: dark)
    }

    // 同类页面共用一张联系图，每个视图按自己的实际尺寸离屏绘制。
    static func sheet(_ views: [AnyView], name: String, dark: Bool, columns: Int = 2) throws {
        let images = try views.map { try DevelopmentPreview.nativeBitmap($0, dark: dark) }
        let rows = stride(from: 0, to: images.count, by: columns)
        let content = VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(Array(rows), id: \.self) { row in
                HStack(alignment: .top, spacing: Space.sm) {
                    ForEach(row..<min(row + columns, images.count), id: \.self) { index in
                        Image(nsImage: images[index])
                    }
                }
            }
        }.padding(Space.sm).background(TartkitTheme.border)
        try DevelopmentPreview.save(content, to: directory.appending(path: name + (dark ? "-dark.png" : "-light.png")), dark: dark)
    }
}
#endif
