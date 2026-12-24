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
                    L10n.t("View", "Вид", lang: lang),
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
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()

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
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()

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
    @State private var configuringProvider: ConnectionReading?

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
                                settings.addProvider(candidate.id)
                                onChanged(true)
                            } label: {
                                let suffix = candidate.installed == true
                                    ? L10n.t(" · Detected", " · Найден", lang: lang)
                                    : ""
                                Text("\(candidate.name)\(suffix)")
                            }
                        }
                    } label: {
                        Text(L10n.t("Add Provider…", "Добавить провайдер…", lang: lang))
                    }
                    .fixedSize()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            }
        }
        .sheet(item: $configuringProvider) { row in
            ProviderSetupSheet(
                row: row,
                language: lang,
                onRefresh: {
                    onChanged(true)
                }
            )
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

            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.body)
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
                    configuringProvider = row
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

private struct ProviderSetupSheet: View {
    let row: ConnectionReading
    let language: AppLanguage
    let onRefresh: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.35))
                    ProviderIconView(providerID: QuotaPresentation.iconID(for: row.id), size: 20)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name)
                        .font(.headline)
                    Text(L10n.connectionStatus(row.connection, plan: row.plan, lang: language))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text(L10n.providerSetupGuide(for: row.id, lang: language))
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(L10n.t("Check Again", "Проверить", lang: language)) {
                    onRefresh()
                    dismiss()
                }
                Button(L10n.t("Done", "Готово", lang: language)) {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 360)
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
        VStack(spacing: 16) {
            Spacer(minLength: 12)

            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(spacing: 4) {
                Text("Inferro")
                    .font(.title3.weight(.semibold))
                Text(versionString)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text(L10n.t(
                "Local, read-only macOS menu bar monitor for AI service quotas.",
                "Локальный монитор квот AI-сервисов для строки меню macOS.",
                lang: language
            ))
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 340)

            VStack(spacing: 6) {
                Text(L10n.t(
                    "Denis Serebryakov · MIT License",
                    "Денис Серебряков · Лицензия MIT",
                    lang: language
                ))
                .font(.subheadline)
                .foregroundStyle(.secondary)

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
                .font(.subheadline)
            }

            Spacer(minLength: 12)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
