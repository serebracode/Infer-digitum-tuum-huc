import Foundation

/// High-level cadence category for recurring quota windows used by alerts and UI.
public enum QuotaWindowCategory: String, Codable, Equatable, Hashable, Sendable {
    /// Short rolling windows (e.g. 5-hour session limits and short model pools).
    case session
    /// Weekly rolling limits (including per-model weekly pools).
    case weekly
}

public enum QuotaAlertSeverity: String, Codable, Equatable, Comparable, Sendable {
    case low
    case exhausted

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs == .low && rhs == .exhausted
    }
}

public struct QuotaAlertSettings: Codable, Equatable, Sendable {
    public var sessionEnabled: Bool
    public var weeklyEnabled: Bool
    /// Remaining percentage at or below which a `.low` alert fires (clamped to 1...50).
    public var sessionThresholdPercent: Double
    /// Remaining percentage at or below which a `.low` alert fires (clamped to 1...50).
    public var weeklyThresholdPercent: Double

    public static let `default` = QuotaAlertSettings(
        sessionEnabled: true,
        weeklyEnabled: true,
        sessionThresholdPercent: 20,
        weeklyThresholdPercent: 20
    )

    public init(
        sessionEnabled: Bool = true,
        weeklyEnabled: Bool = true,
        sessionThresholdPercent: Double = 20,
        weeklyThresholdPercent: Double = 20
    ) {
        self.sessionEnabled = sessionEnabled
        self.weeklyEnabled = weeklyEnabled
        self.sessionThresholdPercent = Self.clampThreshold(sessionThresholdPercent)
        self.weeklyThresholdPercent = Self.clampThreshold(weeklyThresholdPercent)
    }

    public var isAnyEnabled: Bool {
        sessionEnabled || weeklyEnabled
    }

    public func isEnabled(for category: QuotaWindowCategory) -> Bool {
        switch category {
        case .session: sessionEnabled
        case .weekly: weeklyEnabled
        }
    }

    public func thresholdPercent(for category: QuotaWindowCategory) -> Double {
        switch category {
        case .session: Self.clampThreshold(sessionThresholdPercent)
        case .weekly: Self.clampThreshold(weeklyThresholdPercent)
        }
    }

    private static func clampThreshold(_ value: Double) -> Double {
        guard value.isFinite else { return 20 }
        return min(max(value, 1), 50)
    }
}

public struct QuotaAlert: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let providerID: String
    public let providerName: String
    public let quotaID: String
    public let quotaLabel: String
    public let category: QuotaWindowCategory
    public let severity: QuotaAlertSeverity
    public let remainingPercent: Double
    public let resetsAt: Date?

    public init(
        id: String,
        providerID: String,
        providerName: String,
        quotaID: String,
        quotaLabel: String,
        category: QuotaWindowCategory,
        severity: QuotaAlertSeverity,
        remainingPercent: Double,
        resetsAt: Date?
    ) {
        self.id = id
        self.providerID = providerID
        self.providerName = providerName
        self.quotaID = quotaID
        self.quotaLabel = quotaLabel
        self.category = category
        self.severity = severity
        self.remainingPercent = remainingPercent
        self.resetsAt = resetsAt
    }
}

/// Persistable deduplication history so restarts do not re-fire alerts for the same reset cycle.
public struct QuotaAlertState: Codable, Equatable, Sendable {
    public struct Record: Codable, Equatable, Sendable {
        public let severity: QuotaAlertSeverity
        public let resetsAt: Date?

        public init(severity: QuotaAlertSeverity, resetsAt: Date?) {
            self.severity = severity
            self.resetsAt = resetsAt
        }
    }

    public var records: [String: Record]

    public init(records: [String: Record] = [:]) {
        self.records = records
    }
}

/// Pure, UI-independent evaluator that emits low-quota alerts for 5-hour (session)
/// and weekly windows without spamming within the same reset cycle.
public struct QuotaAlertTracker: Sendable {
    public private(set) var state: QuotaAlertState

    /// Tolerance for API timestamp jitter in `resetsAt` within the same window cycle.
    private static let resetDriftTolerance: TimeInterval = 15 * 60
    /// Recovery margin used when a provider omits `resetsAt`.
    private static let recoveryHysteresisPercent: Double = 5

    public init(state: QuotaAlertState = QuotaAlertState()) {
        self.state = state
    }

    public mutating func evaluate(
        _ readings: [ConnectionReading],
        settings: QuotaAlertSettings
    ) -> [QuotaAlert] {
        var alerts: [QuotaAlert] = []

        for row in readings {
            guard row.enabled, !row.stale, row.connection == "connected" else {
                continue
            }

            for quota in row.quotas {
                guard let category = quota.category else { continue }
                let threshold = settings.thresholdPercent(for: category)
                let key = "\(row.id):\(quota.id)"
                let remaining = quota.remainingPercent

                // Clear prior alert record once the window moves to a new reset cycle.
                if let previous = state.records[key],
                   isNewCycle(
                       previous: previous,
                       resetsAt: quota.resetsAt,
                       remainingPercent: remaining,
                       threshold: threshold
                   ) {
                    state.records.removeValue(forKey: key)
                }

                guard settings.isEnabled(for: category) else { continue }

                guard let severity = severity(for: remaining, threshold: threshold) else {
                    continue
                }

                if let previous = state.records[key], severity <= previous.severity {
                    continue
                }

                state.records[key] = QuotaAlertState.Record(
                    severity: severity,
                    resetsAt: quota.resetsAt
                )

                let cycleBucket = quota.resetsAt.map {
                    String(Int(($0.timeIntervalSince1970 / 900).rounded()))
                } ?? "open"

                alerts.append(
                    QuotaAlert(
                        id: "\(row.id).\(quota.id).\(severity.rawValue).\(cycleBucket)",
                        providerID: row.id,
                        providerName: row.name,
                        quotaID: quota.id,
                        quotaLabel: quota.label,
                        category: category,
                        severity: severity,
                        remainingPercent: remaining,
                        resetsAt: quota.resetsAt
                    )
                )
            }
        }

        return alerts
    }

    private func isNewCycle(
        previous: QuotaAlertState.Record,
        resetsAt: Date?,
        remainingPercent: Double,
        threshold: Double
    ) -> Bool {
        if let prevReset = previous.resetsAt, let currentReset = resetsAt {
            return abs(currentReset.timeIntervalSince(prevReset)) > Self.resetDriftTolerance
        }
        return remainingPercent > threshold + Self.recoveryHysteresisPercent
    }

    private func severity(
        for remainingPercent: Double,
        threshold: Double
    ) -> QuotaAlertSeverity? {
        if remainingPercent <= 0 {
            return .exhausted
        }
        if remainingPercent <= threshold {
            return .low
        }
        return nil
    }
}

extension QuotaRenewalCategory {
    var windowCategory: QuotaWindowCategory {
        switch self {
        case .session: .session
        case .weekly: .weekly
        }
    }
}
