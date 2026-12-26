import Foundation

/// UI-neutral values. The front end never receives credentials or raw responses.
public struct QuotaReading: Codable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let category: QuotaWindowCategory?
    public let usedPercent: Double
    public var remainingPercent: Double { 100 - min(max(usedPercent, 0), 100) }
    public let resetsAt: Date?
    public let startsAt: Date?

    public init(
        id: String,
        label: String,
        category: QuotaWindowCategory? = nil,
        usedPercent: Double,
        resetsAt: Date?,
        startsAt: Date?
    ) {
        self.id = id
        self.label = label
        self.category = category
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.startsAt = startsAt
    }
}

public struct ConnectionReading: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let connection: String
    public let enabled: Bool
    public let installed: Bool?
    public let plan: String?
    public let fetchedAt: Date?
    public let stale: Bool
    public let quotas: [QuotaReading]
    public let bankedResets: Int?
    public let resetExpirations: [Date]
    /// A deliberately narrow diagnostic; never backend response bodies.
    public let failureKind: String?

    public init(
        id: String,
        name: String,
        connection: String,
        enabled: Bool,
        installed: Bool?,
        plan: String?,
        fetchedAt: Date?,
        stale: Bool,
        quotas: [QuotaReading],
        bankedResets: Int?,
        resetExpirations: [Date],
        failureKind: String?
    ) {
        self.id = id
        self.name = name
        self.connection = connection
        self.enabled = enabled
        self.installed = installed
        self.plan = plan
        self.fetchedAt = fetchedAt
        self.stale = stale
        self.quotas = quotas
        self.bankedResets = bankedResets
        self.resetExpirations = resetExpirations
        self.failureKind = failureKind
    }
}

