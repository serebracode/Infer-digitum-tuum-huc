import AppKit
import CoreText
import QuotaCore
import SwiftUI

private enum SettingsTab: String, CaseIterable {
    case general
    case providers
    case about

    var toolbarIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("inferro.settings.\(rawValue)")
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .providers: "square.stack.3d.up"
        case .about: "info.circle"
        }
    }

    func title(lang: AppLanguage) -> String {
        switch self {
        case .general: L10n.t("General", "Общие", lang: lang)
        case .providers: L10n.t("Providers", "Провайдеры", lang: lang)
        case .about: L10n.t("About", "О программе", lang: lang)
        }
    }
}

/// Callbacks bridging the Settings drill-down UI to `QuotaEngine` without exposing secrets to views.
@MainActor
struct ProviderSetupActions {
    let setupSpec: (String) -> ProviderSetupSpec
    let saveCredentials: (String, String?, String?) throws -> Void
    let clearCredentials: (String) -> Void
    let probeProvider: (String) async -> ConnectionReading?
}

/// Native macOS Settings window using `NSToolbar` with `.preference` style
/// (no overlapping SwiftUI TabView bar) and three tabs: General, Providers, About.
/// The window, hosting controller, and view model are created lazily on open and
/// released on close so closed Settings consume zero SwiftUI / backing-store memory.
@MainActor
final class ConnectionsWindow: NSObject, NSToolbarDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var toolbar: NSToolbar?
    private var viewModel: SettingsViewModel?
    private var lastSelectedTab: SettingsTab = .general

    func show(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        providerSetupActions: ProviderSetupActions,
        onTestNotification: @escaping () async -> NotificationTestResult,
        updateResult: UpdateCheckResult?,
        isCheckingUpdates: Bool,
        onCheckForUpdates: @escaping () async -> Void,
        onDownloadUpdate: @escaping () async -> Result<VerifiedUpdateArtifact, UpdateDownloadError>?,
        onSettingsChanged: @escaping (_ needsRefresh: Bool) -> Void
    ) {
        let vm = viewModel ?? {
            let created = SettingsViewModel()
            created.selectedTab = lastSelectedTab
            viewModel = created
            return created
        }()

        vm.update(
            rows: rows,
            settings: settings,
            notificationsDenied: notificationsDenied,
            providerSetupActions: providerSetupActions,
            onTestNotification: onTestNotification,
            updateResult: updateResult,
            isCheckingUpdates: isCheckingUpdates,
            onCheckForUpdates: onCheckForUpdates,
            onDownloadUpdate: onDownloadUpdate,
            onSettingsChanged: { [weak self] needsRefresh in
                self?.syncWindowChrome()
                onSettingsChanged(needsRefresh)
            }
        )

        if window == nil {
            let root = SettingsRootView(model: vm)
            let hosting = NSHostingController(rootView: root)
            let w = NSWindow(contentViewController: hosting)
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 500, height: 590))
            w.minSize = NSSize(width: 480, height: 580)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.toolbarStyle = .preference

            let tb = NSToolbar(identifier: NSToolbar.Identifier("inferro.settings.toolbar"))
            tb.delegate = self
            tb.displayMode = .iconAndLabel
            tb.allowsUserCustomization = false
            tb.selectedItemIdentifier = vm.selectedTab.toolbarIdentifier
            w.toolbar = tb

            w.center()
            toolbar = tb
            window = w
        }

        syncWindowChrome()
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func update(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool
    ) {
        guard let viewModel else { return }
        viewModel.readings = rows
        viewModel.settings = settings
        viewModel.notificationsDenied = notificationsDenied
        syncWindowChrome()
    }

    func updateUpdateStatus(result: UpdateCheckResult?, isChecking: Bool) {
        guard let viewModel else { return }
        viewModel.updateResult = result
        viewModel.isCheckingUpdates = isChecking
    }

    func windowWillClose(_ notification: Notification) {
        if let selected = viewModel?.selectedTab {
            lastSelectedTab = selected
        }
        window?.delegate = nil
        window?.toolbar = nil
        window?.contentViewController = nil
        window = nil
        toolbar = nil
        viewModel = nil
    }

    private func syncWindowChrome() {
        guard let viewModel, let settings = viewModel.settings else { return }
        let lang = settings.language
        window?.title = viewModel.selectedTab.title(lang: lang)
        toolbar?.selectedItemIdentifier = viewModel.selectedTab.toolbarIdentifier
        if let items = toolbar?.items {
            for item in items {
                if let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == item.itemIdentifier }) {
                    item.label = tab.title(lang: lang)
                }
            }
        }
    }

    // MARK: - NSToolbarDelegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.toolbarIdentifier)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == itemIdentifier }) else {
            return nil
        }
        let lang = viewModel?.settings?.language ?? .en
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.title(lang: lang)
        item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: item.label)
        item.target = self
        item.action = #selector(selectTab(_:))
        return item
    }

    @objc private func selectTab(_ sender: NSToolbarItem) {
        guard let viewModel,
              let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == sender.itemIdentifier }) else {
            return
        }
        viewModel.selectedTab = tab
        lastSelectedTab = tab
        syncWindowChrome()
    }
}

