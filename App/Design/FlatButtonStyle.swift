import SwiftUI

struct FlatButtonStyle: ButtonStyle {
    var prominent = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        configuration.label
            .font(.body.weight(.medium))
            .padding(.horizontal, Space.md)
            .frame(minHeight: 28)
            .foregroundStyle(foreground(for: configuration.role))
            .background(fill(pressed: configuration.isPressed), in: shape)
            .overlay {
                shape.strokeBorder(isFocused ? TartkitTheme.focus : TartkitTheme.border,
                                   lineWidth: isFocused ? 2 : 1)
            }
            .contentShape(shape)
            .pointerStyle(isEnabled ? .link : nil)
            .offset(y: configuration.isPressed && isEnabled && !reduceMotion ? 1 : 0)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private func foreground(for role: ButtonRole?) -> Color {
        if !isEnabled { return TartkitTheme.disabledText }
        if prominent { return TartkitTheme.background }
        return role == .destructive ? TartkitTheme.error : TartkitTheme.primaryText
    }

    private func fill(pressed: Bool) -> Color {
        if !isEnabled { return TartkitTheme.disabledSurface }
        if prominent { return pressed || hovering ? TartkitTheme.secondaryText : TartkitTheme.primaryText }
        if pressed { return TartkitTheme.pressed }
        return hovering ? TartkitTheme.hover : TartkitTheme.controlFill
    }
}
