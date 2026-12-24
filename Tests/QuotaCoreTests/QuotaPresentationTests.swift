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
        XCTAssertEqual(remaining[0].content, .single(QuotaMetricValue(prefix: "W", periodLabel: "Неделя", percent: 30, isExhausted: false)))
        XCTAssertEqual(
            remaining[1].content,
            .dual(
                session: QuotaMetricValue(prefix: "S", periodLabel: "5 ч", percent: 100, isExhausted: false),
                weekly: QuotaMetricValue(prefix: "W", periodLabel: "Неделя", percent: 45, isExhausted: false)
            )
        )
        XCTAssertEqual(remaining[2].content, .single(QuotaMetricValue(prefix: nil, periodLabel: "Credits", percent: 75, isExhausted: false)))
        if case let .single(metric) = remaining[0].content {
            XCTAssertEqual(metric.compactText, "30%")
        } else {
            XCTFail("Expected single metric")
        }

        let used = QuotaPresentation.makeItem(from: dualReading, mode: .used)
        XCTAssertEqual(
            used.content,
            .dual(
                session: QuotaMetricValue(prefix: "S", periodLabel: "5 ч", percent: 0, isExhausted: false),
                weekly: QuotaMetricValue(prefix: "W", periodLabel: "Неделя", percent: 55, isExhausted: false)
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
        XCTAssertEqual(zeroItem.content, .single(QuotaMetricValue(prefix: "S", periodLabel: "5 ч", percent: 0, isExhausted: true)))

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
        XCTAssertEqual(compact.totalWidth, 27.0)
        XCTAssertEqual(compact.compactMarkX, 6.0)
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
        // codex: "100%" (4*6=24) vs "45%" (3*6=18) -> metricWidth 24, blockWidth 15+4+24 = 43
        XCTAssertEqual(strip.blocks[0].x, 6.0)
        XCTAssertEqual(strip.blocks[0].metricWidth, 24.0)
        XCTAssertEqual(strip.blocks[0].width, 43.0)
        // grok: "30%" (3*8=24) -> x = 6 + 43 + 10 = 59, blockWidth 15+4+24 = 43
        XCTAssertEqual(strip.blocks[1].x, 59.0)
        XCTAssertEqual(strip.blocks[1].width, 43.0)
        // zai warning: metricWidth 13 -> x = 59 + 43 + 10 = 112, blockWidth 15+4+13 = 32
        XCTAssertEqual(strip.blocks[2].x, 112.0)
        XCTAssertEqual(strip.blocks[2].width, 32.0)
        // claude loading: metricWidth 10 -> x = 112 + 32 + 10 = 154, blockWidth 15+4+10 = 29
        XCTAssertEqual(strip.blocks[3].x, 154.0)
        XCTAssertEqual(strip.blocks[3].width, 29.0)
        // totalWidth = 154 + 29 + 6 = 189
        XCTAssertEqual(strip.totalWidth, 189.0)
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
