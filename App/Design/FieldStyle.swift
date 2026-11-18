import SwiftUI

// 表单输入框：高 28、圆角和搜索框一致、浅填充加细边；正在输入时换成焦点色描边
private struct TartkitFieldModifier: ViewModifier {
  let explicitFocus: Bool?
  @FocusState private var hasFocus: Bool
  private var focused: Bool { explicitFocus ?? hasFocus }
  let horizontalPadding: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
    content
      .textFieldStyle(.plain)
      .focused($hasFocus)
      .padding(.horizontal, horizontalPadding)
      .frame(height: 28)
      .background(TartkitTheme.field, in: shape)
      .overlay {
        shape.strokeBorder(focused ? TartkitTheme.focus : TartkitTheme.border, lineWidth: focused ? 2 : 0.5)
      }
      .animation(Motion.hover(reduceMotion: reduceMotion), value: focused)
      // 加高后表单拿到的基线偏上，左边标签会高出一截；按 13 号字在框内居中时的基线对齐
      .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
      .alignmentGuide(.lastTextBaseline) { $0[VerticalAlignment.center] + 4 }
  }
}

extension View {
  func tartkitField(focused: Bool? = nil, horizontalPadding: CGFloat = 10) -> some View {
    modifier(TartkitFieldModifier(explicitFocus: focused, horizontalPadding: horizontalPadding))
  }
}
