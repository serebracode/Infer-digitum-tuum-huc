import Foundation
import XCTest
@testable import QuotaCore

@MainActor
final class QuotaSnapshotCacheTests: XCTestCase {
    func testRestartRestoresOnlyStaleReportedWindowsAndAuthFailureRemovesThem() async {
        let suite = "InferroTests.cache." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let cache = QuotaSnapshotCache(defaults: defaults)
        let now = Date()
        let snapshot = ProviderSnapshot(
            provider: .codex, planName: "Pro",
            windows: [QuotaWindow(kind: .session, usedPercent: 72, resetsAt: now.addingTimeInterval(-60))],
            resets: UsageResets(availableCount: 2), fetchedAt: now
        )
        let first = UsageStore(
            providers: [SequencedProvider(id: .codex, results: [.success(snapshot)])],
            availabilityChecker: FixedProviderAvailabilityChecker(installed: [.codex]),
            snapshotCache: cache
        )
        await first.refresh()
        let restarted = UsageStore(
            providers: [SequencedProvider(id: .codex, results: [.failure(ProviderFailure(.authentication, "Logged out"))])],
            availabilityChecker: FixedProviderAvailabilityChecker(installed: [.codex]),
            snapshotCache: cache
        )
        XCTAssertTrue(restarted.states[.codex]?.isStale == true)
        XCTAssertEqual(restarted.states[.codex]?.snapshot?.windows, snapshot.windows)
        XCTAssertEqual(restarted.states[.codex]?.snapshot?.fetchedAt, now)
        XCTAssertNil(restarted.states[.codex]?.snapshot?.resets)
        XCTAssertNil(restarted.states[.codex]?.snapshot?.planName)
        await restarted.refresh()
        XCTAssertNil(restarted.states[.codex]?.snapshot)
        XCTAssertNil(cache.load(.codex))
    }

    func testCacheExpiresAndManualInvalidationClearsIt() {
        let suite = "InferroTests.cache." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let cache = QuotaSnapshotCache(defaults: defaults)
        let now = Date()
        let snapshot = ProviderSnapshot(provider: .claude, planName: nil,
            windows: [QuotaWindow(kind: .weekly, usedPercent: 10, resetsAt: nil)], fetchedAt: now)
        cache.save(snapshot)
        XCTAssertNil(cache.load(.claude, now: now.addingTimeInterval(QuotaSnapshotCache.maximumAge + 1)))
        cache.save(snapshot)
        let store = UsageStore(snapshotCache: cache)
        store.invalidateReading(for: .claude)
        XCTAssertNil(cache.load(.claude))
        XCTAssertNil(store.states[.claude]?.snapshot)
    }
}
