import Foundation
import XCTest
@testable import QuotaCore

final class QuotaAlertTrackerTests: XCTestCase {
    private let baseReset = Date(timeIntervalSince1970: 1_760_000_000)

    func testFiresLowAlertForSessionAndWeeklyAndDeduplicatesWithinSameCycle() {
        var tracker = QuotaAlertTracker()
        let readings = [
            makeReading(
                id: "codex",
                name: "Codex",
                quotas: [
                    QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 82, resetsAt: baseReset, startsAt: nil),
                    QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 85, resetsAt: baseReset.addingTimeInterval(86_400 * 3), startsAt: nil),
                    QuotaReading(id: "daily", label: "Daily", category: nil, usedPercent: 95, resetsAt: baseReset, startsAt: nil)
                ]
            )
        ]

        let first = tracker.evaluate(readings, settings: .default)
        XCTAssertEqual(first.count, 2)
        XCTAssertEqual(first.map(\.quotaID), ["session", "weekly"])
        XCTAssertEqual(first.map(\.severity), [.low, .low])

        // Minor API jitter in resetsAt (+45s) stays in the same cycle and does not re-fire.
        let jittered = [
            makeReading(
                id: "codex",
                name: "Codex",
                quotas: [
                    QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 88, resetsAt: baseReset.addingTimeInterval(45), startsAt: nil),
                    QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 86, resetsAt: baseReset.addingTimeInterval(86_400 * 3 - 30), startsAt: nil)
                ]
            )
        ]
        XCTAssertTrue(tracker.evaluate(jittered, settings: .default).isEmpty)
    }

    func testEscalatesFromLowToExhaustedAndDoesNotDowngradeSpam() {
        var tracker = QuotaAlertTracker()
        let low = [makeReading(id: "claude", name: "Claude Code", quotas: [
            QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 85, resetsAt: baseReset, startsAt: nil)
        ])]
        let exhausted = [makeReading(id: "claude", name: "Claude Code", quotas: [
            QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 100, resetsAt: baseReset, startsAt: nil)
        ])]

        XCTAssertEqual(tracker.evaluate(low, settings: .default).map(\.severity), [.low])
        XCTAssertEqual(tracker.evaluate(exhausted, settings: .default).map(\.severity), [.exhausted])
        XCTAssertTrue(tracker.evaluate(exhausted, settings: .default).isEmpty)
        XCTAssertTrue(tracker.evaluate(low, settings: .default).isEmpty)
    }

    func testFiresAgainAfterResetCycleAdvances() {
        var tracker = QuotaAlertTracker()
        let firstCycle = [makeReading(id: "codex", name: "Codex", quotas: [
            QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 90, resetsAt: baseReset, startsAt: nil)
        ])]
        let nextCycle = [makeReading(id: "codex", name: "Codex", quotas: [
            QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 84, resetsAt: baseReset.addingTimeInterval(5 * 3600), startsAt: nil)
        ])]

        XCTAssertEqual(tracker.evaluate(firstCycle, settings: .default).count, 1)
        XCTAssertEqual(tracker.evaluate(nextCycle, settings: .default).count, 1)
    }

    func testIgnoresStaleErrorAndDisabledProvidersWithoutLosingDeduplicationState() {
        var tracker = QuotaAlertTracker()
        let connected = [makeReading(id: "zai", name: "Z.ai", quotas: [
            QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 85, resetsAt: baseReset, startsAt: nil)
        ])]
        let stale = [makeReading(id: "zai", name: "Z.ai", connection: "stale", stale: true, quotas: [
            QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 100, resetsAt: baseReset, startsAt: nil)
        ])]
        let errored = [makeReading(id: "zai", name: "Z.ai", connection: "error", quotas: [
            QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 100, resetsAt: baseReset, startsAt: nil)
        ])]

        XCTAssertEqual(tracker.evaluate(connected, settings: .default).count, 1)
        XCTAssertTrue(tracker.evaluate(stale, settings: .default).isEmpty)
        XCTAssertTrue(tracker.evaluate(errored, settings: .default).isEmpty)
        // Returning to connected in the same cycle still does not duplicate.
        XCTAssertTrue(tracker.evaluate(connected, settings: .default).isEmpty)
    }

    func testRespectsCategoryTogglesAndPersistsStateAcrossRestart() throws {
        var tracker = QuotaAlertTracker()
        let readings = [makeReading(id: "codex", name: "Codex", quotas: [
            QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 90, resetsAt: baseReset, startsAt: nil),
            QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 90, resetsAt: baseReset, startsAt: nil)
        ])]
        let weeklyOnly = QuotaAlertSettings(sessionEnabled: false, weeklyEnabled: true, sessionThresholdPercent: 20, weeklyThresholdPercent: 20)

        let alerts = tracker.evaluate(readings, settings: weeklyOnly)
        XCTAssertEqual(alerts.map(\.quotaID), ["weekly"])

        let encoded = try JSONEncoder().encode(tracker.state)
        let decoded = try JSONDecoder().decode(QuotaAlertState.self, from: encoded)
        var restored = QuotaAlertTracker(state: decoded)
        XCTAssertTrue(restored.evaluate(readings, settings: weeklyOnly).isEmpty)
    }

    func testHysteresisWhenResetsAtIsMissing() {
        var tracker = QuotaAlertTracker()
        let low = [makeReading(id: "grok", name: "Grok", quotas: [
            QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 85, resetsAt: nil, startsAt: nil)
        ])]
        let slightBounce = [makeReading(id: "grok", name: "Grok", quotas: [
            QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 78, resetsAt: nil, startsAt: nil)
        ])]
        let recovered = [makeReading(id: "grok", name: "Grok", quotas: [
            QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 50, resetsAt: nil, startsAt: nil)
        ])]

        XCTAssertEqual(tracker.evaluate(low, settings: .default).count, 1)
        // 22% remaining is still within threshold (20%) + hysteresis (5%), so no reset yet.
        XCTAssertTrue(tracker.evaluate(slightBounce, settings: .default).isEmpty)
        XCTAssertTrue(tracker.evaluate(low, settings: .default).isEmpty)
        // Full recovery clears the cycle, allowing a fresh alert next time.
        XCTAssertTrue(tracker.evaluate(recovered, settings: .default).isEmpty)
        XCTAssertEqual(tracker.evaluate(low, settings: .default).count, 1)
    }

    private func makeReading(
        id: String,
        name: String,
        connection: String = "connected",
        enabled: Bool = true,
        stale: Bool = false,
        quotas: [QuotaReading]
    ) -> ConnectionReading {
        ConnectionReading(
            id: id,
            name: name,
            connection: connection,
            enabled: enabled,
            installed: true,
            plan: nil,
            fetchedAt: Date(),
            stale: stale,
            quotas: quotas,
            bankedResets: nil,
            resetExpirations: [],
            failureKind: nil
        )
    }
}
