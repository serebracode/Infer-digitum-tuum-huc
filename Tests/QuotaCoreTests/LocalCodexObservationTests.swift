import Foundation
import XCTest
@testable import QuotaCore

final class LocalCodexObservationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_900_000)

    private func parse(_ text: String, chunk: Int = 17) throws -> LocalCodexObservation.Report {
        try parse(Data(text.utf8), chunk: chunk)
    }

    private func parse(_ data: Data, chunk: Int = 17) throws -> LocalCodexObservation.Report {
        var offset = 0
        return try LocalCodexObservation.read(now: now) { requested in
            guard offset < data.count else { return nil }
            let end = min(offset + min(requested, chunk), data.count)
            defer { offset = end }
            return data.subdata(in: offset..<end)
        }
    }

    private func row(_ time: Int, _ rateLimits: String?, total: String? = nil) -> String {
        let rate = rateLimits.map { ",\"rate_limits\":\($0)" } ?? ""
        let usage = total.map {
            ",\"info\":{\"total_token_usage\":{\"total_tokens\":\($0)},\"last_token_usage\":{\"total_tokens\":50}}"
        } ?? ""
        return "{\"timestamp\":\(time),\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\"\(rate)\(usage)}}"
    }

    private func window(_ used: String, minutes: String = "300", reset: String = "1798903600") -> String {
        "{\"window_minutes\":\(minutes),\"used_percent\":\(used),\"resets_at\":\(reset)}"
    }

    func testLatestPerBucketNoMixingOrCumulativeAddition() throws {
        let first = row(1_798_899_950, "{\"limit_id\":\"codex\",\"primary\":\(window("25")),\"secondary\":\(window("44",minutes:"10080"))}", total:"1000")
        let second = row(1_798_899_980, "{\"limit_id\":\"codex\",\"primary\":\(window("30"))}", total:"1200")
        let other = row(1_798_899_990, "{\"limit_id\":\"sensitive-bucket-personal\",\"primary\":\(window("70"))}", total:"1400")
        let unnamed = row(1_798_899_995, "{\"primary\":\(window("12"))}", total:"1600")
        let report = try parse([first,second,other,unnamed,first].joined(separator:"\n"))
        XCTAssertTrue(report.historical)
        XCTAssertEqual(report.accountBinding,"unverified")
        XCTAssertEqual(report.buckets.map(\.kind),["codex","other","unlabeled"])
        XCTAssertEqual(report.buckets.map(\.index),[1,2,3])
        XCTAssertEqual(report.buckets[0].windows.map(\.usedPercent),[30])
        XCTAssertEqual(report.buckets[0].windows.map(\.slot),["primary"])
        XCTAssertEqual(report.buckets[1].windows.map(\.remainingPercent),[30])
        XCTAssertEqual(report.buckets[2].windows.map(\.remainingPercent),[88])
        XCTAssertEqual(report.latestReportedCumulativeSessionTokens?.totalTokens,1600)
        let encoded = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(encoded.contains("sensitive-bucket-personal"))
        XCTAssertFalse(encoded.contains("limit_id"))
    }

    func testNoIdentityOrPromptOrFilePathEscapes() throws {
        let header = #"{ "type": "session_meta", "payload": {"creator_account_id":"example-account", "creator_user_id":"example-user", "cwd":"/private/example-path"} }"#
        let message = #"{ "type": "response_item", "payload": {"type":"message","message":"example-secret-prompt"} }"#
        let event = row(1_798_899_999, "{\"limit_id\":\"private-id\",\"plan_type\":\"private-plan\",\"primary\":\(window("11"))}")
        let report = try parse([header,message,event].joined(separator:"\r\n")+"\r\n")
        let encoded = String(decoding:try JSONEncoder().encode(report),as:UTF8.self)
        for secret in ["example-account","example-user","example-path","example-secret-prompt","private-id","private-plan"] {
            XCTAssertFalse(encoded.contains(secret))
        }
        XCTAssertEqual(report.buckets[0].windows[0].remainingPercent,89)
        XCTAssertEqual(report.buckets[0].windows[0].freshness,.recentHistorical)
    }

    func testHistoricalFreshnessAndNoResetInference() throws {
        let old = row(1_798_899_699, "{\"limit_id\":\"old\",\"primary\":\(window("99"))}")
        let reset = row(1_798_899_990, "{\"limit_id\":\"passed\",\"primary\":\(window("99",reset:"1798900000"))}")
        let unknown = row(1_798_899_999, "{\"limit_id\":\"unknown\",\"primary\":\(window("50",reset:"null"))}")
        let future = row(1_798_900_001, "{\"limit_id\":\"future\",\"primary\":\(window("10"))}")
        let recent = row(1_798_899_700, "{\"limit_id\":\"recent\",\"primary\":\(window("0"))}")
        let report = try parse([old,reset,unknown,future,recent].joined(separator:"\n"))
        XCTAssertEqual(report.buckets.map { $0.windows[0].freshness },
                       [.stale,.resetPassed,.resetUnknown,.futureObservation,.recentHistorical])
        // Only a value actually reported as 0 used becomes 100 remaining.
        XCTAssertEqual(report.buckets.map { $0.windows[0].remainingPercent },[1,1,50,90,100])
    }

    func testInvalidOrMissingFieldsRemainUnavailable() throws {
        let prior = row(1_798_899_990, "{\"limit_id\":\"codex\",\"primary\":\(window("20")),\"secondary\":\(window("30",minutes:"10080"))}", total:"1750")
        let latest = row(1_798_899_999, "{\"limit_id\":\"codex\",\"primary\":\(window("true")),\"secondary\":\(window("101"))}",total:"false")
        let report = try parse(prior+"\n"+latest)
        XCTAssertNil(report.latestReportedCumulativeSessionTokens)
        XCTAssertEqual(report.buckets[0].windows.map(\.freshness),[.unavailable,.unavailable])
        XCTAssertTrue(report.buckets[0].windows.allSatisfy{ $0.usedPercent == nil && $0.remainingPercent == nil })
        let malformedDuration = try parse(row(1_798_899_999,"{\"primary\":\(window("20",minutes:"2.5"))}"))
        XCTAssertNil(malformedDuration.buckets[0].windows[0].windowMinutes)
        XCTAssertEqual(malformedDuration.buckets[0].windows[0].freshness,.unavailable)
        let empty = try parse(prior+"\n"+row(1_798_899_999,#"{"limit_id":"codex"}"#))
        XCTAssertTrue(empty.buckets[0].windows.isEmpty)
    }

    func testLaterTokenOnlyEventDoesNotEraseQuotaObservation() throws {
        let report = try parse(row(1_798_899_900,"{\"primary\":\(window("50"))}",total:"20") + "\n" +
                               row(1_798_899_999,nil,total:"100"))
        XCTAssertEqual(report.buckets[0].windows[0].remainingPercent,50)
        XCTAssertEqual(report.latestReportedCumulativeSessionTokens?.totalTokens,100)
        XCTAssertEqual(report.buckets[0].observedAt,Date(timeIntervalSince1970:1_798_899_900))
    }

    func testISO8601AndOrderingByTimestampRatherThanLineOrder() throws {
        let date = ISO8601DateFormatter().string(from: now.addingTimeInterval(-5))
        let first = row(1_798_899_999,"{\"primary\":\(window("25"))}")
        let second = row(1_798_899_995,"{\"primary\":\(window("30"))}").replacingOccurrences(of:"1798899995",with:"\"\(date)\"")
        let report = try parse(first+"\n"+second)
        XCTAssertEqual(report.buckets[0].windows[0].usedPercent,25)
        let fractional = date.replacingOccurrences(of:"Z",with:".500Z")
        let newer = second.replacingOccurrences(of:date,with:fractional)
        let pair = try parse(second+"\n"+newer)
        XCTAssertEqual(pair.buckets[0].observedAt.timeIntervalSince1970,1_798_899_995.5,accuracy:0.0001)
    }

    func testNoInputAndFailClosedOnMalformedOrMultipleHeaders() throws {
        XCTAssertTrue(try parse(" \r\n").buckets.isEmpty)
        let header = #"{ "type": "session_meta", "payload": {} }"#
        XCTAssertThrowsError(try parse(header+"\n"+header))
        XCTAssertThrowsError(try parse(header+"\n{"))
        XCTAssertThrowsError(try parse(row(1_798_899_999,"true")))
        XCTAssertThrowsError(try parse(row(1_798_899_999,#"{"limit_id":false}"#)))
        XCTAssertThrowsError(try parse(row(1_798_899_999,#"{}"#).replacingOccurrences(of:"1798899999",with:"true")))
    }

    func testBoundsRejectWholeReportNotPartialResult() throws {
        let largeLine = Data(repeating:0x20,count:LocalCodexObservation.maximumLineBytes+1)
        XCTAssertThrowsError(try parse(largeLine,chunk:32*1024))
        let buckets = (0...LocalCodexObservation.maximumBuckets).map { i in
            row(1_798_899_999,"{\"limit_id\":\"bucket-\(i)\"}")
        }.joined(separator:"\n")
        XCTAssertThrowsError(try parse(buckets))
        let largeInput = Data(repeating:0x20,count:LocalCodexObservation.maximumInputBytes+1)
        // Inject a single over-limit chunk to exercise aggregate ceiling without
        // allocating or parsing real transcripts.
        XCTAssertThrowsError(try LocalCodexObservation.read(now:now) { _ in largeInput })
        let tooManyLines = Data(repeating:0x0A,count:LocalCodexObservation.maximumLines+1)
        XCTAssertThrowsError(try parse(tooManyLines,chunk:32*1024))
    }
}
