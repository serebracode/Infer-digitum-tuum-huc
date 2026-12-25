import Foundation
import QuotaCore
import ServiceManagement

/// Refresh cadence options for background quota polling.
enum RefreshCadence: Int, CaseIterable, Codable, Identifiable, Sendable {
    case fiveMinutes = 300
    case tenMinutes = 600
    case fifteenMinutes = 900
    case thirtyMinutes = 1800

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .fiveMinutes: "5 min"
        case .tenMinutes: "10 min"
        case .fifteenMinutes: "15 min"
        case .thirtyMinutes: "30 min"
        }
    }

    var timeInterval: TimeInterval { TimeInterval(rawValue) }
}

/// Persistent UI settings stored in the app's own UserDefaults domain.
@MainActor
final class InferSettingsStore: ObservableObject {
    private enum Key {
        static let enabledProviders = "enabledProviders"
        static let menuBarProviders = "menuBarProviders.v1"
        static let providerOrder = "providerOrder.v1"
        static let valueMode = "quotaValueMode.v1"
        static let showPercentSign = "showPercentSign.v1"
        static let language = "appLanguage.v1"
        static let menuBarDisplayMode = "menuBarDisplayMode.v1"
        static let refreshCadence = "refreshCadence.v1"
        static let alertSettings = "quotaAlertSettings.v1"
        static let alertState = "quotaAlertState.v1"
        static let antigravityClaudeSeeded = "antigravityClaudeSeeded.v1"
        static let autoDetectedOnly = "autoDetectedOnly.v1"
        static let manuallyRemovedProviders = "manuallyRemovedProviders.v1"
        static let lastUpdateCheckAt = "lastUpdateCheckAt.v1"
        static let automaticUpdatesEnabled = "automaticUpdatesEnabled.v1"
        static let lastNotifiedUpdateVersion = "lastNotifiedUpdateVersion.v1"
    }

    private let defaults: UserDefaults

    @Published var enabledProviderIDs: Set<String> {
        didSet {
            defaults.set(Array(enabledProviderIDs).sorted(), forKey: Key.enabledProviders)
        }
    }

    private(set) var manuallyRemovedProviderIDs: Set<String> {
        didSet {
            defaults.set(Array(manuallyRemovedProviderIDs).sorted(), forKey: Key.manuallyRemovedProviders)
        }
    }

    @Published var menuBarProviderIDs: Set<String> {
        didSet {
            defaults.set(Array(menuBarProviderIDs).sorted(), forKey: Key.menuBarProviders)
        }
    }

    @Published var providerOrder: [String] {
        didSet {
            defaults.set(providerOrder, forKey: Key.providerOrder)
        }
    }

    @Published var valueMode: QuotaValueMode {
        didSet {
            defaults.set(valueMode.rawValue, forKey: Key.valueMode)
        }
    }

    @Published var showPercentSign: Bool {
        didSet {
            defaults.set(showPercentSign, forKey: Key.showPercentSign)
        }
    }

