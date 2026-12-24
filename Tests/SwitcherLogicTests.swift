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

    func testSearchMatchesTitleAndAppName() {
        let items = [
            makeItem(id: "设计稿 — Figma", appName: "Figma"),
            makeItem(id: "Terminal — zsh", appName: "Terminal"),
            makeItem(id: "未命名", appName: "TextEdit")
        ]
        XCTAssertEqual(WindowSearch.filter(items, query: "fig").count, 1)
        XCTAssertEqual(WindowSearch.filter(items, query: "terminal").count, 1)
        XCTAssertEqual(WindowSearch.filter(items, query: "").count, 3)
        XCTAssertEqual(WindowSearch.filter(items, query: "  ").count, 3)
    }

    func testSearchRequiresAllTokensAndIgnoresCase() {
        let items = [
            makeItem(id: "Project Alpha — Notes", appName: "Notes"),
            makeItem(id: "Project Beta — Notes", appName: "Notes")
        ]
        XCTAssertEqual(WindowSearch.filter(items, query: "project alpha").map(\.id), ["Project Alpha — Notes"])
        XCTAssertEqual(WindowSearch.filter(items, query: "notes beta").map(\.id), ["Project Beta — Notes"])
        XCTAssertTrue(WindowSearch.filter(items, query: "missing").isEmpty)
    }

    func testSearchSupportsPinyinForChineseApps() {
        let items = [
            makeItem(id: "微信", appName: "微信"),
            makeItem(id: "设置", appName: "系统设置"),
            makeItem(id: "Figma — 设计稿", appName: "Figma")
        ]
        // 首字母、全拼、原文都能命中。
        XCTAssertEqual(WindowSearch.filter(items, query: "wx").map(\.id), ["微信"])
        XCTAssertEqual(WindowSearch.filter(items, query: "weixin").map(\.id), ["微信"])
        XCTAssertEqual(WindowSearch.filter(items, query: "微信").map(\.id), ["微信"])
        XCTAssertEqual(WindowSearch.filter(items, query: "xtsz").map(\.id), ["设置"])
        XCTAssertEqual(WindowSearch.filter(items, query: "xitosng").count, 0)
    }

    func testQuickKeysUseAppInitialAndAllowDuplicates() {
        let items = [
            makeItem(id: "safari", appName: "Safari"),
            makeItem(id: "slack", appName: "Slack"),
            makeItem(id: "terminal", appName: "Terminal")
        ]
        let keys = QuickKeyAssigner.assign(to: items)
        // 有候选这一级，所以不同应用可以共用同一个字母。
        XCTAssertEqual(keys["safari"], "s")
        XCTAssertEqual(keys["slack"], "s")
        XCTAssertEqual(keys["terminal"], "t")
    }

    func testQuickKeysShareLetterAcrossWindowsOfSameApp() {
        let items = [
            makeItem(id: "w1", appName: "Finder"),
            makeItem(id: "w2", appName: "Finder"),
            makeItem(id: "w3", appName: "Finder")
        ]
        let keys = QuickKeyAssigner.assign(to: items)
        XCTAssertEqual(keys.values.sorted(), ["f", "f", "f"])
    }

    func testQuickKeysUsePinyinInitialForChineseAppName() {
        let items = [
            makeItem(id: "finder", appName: "访达"),
            makeItem(id: "notes", appName: "备忘录"),
            makeItem(id: "settings", appName: "系统设置"),
            makeItem(id: "terminal", appName: "终端")
        ]
        let keys = QuickKeyAssigner.assign(to: items)
        XCTAssertEqual(keys["finder"], "f")
        XCTAssertEqual(keys["notes"], "b")
        XCTAssertEqual(keys["settings"], "x")
        XCTAssertEqual(keys["terminal"], "z")
        // 角标只能是 a–z，中文不能把汉字当成快捷键。
        for value in keys.values {
            XCTAssertEqual(value.count, 1)
            XCTAssertTrue(value.first.map { $0.isASCII && $0.isLetter } ?? false)
        }
    }

    func testQuickKeysSkipLeadingNonLetters() {
        XCTAssertEqual(QuickKeyAssigner.initialLetter(of: "1Password"), "p")
        XCTAssertEqual(QuickKeyAssigner.initialLetter(of: "  Safari"), "s")
        XCTAssertNil(QuickKeyAssigner.initialLetter(of: "123"))
    }

    func testSubKeysAreNumbersForCandidates() {
        let items = (1...3).map { makeItem(id: "w\($0)", appName: "微信") }
        let keys = QuickKeyAssigner.assignSubKeys(to: items)
        XCTAssertEqual(keys["w1"], "1")
        XCTAssertEqual(keys["w2"], "2")
        XCTAssertEqual(keys["w3"], "3")
    }

    func testSubKeysStopAtNine() {
        let items = (1...12).map { makeItem(id: "w\($0)") }
        let keys = QuickKeyAssigner.assignSubKeys(to: items)
        XCTAssertEqual(keys.count, 9)
        XCTAssertNil(keys["w10"])
    }

    // MARK: - 预览图缓存键

    func testStableThumbnailKeyPrefersBundleIDAndTrimsTitle() {
        XCTAssertEqual(
            ThumbnailStore.stableKey(bundleID: "com.apple.Safari", appName: "Safari", title: "  文档  "),
            "com.apple.Safari|文档"
        )
        // 没有 Bundle ID 时退回应用名，保证窗口重开后仍能命中上一帧。
        XCTAssertEqual(
            ThumbnailStore.stableKey(bundleID: nil, appName: "微信", title: "微信"),
            "微信|微信"
        )
    }

    func testStableThumbnailKeyClipsLongTitle() {
        let longTitle = String(repeating: "标", count: 120)
        let key = ThumbnailStore.stableKey(bundleID: "com.example.app", appName: "App", title: longTitle)
        XCTAssertEqual(key, "com.example.app|" + String(repeating: "标", count: 80))
    }

    // MARK: - 窗口与 AX 记录匹配

    func testGhostWindowCannotClaimRecordWithWindowID() {
        // 微信真实窗口 436（AX 有窗口号）+ 同名离屏残留浮层 166：
        // 浮层不能冒领 436 的记录，否则列表里会出现两条「微信」。
        let records = [
            AXWindowMatcher.Record(windowID: 436, title: "微信", frame: CGRect(x: 56, y: 331, width: 943, height: 779))
        ]
        let index = AXWindowMatcher.matchIndex(
            windowID: 166,
            title: "微信",
            frame: CGRect(x: 860, y: 455, width: 280, height: 380),
            records: records
        )
        XCTAssertNil(index)
    }

    func testMinimizedWindowMatchesByTitleWhenWindowIDMissing() {
        let frame = CGRect(x: 351, y: 58, width: 1408, height: 1252)
        let records = [AXWindowMatcher.Record(windowID: nil, title: "项目文档", frame: frame)]
        let index = AXWindowMatcher.matchIndex(
            windowID: 900,
            title: "项目文档",
            frame: frame,
            records: records
        )
        XCTAssertEqual(index, 0)
    }

    func testClaimedRecordIsNotReusedByAnotherWindow() {
        let records = [AXWindowMatcher.Record(windowID: nil, title: "微信", frame: nil)]
        XCTAssertNil(
            AXWindowMatcher.matchIndex(windowID: 1, title: "微信", frame: .zero, records: records, claimed: [0])
        )
        XCTAssertEqual(
            AXWindowMatcher.matchIndex(windowID: 2, title: "微信", frame: .zero, records: records),
            0
        )
    }

    func testWindowIDMatchWinsOverTitleFallback() {
        let records = [
            AXWindowMatcher.Record(windowID: nil, title: "备忘录", frame: nil),
            AXWindowMatcher.Record(windowID: 777, title: "备忘录", frame: nil)
        ]
        XCTAssertEqual(
            AXWindowMatcher.matchIndex(windowID: 777, title: "备忘录", frame: .zero, records: records),
            1
        )
    }

    private func makeItem(
        id: String,
        appName: String = "App",
        isMinimized: Bool = false,
        isAppOnly: Bool = false
    ) -> WindowItem {
        WindowItem(
            id: id,
            windowID: 1,
            pid: 1,
            title: id,
            appName: appName,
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