@MainActor
private final class SettingsViewModel: ObservableObject {
    @Published var selectedTab: SettingsTab = .general
    @Published var readings: [ConnectionReading] = []
    @Published var settings: InferSettingsStore?
    @Published var notificationsDenied: Bool = false
    @Published var testNotificationResult: NotificationTestResult?
    @Published var isTestingNotification: Bool = false
    @Published var updateResult: UpdateCheckResult?
    @Published var isCheckingUpdates: Bool = false
    @Published var isDownloadingUpdate: Bool = false
    @Published var updateDownloadStatus: String?
    @Published var updateDownloadIsError: Bool = false
    var providerSetupActions: ProviderSetupActions?
    var onTestNotification: (() async -> NotificationTestResult)?
    var onCheckForUpdates: (() async -> Void)?
    var onDownloadUpdate: (() async -> Result<VerifiedUpdateArtifact, UpdateDownloadError>?)?
    var onSettingsChanged: ((_ needsRefresh: Bool) -> Void)?

    func update(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        providerSetupActions: ProviderSetupActions,
        onTestNotification: @escaping () async -> NotificationTestResult,
        updateResult: UpdateCheckResult?,
        isCheckingUpdates: Bool,
        onCheckForUpdates: @escaping () async -> Void,
        onDownloadUpdate: @escaping () async -> Result<VerifiedUpdateArtifact, UpdateDownloadError>?,
        onSettingsChanged: @escaping (_ needsRefresh: Bool) -> Void
    ) {
        self.readings = rows
        self.settings = settings
        self.notificationsDenied = notificationsDenied
        self.providerSetupActions = providerSetupActions
        self.onTestNotification = onTestNotification
        self.updateResult = updateResult
        self.isCheckingUpdates = isCheckingUpdates
        self.onCheckForUpdates = onCheckForUpdates
        self.onDownloadUpdate = onDownloadUpdate
        self.onSettingsChanged = onSettingsChanged
    }
}

private struct SettingsRootView: View {
    @ObservedObject var model: SettingsViewModel

    var body: some View {
        if let settings = model.settings {
            Group {
                switch model.selectedTab {
                case .general:
                    GeneralSettingsTab(
                        settings: settings,
                        notificationsDenied: model.notificationsDenied,
                        testResult: model.testNotificationResult,
                        isTestingNotification: model.isTestingNotification,
                        onTestNotification: {
                            guard !model.isTestingNotification else { return }
                            model.isTestingNotification = true
                            model.testNotificationResult = nil
                            Task {
                                let result = await model.onTestNotification?() ?? .unavailable
                                model.isTestingNotification = false
                                model.testNotificationResult = result
                                if result == .openSystemSettings,
                                   let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                                try? await Task.sleep(for: .seconds(2.5))
                                if model.testNotificationResult == result {
                                    model.testNotificationResult = nil
                                }
                            }
                        },
                        onChanged: { needsRefresh in
                            model.onSettingsChanged?(needsRefresh)
                        }
                    )
                case .providers:
                    ProvidersSettingsTab(
                        readings: model.readings,
                        settings: settings,
                        setupActions: model.providerSetupActions,
                        onChanged: { needsRefresh in
                            model.onSettingsChanged?(needsRefresh)
                        }
                    )
                case .about:
                    AboutSettingsTab(
                        settings: settings,
                        updateResult: model.updateResult,
                        isCheckingUpdates: model.isCheckingUpdates,
                        isDownloadingUpdate: model.isDownloadingUpdate,
                        updateDownloadStatus: model.updateDownloadStatus,
                        updateDownloadIsError: model.updateDownloadIsError,
                        onCheckForUpdates: {
                            model.updateDownloadStatus = nil
                            model.updateDownloadIsError = false
                            Task {
                                await model.onCheckForUpdates?()
                            }
                        },
                        onDownloadUpdate: {
                            guard !model.isDownloadingUpdate else { return }
                            model.isDownloadingUpdate = true
                            model.updateDownloadStatus = nil
                            model.updateDownloadIsError = false
                            let lang = settings.language
                            Task {
                                let outcome = await model.onDownloadUpdate?()
                                model.isDownloadingUpdate = false
                                switch outcome {
                                case let .success(artifact):
                                    model.updateDownloadIsError = false
                                    model.updateDownloadStatus = L10n.t(
                                        "Verified (SHA-256 & DMG) and opened: \(artifact.fileURL.lastPathComponent)",
                                        "Проверено (SHA-256 и DMG) и открыто: \(artifact.fileURL.lastPathComponent)",
                                        lang: lang
                                    )
                                case let .failure(error):
                                    model.updateDownloadIsError = true
                                    model.updateDownloadStatus = Self.downloadErrorMessage(error, lang: lang)
                                case nil:
                                    break
                                }
                            }
                        },
                        onChanged: { needsRefresh in
                            model.onSettingsChanged?(needsRefresh)
                        }
                    )
                }
            }
            .frame(minWidth: 480, idealWidth: 500, minHeight: 580, idealHeight: 590)
        } else {
            EmptyView()
        }
    }

