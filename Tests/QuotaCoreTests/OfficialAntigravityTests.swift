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

    private static let usageArguments = ["--log-file", "/dev/null", "usage", "--json"]
    private static let liveUsage = ProcessResult(exitCode: 0, stdout: #"{"status":"SUCCESS","num_turns":0,"usage":{"total_tokens":0},"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.87},{"id":"gemini-5h","window":"5h","remaining_fraction":0.96}]}]}}}"#, stderr: "")

    private func withFixture(_ body: (URL, AntigravityCLIClient, VersionGateRunner) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appendingPathComponent("agy")
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0x00]).write(to: executable)
        let runner = VersionGateRunner(usage: Self.liveUsage)
        let client = AntigravityCLIClient(runner: runner, findExecutable: { executable.path })
        try body(executable, client, runner)
    }

    func testCompatibleVersionReusedButUsageAlwaysRunsAndTTLIsNotSliding() throws {
        try withFixture { _, client, runner in
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            for offset in [0.0, 120, 300, 599, 600] {
                guard case .snapshot = client.readSnapshot(now: start.addingTimeInterval(offset)) else {
                    return XCTFail("Expected freshly fetched usage")
                }
            }
            XCTAssertEqual(runner.recordedCalls(), [
                ["--version"], Self.usageArguments,
                Self.usageArguments, Self.usageArguments, Self.usageArguments,
                ["--version"], Self.usageArguments
            ])
        }
    }

    func testReplacementOrUnknownMetadataRequiresFreshVersionProbe() throws {
        try withFixture { executable, client, runner in
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            _ = client.readSnapshot(now: start)
            try Data([0xcf, 0xfa, 0xed, 0xfe, 0x01, 0x02]).write(to: executable)
            _ = client.readSnapshot(now: start.addingTimeInterval(120))
            // The fake CLI can still answer the runner; missing identity must disable caching.
            try FileManager.default.removeItem(at: executable)
            _ = client.readSnapshot(now: start.addingTimeInterval(240))
            _ = client.readSnapshot(now: start.addingTimeInterval(360))
            XCTAssertEqual(runner.recordedCalls(), (0..<4).flatMap { _ in [["--version"], Self.usageArguments] })
        }
    }

    func testKnownHomebrewWrapperChecksTargetIdentityAndUnknownWrapperDisablesCache() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let wrapperDirectory = root.appendingPathComponent(".homebrew-command-wrappers")
        try FileManager.default.createDirectory(at: wrapperDirectory, withIntermediateDirectories: false)
        let executable = wrapperDirectory.appendingPathComponent("agy")
        let binary = root.appendingPathComponent("antigravity")
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0x00]).write(to: binary)
        let target = binary.resolvingSymlinksInPath().path
        let wrapper = "#!/bin/bash\nAGY_CLI_DISABLE_AUTO_UPDATE=\"true\" exec \"\(target)\"  \"$@\"\n"
        try Data(wrapper.utf8).write(to: executable)
        let runner = VersionGateRunner(usage: Self.liveUsage)
        let client = AntigravityCLIClient(runner: runner, findExecutable: { executable.path })
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        _ = client.readSnapshot(now: start)
        _ = client.readSnapshot(now: start.addingTimeInterval(120))
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0x01, 0x02]).write(to: binary)
        _ = client.readSnapshot(now: start.addingTimeInterval(240))
        try Data((wrapper + "# unknown version\n").utf8).write(to: executable)
        _ = client.readSnapshot(now: start.addingTimeInterval(360))
        _ = client.readSnapshot(now: start.addingTimeInterval(480))
        XCTAssertEqual(runner.recordedCalls(), [
            ["--version"], Self.usageArguments, Self.usageArguments,
            ["--version"], Self.usageArguments, ["--version"], Self.usageArguments,
            ["--version"], Self.usageArguments
        ])
    }

    func testUsageFailuresInvalidateGateAndVersionProbeFailureStaysTransient() throws {
        try withFixture { _, client, runner in
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            guard case .snapshot = client.readSnapshot(now: start) else { return XCTFail("Expected snapshot") }
            runner.setUsage(ProcessResult(exitCode: 1, stdout: "", stderr: "HTTP 429 Too Many Requests"))
            guard case .failure(let limited) = client.readSnapshot(now: start.addingTimeInterval(120)) else {
                return XCTFail("Expected explicit rate limit")
            }
            XCTAssertEqual(limited.kind, .rateLimited)
            runner.setVersion(ProcessResult(exitCode: 1, stdout: "", stderr: "timed out"))
            runner.setUsage(Self.liveUsage)
            guard case .failure(let failure) = client.readSnapshot(now: start.addingTimeInterval(240)) else {
                return XCTFail("Failed probe must not masquerade as authentication")
            }
            XCTAssertEqual(failure.kind, .transient)
            runner.setVersion(ProcessResult(exitCode: 0, stdout: "1.5.29", stderr: ""))
            guard case .snapshot = client.readSnapshot(now: start.addingTimeInterval(360)) else {
                return XCTFail("Expected immediate recovery at next scheduled call")
            }
            XCTAssertEqual(runner.recordedCalls(), [
                ["--version"], Self.usageArguments,
                Self.usageArguments, ["--version"], ["--version"], Self.usageArguments
            ])
        }
    }

    func testOldVersionDoesNotPopulateCacheOrRunUsage() throws {
        try withFixture { _, client, runner in
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            runner.setVersion(ProcessResult(exitCode: 0, stdout: "1.5.21", stderr: ""))
            XCTAssertEqual(client.readSnapshot(now: start), .unavailable)
            XCTAssertEqual(client.readSnapshot(now: start.addingTimeInterval(120)), .unavailable)
            XCTAssertEqual(runner.recordedCalls(), [["--version"], ["--version"]])
        }
    }

    @MainActor func testCatalogIncludesAllDonorProviders() {
        XCTAssertEqual(Set(QuotaEngine.providerIDs).count, 11)
        let engine = QuotaEngine(enabledIDs: ["codex", "antigravity", "zai"])
        XCTAssertEqual(engine.readings.filter(\.enabled).count, 3)
        XCTAssertTrue(engine.readings.allSatisfy { $0.quotas.isEmpty })
    }
}

private final class VersionGateRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var version = ProcessResult(exitCode: 0, stdout: "1.5.29", stderr: "")
    private var usage: ProcessResult
    private var calls: [[String]] = []

    init(usage: ProcessResult) { self.usage = usage }

    func setVersion(_ value: ProcessResult) { lock.withLock { version = value } }
    func setUsage(_ value: ProcessResult) { lock.withLock { usage = value } }
    func recordedCalls() -> [[String]] { lock.withLock { calls } }

    func run(executable: String, arguments: [String], environment: [String: String],
             timeout: TimeInterval) throws -> ProcessResult {
        lock.withLock {
            calls.append(arguments)
            return arguments == ["--version"] ? version : usage
        }
    }
}
