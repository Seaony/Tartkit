import Testing
@testable import TartCore

@Suite struct CreatePickerSelectionTests {
    private let picker = CreatePickerSelection(rows: [
        [nil, .macOS(.tahoe), nil, .macOS(.sonoma)], [nil],
        [.linux(.ubuntu2404), .linux(.debian), .blankLinux], [.customURL, .localFile],
    ])

    @Test func opensNeutralAndRequiresExplicitConfirmation() {
        #expect(!picker.canAdvance(nil))
        #expect(picker.apply(.confirm, to: nil).advance == false)
        let clicked = picker.apply(.click(.localFile), to: nil)
        #expect(clicked.selected == .localFile && !clicked.advance)
        #expect(picker.apply(.confirm, to: clicked.selected).advance)
        let doubled = picker.apply(.doubleClick(.customURL), to: clicked.selected)
        #expect(doubled.selected == .customURL && doubled.advance)
        #expect(!picker.apply(.doubleClick(.macOS(.goldenGate)), to: clicked.selected).advance)
    }

    @Test func horizontalMovementSkipsDisabledAndStaysInItsRow() {
        #expect(picker.apply(.move(.left), to: nil).selected == .macOS(.tahoe))
        #expect(picker.apply(.move(.right), to: .macOS(.tahoe)).selected == .macOS(.sonoma))
        #expect(picker.apply(.move(.right), to: .macOS(.sonoma)).selected == .macOS(.sonoma))
        #expect(picker.apply(.move(.left), to: .macOS(.tahoe)).selected == .macOS(.tahoe))
    }

    @Test func verticalMovementPreservesColumnAndClampsShortRows() {
        #expect(picker.apply(.move(.down), to: .macOS(.tahoe)).selected == .linux(.debian))
        #expect(picker.apply(.move(.down), to: .macOS(.sonoma)).selected == .blankLinux)
        #expect(picker.apply(.move(.down), to: .blankLinux).selected == .localFile)
        #expect(picker.apply(.move(.up), to: .localFile).selected == .linux(.debian))
        #expect(picker.apply(.move(.up), to: .macOS(.tahoe)).selected == .macOS(.tahoe))
    }

    @Test func backRetainsTheConfirmedChoiceButARefreshCanInvalidateIt() {
        let clicked = picker.apply(.click(.blankLinux), to: nil)
        let confirmed = picker.apply(.confirm, to: clicked.selected)
        #expect(confirmed.selected == clicked.selected)
        #expect(picker.canAdvance(confirmed.selected))
        #expect(!CreatePickerSelection(rows: [[.latest]]).canAdvance(confirmed.selected))
    }
}
