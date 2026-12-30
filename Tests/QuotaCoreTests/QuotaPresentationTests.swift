import Foundation
import XCTest
@testable import QuotaCore

final class QuotaPresentationTests: XCTestCase {
    func testBuildsDualSingleAndFallbackItemsInRemainingAndUsedModes() {
        let dualReading = makeReading(
            id: "codex",
            name: "Codex",
            quotas: [
                QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 0, resetsAt: nil, startsAt: nil),
                QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 55, resetsAt: nil, startsAt: nil)
            ]
        )
        let singleWeekly = makeReading(
            id: "grok",
            name: "Grok",
            quotas: [
                QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 70, resetsAt: nil, startsAt: nil)
            ]
        )
        let singleFallback = makeReading(
            id: "copilot",
            name: "GitHub Copilot",
            quotas: [
                QuotaReading(id: "credits", label: "Credits", category: nil, usedPercent: 25, resetsAt: nil, startsAt: nil)
            ]
        )

        let remaining = QuotaPresentation.buildItems(
            from: [dualReading, singleWeekly, singleFallback],
            order: ["grok", "codex", "copilot"],
            mode: .remaining
        )
        XCTAssertEqual(remaining.map(\.id), ["grok", "codex", "copilot"])
        XCTAssertEqual(remaining[0].content, .single(QuotaMetricValue(prefix: "W", periodLabel: "Weekly", percent: 30, isExhausted: false)))
        XCTAssertEqual(
            remaining[1].content,
            .dual(
                session: QuotaMetricValue(prefix: "S", periodLabel: "5h", percent: 100, isExhausted: false),
                weekly: QuotaMetricValue(prefix: "W", periodLabel: "Weekly", percent: 45, isExhausted: false)
            )
        )
        XCTAssertEqual(remaining[2].content, .single(QuotaMetricValue(prefix: nil, periodLabel: "Credits", percent: 75, isExhausted: false)))
        if case let .single(metric) = remaining[0].content {
            XCTAssertEqual(metric.compactText, "30%")
            XCTAssertEqual(metric.formattedValue(showPercentSign: true), "30%")
            XCTAssertEqual(metric.formattedValue(showPercentSign: false), "30")
        } else {
            XCTFail("Expected single metric")
        }

        let used = QuotaPresentation.makeItem(from: dualReading, mode: .used)
        XCTAssertEqual(
            used.content,
            .dual(
                session: QuotaMetricValue(prefix: "S", periodLabel: "5h", percent: 0, isExhausted: false),
                weekly: QuotaMetricValue(prefix: "W", periodLabel: "Weekly", percent: 55, isExhausted: false)
            )
        )
    }

    func testDistinguishesRealZeroFromErrorsStaleAndAuthFailures() {
        let realZero = makeReading(
            id: "claude",
            name: "Claude Code",
            quotas: [
                QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 100, resetsAt: nil, startsAt: nil)
            ]
        )
        let staleRow = makeReading(
            id: "codex",
            name: "Codex",
            connection: "stale",
            stale: true,
            quotas: [
                QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 10, resetsAt: nil, startsAt: nil)
            ]
        )
        let authRow = makeReading(id: "zai", name: "Z.ai", connection: "signInRequired", quotas: [])
        let errorRow = makeReading(id: "antigravity", name: "Antigravity", connection: "error", quotas: [])

        let zeroItem = QuotaPresentation.makeItem(from: realZero, mode: .remaining)
        XCTAssertEqual(zeroItem.content, .single(QuotaMetricValue(prefix: "S", periodLabel: "5h", percent: 0, isExhausted: true)))

        for failing in [staleRow, authRow, errorRow] {
            if case .warning = QuotaPresentation.makeItem(from: failing, mode: .remaining).content {
                // Expected warning state rather than 0%.
            } else {
                XCTFail("Expected warning state for \(failing.id)")
            }
        }
    }

    func testFiltersMenuBarSubsetAndFindsLatestSuccessfulFetch() {
        let older = Date(timeIntervalSince1970: 1_760_000_000)
        let newer = Date(timeIntervalSince1970: 1_760_000_600)
        let readings = [
            makeReading(id: "codex", name: "Codex", fetchedAt: older, quotas: [
                QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 10, resetsAt: nil, startsAt: nil)
            ]),
            makeReading(id: "claude", name: "Claude Code", fetchedAt: newer, quotas: [
                QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 20, resetsAt: nil, startsAt: nil)
            ]),
            makeReading(id: "zai", name: "Z.ai", installed: false, fetchedAt: newer.addingTimeInterval(300), quotas: [])
        ]

        let menuBarOnly = QuotaPresentation.buildItems(
            from: readings,
            order: ["claude", "codex", "zai"],
            mode: .remaining,
            onlyIDs: ["codex"]
        )
        XCTAssertEqual(menuBarOnly.map(\.id), ["codex"])

        let emptyMenuBar = QuotaPresentation.buildItems(
            from: readings,
            order: ["claude", "codex"],
            mode: .remaining,
            onlyIDs: []
        )
        XCTAssertTrue(emptyMenuBar.isEmpty)
        XCTAssertEqual(QuotaPresentation.latestSuccessfulFetch(in: readings), newer)
    }

    func testMenuBarExpansionLogicCoversAlwaysExpandedAndCompactHoverModes() {
        let items = QuotaPresentation.buildItems(
            from: [
                makeReading(id: "codex", name: "Codex", quotas: [
                    QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 20, resetsAt: nil, startsAt: nil),
                    QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 40, resetsAt: nil, startsAt: nil)
                ])
            ],
            order: ["codex"],
            mode: .remaining
        )

        XCTAssertEqual(
            MenuBarExpansionLogic.visibleItems(from: items, mode: .alwaysExpanded, isHoverExpanded: false).map(\.id),
            ["codex"]
        )
        XCTAssertTrue(
            MenuBarExpansionLogic.visibleItems(from: items, mode: .compactHover, isHoverExpanded: false).isEmpty
        )
        XCTAssertEqual(
            MenuBarExpansionLogic.visibleItems(from: items, mode: .compactHover, isHoverExpanded: true).map(\.id),
            ["codex"]
        )
        XCTAssertTrue(
            MenuBarExpansionLogic.visibleItems(from: [], mode: .compactHover, isHoverExpanded: true).isEmpty
        )
    }

    func testExpandsAntigravityBuiltInClaudePoolIntoSeparateOrderableEntry() {
        let antigravity = makeReading(
            id: "antigravity",
            name: "Antigravity",
            quotas: [
                QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 4, resetsAt: nil, startsAt: nil),
                QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 13, resetsAt: nil, startsAt: nil),
                QuotaReading(id: "claudePool", label: "Claude", category: .session, usedPercent: 0, resetsAt: nil, startsAt: nil),
                QuotaReading(id: "claudePoolWeekly", label: "Claude Weekly", category: .weekly, usedPercent: 20, resetsAt: nil, startsAt: nil)
            ]
        )

        let expanded = QuotaPresentation.expandedReadings(from: [antigravity])
        XCTAssertEqual(expanded.map(\.id), ["antigravity", QuotaPresentation.antigravityClaudeID])
        XCTAssertEqual(expanded.map(\.name), ["Antigravity", "Claude Antigravity"])
        let primaryName = QuotaPresentation.splitDisplayName(id: "antigravity", name: expanded[0].name)
        XCTAssertEqual(primaryName.primary, "Antigravity")
        XCTAssertNil(primaryName.parent)
        let claudeName = QuotaPresentation.splitDisplayName(id: QuotaPresentation.antigravityClaudeID, name: expanded[1].name)
        XCTAssertEqual(claudeName.primary, "Claude")
        XCTAssertEqual(claudeName.parent, "Antigravity")
        XCTAssertEqual(QuotaPresentation.splitDisplayName(id: "claude", name: "Claude Code").primary, "Claude Code")

        let items = QuotaPresentation.buildItems(
            from: expanded,
            order: [QuotaPresentation.antigravityClaudeID, "antigravity"],
            mode: .remaining
        )
        XCTAssertEqual(items.map(\.id), [QuotaPresentation.antigravityClaudeID, "antigravity"])
        XCTAssertEqual(items[0].iconID, "claude")
        XCTAssertEqual(
            items[0].content,
            .dual(
                session: QuotaMetricValue(prefix: "S", periodLabel: "5h", percent: 100, isExhausted: false),
                weekly: QuotaMetricValue(prefix: "W", periodLabel: "Weekly", percent: 80, isExhausted: false)
            )
        )
        XCTAssertEqual(items[1].iconID, "antigravity")
        XCTAssertEqual(
            items[1].content,
            .dual(
                session: QuotaMetricValue(prefix: "S", periodLabel: "5h", percent: 96, isExhausted: false),
                weekly: QuotaMetricValue(prefix: "W", periodLabel: "Weekly", percent: 87, isExhausted: false)
            )
        )
    }

    func testMenuBarHoverStateTransitionsPreventCollapseWhileMenuOpenOrPointerInside() {
        XCTAssertTrue(MenuBarExpansionLogic.shouldExpandOnMouseEnter(mode: .compactHover, hasItems: true, isHoverExpanded: false))
        XCTAssertFalse(MenuBarExpansionLogic.shouldExpandOnMouseEnter(mode: .compactHover, hasItems: false, isHoverExpanded: false))
        XCTAssertFalse(MenuBarExpansionLogic.shouldExpandOnMouseEnter(mode: .alwaysExpanded, hasItems: true, isHoverExpanded: false))
        XCTAssertFalse(MenuBarExpansionLogic.shouldExpandOnMouseEnter(mode: .compactHover, hasItems: true, isHoverExpanded: true))

        XCTAssertTrue(MenuBarExpansionLogic.shouldScheduleCollapseOnMouseExit(mode: .compactHover, isHoverExpanded: true, isMenuOpen: false))
        XCTAssertFalse(MenuBarExpansionLogic.shouldScheduleCollapseOnMouseExit(mode: .compactHover, isHoverExpanded: true, isMenuOpen: true))
        XCTAssertFalse(MenuBarExpansionLogic.shouldScheduleCollapseOnMouseExit(mode: .alwaysExpanded, isHoverExpanded: true, isMenuOpen: false))

        XCTAssertTrue(MenuBarExpansionLogic.shouldCollapseAfterDelay(mode: .compactHover, isHoverExpanded: true, isMenuOpen: false, isPointerInside: false))
        XCTAssertFalse(MenuBarExpansionLogic.shouldCollapseAfterDelay(mode: .compactHover, isHoverExpanded: true, isMenuOpen: false, isPointerInside: true))
        XCTAssertFalse(MenuBarExpansionLogic.shouldCollapseAfterDelay(mode: .compactHover, isHoverExpanded: true, isMenuOpen: true, isPointerInside: false))
    }

    func testMenuBarStripLayoutComputesCompactDualSingleWarningAndLoadingWidths() {
        let compact = MenuBarStripLayout.compute(
            items: [],
            measureDual: { Double($0.count) * 6.0 },
            measureSingle: { Double($0.count) * 8.0 },
            measureLoading: { 10.0 }
        )
        XCTAssertTrue(compact.showsCompactMarkOnly)
        XCTAssertEqual(compact.totalWidth, 24.0)
        XCTAssertEqual(compact.compactMarkX, 4.5, accuracy: 0.001)
        XCTAssertTrue(compact.blocks.isEmpty)

        let items = QuotaPresentation.buildItems(
            from: [
                makeReading(id: "codex", name: "Codex", quotas: [
                    QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 0, resetsAt: nil, startsAt: nil),
                    QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 55, resetsAt: nil, startsAt: nil)
                ]),
                makeReading(id: "grok", name: "Grok", quotas: [
                    QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 70, resetsAt: nil, startsAt: nil)
                ]),
                makeReading(id: "zai", name: "Z.ai", connection: "error", quotas: []),
                makeReading(id: "claude", name: "Claude Code", connection: "refreshing", quotas: [])
            ],
            order: ["codex", "grok", "zai", "claude"],
            mode: .remaining
        )

        let strip = MenuBarStripLayout.compute(
            items: items,
            measureDual: { Double($0.count) * 6.0 },
            measureSingle: { Double($0.count) * 8.0 },
            measureLoading: { 10.0 }
        )

        XCTAssertFalse(strip.showsCompactMarkOnly)
        XCTAssertEqual(strip.blocks.count, 4)
        // codex: "100%" (4*6=24) vs "45%" (3*6=18) -> metricWidth 24, blockWidth 21+4+24 = 49
        XCTAssertEqual(strip.blocks[0].x, 6.0)
        XCTAssertEqual(strip.blocks[0].metricWidth, 24.0)
        XCTAssertEqual(strip.blocks[0].width, 49.0)
        // grok: "30%" (3*8=24) -> x = 6 + 49 + 10 = 65, blockWidth 21+4+24 = 49
        XCTAssertEqual(strip.blocks[1].x, 65.0)
        XCTAssertEqual(strip.blocks[1].width, 49.0)
        // zai warning: metricWidth 14 -> x = 65 + 49 + 10 = 124, blockWidth 21+4+14 = 39
        XCTAssertEqual(strip.blocks[2].x, 124.0)
        XCTAssertEqual(strip.blocks[2].width, 39.0)
        // claude loading: metricWidth 10 -> x = 124 + 39 + 10 = 173, blockWidth 21+4+10 = 35
        XCTAssertEqual(strip.blocks[3].x, 173.0)
        XCTAssertEqual(strip.blocks[3].width, 35.0)
        // totalWidth = 173 + 35 + 6 = 214
        XCTAssertEqual(strip.totalWidth, 214.0)

        let noPercentStrip = MenuBarStripLayout.compute(
            items: [items[0]],
            showPercentSign: false,
            measureDual: { Double($0.count) * 6.0 },
            measureSingle: { Double($0.count) * 8.0 },
            measureLoading: { 10.0 }
        )
        // codex without "%": "100" (3*6=18) vs "45" (2*6=12) -> metricWidth 18
        XCTAssertEqual(noPercentStrip.blocks[0].metricWidth, 18.0)
    }

    func testFormatsResetCountdownInDaysHoursAndMinutes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let past = QuotaMetricValue(prefix: "S", percent: 50, isExhausted: false, resetsAt: now.addingTimeInterval(-10))
        XCTAssertNil(past.formattedResetCountdown(now: now, isRussian: false))

        let underMinute = QuotaMetricValue(prefix: "S", percent: 50, isExhausted: false, resetsAt: now.addingTimeInterval(30))
        XCTAssertEqual(underMinute.formattedResetCountdown(now: now, isRussian: false), "<1m")
        XCTAssertEqual(underMinute.formattedResetCountdown(now: now, isRussian: true), "<1м")

        let minutesOnly = QuotaMetricValue(prefix: "S", percent: 50, isExhausted: false, resetsAt: now.addingTimeInterval(42 * 60))
        XCTAssertEqual(minutesOnly.formattedResetCountdown(now: now, isRussian: false), "42m")
        XCTAssertEqual(minutesOnly.formattedResetCountdown(now: now, isRussian: true), "42м")

        let hoursAndMinutes = QuotaMetricValue(
            prefix: "S",
            percent: 50,
            isExhausted: false,
            resetsAt: now.addingTimeInterval((3 * 3600) + (25 * 60))
        )
        XCTAssertEqual(hoursAndMinutes.formattedResetCountdown(now: now, isRussian: false), "3h 25m")
        XCTAssertEqual(hoursAndMinutes.formattedResetCountdown(now: now, isRussian: true), "3ч 25м")

        let daysAndHours = QuotaMetricValue(
            prefix: "W",
            percent: 20,
            isExhausted: false,
            resetsAt: now.addingTimeInterval((2 * 86_400) + (5 * 3600))
        )
        XCTAssertEqual(daysAndHours.formattedResetCountdown(now: now, isRussian: false), "2d 5h")
        XCTAssertEqual(daysAndHours.formattedResetCountdown(now: now, isRussian: true), "2д 5ч")
    }

    private func makeReading(
        id: String,
        name: String,
        connection: String = "connected",
        enabled: Bool = true,
        installed: Bool? = true,
        fetchedAt: Date? = Date(),
        stale: Bool = false,
        quotas: [QuotaReading]
    ) -> ConnectionReading {
        ConnectionReading(
            id: id,
            name: name,
            connection: connection,
            enabled: enabled,
            installed: installed,
            plan: nil,
            fetchedAt: fetchedAt,
            stale: stale,
            quotas: quotas,
            bankedResets: nil,
            resetExpirations: [],
            failureKind: nil
        )
    }
}
