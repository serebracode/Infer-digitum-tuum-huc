import CoreFoundation
import Foundation

/// A one-shot, historical diagnostic, deliberately unrelated to ProviderSnapshot,
/// UsageStore or account/auth state. No process, directory, credential or network
/// access. The caller supplies one finite rollout stream; account attribution
/// cannot be established from its contents.
public enum LocalCodexObservation {
    static let maximumInputBytes = 16 * 1024 * 1024
    static let maximumLineBytes = 1024 * 1024
    static let maximumLines = 100_000
    static let maximumBuckets = 16
    static let recentAge: TimeInterval = 300

    public enum Failure: Error {
        case inputLimit
        case malformedRecord
        case multipleSessionHeaders
        case bucketLimit
    }

    public struct Report: Encodable, Sendable {
        public let source = "codexLocalJSONL"
        public let historical = true
        public let accountBinding = "unverified"
        public let buckets: [Bucket]
        public let latestReportedCumulativeSessionTokens: TokenObservation?
    }

    public struct Bucket: Encodable, Sendable {
        // Stream-local ordinal, not an actual bucket/account identifier.
        public let index: Int
        public let kind: String
        public let observedAt: Date
        public let windows: [Window]
    }

    public struct Window: Encodable, Sendable {
        public let slot: String
        public let windowMinutes: Int?
        public let usedPercent: Double?
        public let remainingPercent: Double?
        public let resetsAt: Date?
        public let freshness: Freshness
    }

    public enum Freshness: String, Encodable, Sendable {
        case recentHistorical
        case stale
        case futureObservation
        case resetPassed
        case resetUnknown
        case unavailable
    }

    public struct TokenObservation: Encodable, Sendable {
        public let observedAt: Date
        public let totalTokens: Int64
    }

    /// The file handle is already open (normally stdin); this function opens
    /// no files itself. All resource bounds apply before a report is emitted.
    public static func read(from handle: FileHandle, now: Date = Date()) throws -> Report {
        try read(now: now) { try handle.read(upToCount: $0) }
    }

    /// Injectable chunk source for bounded parser tests. No raw record is logged
    /// or retained in the report, including unrecognized nested fields.
    static func read(now: Date, next: (Int) throws -> Data?) throws -> Report {
        var parser = Parser(now: now)
        var buffer = Data()
        var bytes = 0
        var lines = 0

        func finishLine() throws {
            lines += 1
            guard lines <= maximumLines else { throw Failure.inputLimit }
            try parser.consume(buffer)
            buffer.removeAll(keepingCapacity: true)
        }

        while let chunk = try next(32 * 1024), !chunk.isEmpty {
            guard chunk.count <= maximumInputBytes - bytes else { throw Failure.inputLimit }
            bytes += chunk.count
            var start = chunk.startIndex
            while start < chunk.endIndex {
                let newline = chunk[start...].firstIndex(of: 0x0A)
                let end = newline ?? chunk.endIndex
                let size = end - start
                guard size <= maximumLineBytes - buffer.count else { throw Failure.inputLimit }
                buffer.append(contentsOf: chunk[start..<end])
                guard let newline else { break }
                try finishLine()
                start = newline + 1
            }
        }
        if !buffer.isEmpty {
            try finishLine()
        }
        return parser.report()
    }

    private enum BucketKey: Hashable {
        case unnamed
        case named(String)

        var kind: String {
            switch self {
            case .unnamed: "unlabeled"
            case .named("codex"): "codex"
            case .named: "other"
            }
        }
    }

    private struct Parser {
        let now: Date
        private var headers = 0
        private var indices: [BucketKey: Int] = [:]
        private var buckets: [Bucket] = []
        private var tokens: TokenObservation?
        private var tokenEventAt: Date?
        private let plain = ISO8601DateFormatter()
        private let fractional: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()

        init(now: Date) {
            self.now = now
        }

        mutating func consume(_ data: Data) throws {
            // Accept empty lines and CRLF, including a final complete line
            // without a newline. A malformed record causes a generic failure;
            // it must not silently resurrect an earlier percentage.
            if data.allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }) {
                return
            }
            guard let raw = try? JSONSerialization.jsonObject(with: data),
                  let record = raw as? [String: Any],
                  let kind = record["type"] as? String else {
                throw Failure.malformedRecord
            }
            if kind == "session_meta" {
                headers += 1
                guard headers == 1 else { throw Failure.multipleSessionHeaders }
                return
            }
            guard kind == "event_msg",
                  let payload = record["payload"] as? [String: Any],
                  payload["type"] as? String == "token_count" else { return }
            guard let observed = date(record["timestamp"]) else {
                throw Failure.malformedRecord
            }