@MainActor
public final class QuotaEngine {
    private let store: UsageStore
    private var adaptive = AdaptiveRefreshSchedule()
    private var adaptiveRefreshInProgress = false
    public static var providerIDs: [String] { ProviderID.allCases.map(\.rawValue) }
    public init(enabledIDs: Set<String> = Set(providerIDs), persistReadings: Bool = false) {
        store = UsageStore(
            trackedProviderIDs: Set(enabledIDs.compactMap(ProviderID.init(rawValue:))),
            snapshotCache: persistReadings ? QuotaSnapshotCache(defaults: .standard) : nil
        )
    }
    public func setEnabledIDs(_ ids: Set<String>) {
        store.setTrackedProviders(Set(ids.compactMap(ProviderID.init(rawValue:))))
    }
    public func refresh() async -> [ConnectionReading] {
        await store.refresh()
        return readings
    }
    /// The app uses one schedule for each real provider, including both Antigravity pools.
    public func refreshDue(interactive: Bool = false) async -> [ConnectionReading] {
        guard !adaptiveRefreshInProgress else { return readings }
        let due = adaptive.due(store.trackedProviderIDs, now: Date(), interactive: interactive)
        guard !due.isEmpty else { return readings }
        adaptiveRefreshInProgress = true
        defer { adaptiveRefreshInProgress = false }
        let previous = store.states
        await store.refresh(providerIDs: due)
        let now = Date()
        for id in due {
            adaptive.record(id, before: previous[id]?.snapshot, after: store.states[id], now: now)
        }
        return readings
    }
    public var nextAdaptiveRefreshDelay: TimeInterval {
        adaptiveRefreshInProgress ? 10 : adaptive.delay(store.trackedProviderIDs, now: Date())
    }
    public func hasDueRefresh(interactive: Bool = false) -> Bool {
        !adaptive.due(store.trackedProviderIDs, now: Date(), interactive: interactive).isEmpty
    }
    public func setupSpec(for displayID: String) -> ProviderSetupSpec {
        ProviderSetupSpec.make(for: displayID)
    }
    public func saveManualCredentials(
        for displayID: String,
        apiKey: String?,
        endpointURL: String?
    ) throws {
        let engineID = displayID == QuotaPresentation.antigravityClaudeID ? "antigravity" : displayID
        let oldKey = InferroCredentialStore.loadAPIKey(for: engineID)
        let oldEndpoint = InferroCredentialStore.loadEndpointURL(for: engineID)
        if let apiKey {
            try InferroCredentialStore.saveAPIKey(apiKey, for: engineID)
        }
        InferroCredentialStore.saveEndpointURL(endpointURL, for: engineID)
        if let id = ProviderID(rawValue: engineID) {
            adaptive.credentialsChanged(id, state: store.states[id])
            if oldKey != InferroCredentialStore.loadAPIKey(for: engineID)
                || oldEndpoint != InferroCredentialStore.loadEndpointURL(for: engineID) {
                store.invalidateReading(for: id)
            }
        }
    }
    public func clearManualCredentials(for displayID: String) {
        let engineID = displayID == QuotaPresentation.antigravityClaudeID ? "antigravity" : displayID
        InferroCredentialStore.deleteAPIKey(for: engineID)
        InferroCredentialStore.saveEndpointURL(nil, for: engineID)
        if let id = ProviderID(rawValue: engineID) {
            adaptive.credentialsChanged(id, state: store.states[id])
            store.invalidateReading(for: id)
        }
    }
    /// Performs a read-only probe of a single provider without permanently changing enabled providers.
    public func probeProvider(_ displayID: String) async -> ConnectionReading? {
        let engineID = displayID == QuotaPresentation.antigravityClaudeID ? "antigravity" : displayID
        guard let providerID = ProviderID(rawValue: engineID) else { return nil }
        guard !adaptiveRefreshInProgress,
              adaptive.due([providerID], now: Date(), interactive: true).contains(providerID) else {
            return QuotaPresentation.expandedReadings(from: readings).first { $0.id == displayID }
        }
        adaptiveRefreshInProgress = true
        defer { adaptiveRefreshInProgress = false }
        let previousState = store.states[providerID]?.snapshot
        let previous = store.trackedProviderIDs
        let temporarilyAdded = !previous.contains(providerID)
        if temporarilyAdded {
            var expanded = previous
            expanded.insert(providerID)
            store.setTrackedProviders(expanded)
        }
        await store.refresh(providerIDs: [providerID])
        adaptive.record(providerID, before: previousState, after: store.states[providerID], now: Date())
        let probedRows = QuotaPresentation.expandedReadings(from: readings)
        let match = probedRows.first(where: { $0.id == displayID })
            ?? readings.first(where: { $0.id == engineID })
        if temporarilyAdded {
            store.setTrackedProviders(previous)
        }
        return match
    }
    public var readings: [ConnectionReading] {
        ProviderID.allCases.map { id in
            let state = store.states[id] ?? ProviderState(provider: id)
            let enabled = store.trackedProviderIDs.contains(id)
            let status: String
            if !enabled { status = "disabled" }
            else if state.isToolInstalled == false { status = "notDetected" }
            else if state.isRefreshing { status = "refreshing" }
            else if state.isStale { status = "stale" }
            else if let failure = state.failure { status = failure.kind == .authentication ? "signInRequired" : "error" }
            else if state.snapshot != nil { status = "connected" }
            else { status = "waiting" }
            let snapshot = state.snapshot
            return ConnectionReading(
                id: id.rawValue, name: id.displayName, connection: status,
                enabled: enabled, installed: state.isToolInstalled,
                plan: snapshot?.planName, fetchedAt: snapshot?.fetchedAt,
                stale: state.isStale,
                quotas: (snapshot?.windows ?? []).map { w in
                    QuotaReading(id: w.kind.rawValue, label: w.kind.title,
                                 category: w.kind.renewalCategory?.windowCategory,
                                 usedPercent: w.usedPercent, resetsAt: w.resetsAt, startsAt: w.startsAt)
                }, bankedResets: snapshot?.resets?.availableCount,
                resetExpirations: snapshot?.resets?.expirations ?? [],
                failureKind: state.failure?.kind.rawValue
            )
        }
    }
}
