import XCTest
import AppKit

final class SwitcherLogicTests: XCTestCase {
    // MARK: - 快捷键

    func testLegacyHotkeyComboDefaultsToAnyCommandSide() throws {
        let data = Data(#"{"keyCode":48,"modifiers":1048576,"keyLabel":"Tab"}"#.utf8)
        let combo = try JSONDecoder().decode(HotkeyCombo.self, from: data)
        XCTAssertEqual(combo.commandSide, .any)
        XCTAssertEqual(combo.keyCode, 48)
    }

    func testHotkeyComboCommandSideSurvivesRoundTrip() throws {
        let data = try JSONEncoder().encode(HotkeyCombo.leftCommandTab)
        let decoded = try JSONDecoder().decode(HotkeyCombo.self, from: data)
        XCTAssertEqual(decoded, HotkeyCombo.leftCommandTab)
        XCTAssertEqual(decoded.commandSide, .left)
    }

    func testIsCommandTab() {
        XCTAssertTrue(HotkeyCombo.leftCommandTab.isCommandTab)
        XCTAssertTrue(HotkeyCombo.rightCommandTab.isCommandTab)
        XCTAssertFalse(HotkeyCombo.default.isCommandTab)
    }

    func testDisplayStringDistinguishesCommandSide() {
        XCTAssertTrue(HotkeyCombo.leftCommandTab.displayString.contains("左⌘"))
        XCTAssertTrue(HotkeyCombo.rightCommandTab.displayString.contains("右⌘"))

        let anyCommand = HotkeyCombo(
            keyCode: 48,
            modifiers: NSEvent.ModifierFlags.command.rawValue,
            keyLabel: "Tab"
        )
        XCTAssertTrue(anyCommand.displayString.hasSuffix("⌘Tab"))
        XCTAssertFalse(anyCommand.displayString.contains("左"))
        XCTAssertFalse(anyCommand.displayString.contains("右"))
    }

    // MARK: - 呼出范围

    func testLitOnlyScopeKeepsOnlyOpenWindows() {
        let items = [
            makeItem(id: "open"),
            makeItem(id: "minimized", isMinimized: true),
            makeItem(id: "app-only", isAppOnly: true)
        ]

        XCTAssertEqual(ListScope.all.apply(to: items).map(\.id), ["open", "minimized", "app-only"])
        XCTAssertEqual(ListScope.litOnly.apply(to: items).map(\.id), ["open"])
    }

    func testIndicatorOnlyLightsForOpenWindows() {
        XCTAssertTrue(makeItem(id: "open").isOpenOnDesktop)
        XCTAssertFalse(makeItem(id: "minimized", isMinimized: true).isOpenOnDesktop)
        XCTAssertFalse(makeItem(id: "app-only", isAppOnly: true).isOpenOnDesktop)
    }

    private func makeItem(id: String, isMinimized: Bool = false, isAppOnly: Bool = false) -> WindowItem {
        WindowItem(
            id: id,
            windowID: 1,
            pid: 1,
            title: id,
            appName: "App",
            appIcon: nil,
            frame: .zero,
            isOnScreen: true,
            isMinimized: isMinimized,
            axElement: nil,
            app: nil,
            isAppOnly: isAppOnly
        )
    }
}
