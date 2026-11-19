import SwiftUI

// 添加窗口的表单（对照设计稿）：分组是带细边框的卡片，每行上下留白一样、内容垂直居中；
// 带标题的行左边是固定宽的标题列，开关行标题在左、开关在右
struct TartkitFormSection<Content: View, Footer: View>: View {
  var title: LocalizedStringKey?
  let content: Content
  let footer: Footer

  init(title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
    self.title = title
    self.content = content()
    self.footer = footer()
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    VStack(alignment: .leading, spacing: Space.sm) {
      if let title {
        TartkitSectionTitle(title)
      }
      Group(subviews: content) { rows in
        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            // 每行上下留白相同，单行的行一律 44 高，分隔线两侧距离一样
            row.frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
              .padding(.horizontal, 14).padding(.vertical, Space.sm)
            // 行与行之间的分隔线，左右和行内容对齐
            if index < rows.count - 1 { TartkitSeparator().padding(.horizontal, 14) }
          }
        }
      }
      .background(TartkitTheme.surface, in: shape)
      .overlay { shape.strokeBorder(TartkitTheme.border, lineWidth: 0.5) }
      // 卡片下面的说明文字
      footer.font(.system(size: 12)).foregroundStyle(TartkitTheme.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.xs)
    }
  }
}

struct TartkitSectionTitle: View {
  let title: LocalizedStringKey

  init(_ title: LocalizedStringKey) { self.title = title }

  var body: some View {
    Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(TartkitTheme.secondaryText)
      .padding(.horizontal, Space.xs)
  }
}

extension TartkitFormSection where Footer == EmptyView {
  init(title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
    self.init(title: title, content: content, footer: { EmptyView() })
  }
}

// 左边标题、右边控件，同一行里垂直居中；标题自带图标或控件高矮不一时用
struct TartkitSideRow<Label: View, Control: View>: View {
  let label: Label
  let control: Control

  init(@ViewBuilder control: () -> Control, @ViewBuilder label: () -> Label) {
    self.label = label()
    self.control = control()
  }

  var body: some View {
    HStack(spacing: Space.md) {
      label.font(.system(size: 13)).foregroundStyle(TartkitTheme.primaryText)
      Spacer(minLength: 0)
      control
    }
  }
}

extension TartkitSideRow where Label == Text {
  init(_ title: LocalizedStringKey, @ViewBuilder control: () -> Control) {
    self.init(control: control) { Text(title) }
  }
}

// 细分隔线：用边框色，比系统分隔线淡
struct TartkitSeparator: View {
  var body: some View {
    Rectangle().fill(TartkitTheme.border).frame(height: 0.5).accessibilityHidden(true)
  }
}

// 标题列 110 宽，和控件按文字基线对齐；输入框把基线放在框内文字处，所以标题和框里的字齐平。
// 输入框撑满右边，选择器、色块这类不撑满的控件靠右
struct TartkitFormRow<Label: View, Content: View>: View {
  let label: Label
  let content: Content

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Space.md) {
      label.font(.system(size: 13)).foregroundStyle(TartkitTheme.primaryText)
        .frame(width: 110, alignment: .leading)
      content.frame(maxWidth: .infinity, alignment: .trailing)
    }
  }
}

extension TartkitFormRow where Label == Text {
  // 不把标题当成控件的读屏名称：里面每个控件自己有名字时用（色块、配对码各位）
  init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
    self.init(label: Text(title), content: content())
  }
}

struct TartkitFormRowStyle: LabeledContentStyle {
  func makeBody(configuration: Configuration) -> some View {
    TartkitFormRow(label: configuration.label, content: configuration.content)
  }
}

// 标题靠左，右侧原生开关负责键盘操作和读屏名称。
struct TartkitFormSwitchStyle: ToggleStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: Space.lg) {
      configuration.label
        .font(.system(size: 13))
        .foregroundStyle(isEnabled ? TartkitTheme.primaryText : TartkitTheme.disabledText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
      Toggle(isOn: configuration.$isOn) { configuration.label }
        .toggleStyle(.switch).labelsHidden().controlSize(.small)
    }
  }
}
