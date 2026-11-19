import SwiftUI

struct ChoiceButtons<Value: Hashable>: View {
  let options: [Value]
  @Binding var selection: Value
  let title: (Value) -> String
  let icon: (Value) -> SolarIconName?
  let iconOnly: Bool
  let equalWidth: Bool
  @Namespace private var selectionSpace
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    options: [Value], selection: Binding<Value>, title: @escaping (Value) -> String,
    icon: @escaping (Value) -> SolarIconName? = { _ in nil }, iconOnly: Bool = false, equalWidth: Bool = false
  ) {
    self.options = options
    _selection = selection
    self.title = title
    self.icon = icon
    self.iconOnly = iconOnly
    self.equalWidth = equalWidth
  }

  var body: some View {
    if equalWidth {
      segments(horizontalPadding: options.count == 8 ? 1 : Space.xs)
    } else {
      ViewThatFits(in: .horizontal) {
        segments(horizontalPadding: 14)
        segments(horizontalPadding: Space.sm)
      }
    }
  }

  private func segments(horizontalPadding: CGFloat) -> some View {
    HStack(spacing: 2) {
      ForEach(options, id: \.self) { option in
        ChoiceSegment(
          title: title(option), icon: icon(option), iconOnly: iconOnly, selected: option == selection,
          horizontalPadding: horizontalPadding, equalWidth: equalWidth, space: selectionSpace
        ) {
          withAnimation(Motion.change(reduceMotion: reduceMotion)) { selection = option }
        }
      }
    }
    .padding(3)
    .background(TartkitTheme.controlFill, in: .rect(cornerRadius: 10))
  }
}

private struct ChoiceSegment: View {
  let title: String
  let icon: SolarIconName?
  let iconOnly: Bool
  let selected: Bool
  let horizontalPadding: CGFloat
  let equalWidth: Bool
  let space: Namespace.ID
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
    Button(action: action) {
      HStack(spacing: 6) {
        if let icon { SolarIcon(icon, size: 13).accessibilityHidden(true) }
        if !iconOnly { Text(verbatim: title).lineLimit(1).fixedSize() }
      }
      .font(.system(size: 12.5, weight: .medium))
      .foregroundStyle(selected ? TartkitTheme.actionText : TartkitTheme.primaryText)
      .padding(.horizontal, horizontalPadding)
      .frame(maxWidth: equalWidth ? .infinity : nil)
      .frame(height: 28)
      .background {
        if selected {
          shape.fill(TartkitTheme.accent).matchedGeometryEffect(id: "selected", in: space)
        } else if hovering {
          shape.fill(TartkitTheme.primaryText.opacity(0.06))
        }
      }
      .contentShape(shape)
    }
    .buttonStyle(.plain).pointerStyle(.link)
    .onHover { hovering = $0 }
    .help(Text(verbatim: iconOnly ? title : ""))
    .accessibilityLabel(Text(verbatim: title))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

extension View {
  func menuPicker() -> some View {
    labelsHidden()
      .pickerStyle(.menu)
      .buttonStyle(.borderless)
      .tint(TartkitTheme.primaryText)
      .foregroundStyle(TartkitTheme.primaryText)
      .fixedSize()
      // 抵消系统菜单右侧留白，让箭头和同列控件对齐。
      .padding(.trailing, -6)
      .pointerStyle(.link)
  }
}
