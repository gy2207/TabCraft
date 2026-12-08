import XCTest
import CoreGraphics

final class AppCompatibilityTests: XCTestCase {
    // MARK: - 能力分类

    func testCapabilityDetection() {
        XCTAssertEqual(AppWindowCapability(hasMappedAXWindow: true), .accessibility)
        XCTAssertEqual(AppWindowCapability(hasMappedAXWindow: false), .screenCaptureOnly)
    }

    // MARK: - 隐藏辅助窗口

    func testHiddenAuxiliaryWindowRules() {
        // 剪映：AX 可信，离屏且不在 AX 中 → 隐藏辅助窗口
        XCTAssertTrue(
            AppCompatibility.isHiddenAuxiliaryWindow(
                capability: .accessibility,
                hasAXRecord: false,
                isOnScreen: false
            )
        )

        // AX 中存在该窗口 → 保留
        XCTAssertFalse(
            AppCompatibility.isHiddenAuxiliaryWindow(
                capability: .accessibility,
                hasAXRecord: true,
                isOnScreen: false
            )
        )

        // 上屏窗口始终保留
        XCTAssertFalse(
            AppCompatibility.isHiddenAuxiliaryWindow(
                capability: .accessibility,
                hasAXRecord: false,
                isOnScreen: true
            )
        )

        // 微信：AX 不可用，离屏窗口仍由屏幕捕获枚举决定，不按辅助窗口丢弃
        XCTAssertFalse(
            AppCompatibility.isHiddenAuxiliaryWindow(
                capability: .screenCaptureOnly,
                hasAXRecord: false,
                isOnScreen: false
            )
        )
        XCTAssertFalse(
            AppCompatibility.isHiddenAuxiliaryWindow(
                capability: .screenCaptureOnly,
                hasAXRecord: true,
                isOnScreen: false
            )
        )
    }

    // MARK: - 同名幽灵合并开关

    func testMergesSameTitleGhostsByCapability() {
        XCTAssertTrue(AppCompatibility.mergesSameTitleGhosts(capability: .screenCaptureOnly))
        XCTAssertFalse(AppCompatibility.mergesSameTitleGhosts(capability: .accessibility))
    }

    // MARK: - 激活策略

    func testActivationStrategy() {
        XCTAssertEqual(AppCompatibility.activationStrategy(hasAXElement: true), .accessibility)
        XCTAssertEqual(AppCompatibility.activationStrategy(hasAXElement: false), .dockItem)
    }

    // MARK: - 无标题窗口

    func testKeepsUntitledWindowRules() {
        // muda：无标题，但有 AX 对话框记录且在普通层
        XCTAssertTrue(
            AppCompatibility.keepsUntitledWindow(
                hasAXRecord: true,
                subrole: "AXDialog",
                windowLayer: 0
            )
        )
        XCTAssertTrue(
            AppCompatibility.keepsUntitledWindow(
                hasAXRecord: true,
                subrole: "AXStandardWindow",
                windowLayer: 0
            )
        )

        // 没有 AX 记录的匿名窗口
        XCTAssertFalse(
            AppCompatibility.keepsUntitledWindow(
                hasAXRecord: false,
                subrole: nil,
                windowLayer: 0
            )
        )

        // 未知子角色或浮动层
        XCTAssertFalse(
            AppCompatibility.keepsUntitledWindow(
                hasAXRecord: true,
                subrole: "AXUnknown",
                windowLayer: 0
            )
        )
        XCTAssertFalse(
            AppCompatibility.keepsUntitledWindow(
                hasAXRecord: true,
                subrole: "AXDialog",
                windowLayer: 3
            )
        )
    }

    // MARK: - 同名幽灵窗口去重

    func testKeepsLargestWhenAllOffscreen() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("main", "微信", onScreen: false, area: 880 * 802),
            window("ghost", "微信", onScreen: false, area: 280 * 380)
        ])
        XCTAssertEqual(drop, Set(["ghost"]))
    }

    func testDropsOffscreenWhenOnscreenExists() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("onscreen", "微信", onScreen: true, area: 280 * 380),
            window("offscreen", "微信", onScreen: false, area: 880 * 802)
        ])
        XCTAssertEqual(drop, Set(["offscreen"]))
    }

    func testKeepsDifferentTitles() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("a", "剪映专业版", onScreen: false, area: 900),
            window("b", "版本更新", onScreen: false, area: 400)
        ])
        XCTAssertTrue(drop.isEmpty)
    }

    func testIgnoresWindowsWithAXElement() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("a", "项目", onScreen: false, hasAXElement: true, area: 900),
            window("b", "项目", onScreen: false, hasAXElement: true, area: 400)
        ])
        XCTAssertTrue(drop.isEmpty)
    }

    func testIgnoresEmptyTitles() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("a", "   ", onScreen: false, area: 900),
            window("b", "", onScreen: false, area: 400)
        ])
        XCTAssertTrue(drop.isEmpty)
    }

    func testKeepsOnscreenDuplicatesAndDropsOnlyOffscreen() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("onscreen1", "微信", onScreen: true, area: 500),
            window("onscreen2", "微信", onScreen: true, area: 800),
            window("offscreen", "微信", onScreen: false, area: 900)
        ])
        XCTAssertEqual(drop, Set(["offscreen"]))
    }

    func testThreeOffscreenKeepsLargest() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("small", "微信", onScreen: false, area: 100),
            window("large", "微信", onScreen: false, area: 900),
            window("medium", "微信", onScreen: false, area: 400)
        ])
        XCTAssertEqual(drop, Set(["small", "medium"]))
    }

    func testSingleOffscreenIsKept() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("only", "微信", onScreen: false, area: 100)
        ])
        XCTAssertTrue(drop.isEmpty)
    }

    func testGroupsTitlesAfterTrimmingWhitespace() {
        let drop = AppCompatibility.ghostWindowIDsToDrop([
            window("a", "微信", onScreen: false, area: 900),
            window("b", " 微信 ", onScreen: false, area: 100)
        ])
        XCTAssertEqual(drop, Set(["b"]))
    }

    // MARK: - 辅助

    private func window(
        _ id: String,
        _ title: String,
        onScreen: Bool,
        hasAXElement: Bool = false,
        area: CGFloat = 100
    ) -> AppCompatibility.CompatibleWindow {
        AppCompatibility.CompatibleWindow(
            id: id,
            title: title,
            isOnScreen: onScreen,
            hasAXElement: hasAXElement,
            area: area
        )
    }
}
