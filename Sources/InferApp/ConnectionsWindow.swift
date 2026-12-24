import AppKit
import QuotaCore
import SwiftUI

/// Native macOS Settings window for active providers (with standard + / − add/remove),
/// drag-and-drop ordering, notifications, display mode, refresh cadence, and launch at login.
@MainActor
final class ConnectionsWindow: NSObject {
    private var window: NSWindow?
    private let viewModel = SettingsViewModel()

    func show(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        onTestNotification: @escaping () -> Void,
        onSettingsChanged: @escaping (_ needsRefresh: Bool) -> Void
    ) {
        viewModel.update(
            rows: rows,
            settings: settings,
            notificationsDenied: notificationsDenied,
            onTestNotification: onTestNotification,
            onSettingsChanged: onSettingsChanged
        )

        if window == nil {
            let root = SettingsRootView(model: viewModel)
            let hosting = NSHostingController(rootView: root)
            let w = NSWindow(contentViewController: hosting)
            w.title = "Настройки Inferro"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 480, height: 520))
            w.minSize = NSSize(width: 430, height: 420)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }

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
    }
}

@MainActor
private final class SettingsViewModel: ObservableObject {
    @Published var readings: [ConnectionReading] = []
    @Published var settings: InferSettingsStore?
    @Published var notificationsDenied: Bool = false
    var onTestNotification: (() -> Void)?
    var onSettingsChanged: ((_ needsRefresh: Bool) -> Void)?

    func update(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        onTestNotification: @escaping () -> Void,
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
            SettingsFormView(
                readings: model.readings,
                settings: settings,
                notificationsDenied: model.notificationsDenied,
                onTestNotification: { model.onTestNotification?() },
                onChanged: { needsRefresh in
                    model.onSettingsChanged?(needsRefresh)
                }
            )
        } else {
            EmptyView()
        }
    }
}

private struct SettingsFormView: View {
    private static let thresholdOptions: [Int] = [10, 15, 20, 25, 30]

    let readings: [ConnectionReading]
    @ObservedObject var settings: InferSettingsStore
    let notificationsDenied: Bool
    let onTestNotification: () -> Void
    let onChanged: (_ needsRefresh: Bool) -> Void
    @State private var dropTargetID: String?

    private var orderedAllRows: [ConnectionReading] {
        let byID = Dictionary(uniqueKeysWithValues: readings.map { ($0.id, $0) })
        let order = QuotaPresentation.normalizedOrder(settings.providerOrder, knownIDs: readings.map(\.id))
        return order.compactMap { byID[$0] }
    }

    /// Only providers currently added/active on this Mac.
    private var activeRows: [ConnectionReading] {
        orderedAllRows.filter { settings.enabledProviderIDs.contains($0.id) }
    }

    /// Providers not yet added, offered in the native macOS "+" menu.
    private var availableToAdd: [ConnectionReading] {
        orderedAllRows.filter { !settings.enabledProviderIDs.contains($0.id) }
    }

    var body: some View {
        Form {
            providersSection
            notificationsSection
            generalSection
        }
        .formStyle(.grouped)
        .frame(minWidth: 430, minHeight: 420)
    }