    private static func downloadErrorMessage(_ error: UpdateDownloadError, lang: AppLanguage) -> String {
        switch error {
        case .untrustedURL:
            return L10n.t(
                "Blocked: untrusted download URL.",
                "Заблокировано: недоверенный адрес загрузки.",
                lang: lang
            )
        case .missingDigest:
            return L10n.t(
                "Missing SHA-256 digest in release metadata.",
                "В метаданных релиза нет контрольной суммы SHA-256.",
                lang: lang
            )
        case .checksumMismatch:
            return L10n.t(
                "Checksum mismatch — downloaded file was discarded.",
                "Контрольная сумма не совпала — скачанный файл удалён.",
                lang: lang
            )
        case .imageVerificationFailed:
            return L10n.t(
                "Disk image verification failed.",
                "Проверка целостности DMG не пройдена.",
                lang: lang
            )
        case let .httpStatus(code):
            return L10n.t(
                "Download failed (HTTP \(code)).",
                "Ошибка загрузки (HTTP \(code)).",
                lang: lang
            )
        case .ioFailure:
            return L10n.t(
                "Could not save or verify the update.",
                "Не удалось сохранить или проверить обновление.",
                lang: lang
            )
        }
    }
}

private struct GeneralSettingsTab: View {
    private static let thresholdOptions: [Int] = [10, 15, 20, 25, 30]

    @ObservedObject var settings: InferSettingsStore
    let notificationsDenied: Bool
    let testResult: NotificationTestResult?
    let isTestingNotification: Bool
    let onTestNotification: () -> Void
    let onChanged: (_ needsRefresh: Bool) -> Void

    private var lang: AppLanguage { settings.language }

    var body: some View {
        Form {
            Section(L10n.t("Menu Bar", "Строка меню", lang: lang)) {
                Picker(
                    L10n.t("Language", "Язык", lang: lang),
                    selection: Binding(
                        get: { settings.language },
                        set: { newValue in
                            settings.language = newValue
                            onChanged(false)
                        }
                    )
                ) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                .pickerStyle(.menu)

                LabeledContent(L10n.t("View", "Вид", lang: lang)) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { settings.menuBarDisplayMode },
                            set: { newValue in
                                settings.menuBarDisplayMode = newValue
                                onChanged(false)
                            }
                        )
                    ) {
                        Text(L10n.t("Expanded", "Развёрнутый", lang: lang))
                            .tag(MenuBarDisplayMode.alwaysExpanded)
                        Text(L10n.t("Compact", "Компактный", lang: lang))
                            .tag(MenuBarDisplayMode.compactHover)
                    }
                    .labelsHidden()
                    .pickerStyle(.radioGroup)
                    .horizontalRadioGroupLayout()
                }

                LabeledContent(L10n.t("Quota values", "Значения квот", lang: lang)) {
                    Picker(
                        "",
                        selection: Binding(
                            get: { settings.valueMode },
                            set: { newValue in
                                settings.valueMode = newValue
                                onChanged(false)
                            }
                        )
                    ) {
                        Text(L10n.t("Remaining", "Остаток", lang: lang)).tag(QuotaValueMode.remaining)
                        Text(L10n.t("Used", "Расход", lang: lang)).tag(QuotaValueMode.used)
                    }
                    .labelsHidden()
                    .pickerStyle(.radioGroup)
                    .horizontalRadioGroupLayout()
                }

