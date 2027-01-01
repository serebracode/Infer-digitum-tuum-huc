import Foundation
import XCTest
@testable import QuotaCore

final class AdaptiveRefreshScheduleTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 100_000)

    func state(_ id: ProviderID, used: Double, at: Date) -> ProviderState {
        ProviderState(provider: id, snapshot: ProviderSnapshot(provider: id, planName: nil,
            windows: [QuotaWindow(kind: .session, usedPercent: used, resetsAt: nil)], fetchedAt: at))
    }

    func testMenuOpenRespectsMinimumAndDoesNotPollOtherProviders() {
        var schedule = AdaptiveRefreshSchedule()
        let ids: Set<ProviderID> = [.codex, .claude, .antigravity]
        XCTAssertEqual(schedule.due(ids, now: now), ids)
        for id in ids { schedule.record(id, before: nil, after: state(id, used: 20, at: now), now: now) }
        XCTAssertEqual(schedule.due(ids, now: now.addingTimeInterval(119), interactive: true), [])
        XCTAssertEqual(schedule.due(ids, now: now.addingTimeInterval(120), interactive: true), [.codex, .antigravity])
        XCTAssertEqual(schedule.due(ids, now: now.addingTimeInterval(120)), [])
        XCTAssertEqual(schedule.delay(ids, now: now), 300)
    }

    func testObservedActivityAndNearLimitShortenOnlyThatProviderDeadline() {
        var schedule = AdaptiveRefreshSchedule()
        let old = state(.codex, used: 10, at: now)
        let updated = now.addingTimeInterval(300)
        schedule.record(.codex, before: old.snapshot, after: state(.codex, used: 15, at: updated), now: updated)
        schedule.record(.zai, before: nil, after: state(.zai, used: 85, at: updated), now: updated)
        schedule.record(.claude, before: nil, after: state(.claude, used: 99, at: updated), now: updated)
        XCTAssertEqual(schedule.due([.codex, .zai, .claude], now: updated.addingTimeInterval(120)), [.codex, .zai])
    }

    func testBackoffAndRetryAfterCannotBeBypassedByMenu() {
        var schedule = AdaptiveRefreshSchedule()
        var failed = state(.antigravity, used: 20, at: now)
        failed.failure = ProviderFailure(.rateLimited, "test", retryAt: now.addingTimeInterval(1800))
        schedule.record(.antigravity, before: nil, after: failed, now: now)
        schedule.credentialsChanged(.antigravity, state: failed)
        XCTAssertEqual(schedule.due([.antigravity], now: now.addingTimeInterval(1799), interactive: true), [])
        let retry = now.addingTimeInterval(1800)
        XCTAssertEqual(schedule.due([.antigravity], now: retry, interactive: true), [.antigravity])
        failed.failure = ProviderFailure(.rateLimited, "test")
        schedule.record(.antigravity, before: nil, after: failed, now: retry)
        XCTAssertEqual(schedule.delay([.antigravity], now: retry), 1800)
        schedule.record(.antigravity, before: nil, after: state(.antigravity, used: 90, at: retry), now: retry)
        XCTAssertEqual(schedule.delay([.antigravity], now: retry), 120)
    }

    func testAuthenticationAndTransportRecoverAtNormalFloorWithoutEscalating() {
        var schedule = AdaptiveRefreshSchedule()
        for id in [ProviderID.antigravity, .codex, .zai, .grok, .claude] {
            let floor = AdaptiveRefreshSchedule.minimumInterval(for: id)
            var failed = state(id, used: 20, at: now)
            for (index, kind) in [ProviderFailureKind.authentication, .transient, .authentication, .invalidResponse].enumerated() {
                let attempt = now.addingTimeInterval(Double(index) * floor)
                failed.failure = ProviderFailure(kind, "interrupted")
                schedule.record(id, before: nil, after: failed, now: attempt)
                XCTAssertEqual(schedule.delay([id], now: attempt), floor)
                XCTAssertEqual(schedule.due([id], now: attempt.addingTimeInterval(floor - 1), interactive: true), [])
                XCTAssertEqual(schedule.due([id], now: attempt.addingTimeInterval(floor)), [id])
            }
            let resumed = now.addingTimeInterval(4 * floor)
            schedule.record(id, before: nil, after: state(id, used: 90, at: resumed), now: resumed)
            XCTAssertEqual(schedule.delay([id], now: resumed), floor)
        }
    }

    func testExplicitRetryAfterRespectedAndOnlyConsecutiveRateLimitsEscalate() {
        var schedule = AdaptiveRefreshSchedule()
        var failed = state(.antigravity, used: 20, at: now)
        failed.failure = ProviderFailure(.transient, "offline", retryAt: now.addingTimeInterval(600))
        schedule.record(.antigravity, before: nil, after: failed, now: now)
        XCTAssertEqual(schedule.delay([.antigravity], now: now), 600)
        failed.failure = ProviderFailure(.rateLimited, "429")
        let retry = now.addingTimeInterval(600)
        schedule.record(.antigravity, before: nil, after: failed, now: retry)
        XCTAssertEqual(schedule.delay([.antigravity], now: retry), 900)
    }

    func testAbsentProviderRescansInFifteenMinutes() {
        var schedule = AdaptiveRefreshSchedule()
        schedule.record(.zai, before: nil, after: ProviderState(provider: .zai, isToolInstalled: false), now: now)
        XCTAssertEqual(schedule.due([.zai], now: now.addingTimeInterval(899), interactive: true), [])
        XCTAssertEqual(schedule.due([.zai], now: now.addingTimeInterval(900)), [.zai])
    }
}
