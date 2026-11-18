import SwiftUI

struct VMCardStyle: ButtonStyle {
  var focused = false
  @State private var hovering = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    return configuration.label
      .background(
        configuration.isPressed ? TartkitTheme.pressed : hovering ? TartkitTheme.hover : TartkitTheme.surface, in: shape
      )
      // 0.5pt 淡细边；只有键盘焦点才画焦点环
      .overlay {
        shape.strokeBorder(focused ? TartkitTheme.focus : TartkitTheme.border, lineWidth: focused ? 2 : 0.5)
      }
      .contentShape(shape)
      .pointerStyle(.link)
      .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
      .animation(Motion.hover(reduceMotion: reduceMotion), value: hovering)
      .onHover { hovering = $0 }
  }
}
