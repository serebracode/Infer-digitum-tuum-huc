import Foundation

/// Local, bounded cache of reported quota windows only. No account IDs, tokens,
/// billing data, raw payloads or reset credits are persisted.
@MainActor
struct QuotaSnapshotCache {
    private struct Entry: Codable {
        let provider: ProviderID
        let windows: [QuotaWindow]
        let fetchedAt: Date
    }

    private let defaults: UserDefaults
    private let prefix = "quotaSnapshot.v1."
    static let maximumAge: TimeInterval = 24 * 60 * 60

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func load(_ provider: ProviderID, now: Date = Date()) -> ProviderSnapshot? {
        guard let data = defaults.data(forKey: prefix + provider.rawValue),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.provider == provider,
              (0...Self.maximumAge).contains(now.timeIntervalSince(entry.fetchedAt)),
              !entry.windows.isEmpty,
              entry.windows.allSatisfy({ $0.usedPercent.isFinite }) else {
            remove(provider)
            return nil
        }
        // Never infer that a window refilled while the application was closed.
        return ProviderSnapshot(provider: provider, planName: nil,
                                windows: entry.windows, fetchedAt: entry.fetchedAt)
    }

    func save(_ snapshot: ProviderSnapshot) {
        guard !snapshot.windows.isEmpty,
              snapshot.windows.allSatisfy({ $0.usedPercent.isFinite }),
              let data = try? JSONEncoder().encode(Entry(
                provider: snapshot.provider, windows: snapshot.windows,
                fetchedAt: snapshot.fetchedAt
              )) else {
            remove(snapshot.provider)
            return
        }
        defaults.set(data, forKey: prefix + snapshot.provider.rawValue)
    }

    func remove(_ provider: ProviderID) {
        defaults.removeObject(forKey: prefix + provider.rawValue)
    }
}
