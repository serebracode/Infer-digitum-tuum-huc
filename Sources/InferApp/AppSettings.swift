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
        case .fiveMinutes: "5 мин"
        case .tenMinutes: "10 мин"
        case .fifteenMinutes: "15 мин"
        case .thirtyMinutes: "30 мин"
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
        static let menuBarDisplayMode = "menuBarDisplayMode.v1"
        static let refreshCadence = "refreshCadence.v1"
        static let alertSettings = "quotaAlertSettings.v1"
        static let alertState = "quotaAlertState.v1"
    }

    private let defaults: UserDefaults

    @Published var enabledProviderIDs: Set<String> {
        didSet {
            defaults.set(Array(enabledProviderIDs).sorted(), forKey: Key.enabledProviders)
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

    @Published private(set) var launchAtLoginEnabled: Bool = false
    @Published private(set) var launchAtLoginMessage: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let allIDs = QuotaEngine.providerIDs

        self.enabledProviderIDs = Set(
            defaults.stringArray(forKey: Key.enabledProviders) ?? allIDs
        )
        self.menuBarProviderIDs = Set(
            defaults.stringArray(forKey: Key.menuBarProviders) ?? allIDs
        )
        self.providerOrder = QuotaPresentation.normalizedOrder(
            defaults.stringArray(forKey: Key.providerOrder) ?? allIDs,
            knownIDs: allIDs
        )
        self.valueMode = defaults.string(forKey: Key.valueMode)
            .flatMap(QuotaValueMode.init(rawValue:)) ?? .remaining
        self.menuBarDisplayMode = defaults.string(forKey: Key.menuBarDisplayMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .alwaysExpanded
        self.refreshCadence = (defaults.object(forKey: Key.refreshCadence) as? Int)
            .flatMap(RefreshCadence.init(rawValue:)) ?? .fiveMinutes
        self.alertSettings = Self.load(
            QuotaAlertSettings.self,
            forKey: Key.alertSettings,
            from: defaults
        ) ?? .default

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
        } else {
            enabledProviderIDs.remove(providerID)
            menuBarProviderIDs.remove(providerID)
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

    func moveProvider(_ providerID: String, by offset: Int) {
        guard let index = providerOrder.firstIndex(of: providerID) else { return }
        let target = min(max(index + offset, 0), providerOrder.count - 1)
        guard target != index else { return }
        var updated = providerOrder
        updated.remove(at: index)
        updated.insert(providerID, at: target)
        providerOrder = updated
    }

    func refreshLaunchAtLoginStatus() {
        guard isRunningFromAppBundle else {
            launchAtLoginEnabled = false
            launchAtLoginMessage = "Доступно при запуске из Inferro.app"
            return
        }
        let status = SMAppService.mainApp.status
        launchAtLoginEnabled = (status == .enabled)
        switch status {
        case .requiresApproval:
            launchAtLoginMessage = "Требуется подтверждение в Системных настройках"
        default:
            launchAtLoginMessage = nil
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard isRunningFromAppBundle else {
            launchAtLoginEnabled = false
            launchAtLoginMessage = "Доступно при запуске из Inferro.app"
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
            launchAtLoginMessage = "Не удалось изменить автозапуск"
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
