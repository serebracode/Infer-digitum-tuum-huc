import Foundation

/// One deadline per real provider, not per displayed quota pool. All requests
/// are read-only and bounded; unspecified endpoint limits are not guarantees.
struct AdaptiveRefreshSchedule {
    private struct Entry {
        let nextAt: Date
        let earliestAt: Date
        let failures: Int
        let successful: Bool
    }

    private var entries: [ProviderID: Entry] = [:]

    static func minimumInterval(for id: ProviderID) -> TimeInterval {
        switch id {
        case .claude: ClaudeProvider.minimumReadInterval
        case .codex, .antigravity, .zai: 120
        default: 300
        }
    }

    func due(_ ids: Set<ProviderID>, now: Date, interactive: Bool = false) -> Set<ProviderID> {
        ids.filter { id in
            guard let entry = entries[id] else { return true }
            // Even repeated menu openings cannot bypass the provider minimum or failure backoff.
            return now >= (interactive && entry.successful ? entry.earliestAt : entry.nextAt)
        }
    }

    func delay(_ ids: Set<ProviderID>, now: Date) -> TimeInterval {
        guard !ids.isEmpty else { return 900 }
        return max(1, ids.map { entries[$0]?.nextAt.timeIntervalSince(now) ?? 0 }.min() ?? 900)
    }

    /// Re-entering credentials can unblock discovery or authentication, but
    /// must never bypass a rate-limit or transport failure cooldown.
    mutating func credentialsChanged(_ id: ProviderID, state: ProviderState?) {
        guard state?.isToolInstalled == false || state?.failure?.kind == .authentication
                || state?.failure?.kind == .storage else { return }
        entries.removeValue(forKey: id)
    }

    mutating func record(_ id: ProviderID, before: ProviderSnapshot?, after: ProviderState?, now: Date) {
        let minimum = Self.minimumInterval(for: id)
        if after?.isToolInstalled == false {
            entries[id] = Entry(nextAt: now.addingTimeInterval(900),
                                earliestAt: now.addingTimeInterval(900), failures: 0, successful: false)
            return
        }

        if let failure = after?.failure {
            // Recover at the provider's ordinary polling floor after a login or
            // transport interruption. Only a confirmed rate limit escalates delay.
            let count = failure.kind == .rateLimited ? min((entries[id]?.failures ?? 0) + 1, 8) : 0
            let interval = failure.kind == .rateLimited
                ? min(3600, max(minimum, 900 * pow(2, Double(count - 1))))
                : minimum
            let deadline = max(now.addingTimeInterval(interval), failure.retryAt ?? now)
            entries[id] = Entry(nextAt: deadline, earliestAt: deadline,
                                failures: count, successful: false)
            return
        }

        guard let snapshot = after?.snapshot else {
            let deadline = now.addingTimeInterval(max(minimum, 300))
            entries[id] = Entry(nextAt: deadline, earliestAt: deadline,
                                failures: 0, successful: false)
            return
        }

        let changed = before.map { old in
            snapshot.windows.contains { window in
                old.windows.first(where: { $0.kind == window.kind }).map {
                    abs($0.usedPercent - window.usedPercent) >= 0.1
                } ?? false
            }
        } ?? false
        let nearLimit = snapshot.windows.contains { $0.usedPercent >= 80 && $0.usedPercent < 100 }
        // A provider with an exhausted pool need not be queried continuously
        // until its known reset approaches. A reset never bypasses the minimum.
        let earliest = now.addingTimeInterval(minimum)
        let idle = now.addingTimeInterval(max(minimum, 300))
        let reset = snapshot.windows.compactMap(\.resetsAt).filter { $0 > now }.min()
        let next = changed || nearLimit ? earliest : min(idle, max(earliest, reset ?? idle))
        entries[id] = Entry(nextAt: next, earliestAt: earliest,
                            failures: 0, successful: true)
    }
}
