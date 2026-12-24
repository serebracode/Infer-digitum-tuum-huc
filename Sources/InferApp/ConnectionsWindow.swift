import AppKit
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

/// Native macOS Settings window using `NSToolbar` with `.preference` style
/// (no overlapping SwiftUI TabView bar) and three tabs: General, Providers, About.
@MainActor
final class ConnectionsWindow: NSObject, NSToolbarDelegate {
    private var window: NSWindow?
    private var toolbar: NSToolbar?
    private let viewModel = SettingsViewModel()

    func show(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        onTestNotification: @escaping () async -> String,
        onSettingsChanged: @escaping (_ needsRefresh: Bool) -> Void
    ) {
        viewModel.update(
            rows: rows,
            settings: settings,
            notificationsDenied: notificationsDenied,
            onTestNotification: onTestNotification,
            onSettingsChanged: { [weak self] needsRefresh in
                self?.syncWindowChrome()
                onSettingsChanged(needsRefresh)
            }
        )

        if window == nil {
            let root = SettingsRootView(model: viewModel)
            let hosting = NSHostingController(rootView: root)
            let w = NSWindow(contentViewController: hosting)
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.setContentSize(NSSize(width: 480, height: 470))
            w.isReleasedWhenClosed = false
            w.toolbarStyle = .preference

            let tb = NSToolbar(identifier: NSToolbar.Identifier("inferro.settings.toolbar"))
            tb.delegate = self
            tb.displayMode = .iconAndLabel
            tb.allowsUserCustomization = false
            tb.selectedItemIdentifier = viewModel.selectedTab.toolbarIdentifier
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
        viewModel.readings = rows
        viewModel.settings = settings
        viewModel.notificationsDenied = notificationsDenied
        syncWindowChrome()
    }

    private func syncWindowChrome() {
        guard let settings = viewModel.settings else { return }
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
        let lang = viewModel.settings?.language ?? .en
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.title(lang: lang)
        item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: item.label)
        item.target = self
        item.action = #selector(selectTab(_:))
        return item
    }

    @objc private func selectTab(_ sender: NSToolbarItem) {
        guard let tab = SettingsTab.allCases.first(where: { $0.toolbarIdentifier == sender.itemIdentifier }) else {
            return
        }
        viewModel.selectedTab = tab
        syncWindowChrome()
    }
}

@MainActor
private final class SettingsViewModel: ObservableObject {
    @Published var selectedTab: SettingsTab = .general
    @Published var readings: [ConnectionReading] = []
    @Published var settings: InferSettingsStore?
    @Published var notificationsDenied: Bool = false
    @Published var testNotificationStatus: String?
    var onTestNotification: (() async -> String)?
    var onSettingsChanged: ((_ needsRefresh: Bool) -> Void)?

    func update(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        onTestNotification: @escaping () async -> String,
        onSettingsChanged: @escaping (_ needsRefresh: Bool) -> Void
    ) {
        self.readings = rows
        self.settings = settings
        self.notificationsDenied = notificationsDenied
        self.onTestNotification = onTestNotification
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
                        testStatus: model.testNotificationStatus,
                        onTestNotification: {
                            Task {
                                if let runner = model.onTestNotification {
                                    model.testNotificationStatus = await runner()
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
                        onChanged: { needsRefresh in
                            model.onSettingsChanged?(needsRefresh)
                        }
                    )
                case .about:
                    AboutSettingsTab(language: settings.language)
                }
            }
            .frame(width: 480, height: 470)
        } else {
            EmptyView()
        }
    }
}

private struct GeneralSettingsTab: View {
    private static let thresholdOptions: [Int] = [10, 15, 20, 25, 30]

    @ObservedObject var settings: InferSettingsStore
    let notificationsDenied: Bool
    let testStatus: String?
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

                Picker(
                    L10n.t("Display mode", "Режим отображения", lang: lang),
                    selection: Binding(
                        get: { settings.menuBarDisplayMode },
                        set: { newValue in
                            settings.menuBarDisplayMode = newValue
                            onChanged(false)
                        }
                    )
                ) {
                    Text(L10n.t("Always expanded", "Постоянно", lang: lang))
                        .tag(MenuBarDisplayMode.alwaysExpanded)
                    Text(L10n.t("Compact (hover)", "Компактный (по наведению)", lang: lang))
                        .tag(MenuBarDisplayMode.compactHover)
                }
                .pickerStyle(.menu)

