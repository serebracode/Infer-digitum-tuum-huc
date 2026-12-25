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

    func testParsesGitHubLatestReleaseWithDMGAssetAndSHA256Digest() {
        let digest = "86c57f6529f3cc7508877b2203c3df4efdfada27449ecab16150b279337cea8a"
        let payload = """
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/tag/v0.2.0",
          "assets": [
            {
              "name": "Inferro.dmg",
              "digest": "sha256:\(digest)",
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
                assetSHA256: digest,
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

    func testRejectsUntrustedReleaseURLsAndNormalizesDigest() {
        XCTAssertTrue(UpdateChecker.isTrustedReleaseURL(URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc")!))
        XCTAssertTrue(UpdateChecker.isTrustedReleaseURL(URL(string: "https://objects.githubusercontent.com/file.dmg")!))
        XCTAssertFalse(UpdateChecker.isTrustedReleaseURL(URL(string: "http://github.com/serebracode/Infer-digitum-tuum-huc")!))
        XCTAssertFalse(UpdateChecker.isTrustedReleaseURL(URL(string: "https://evil.example.com/Inferro.dmg")!))

        let validHex = "86c57f6529f3cc7508877b2203c3df4efdfada27449ecab16150b279337cea8a"
        XCTAssertEqual(UpdateChecker.normalizedSHA256Digest("SHA256:\(validHex.uppercased())"), validHex)
        XCTAssertNil(UpdateChecker.normalizedSHA256Digest("sha256:short"))
        XCTAssertNil(UpdateChecker.normalizedSHA256Digest("not-a-digest"))
    }

    func testAutomaticCheckRespectsEnabledFlagAndDailyCadence() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(UpdateChecker.shouldRunAutomaticCheck(enabled: false, lastCheckedAt: nil, now: now))
        XCTAssertFalse(
            UpdateChecker.shouldRunAutomaticCheck(
                enabled: false,
                lastCheckedAt: now.addingTimeInterval(-30 * 86_400),
                now: now
            )
        )
        XCTAssertTrue(UpdateChecker.shouldRunAutomaticCheck(enabled: true, lastCheckedAt: nil, now: now))
        XCTAssertFalse(
            UpdateChecker.shouldRunAutomaticCheck(
                enabled: true,
                lastCheckedAt: now.addingTimeInterval(-23 * 3_600),
                now: now
            )
        )
        XCTAssertTrue(
            UpdateChecker.shouldRunAutomaticCheck(
                enabled: true,
                lastCheckedAt: now.addingTimeInterval(-24 * 3_600),
                now: now
            )
        )
    }

    func testSHA256HexMatchesKnownFileContent() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("inferro-sha-test-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        try Data("inferro".utf8).write(to: tempURL)
        let digest = try UpdateChecker.sha256Hex(forFileAt: tempURL)
        XCTAssertEqual(digest, "13f50557926c3cb6b4cef5ebf5ed2232790119dfe4ea260a673606fe723da53b")
    }

    func testDownloadRefusesUntrustedURLOrMissingDigest() async {
        let dest = FileManager.default.temporaryDirectory
        do {
            _ = try await UpdateChecker.downloadAndVerifyDMG(
                from: URL(string: "https://evil.example.com/Inferro.dmg")!,
                version: "0.2.0",
                expectedSHA256: "86c57f6529f3cc7508877b2203c3df4efdfada27449ecab16150b279337cea8a",
                destinationDirectory: dest
            )
            XCTFail("Expected untrustedURL error")
        } catch let error as UpdateDownloadError {
            XCTAssertEqual(error, .untrustedURL)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await UpdateChecker.downloadAndVerifyDMG(
                from: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/download/v0.2.0/Inferro.dmg")!,
                version: "0.2.0",
                expectedSHA256: nil,
                destinationDirectory: dest
            )
            XCTFail("Expected missingDigest error")
        } catch let error as UpdateDownloadError {
            XCTAssertEqual(error, .missingDigest)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testUpdateMenuItemStateReflectsAvailabilityDownloadingAndLocalization() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        // No update available -> menu item hidden.
        XCTAssertNil(UpdateMenuItemState.from(result: nil, isDownloading: false))
        XCTAssertNil(
            UpdateMenuItemState.from(
                result: .upToDate(currentVersion: "1.0", latestVersion: "1.0", checkedAt: now),
                isDownloading: false
            )
        )
        XCTAssertNil(
            UpdateMenuItemState.from(
                result: .failed(message: "offline"),
                isDownloading: false
            )
        )

        // Update available -> menu item visible with actual version in EN and RU.
        let available = UpdateCheckResult.updateAvailable(
            currentVersion: "1.0",
            latestVersion: "1.1",
            releaseURL: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/tag/v1.1")!,
            downloadURL: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/download/v1.1/Inferro.dmg")!,
            assetSHA256: "86c57f6529f3cc7508877b2203c3df4efdfada27449ecab16150b279337cea8a",
            checkedAt: now
        )
        let ready = UpdateMenuItemState.from(result: available, isDownloading: false)
        XCTAssertEqual(ready, UpdateMenuItemState(version: "1.1", isDownloading: false))
        XCTAssertEqual(ready?.title(isRussian: false), "Update available: v1.1")
        XCTAssertEqual(ready?.title(isRussian: true), "Доступно обновление: v1.1")

        let downloading = UpdateMenuItemState.from(result: available, isDownloading: true)
        XCTAssertEqual(downloading?.isDownloading, true)
        XCTAssertEqual(downloading?.title(isRussian: false), "Downloading update: v1.1…")
        XCTAssertEqual(downloading?.title(isRussian: true), "Загрузка обновления: v1.1…")
    }

    func testUpdateDownloadErrorsProvideLocalizedMessagesInENAndRU() {
        let errors: [UpdateDownloadError] = [
            .untrustedURL,
            .missingDigest,
            .checksumMismatch(expected: "aaa", actual: "bbb"),
            .imageVerificationFailed("corrupt"),
            .httpStatus(404),
            .ioFailure("disk full")
        ]
        for error in errors {
            let en = error.localizedDescription(isRussian: false)
            let ru = error.localizedDescription(isRussian: true)
            XCTAssertFalse(en.isEmpty)
            XCTAssertFalse(ru.isEmpty)
            XCTAssertNotEqual(en, ru)
        }
        XCTAssertTrue(UpdateDownloadError.httpStatus(503).localizedDescription(isRussian: false).contains("503"))
        XCTAssertTrue(UpdateDownloadError.httpStatus(503).localizedDescription(isRussian: true).contains("503"))
    }
}
