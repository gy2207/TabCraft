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

    func testParseReleasePage() throws {
        let html = """
        <a href="/gy2207/TabCraft/releases/download/v1.3.1/TabCraft-1.3.1-macOS.zip">下载</a>
        """
        let url = URL(string: "https://github.com/gy2207/TabCraft/releases/tag/v1.3.1")!
        let release = try UpdateChecker.parseReleasePage(html: html, finalURL: url)

        XCTAssertEqual(release.version, "1.3.1")
        XCTAssertEqual(release.assetName, "TabCraft-1.3.1-macOS.zip")
        XCTAssertEqual(
            release.downloadURL?.absoluteString,
            "https://github.com/gy2207/TabCraft/releases/download/v1.3.1/TabCraft-1.3.1-macOS.zip"
        )
    }

    func testParseReleasePageRejectsNonReleaseURL() {
        let url = URL(string: "https://github.com/gy2207/TabCraft")!
        XCTAssertThrowsError(try UpdateChecker.parseReleasePage(html: "", finalURL: url))
    }
}
