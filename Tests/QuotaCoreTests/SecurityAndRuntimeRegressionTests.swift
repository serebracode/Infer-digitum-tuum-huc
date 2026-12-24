import Foundation
import XCTest
@testable import QuotaCore

final class SecurityAndRuntimeRegressionTests: XCTestCase {
    func testSharedURLSessionIsStatelessWithoutCookiesCacheOrPersistentHeaders() {
        let first = URLSessionHTTPClient()
        let second = URLSessionHTTPClient()

        XCTAssertTrue(first.session === second.session)
        XCTAssertTrue(first.session === URLSessionHTTPClient.sharedSession)

        let config = first.session.configuration
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
        XCTAssertNil(config.httpAdditionalHeaders)
    }

    func testSystemProcessRunnerEnforcesTimeoutWithoutHanging() {
        let runner = SystemProcessRunner()
        let start = Date()

        XCTAssertThrowsError(
            try runner.run(executable: "/bin/sleep", arguments: ["5"], timeout: 0.15)
        ) { error in
            XCTAssertEqual(
                error as? ProcessRunnerError,
                .timedOut(executable: "/bin/sleep", timeout: 0.15)
            )
        }

        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 2.0)
    }

    func testMenuBarExpansionAndEmptyStateRemainConsistentAcrossTransitions() {
        let reading = ConnectionReading(
            id: "codex",
            name: "Codex",
            connection: "connected",
            enabled: true,
            installed: true,
            plan: nil,
            fetchedAt: Date(),
            stale: false,
            quotas: [
                QuotaReading(id: "session", label: "Session", category: .session, usedPercent: 100, resetsAt: nil, startsAt: nil),
                QuotaReading(id: "weekly", label: "Weekly", category: .weekly, usedPercent: 25, resetsAt: nil, startsAt: nil)
            ],
            bankedResets: nil,
            resetExpirations: [],
            failureKind: nil
        )
        let items = QuotaPresentation.buildItems(from: [reading], order: ["codex"], mode: .remaining)
        XCTAssertEqual(items.count, 1)

        // Compact mode closed -> empty visible strip; open on hover -> full strip; menu open -> stays expanded.
        XCTAssertTrue(MenuBarExpansionLogic.visibleItems(from: items, mode: .compactHover, isHoverExpanded: false).isEmpty)
        XCTAssertEqual(MenuBarExpansionLogic.visibleItems(from: items, mode: .compactHover, isHoverExpanded: true).map(\.id), ["codex"])
        XCTAssertFalse(MenuBarExpansionLogic.shouldScheduleCollapseOnMouseExit(mode: .compactHover, isHoverExpanded: true, isMenuOpen: true))
        XCTAssertTrue(MenuBarExpansionLogic.shouldCollapseAfterDelay(mode: .compactHover, isHoverExpanded: true, isMenuOpen: false, isPointerInside: false))

        // Real 0% remaining on session stays distinct from warning/stale.
        if case let .dual(session, weekly) = items[0].content {
            XCTAssertEqual(session.percent, 0)
            XCTAssertTrue(session.isExhausted)
            XCTAssertEqual(weekly.percent, 75)
            XCTAssertFalse(weekly.isExhausted)
        } else {
            XCTFail("Expected dual quota content")
        }
    }
}