                Toggle(
                    L10n.t("Show % sign in menu bar", "Показывать знак % в трее", lang: lang),
                    isOn: Binding(
                        get: { settings.showPercentSign },
                        set: { newValue in
                            settings.showPercentSign = newValue
                            onChanged(false)
                        }
                    )
                )
            }

            Section(L10n.t("Refresh & Startup", "Обновление и запуск", lang: lang)) {
                Picker(
                    L10n.t("Auto-refresh", "Автообновление", lang: lang),
                    selection: Binding(
                        get: { settings.refreshCadence },
                        set: { newValue in
                            settings.refreshCadence = newValue
                            onChanged(false)
                        }
                    )
                ) {
                    ForEach(RefreshCadence.allCases) { option in
                        Text(L10n.cadenceTitle(option, lang: lang)).tag(option)
                    }
                }
                .pickerStyle(.menu)

                Toggle(
                    L10n.t("Launch at login", "Запускать при входе в macOS", lang: lang),
                    isOn: Binding(
                        get: { settings.launchAtLoginEnabled },
                        set: { newValue in
                            settings.setLaunchAtLogin(newValue)
                        }
                    )
                )
                .disabled(!settings.isRunningFromAppBundle)

                Toggle(
                    L10n.t(
                        "Check for updates automatically",
                        "Автоматически проверять обновления",
                        lang: lang
                    ),
                    isOn: Binding(
                        get: { settings.automaticUpdatesEnabled },
                        set: { newValue in
                            settings.automaticUpdatesEnabled = newValue
                            onChanged(false)
                        }
                    )
                )
            }

            Section(L10n.t("Notifications", "Уведомления", lang: lang)) {
                LabeledContent(L10n.t("Notify on", "Уведомлять", lang: lang)) {
                    HStack(spacing: 14) {
                        Toggle(
                            L10n.t("5-hour", "5 часов", lang: lang),
                            isOn: Binding(
                                get: { settings.alertSettings.sessionEnabled },
                                set: { newValue in
                                    settings.alertSettings.sessionEnabled = newValue
                                    onChanged(false)
                                }
                            )
                        )
                        .toggleStyle(.checkbox)

                        Toggle(
                            L10n.t("Weekly", "Неделя", lang: lang),
                            isOn: Binding(
                                get: { settings.alertSettings.weeklyEnabled },
                                set: { newValue in
                                    settings.alertSettings.weeklyEnabled = newValue
                                    onChanged(false)
                                }
                            )
                        )
                        .toggleStyle(.checkbox)
                    }
                }

                Picker(
                    L10n.t("Warning threshold", "Порог предупреждения", lang: lang),
                    selection: Binding(
                        get: { Int(settings.alertSettings.weeklyThresholdPercent.rounded()) },
                        set: { newValue in
                            settings.alertSettings.sessionThresholdPercent = Double(newValue)
                            settings.alertSettings.weeklyThresholdPercent = Double(newValue)
                            onChanged(false)
                        }
                    )
                ) {
                    ForEach(Self.thresholdOptions, id: \.self) { value in
                        Text("\(value)%").tag(value)
                    }
                }
                .pickerStyle(.menu)
                .disabled(!settings.alertSettings.isAnyEnabled)

                LabeledContent(L10n.t("Test notification", "Проверить уведомление", lang: lang)) {
                    Button(testButtonTitle) {
                        if notificationsDenied {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        } else {
                            onTestNotification()
                        }
                    }
                    .disabled(!settings.isRunningFromAppBundle || isTestingNotification)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var testButtonTitle: String {
        if notificationsDenied {
            return L10n.t("System Settings…", "Настройки…", lang: lang)
        }
        if isTestingNotification {
            return L10n.t("Sending…", "Отправка…", lang: lang)
        }
        switch testResult {
        case .sent:
            return L10n.t("Sent", "Отправлено", lang: lang)
        case .openSystemSettings:
            return L10n.t("Settings opened", "Открыты настройки", lang: lang)
        case .unavailable, .none:
            return L10n.t("Test", "Проверить", lang: lang)
        }
    }
}

private struct ProviderDetailTarget: Equatable {
    let providerID: String
    let isAddingNew: Bool
}

private struct ProvidersSettingsTab: View {
    let readings: [ConnectionReading]
    @ObservedObject var settings: InferSettingsStore
    let setupActions: ProviderSetupActions?
    let onChanged: (_ needsRefresh: Bool) -> Void
    @State private var dropTargetID: String?
    @State private var detailTarget: ProviderDetailTarget?

    private var lang: AppLanguage { settings.language }

    private var orderedAllRows: [ConnectionReading] {
        let byID = Dictionary(uniqueKeysWithValues: readings.map { ($0.id, $0) })
        let order = QuotaPresentation.normalizedOrder(settings.providerOrder, knownIDs: readings.map(\.id))
        return order.compactMap { byID[$0] }
    }

    private var activeRows: [ConnectionReading] {
        orderedAllRows.filter { settings.enabledProviderIDs.contains($0.id) }
    }

    private var availableToAdd: [ConnectionReading] {
        orderedAllRows.filter { !settings.enabledProviderIDs.contains($0.id) }
    }

    var body: some View {
        if let target = detailTarget,
           let row = orderedAllRows.first(where: { $0.id == target.providerID }) {
            ProviderDetailView(
                initialRow: row,
                isAddingNew: target.isAddingNew,
                language: lang,
                setupActions: setupActions,
                onCancel: {
                    detailTarget = nil
                },
                onCommit: { shouldAdd in
                    if shouldAdd {
                        settings.addProvider(row.id)
                    }
                    detailTarget = nil
                    onChanged(true)
                }
            )
        } else {
            providersListBody
        }
    }

    private var providersListBody: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    if activeRows.isEmpty {
                        Text(L10n.t(
                            "No providers added.",
                            "Нет добавленных провайдеров.",
                            lang: lang
                        ))
                        .foregroundStyle(.secondary)
                    } else {
                        ForEach(activeRows) { row in
                            providerRow(row)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            if !availableToAdd.isEmpty {
                HStack {
                    Spacer()
                    Menu {
                        ForEach(availableToAdd) { candidate in
                            Button {
                                detailTarget = ProviderDetailTarget(
                                    providerID: candidate.id,
                                    isAddingNew: true
                                )
                            } label: {
                                let suffix = candidate.installed == true
                                    ? L10n.t(" · Detected", " · Найден", lang: lang)
                                    : ""
                                Text("\(candidate.name)\(suffix)")
                            }
                        }
                    } label: {
                        Text(L10n.t("Add Provider", "Добавить провайдер", lang: lang))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .fixedSize()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            }
        }
    }

    private func providerRow(_ row: ConnectionReading) -> some View {
        let isInMenuBar = settings.menuBarProviderIDs.contains(row.id)

        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .help(L10n.t("Drag to reorder", "Перетащите для изменения порядка", lang: lang))

            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.35))
                ProviderIconView(providerID: QuotaPresentation.iconID(for: row.id), size: 17)
            }
            .frame(width: 30, height: 30)

            let nameParts = QuotaPresentation.splitDisplayName(id: row.id, name: row.name)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(nameParts.primary)
                        .font(.body)
                        .foregroundStyle(.primary)
                    if let parent = nameParts.parent {
                        Text(parent)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusDotColor(for: row))
                        .frame(width: 7, height: 7)
                    Text(L10n.connectionStatus(row.connection, plan: row.plan, lang: lang))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Toggle(
                L10n.t("Menu Bar", "В строке", lang: lang),
                isOn: Binding(
                    get: { isInMenuBar },
                    set: { newValue in
                        settings.setInMenuBar(newValue, for: row.id)
                        onChanged(false)
                    }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .help(L10n.t("Show in menu bar", "Показывать в строке меню", lang: lang))

            Menu {
                Button(L10n.t("Configure…", "Настроить…", lang: lang)) {
                    detailTarget = ProviderDetailTarget(
                        providerID: row.id,
                        isAddingNew: false
                    )
                }

                Divider()

                Button(role: .destructive) {
                    settings.removeProvider(row.id)
                    onChanged(false)
                } label: {
                    Text(L10n.t("Remove", "Удалить", lang: lang))
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(dropTargetID == row.id ? Color.accentColor.opacity(0.14) : Color.clear)
        )
        .contentShape(Rectangle())
        .draggable(row.id)
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let sourceID = droppedIDs.first, sourceID != row.id else { return false }
            settings.moveProvider(sourceID, to: row.id)
            onChanged(false)
            return true
        } isTargeted: { targeted in
            dropTargetID = targeted ? row.id : (dropTargetID == row.id ? nil : dropTargetID)
        }
    }

    private func statusDotColor(for row: ConnectionReading) -> Color {
        switch row.connection {
        case "connected":
            return .green
        case "signInRequired", "stale", "error":
            return .orange
        default:
            return Color(nsColor: .tertiaryLabelColor)
        }
    }
}

private enum CredentialSourceMode: String, CaseIterable {
    case autoDetect
    case manual
}

/// Unified in-window drill-down screen (`< Providers`) for adding or configuring any provider.
private struct ProviderDetailView: View {
    let initialRow: ConnectionReading
    let isAddingNew: Bool
    let language: AppLanguage
    let setupActions: ProviderSetupActions?
    let onCancel: () -> Void
    let onCommit: (_ shouldAdd: Bool) -> Void

    @State private var currentRow: ConnectionReading
    @State private var spec: ProviderSetupSpec
    @State private var sourceMode: CredentialSourceMode
    @State private var apiKeyInput: String = ""
    @State private var endpointInput: String
    @State private var isProbing = false
    @State private var feedbackMessage: String?
    @State private var isErrorFeedback = false

    init(
        initialRow: ConnectionReading,
        isAddingNew: Bool,
        language: AppLanguage,
        setupActions: ProviderSetupActions?,
        onCancel: @escaping () -> Void,
        onCommit: @escaping (_ shouldAdd: Bool) -> Void
    ) {
        self.initialRow = initialRow
        self.isAddingNew = isAddingNew
        self.language = language
        self.setupActions = setupActions
        self.onCancel = onCancel
        self.onCommit = onCommit

        let loadedSpec = setupActions?.setupSpec(initialRow.id) ?? ProviderSetupSpec.make(for: initialRow.id)
        _currentRow = State(initialValue: initialRow)
        _spec = State(initialValue: loadedSpec)
        _sourceMode = State(initialValue: loadedSpec.hasStoredAPIKey ? .manual : .autoDetect)
        _endpointInput = State(initialValue: loadedSpec.storedEndpointURL ?? loadedSpec.defaultEndpointURL ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    onCancel()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text(L10n.t("Providers", "Провайдеры", lang: language))
                            .font(.body)
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.accentColor)

                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            Divider()

            Form {
                Section {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.35))
                            ProviderIconView(providerID: QuotaPresentation.iconID(for: currentRow.id), size: 20)
                        }
                        .frame(width: 36, height: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(currentRow.name)
                                .font(.headline)
                            HStack(spacing: 5) {
                                if isProbing {
                                    ProgressView()
                                        .controlSize(.mini)
                                    Text(L10n.t("Checking…", "Проверка…", lang: language))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Circle()
                                        .fill(statusDotColor)
                                        .frame(width: 7, height: 7)
                                    Text(L10n.connectionStatus(currentRow.connection, plan: currentRow.plan, lang: language))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Spacer()
                    }
                    .padding(.vertical, 2)
                }

                Section(L10n.t("Connection", "Подключение", lang: language)) {
                    if spec.supportsManualAPIKey {
                        LabeledContent(L10n.t("Source", "Источник", lang: language)) {
                            Picker("", selection: $sourceMode) {
                                Text(L10n.t("Auto-detect", "Автопоиск", lang: language))
                                    .tag(CredentialSourceMode.autoDetect)
                                Text(L10n.t("Manual (Keychain)", "Вручную (Keychain)", lang: language))
                                    .tag(CredentialSourceMode.manual)
                            }
                            .labelsHidden()
                            .pickerStyle(.radioGroup)
                            .horizontalRadioGroupLayout()
                        }
                    }

                    if spec.supportsManualAPIKey && sourceMode == .manual {
                        if spec.supportsEndpointURL {
                            TextField(
                                L10n.t("Endpoint URL", "Адрес (URL)", lang: language),
                                text: $endpointInput,
                                prompt: Text(spec.defaultEndpointURL ?? "https://")
                            )
                            if !spec.suggestedEndpoints.isEmpty {
                                HStack(spacing: 8) {
                                    Spacer()
                                    ForEach(spec.suggestedEndpoints, id: \.self) { preset in
                                        Button(preset.replacingOccurrences(of: "https://", with: "")) {
                                            endpointInput = preset
                                        }
                                        .buttonStyle(.link)
                                        .font(.caption)
                                    }
                                }
                            }
                        }

                        SecureField(
                            L10n.t("API Key", "API-ключ", lang: language),
                            text: $apiKeyInput,
                            prompt: Text(
                                spec.hasStoredAPIKey
                                    ? L10n.t("Stored in Keychain (enter to replace)", "Сохранён в Keychain (введите для замены)", lang: language)
                                    : L10n.t("Paste API key", "Вставьте API-ключ", lang: language)
                            )
                        )

                        if spec.hasStoredAPIKey {
                            HStack {
                                Text(L10n.t("Saved in macOS Keychain", "Сохранён в связке ключей macOS", lang: language))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(role: .destructive) {
                                    setupActions?.clearCredentials(currentRow.id)
                                    apiKeyInput = ""
                                    spec = setupActions?.setupSpec(currentRow.id) ?? ProviderSetupSpec.make(for: currentRow.id)
                                    feedbackMessage = L10n.t("Key removed from Keychain.", "Ключ удалён из Keychain.", lang: language)
                                    isErrorFeedback = false
                                } label: {
                                    Text(L10n.t("Clear Key", "Удалить ключ", lang: language))
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.small)
                            }
                        }
                    } else {
                        Text(L10n.providerSetupGuide(for: currentRow.id, lang: language))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let cmd = spec.cliCommandHint {
                            LabeledContent(L10n.t("Sign-in command", "Команда входа", lang: language)) {
                                Text(cmd)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            if let feedbackMessage {
                Text(feedbackMessage)
                    .font(.caption)
                    .foregroundStyle(isErrorFeedback ? .red : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }

            HStack {
                Button(L10n.t("Test Connection", "Проверить", lang: language)) {
                    Task { await runProbe(saveManualFirst: true) }
                }
                .disabled(isProbing)

                Spacer()

                Button(L10n.t("Cancel", "Отмена", lang: language)) {
                    onCancel()
                }

                Button(
                    isAddingNew
                        ? L10n.t("Add", "Добавить", lang: language)
                        : L10n.t("Done", "Готово", lang: language)
                ) {
                    if persistManualIfNeeded() {
                        onCommit(isAddingNew)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isProbing)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .task(id: initialRow.id) {
            if isAddingNew {
                await runProbe(saveManualFirst: false)
            }
        }
    }

    private var statusDotColor: Color {
        switch currentRow.connection {
        case "connected":
            return .green
        case "signInRequired", "stale", "error":
            return .orange
        default:
            return Color(nsColor: .tertiaryLabelColor)
        }
    }

    @discardableResult
    private func persistManualIfNeeded() -> Bool {
        guard spec.supportsManualAPIKey else { return true }
        if sourceMode == .autoDetect {
            if spec.hasStoredAPIKey {
                setupActions?.clearCredentials(currentRow.id)
                spec = setupActions?.setupSpec(currentRow.id) ?? ProviderSetupSpec.make(for: currentRow.id)
            }
            return true
        }
        let trimmedKey = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpointToSave: String? = spec.supportsEndpointURL ? endpointInput : nil
        do {
            try setupActions?.saveCredentials(
                currentRow.id,
                trimmedKey.isEmpty ? nil : trimmedKey,
                endpointToSave
            )
            apiKeyInput = ""
            spec = setupActions?.setupSpec(currentRow.id) ?? ProviderSetupSpec.make(for: currentRow.id)
            return true
        } catch {
            feedbackMessage = error.localizedDescription
            isErrorFeedback = true
            return false
        }
    }

    private func runProbe(saveManualFirst: Bool) async {
        if saveManualFirst, !persistManualIfNeeded() {
            return
        }
        isProbing = true
        feedbackMessage = nil
        isErrorFeedback = false
        if let probed = await setupActions?.probeProvider(currentRow.id) {
            currentRow = probed
            if probed.connection == "connected" {
                feedbackMessage = L10n.t(
                    "Connection verified.",
                    "Подключение подтверждено.",
                    lang: language
                )
                isErrorFeedback = false
            } else {
                feedbackMessage = L10n.connectionStatus(probed.connection, plan: probed.plan, lang: language)
                isErrorFeedback = true
            }
        }
        isProbing = false
    }
}

@MainActor
private enum AboutAssets {
    private static var fontsRegistered = false

    static func registerBundledFontsIfNeeded() {
        guard !fontsRegistered else { return }
        fontsRegistered = true

        let candidates: [URL?] = [
            Bundle.main.url(
                forResource: "EBGaramond-Variable",
                withExtension: "ttf",
                subdirectory: "Fonts/EBGaramond"
            ),
            Bundle.main.resourceURL?.appendingPathComponent("Fonts/EBGaramond/EBGaramond-Variable.ttf"),
            Bundle.module.url(
                forResource: "EBGaramond-Variable",
                withExtension: "ttf",
                subdirectory: "Fonts/EBGaramond"
            ),
            Bundle.main.url(
                forResource: "EBGaramond-Italic-Variable",
                withExtension: "ttf",
                subdirectory: "Fonts/EBGaramond"
            ),
            Bundle.main.resourceURL?.appendingPathComponent("Fonts/EBGaramond/EBGaramond-Italic-Variable.ttf"),
            Bundle.module.url(
                forResource: "EBGaramond-Italic-Variable",
                withExtension: "ttf",
                subdirectory: "Fonts/EBGaramond"
            )
        ]

        var seen = Set<String>()
        for case let url? in candidates {
            guard seen.insert(url.path).inserted,
                  FileManager.default.fileExists(atPath: url.path)
            else {
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func loadCaravaggioImage() -> NSImage? {
        let candidates: [URL?] = [
            Bundle.main.url(
                forResource: "caravaggio-incredulity-of-saint-thomas",
                withExtension: "jpg",
                subdirectory: "Images"
            ),
            Bundle.main.resourceURL?.appendingPathComponent("Images/caravaggio-incredulity-of-saint-thomas.jpg"),
            Bundle.module.url(
                forResource: "caravaggio-incredulity-of-saint-thomas",
                withExtension: "jpg",
                subdirectory: "Images"
            )
        ]

        for case let url? in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let image = NSImage(contentsOf: url) {
                return image
            }
        }
        return nil
    }

    static func ebGaramondOldstyleFont(size: CGFloat) -> Font {
        registerBundledFontsIfNeeded()
        guard let base = NSFont(name: "EBGaramond-Regular", size: size) else {
            return .custom("EBGaramond-Regular", size: size)
        }
        let descriptor = base.fontDescriptor.addingAttributes([
            .featureSettings: [
                [
                    NSFontDescriptor.FeatureKey.typeIdentifier: kNumberCaseType,
                    NSFontDescriptor.FeatureKey.selectorIdentifier: kLowerCaseNumbersSelector
                ]
            ]
        ])
        if let configured = NSFont(descriptor: descriptor, size: size) {
            return Font(configured)
        }
        return .custom("EBGaramond-Regular", size: size)
    }

    static func loadGitHubIcon() -> NSImage? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "github", withExtension: "svg", subdirectory: "Icons"),
            Bundle.main.resourceURL?.appendingPathComponent("Icons/github.svg"),
            Bundle.module.url(forResource: "github", withExtension: "svg", subdirectory: "Icons")
        ]
        for case let url? in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let image = NSImage(contentsOf: url) {
                image.isTemplate = true
                return image
            }
        }
        return nil
    }

    nonisolated static func fetchGitHubStarCount() async -> Int? {
        guard let url = URL(
            string: "https://api.github.com/repos/serebracode/Infer-digitum-tuum-huc"
        ) else {
            return nil
        }
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Inferro", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let count = json["stargazers_count"] as? Int
            else {
                return nil
            }
            return count
        } catch {
            return nil
        }
    }
}

private struct GitHubStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 12 * sx, y: 3 * sy))
        path.addLine(to: CGPoint(x: 14.8 * sx, y: 8.7 * sy))
        path.addLine(to: CGPoint(x: 21.0 * sx, y: 9.6 * sy))
        path.addLine(to: CGPoint(x: 16.5 * sx, y: 14.0 * sy))
        path.addLine(to: CGPoint(x: 17.6 * sx, y: 20.2 * sy))
        path.addLine(to: CGPoint(x: 12.0 * sx, y: 17.3 * sy))
        path.addLine(to: CGPoint(x: 6.4 * sx, y: 20.2 * sy))
        path.addLine(to: CGPoint(x: 7.5 * sx, y: 14.0 * sy))
        path.addLine(to: CGPoint(x: 3.0 * sx, y: 9.6 * sy))
        path.addLine(to: CGPoint(x: 9.2 * sx, y: 8.7 * sy))
        path.closeSubpath()
        return path
    }
}

private struct AboutSettingsTab: View {
    private static let githubRepoURL = URL(
        string: "https://github.com/serebracode/Infer-digitum-tuum-huc"
    )!
    private static let paintingSourceURL = URL(
        string: "https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg"
    )!

    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var settings: InferSettingsStore
    let updateResult: UpdateCheckResult?
    let isCheckingUpdates: Bool
    let isDownloadingUpdate: Bool
    let updateDownloadStatus: String?
    let updateDownloadIsError: Bool
    let onCheckForUpdates: () -> Void
    let onDownloadUpdate: () -> Void
    let onChanged: (_ needsRefresh: Bool) -> Void

    @State private var paintingImage: NSImage?
    @State private var githubIcon: NSImage?
    @State private var starCount: Int?
    @State private var isCaptionHovered = false
    @State private var isStarButtonHovered = false

    private var language: AppLanguage { settings.language }

    private var versionTitle: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "Inferro v\(short)"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            Text(versionTitle)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)

            Text("Infer digitum tuum huc")
                .font(.custom("EBGaramond-Regular", size: 30))
                .foregroundStyle(.primary)
                .padding(.top, 12)

            Text("Ioannes 20, 27")
                .font(AboutAssets.ebGaramondOldstyleFont(size: 17))
                .foregroundStyle(.primary.opacity(0.88))
                .padding(.top, 4)

            if let paintingImage {
                Image(nsImage: paintingImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 368, height: 272)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(.top, 24)
            }

            Button {
                NSWorkspace.shared.open(Self.paintingSourceURL)
            } label: {
                Text("Caravaggio, The Incredulity of Saint Thomas, c. 1601–1602")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(isCaptionHovered ? .primary : .secondary)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isCaptionHovered = hovering
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .padding(.top, 8)

            Button {
                NSWorkspace.shared.open(Self.githubRepoURL)
            } label: {
                githubStarButtonContent
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isStarButtonHovered = hovering
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .padding(.top, 36)
            .padding(.bottom, 12)

            if case let .updateAvailable(_, latest, _, downloadURL, assetSHA256, _) = updateResult {
                HStack(spacing: 8) {
                    Text(L10n.t(
                        "Version \(latest) is available",
                        "Доступна версия \(latest)",
                        lang: language
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                    Button(
                        (downloadURL != nil && assetSHA256 != nil)
                            ? L10n.t("Download & Verify", "Скачать и проверить", lang: language)
                            : L10n.t("Open Release", "Открыть релиз", lang: language)
                    ) {
                        onDownloadUpdate()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
                    .disabled(isDownloadingUpdate)
                }
                .padding(.top, 12)
            }

            if let updateDownloadStatus {
                Text(updateDownloadStatus)
                    .font(.system(size: 11))
                    .foregroundStyle(updateDownloadIsError ? Color.red : Color.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
                    .padding(.top, 6)
            }

            Spacer(minLength: 16)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            AboutAssets.registerBundledFontsIfNeeded()
            if paintingImage == nil {
                paintingImage = AboutAssets.loadCaravaggioImage()
            }
            if githubIcon == nil {
                githubIcon = AboutAssets.loadGitHubIcon()
            }
        }
        .task {
            starCount = await AboutAssets.fetchGitHubStarCount()
        }
        .onDisappear {
            if isCaptionHovered {
                isCaptionHovered = false
                NSCursor.pop()
            }
            if isStarButtonHovered {
                isStarButtonHovered = false
                NSCursor.pop()
            }
        }
    }

    private var githubStarButtonContent: some View {
        let isDark = colorScheme == .dark
        let foreground = isDark
            ? Color(red: 0.92, green: 0.92, blue: 0.94)
            : Color(red: 0.20, green: 0.20, blue: 0.20)
        let border = isDark
            ? Color.white.opacity(0.22)
            : Color(red: 0.788, green: 0.788, blue: 0.812) // #C9C9CF
        let starGold = Color(red: 0.918, green: 0.702, blue: 0.031) // #EAB308

        let backgroundFill: AnyShapeStyle = {
            if isDark {
                if isStarButtonHovered {
                    return AnyShapeStyle(Color(red: 0.26, green: 0.26, blue: 0.28))
                }
                return AnyShapeStyle(LinearGradient(
                    colors: [
                        Color(red: 0.23, green: 0.23, blue: 0.25),
                        Color(red: 0.16, green: 0.16, blue: 0.18)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ))
            } else {
                if isStarButtonHovered {
                    return AnyShapeStyle(Color(red: 0.969, green: 0.969, blue: 0.973)) // #F7F7F8
                }
                return AnyShapeStyle(LinearGradient(
                    colors: [
                        Color.white, // #FFFFFF
                        Color(red: 0.933, green: 0.933, blue: 0.933) // #EEEEEE
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ))
            }
        }()

        return HStack(spacing: 7) {
            if let githubIcon {
                Image(nsImage: githubIcon)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(foreground)
            }

            GitHubStarShape()
                .fill(starGold)
                .overlay(
                    GitHubStarShape()
                        .stroke(starGold, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
                )
                .frame(width: 16, height: 16)

            Text(starCount.map(String.init) ?? "—")
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .foregroundStyle(foreground)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 31)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(backgroundFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(border, lineWidth: 1)
        )
    }
}
