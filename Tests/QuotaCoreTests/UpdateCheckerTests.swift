import Foundation
import XCTest
@testable import QuotaCore

final class UpdateCheckerTests: XCTestCase {
    func testVersionComparisonHandlesPrefixAndVariableComponentCounts() {
        XCTAssertTrue(UpdateChecker.isNewer("v0.2.0", than: "0.1.0"))
        XCTAssertTrue(UpdateChecker.isNewer("1.0", than: "0.9.9"))
        XCTAssertTrue(UpdateChecker.isNewer("0.1.1", than: "0.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("v0.1.0", than: "0.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.0.9", than: "0.1.0"))
    }

    func testParsesGitHubLatestReleaseWithDMGAsset() {
        let payload = """
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/tag/v0.2.0",
          "assets": [
            {
              "name": "Inferro.dmg",
              "browser_download_url": "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/download/v0.2.0/Inferro.dmg"
            }
          ]
        }
        """
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let result = UpdateChecker.parseReleasePayload(
            Data(payload.utf8),
            currentVersion: "0.1.0",
            now: now
        )
        XCTAssertEqual(
            result,
            .updateAvailable(
                currentVersion: "0.1.0",
                latestVersion: "0.2.0",
                releaseURL: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/tag/v0.2.0")!,
                downloadURL: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/download/v0.2.0/Inferro.dmg")!,
                checkedAt: now
            )
        )

        let upToDate = UpdateChecker.parseReleasePayload(
            Data(payload.utf8),
            currentVersion: "0.2.0",
            now: now
        )
        XCTAssertEqual(
            upToDate,
            .upToDate(currentVersion: "0.2.0", latestVersion: "0.2.0", checkedAt: now)
        )
    }

    func testAutomaticCheckIntervalIsSixMonths() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(UpdateChecker.shouldRunAutomaticCheck(lastCheckedAt: nil, now: now))
        XCTAssertFalse(
            UpdateChecker.shouldRunAutomaticCheck(
                lastCheckedAt: now.addingTimeInterval(-179 * 86_400),
                now: now
            )
        )
        XCTAssertTrue(
            UpdateChecker.shouldRunAutomaticCheck(
                lastCheckedAt: now.addingTimeInterval(-180 * 86_400),
                now: now
            )
        )
    }
}