                Picker(
                    L10n.t("Quota values", "Значения квот", lang: lang),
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
                .pickerStyle(.segmented)

                Toggle(
                    L10n.t("Show % sign", "Показывать знак %", lang: lang),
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
            }

            Section(L10n.t("Notifications", "Уведомления", lang: lang)) {
                Toggle(
                    L10n.t("5-hour limits", "5-часовые лимиты", lang: lang),
                    isOn: Binding(
                        get: { settings.alertSettings.sessionEnabled },
                        set: { newValue in
                            settings.alertSettings.sessionEnabled = newValue
                            onChanged(false)
                        }
                    )
                )

                Toggle(
                    L10n.t("Weekly limits", "Недельные лимиты", lang: lang),
                    isOn: Binding(
                        get: { settings.alertSettings.weeklyEnabled },
                        set: { newValue in
                            settings.alertSettings.weeklyEnabled = newValue
                            onChanged(false)
                        }
                    )
                )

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

                HStack {
                    if notificationsDenied {
                        ProviderWarningIcon(size: 12)
                        Text(L10n.t(
                            "Disabled in System Settings",
                            "Отключено в Системных настройках",
                            lang: lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Spacer()
                        Button(L10n.t("Open Settings", "Открыть", lang: lang)) {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    } else {
                        Text(testStatus ?? L10n.t(
                            "Test notification",
                            "Проверить уведомление",
                            lang: lang
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        Spacer()
                        Button(L10n.t("Test", "Проверить", lang: lang)) {
                            onTestNotification()
                        }
                        .controlSize(.small)
                        .disabled(!settings.isRunningFromAppBundle)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ProvidersSettingsTab: View {
    let readings: [ConnectionReading]
    @ObservedObject var settings: InferSettingsStore
    let onChanged: (_ needsRefresh: Bool) -> Void
    @State private var dropTargetID: String?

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
        Form {
            Section(L10n.t("Active Providers", "Активные провайдеры", lang: lang)) {
                if activeRows.isEmpty {
                    Text(L10n.t(
                        "No active providers. Click Add… to connect a service.",
                        "Нет активных провайдеров. Нажмите «Добавить…», чтобы подключить сервис.",
                        lang: lang
                    ))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                } else {
                    HStack(spacing: 8) {
                        Text(L10n.t("Provider", "Провайдер", lang: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(L10n.t("Order", "Порядок", lang: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .center)
                        Text(L10n.t("Menu bar", "В строке", lang: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 60, alignment: .center)
                        Spacer()
                            .frame(width: 24)
                    }

                    ForEach(Array(activeRows.enumerated()), id: \.element.id) { index, row in
                        providerRow(row, index: index, total: activeRows.count)
                    }
                }

                HStack {
                    Menu {
                        ForEach(availableToAdd) { candidate in
                            Button {
                                settings.addProvider(candidate.id)
                                onChanged(true)
                            } label: {
                                let suffix = candidate.installed == true
                                    ? L10n.t(" · detected", " · найден", lang: lang)
                                    : ""
                                Text("\(candidate.name)\(suffix)")
                            }
                        }
                    } label: {
                        Label(L10n.t("Add…", "Добавить…", lang: lang), systemImage: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(availableToAdd.isEmpty)

                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .formStyle(.grouped)
    }

    private func providerRow(_ row: ConnectionReading, index: Int, total: Int) -> some View {
        let isInMenuBar = settings.menuBarProviderIDs.contains(row.id)
        let visibleIDs = activeRows.map(\.id)

        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .help(L10n.t("Drag to reorder", "Перетащите для изменения порядка", lang: lang))

            ProviderIconView(providerID: QuotaPresentation.iconID(for: row.id), size: 16)

            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                    .font(.body)
                Text(L10n.connectionStatus(row.connection, plan: row.plan, lang: lang))
                    .font(.caption)
                    .foregroundStyle(statusColor(for: row))
            }

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                Button {
                    settings.moveProvider(row.id, by: -1, within: visibleIDs)
                    onChanged(false)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .help(L10n.t("Move up", "Поднять выше", lang: lang))

                Button {
                    settings.moveProvider(row.id, by: 1, within: visibleIDs)
                    onChanged(false)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index >= total - 1)
                .help(L10n.t("Move down", "Опустить ниже", lang: lang))
            }
            .frame(width: 48)

            Toggle("", isOn: Binding(
                get: { isInMenuBar },
                set: { newValue in
                    settings.setInMenuBar(newValue, for: row.id)
                    onChanged(false)
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .frame(width: 60, alignment: .center)

            Button {
                settings.removeProvider(row.id)
                onChanged(false)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 20)
            }
            .buttonStyle(.borderless)
            .help(L10n.t("Remove provider", "Убрать провайдер", lang: lang))
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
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

    private func statusColor(for row: ConnectionReading) -> Color {
        switch row.connection {
        case "signInRequired", "stale", "error":
            return .orange
        default:
            return .secondary
        }
    }
}

private struct AboutSettingsTab: View {
    let language: AppLanguage

    private var versionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return L10n.t("Version \(short) (\(build))", "Версия \(short) (\(build))", lang: language)
    }

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 8)

            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)

            VStack(spacing: 4) {
                Text("Inferro")
                    .font(.title2.weight(.semibold))
                Text("Infer digitum tuum huc")
                    .font(.subheadline.italic())
                    .foregroundStyle(.secondary)
                Text(versionString)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Text(L10n.t(
                "Local, read-only macOS menu bar monitor for AI service quotas. No model generations, no telemetry, no local server.",
                "Локальный монитор квот AI-сервисов для строки меню macOS. Без генерации запросов, телеметрии и собственного сервера.",
                lang: language
            ))
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 360)

            Divider()
                .frame(maxWidth: 320)

            VStack(spacing: 6) {
                Text(L10n.t(
                    "Design & Product: Denis Serebryakov",
                    "Дизайн и разработка: Денис Серебряков",
                    lang: language
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                Text("License: MIT · Built with QuotaCore")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                HStack(spacing: 16) {
                    Link(
                        "GitHub",
                        destination: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc")!
                    )
                    Link(
                        L10n.t("Releases", "Релизы", lang: language),
                        destination: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest")!
                    )
                }
                .font(.caption)
                .padding(.top, 2)
            }

            Spacer(minLength: 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