    @Published var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: Key.language)
        }
    }

    @Published var menuBarDisplayMode: MenuBarDisplayMode {
        didSet {
            defaults.set(menuBarDisplayMode.rawValue, forKey: Key.menuBarDisplayMode)
        }
    }

    @Published var refreshCadence: RefreshCadence {
        didSet {
            defaults.set(refreshCadence.rawValue, forKey: Key.refreshCadence)
        }
    }

    @Published var alertSettings: QuotaAlertSettings {
        didSet {
            save(alertSettings, forKey: Key.alertSettings)
        }
    }

    @Published var automaticUpdatesEnabled: Bool {
        didSet {
            defaults.set(automaticUpdatesEnabled, forKey: Key.automaticUpdatesEnabled)
        }
    }

    @Published private(set) var launchAtLoginEnabled: Bool = false
    @Published private(set) var launchAtLoginMessage: String?

    var lastUpdateCheckAt: Date? {
        get { defaults.object(forKey: Key.lastUpdateCheckAt) as? Date }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Key.lastUpdateCheckAt)
            } else {
                defaults.removeObject(forKey: Key.lastUpdateCheckAt)
            }
        }
    }

    var lastNotifiedUpdateVersion: String? {
        get { defaults.string(forKey: Key.lastNotifiedUpdateVersion) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Key.lastNotifiedUpdateVersion)
            } else {
                defaults.removeObject(forKey: Key.lastNotifiedUpdateVersion)
            }
        }
    }

    var needsInitialAutoDetection: Bool {
        defaults.object(forKey: Key.autoDetectedOnly) == nil
    }

    /// On first run (or migration), keeps only providers actually detected on this Mac
    /// so absent tools are never pre-enabled or cluttering Settings.
    /// On subsequent refreshes, any newly detected local provider (unless manually removed)
    /// is added to the providers list without forcing it into the menu bar.
    func syncDetectedProviders(from expandedReadings: [ConnectionReading]) {
        let detected = Set(
            expandedReadings
                .filter { $0.installed == true }
                .map(\.id)
        )
        if needsInitialAutoDetection {
            guard !detected.isEmpty else {
                defaults.set(true, forKey: Key.autoDetectedOnly)
                return
            }
            enabledProviderIDs = detected
            menuBarProviderIDs = menuBarProviderIDs.intersection(detected)
            if menuBarProviderIDs.isEmpty {
                menuBarProviderIDs = detected
            }
            defaults.set(true, forKey: Key.autoDetectedOnly)
            return
        }

        let newlyDetected = detected.subtracting(enabledProviderIDs).subtracting(manuallyRemovedProviderIDs)
        guard !newlyDetected.isEmpty else { return }
        for providerID in newlyDetected {
            setEnabled(true, for: providerID)
        }
    }

    /// Adds a provider via the native "+" menu (tracks it and enables menu bar by default).
    func addProvider(_ providerID: String) {
        manuallyRemovedProviderIDs.remove(providerID)
        setEnabled(true, for: providerID)
        menuBarProviderIDs.insert(providerID)
    }

    /// Removes a provider via the native "−" button (stops tracking and removes from menu bar).
    func removeProvider(_ providerID: String) {
        manuallyRemovedProviderIDs.insert(providerID)
        setEnabled(false, for: providerID)
    }

    var discoveryEngineProviderIDs: Set<String> {
        Set(QuotaEngine.providerIDs).subtracting(manuallyRemovedProviderIDs)
    }

    static var defaultDisplayOrder: [String] {
        var ids = QuotaEngine.providerIDs
        if let index = ids.firstIndex(of: "antigravity") {
            ids.insert(QuotaPresentation.antigravityClaudeID, at: index + 1)
        } else {
            ids.append(QuotaPresentation.antigravityClaudeID)
        }
        return ids
    }

    var engineEnabledProviderIDs: Set<String> {
        var ids = enabledProviderIDs.intersection(Set(QuotaEngine.providerIDs))
        if enabledProviderIDs.contains(QuotaPresentation.antigravityClaudeID) {
            ids.insert("antigravity")
        }
        return ids
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let allIDs = Self.defaultDisplayOrder

        var initialEnabled = Set(defaults.stringArray(forKey: Key.enabledProviders) ?? allIDs)
        var initialMenuBar = Set(defaults.stringArray(forKey: Key.menuBarProviders) ?? allIDs)
        var initialOrder = QuotaPresentation.normalizedOrder(
            defaults.stringArray(forKey: Key.providerOrder) ?? allIDs,
            knownIDs: allIDs
        )

        // One-time seed so existing installs automatically surface Antigravity's built-in Claude pool.
        if defaults.object(forKey: Key.antigravityClaudeSeeded) == nil {
            let claudePoolID = QuotaPresentation.antigravityClaudeID
            if initialEnabled.contains("antigravity") {
                initialEnabled.insert(claudePoolID)
            }
            if initialMenuBar.contains("antigravity") {
                initialMenuBar.insert(claudePoolID)
            }
            if let agIndex = initialOrder.firstIndex(of: "antigravity"),
               let poolIndex = initialOrder.firstIndex(of: claudePoolID),
               poolIndex != agIndex + 1 {
                initialOrder.remove(at: poolIndex)
                let insertAt = initialOrder.firstIndex(of: "antigravity").map { $0 + 1 } ?? initialOrder.count
                initialOrder.insert(claudePoolID, at: insertAt)
            }
            defaults.set(true, forKey: Key.antigravityClaudeSeeded)
            defaults.set(Array(initialEnabled).sorted(), forKey: Key.enabledProviders)
            defaults.set(Array(initialMenuBar).sorted(), forKey: Key.menuBarProviders)
            defaults.set(initialOrder, forKey: Key.providerOrder)
        }

        self.enabledProviderIDs = initialEnabled
        self.manuallyRemovedProviderIDs = Set(defaults.stringArray(forKey: Key.manuallyRemovedProviders) ?? [])
        self.menuBarProviderIDs = initialMenuBar
        self.providerOrder = initialOrder
        self.valueMode = defaults.string(forKey: Key.valueMode)
            .flatMap(QuotaValueMode.init(rawValue:)) ?? .remaining
        self.showPercentSign = defaults.object(forKey: Key.showPercentSign) as? Bool ?? true
        self.language = defaults.string(forKey: Key.language)
            .flatMap(AppLanguage.init(rawValue:)) ?? .en
        self.menuBarDisplayMode = defaults.string(forKey: Key.menuBarDisplayMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .alwaysExpanded
        self.refreshCadence = (defaults.object(forKey: Key.refreshCadence) as? Int)
            .flatMap(RefreshCadence.init(rawValue:)) ?? .fiveMinutes
        self.alertSettings = Self.load(
            QuotaAlertSettings.self,
            forKey: Key.alertSettings,
            from: defaults
        ) ?? .default
        self.automaticUpdatesEnabled = defaults.object(forKey: Key.automaticUpdatesEnabled) as? Bool ?? true

        refreshLaunchAtLoginStatus()
    }

    var isRunningFromAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    func loadAlertState() -> QuotaAlertState {
        Self.load(QuotaAlertState.self, forKey: Key.alertState, from: defaults) ?? QuotaAlertState()
    }

    func saveAlertState(_ state: QuotaAlertState) {
        save(state, forKey: Key.alertState)
    }

    func setEnabled(_ enabled: Bool, for providerID: String) {
        if enabled {
            enabledProviderIDs.insert(providerID)
            if providerID == QuotaPresentation.antigravityClaudeID {
                enabledProviderIDs.insert("antigravity")
            }
        } else {
            enabledProviderIDs.remove(providerID)
            menuBarProviderIDs.remove(providerID)
            if providerID == "antigravity" {
                enabledProviderIDs.remove(QuotaPresentation.antigravityClaudeID)
                menuBarProviderIDs.remove(QuotaPresentation.antigravityClaudeID)
            }
        }
    }

    func setInMenuBar(_ visible: Bool, for providerID: String) {
        if visible {
            guard enabledProviderIDs.contains(providerID) else { return }
            menuBarProviderIDs.insert(providerID)
        } else {
            menuBarProviderIDs.remove(providerID)
        }
    }

    func moveProvider(_ providerID: String, by offset: Int, within visibleIDs: [String]? = nil) {
        let scope = visibleIDs.map { subset in
            let included = Set(subset)
            return providerOrder.filter { included.contains($0) }
        } ?? providerOrder
        guard let index = scope.firstIndex(of: providerID) else { return }
        let targetIndex = min(max(index + offset, 0), scope.count - 1)
        guard targetIndex != index else { return }
        moveProvider(providerID, to: scope[targetIndex])
    }

    func moveProvider(_ sourceID: String, to targetID: String) {
        guard sourceID != targetID,
              let sourceIndex = providerOrder.firstIndex(of: sourceID),
              let targetIndex = providerOrder.firstIndex(of: targetID)
        else { return }
        var updated = providerOrder
        updated.remove(at: sourceIndex)
        updated.insert(sourceID, at: targetIndex)
        providerOrder = updated
    }

    func refreshLaunchAtLoginStatus() {
        guard isRunningFromAppBundle else {
            launchAtLoginEnabled = false
            launchAtLoginMessage = "Available when launched from Inferro.app"
            return
        }
        let status = SMAppService.mainApp.status
        launchAtLoginEnabled = (status == .enabled)
        switch status {
        case .requiresApproval:
            launchAtLoginMessage = "Approval required in System Settings"
        default:
            launchAtLoginMessage = nil
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard isRunningFromAppBundle else {
            launchAtLoginEnabled = false
            launchAtLoginMessage = "Available when launched from Inferro.app"
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
        } catch {
            refreshLaunchAtLoginStatus()
            launchAtLoginMessage = "Could not update Launch at Login"
        }
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(
        _ type: T.Type,
        forKey key: String,
        from defaults: UserDefaults
    ) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
