import SwiftUI

extension EnvironmentValues {
  @Entry var vmCardFill: Color = TartkitTheme.surface
}

struct VMCardStyle: ButtonStyle {
  var selected = false
  var focused = false
  @State private var hovering = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    let fill: Color = if selected { TartkitTheme.selection }
      else if isEnabled && configuration.isPressed { TartkitTheme.pressed }
      else if isEnabled && hovering { TartkitTheme.hover }
      else { TartkitTheme.surface }
    return configuration.label
      .environment(\.vmCardFill, fill)
      .background(fill, in: shape)
      // 0.5pt 淡细边；只有键盘焦点才画焦点环
      .overlay {
        shape.strokeBorder(focused ? TartkitTheme.focus : TartkitTheme.border, lineWidth: focused ? 2 : 0.5)
      }
      .contentShape(shape)
      .pointerStyle(isEnabled ? .link : nil)
      .offset(y: configuration.isPressed && !reduceMotion ? 1 : 0)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
      .animation(Motion.hover(reduceMotion: reduceMotion), value: hovering)
      .onHover { hovering = $0 }
  }
}