            // total_token_usage is already cumulative. A newer event replaces
            // this optional observation, even if its usage fields are absent.
            // Neither token deltas nor account quotas are derived from it.
            if tokenEventAt.map({ observed >= $0 }) ?? true {
                tokenEventAt = observed
                let info = payload["info"] as? [String: Any]
                let total = info?["total_token_usage"] as? [String: Any]
                tokens = Self.wholeNumber(total?["total_tokens"], maximum: 9_007_199_254_740_991)
                    .map { TokenObservation(observedAt: observed, totalTokens: $0) }
            }

            // A token-only event is not a newer quota observation. Only a
            // concrete rate_limits object replaces a bucket. An incomplete
            // object replaces the previous windows, never merges with them.
            guard let limits = payload["rate_limits"], !(limits is NSNull) else { return }
            guard let rates = limits as? [String: Any] else { throw Failure.malformedRecord }
            let key: BucketKey
            if let rawID = rates["limit_id"], !(rawID is NSNull) {
                guard let id = rawID as? String, !id.isEmpty, id.utf8.count <= 240,
                      id.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 }) else {
                    throw Failure.malformedRecord
                }
                key = .named(id)
            } else {
                // Missing bucket ID must not absorb an explicit "codex" bucket.
                key = .unnamed
            }
            let index: Int
            if let existing = indices[key] {
                index = existing
                guard observed >= buckets[index].observedAt else { return }
            } else {
                guard buckets.count < maximumBuckets else { throw Failure.bucketLimit }
                index = buckets.count
                indices[key] = index
            }
            let windows = ["primary", "secondary"].compactMap { slot -> Window? in
                guard let raw = rates[slot], !(raw is NSNull) else { return nil }
                let object = raw as? [String: Any] ?? [:]
                let minutes = Self.wholeNumber(object["window_minutes"], maximum: 52_560_000)
                    .flatMap { $0 > 0 ? Int($0) : nil }
                let used = Self.number(object["used_percent"], maximum: 100)
                let reset = date(object["resets_at"])
                let freshness: Freshness
                if used == nil || minutes == nil { freshness = .unavailable }
                else if observed > now { freshness = .futureObservation }
                else if let reset, reset <= now { freshness = .resetPassed }
                else if reset == nil { freshness = .resetUnknown }
                else if now.timeIntervalSince(observed) > LocalCodexObservation.recentAge { freshness = .stale }
                else { freshness = .recentHistorical }
                return Window(slot: slot, windowMinutes: minutes, usedPercent: used,
                              remainingPercent: used.map { 100 - $0 }, resetsAt: reset,
                              freshness: freshness)
            }
            let snapshot = Bucket(index: index + 1, kind: key.kind, observedAt: observed, windows: windows)
            if index == buckets.count { buckets.append(snapshot) }
            else { buckets[index] = snapshot }
        }

        func report() -> Report {
            Report(buckets: buckets, latestReportedCumulativeSessionTokens: tokens)
        }

        private func date(_ value: Any?) -> Date? {
            let unix: Double?
            if let value = value as? String {
                guard value.utf8.count <= 64,
                      let parsed = fractional.date(from: value) ?? plain.date(from: value) else { return nil }
                unix = parsed.timeIntervalSince1970
            } else {
                unix = Self.number(value, maximum: 253_402_300_799)
            }
            guard let unix, unix >= 1, unix <= 253_402_300_799 else { return nil }
            return Date(timeIntervalSince1970: unix)
        }

        private static func number(_ value: Any?, maximum: Double) -> Double? {
            // NSNumber bridges JSON bools as well as numbers, so reject bools
            // explicitly. No permissive string-to-number or clamping.
            guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
            let number = value.doubleValue
            return number.isFinite && number >= 0 && number <= maximum ? number : nil
        }

        private static func wholeNumber(_ value: Any?, maximum: Double) -> Int64? {
            number(value, maximum: maximum).flatMap { Int64(exactly: $0) }
        }
    }
}
