import XCTest

final class UpdateCheckerTests: XCTestCase {
    func testEqualVersionsWithDifferentComponentCount() {
        XCTAssertFalse(UpdateChecker.isNewer("1.0.0", than: "1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0", than: "1.0.0"))
    }

    func testPatchUpdate() {
        XCTAssertTrue(UpdateChecker.isNewer("1.0.1", than: "1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0", than: "1.0.1"))
    }

    func testMinorAndMajorUpdate() {
        XCTAssertTrue(UpdateChecker.isNewer("1.1", than: "1.0"))
        XCTAssertTrue(UpdateChecker.isNewer("2.0", than: "1.9.9"))
        XCTAssertFalse(UpdateChecker.isNewer("1.9", than: "2.0"))
    }

    func testNumericInsteadOfLexicographicComparison() {
        XCTAssertTrue(UpdateChecker.isNewer("1.10", than: "1.9"))
    }

    func testPrereleaseSuffixUsesNumericPrefix() {
        XCTAssertTrue(UpdateChecker.isNewer("1.1.0-beta", than: "1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.0.0-beta", than: "1.0.0"))
    }
}
