import XCTest
@testable import QuotaCore

final class OfficialAntigravityTests: XCTestCase {
    func testVersionGate() {
        XCTAssertTrue(AntigravityCLIClient.supportsUsageVersion("1.5.29"))
        XCTAssertTrue(AntigravityCLIClient.supportsUsageVersion("v1.5.22"))
        XCTAssertFalse(AntigravityCLIClient.supportsUsageVersion("1.5.21"))
        XCTAssertFalse(AntigravityCLIClient.supportsUsageVersion("garbage"))
    }
    func testOfficialQuotaMapping() throws {
        let payload = #"{"status":"SUCCESS","num_turns":0,"usage":{"total_tokens":0},"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.87,"reset_time":"2026-12-28T10:44:44Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":0.96,"reset_time":"2026-12-24T16:20:34Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":1},{"id":"3p-5h","window":"5h","remaining_fraction":1}]}]}}}"#
        let snapshot = try XCTUnwrap(AntigravityUsageMapper.cliSummary(Data(payload.utf8), planName: nil, now: Date()))
        XCTAssertEqual(try XCTUnwrap(snapshot.windows.first { $0.kind == .session }).usedPercent, 4, accuracy: 0.00001)
        XCTAssertEqual(try XCTUnwrap(snapshot.windows.first { $0.kind == .weekly }).usedPercent, 13, accuracy: 0.00001)
        XCTAssertEqual(snapshot.windows.first { $0.kind == .claudePool }?.usedPercent, 0)
        XCTAssertEqual(snapshot.windows.first { $0.kind == .claudePoolWeekly }?.usedPercent, 0)
    }
    private func client(version: ProcessResult = ProcessResult(exitCode: 0, stdout: "1.5.29", stderr: ""),
                        usage: ProcessResult) -> AntigravityCLIClient {
        let runner = ScriptedProcessRunner([:], argumentResults: [
            ["--version"]: version,
            ["--log-file", "/dev/null", "usage", "--json"]: usage
        ])
        return AntigravityCLIClient(runner: runner, findExecutable: { "/test/agy" })
    }

    func testVersionProbeFailureIsTransientNotMissingAuthentication() {
        let outcome = client(version: ProcessResult(exitCode: 1, stdout: "", stderr: "timed out"),
                             usage: ProcessResult(exitCode: 1, stdout: "", stderr: "")).readSnapshot(now: Date())
        guard case .failure(let failure) = outcome else { return XCTFail("Expected transient failure") }
        XCTAssertEqual(failure.kind, .transient)
    }

    func testTransportFailureDoesNotMasqueradeAsSignedOut() {
        let result = ProcessResult(exitCode: 1, stdout: "", stderr: "Connection reset; please sign in")
        guard case .failure(let failure) = client(usage: result).readSnapshot(now: Date()) else {
            return XCTFail("Expected transport failure")
        }
        XCTAssertEqual(failure.kind, .transient)
        XCTAssertEqual(client(usage: ProcessResult(exitCode: 1, stdout: "", stderr: "Please sign in")).readSnapshot(now: Date()), .signedOut)
    }

    func testExplicitRateLimitRetainsBackoffClassification() {
        let result = ProcessResult(exitCode: 1, stdout: "", stderr: "HTTP 429 Too Many Requests")
        guard case .failure(let failure) = client(usage: result).readSnapshot(now: Date()) else {
            return XCTFail("Expected rate limit")
        }
        XCTAssertEqual(failure.kind, .rateLimited)
    }

    @MainActor func testCatalogIncludesAllDonorProviders() {
        XCTAssertEqual(Set(QuotaEngine.providerIDs).count, 11)
        let engine = QuotaEngine(enabledIDs: ["codex", "antigravity", "zai"])
        XCTAssertEqual(engine.readings.filter(\.enabled).count, 3)
        XCTAssertTrue(engine.readings.allSatisfy { $0.quotas.isEmpty })
    }
}