    private var providersSection: some View {
        Section {
            if activeRows.isEmpty {
                Text("Нет добавленных провайдеров. Нажмите «Добавить…», чтобы подключить сервис.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                HStack(spacing: 8) {
                    Text("Провайдер")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Порядок")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .center)
                    Text("В строке")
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
                            let suffix = candidate.installed == true ? " · найден" : ""
                            Text("\(candidate.name)\(suffix)")
                        }
                    }
                } label: {
                    Label("Добавить…", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(availableToAdd.isEmpty)

                Spacer()
            }
            .padding(.top, 2)
        } header: {
            Text("Провайдеры")
        } footer: {
            Text("Найденные на Маке сервисы добавляются автоматически. Перетаскивайте строки или используйте ↑↓, чтобы задать порядок; «В строке» выводит блок в строке меню.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func providerRow(_ row: ConnectionReading, index: Int, total: Int) -> some View {
        let isInMenuBar = settings.menuBarProviderIDs.contains(row.id)
        let visibleIDs = activeRows.map(\.id)

        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .help("Перетащите для изменения порядка")

            ProviderIconView(providerID: QuotaPresentation.iconID(for: row.id), size: 15)

            VStack(alignment: .leading, spacing: 1) {
                Text(row.name)
                    .font(.body)
                Text(statusText(for: row))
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
                .help("Поднять выше")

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
                .help("Опустить ниже")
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
            .help("Убрать провайдер")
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

    private var notificationsSection: some View {
        Section {
            Toggle(
                "5-часовые лимиты (S)",
                isOn: Binding(
                    get: { settings.alertSettings.sessionEnabled },
                    set: { newValue in
                        settings.alertSettings.sessionEnabled = newValue
                        onChanged(false)
                    }
                )
            )

            Toggle(
                "Недельные лимиты (W)",
                isOn: Binding(
                    get: { settings.alertSettings.weeklyEnabled },
                    set: { newValue in
                        settings.alertSettings.weeklyEnabled = newValue
                        onChanged(false)
                    }
                )
            )

            Picker(
                "Порог предупреждения (остаток)",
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
            .disabled(!settings.alertSettings.isAnyEnabled)

            HStack {
                if notificationsDenied {
                    ProviderWarningIcon(size: 12)
                    Text("Уведомления отключены в Системных настройках macOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Открыть") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                } else {
                    Text("Проверить доставку системного уведомления")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Проверить") {
                        onTestNotification()
                    }
                    .controlSize(.small)
                    .disabled(!settings.isRunningFromAppBundle)
                }
            }
        } header: {
            Text("Уведомления")
        } footer: {
            Text("Присылает системное уведомление один раз за цикл, когда остаток опускается до порога или до 0%.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var generalSection: some View {
        Section("Общие") {
            VStack(alignment: .leading, spacing: 4) {
                Picker(
                    "Строка меню",
                    selection: Binding(
                        get: { settings.menuBarDisplayMode },
                        set: { newValue in
                            settings.menuBarDisplayMode = newValue
                            onChanged(false)
                        }
                    )
                ) {
                    Text("Постоянно").tag(MenuBarDisplayMode.alwaysExpanded)
                    Text("Компактный").tag(MenuBarDisplayMode.compactHover)
                }
                .pickerStyle(.segmented)

                Text(
                    settings.menuBarDisplayMode == .alwaysExpanded
                        ? "Постоянно показывает ряд выбранных провайдеров с S/W."
                        : "Постоянно видна только иконка Inferro; при наведении курсора блок расширяется в ряд провайдеров."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Picker(
                "Отображение квот",
                selection: Binding(
                    get: { settings.valueMode },
                    set: { newValue in
                        settings.valueMode = newValue
                        onChanged(false)
                    }
                )
            ) {
                Text("Остаток %").tag(QuotaValueMode.remaining)
                Text("Расход %").tag(QuotaValueMode.used)
            }
            .pickerStyle(.segmented)

            Picker(
                "Автообновление",
                selection: Binding(
                    get: { settings.refreshCadence },
                    set: { newValue in
                        settings.refreshCadence = newValue
                        onChanged(false)
                    }
                )
            ) {
                ForEach(RefreshCadence.allCases) { option in
                    Text(option.title).tag(option)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Toggle(
                    "Запускать при входе в macOS",
                    isOn: Binding(
                        get: { settings.launchAtLoginEnabled },
                        set: { newValue in
                            settings.setLaunchAtLogin(newValue)
                        }
                    )
                )
                .disabled(!settings.isRunningFromAppBundle)

                if let message = settings.launchAtLoginMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func statusText(for row: ConnectionReading) -> String {
        switch row.connection {
        case "connected":
            if let plan = row.plan, !plan.isEmpty {
                return "Подключён · \(plan)"
            }
            return "Подключён"
        case "notDetected":
            return "Не найден"
        case "signInRequired":
            return "Нужен вход"
        case "stale":
            return "Нет связи (устарело)"
        case "error":
            return "Ошибка"
        case "refreshing":
            return "Обновление…"
        case "waiting":
            return "Ожидание…"
        case "disabled":
            return "Выключен"
        default:
            return row.connection
        }
    }

    private func statusColor(for row: ConnectionReading) -> Color {
        switch row.connection {
        case "connected":
            return .secondary
        case "signInRequired", "stale", "error":
            return .orange
        default:
            return .secondary
        }
    }
}
