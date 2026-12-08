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

    func testPreferredAssetMatchesArchitecture() {
        let assets = [
            UpdateChecker.ReleaseAsset(
                name: "TabCraft-1.4.0-macOS-x86_64.zip",
                url: URL(string: "https://example.com/x.zip")!
            ),
            UpdateChecker.ReleaseAsset(
                name: "TabCraft-1.4.0-macOS-arm64.zip",
                url: URL(string: "https://example.com/a.zip")!
            )
        ]

        XCTAssertEqual(
            UpdateChecker.preferredAsset(from: assets, architecture: "arm64")?.name,
            "TabCraft-1.4.0-macOS-arm64.zip"
        )
        XCTAssertEqual(
            UpdateChecker.preferredAsset(from: assets, architecture: "x86_64")?.name,
            "TabCraft-1.4.0-macOS-x86_64.zip"
        )
    }

    func testPreferredAssetFallsBackToUniversal() {
        let assets = [
            UpdateChecker.ReleaseAsset(
                name: "TabCraft-1.4.0-macOS-universal.zip",
                url: URL(string: "https://example.com/u.zip")!
            ),
            UpdateChecker.ReleaseAsset(
                name: "TabCraft-1.4.0-macOS-x86_64.zip",
                url: URL(string: "https://example.com/x.zip")!
            )
        ]

        XCTAssertEqual(
            UpdateChecker.preferredAsset(from: assets, architecture: "arm64")?.name,
            "TabCraft-1.4.0-macOS-universal.zip"
        )
    }

    func testPreferredAssetRejectsOtherArchitecture() {
        let assets = [
            UpdateChecker.ReleaseAsset(
                name: "TabCraft-1.4.0-macOS-x86_64.zip",
                url: URL(string: "https://example.com/x.zip")!
            )
        ]

        XCTAssertNil(UpdateChecker.preferredAsset(from: assets, architecture: "arm64"))
    }

    func testParseReleasePageSelectsMatchingArchitecture() throws {
        let html = """
        <a href="/gy2207/TabCraft/releases/download/v1.4.0/TabCraft-1.4.0-macOS-arm64.zip">arm</a>
        <a href="/gy2207/TabCraft/releases/download/v1.4.0/TabCraft-1.4.0-macOS-x86_64.zip">intel</a>
        """
        let url = URL(string: "https://github.com/gy2207/TabCraft/releases/tag/v1.4.0")!

        let arm = try UpdateChecker.parseReleasePage(html: html, finalURL: url, architecture: "arm64")
        XCTAssertEqual(arm.assetName, "TabCraft-1.4.0-macOS-arm64.zip")

        let intel = try UpdateChecker.parseReleasePage(html: html, finalURL: url, architecture: "x86_64")
        XCTAssertEqual(intel.assetName, "TabCraft-1.4.0-macOS-x86_64.zip")
    }
}
