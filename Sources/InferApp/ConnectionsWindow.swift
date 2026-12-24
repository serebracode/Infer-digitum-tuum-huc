import AppKit
import QuotaCore
import SwiftUI

/// Native macOS Settings window for providers, order, notifications, display mode,
/// refresh cadence, and optional launch at login.
@MainActor
final class ConnectionsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var lastFrame: NSRect?
    private let viewModel = SettingsViewModel()

    func show(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        onSettingsChanged: @escaping (_ needsRefresh: Bool) -> Void
    ) {
        viewModel.update(
            rows: rows,
            settings: settings,
            notificationsDenied: notificationsDenied,
            onSettingsChanged: onSettingsChanged
        )

        if window == nil {
            let root = SettingsRootView(model: viewModel)
            let hosting = NSHostingController(rootView: root)
            let w = NSWindow(contentViewController: hosting)
            w.title = "Настройки Inferro"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 500, height: 620))
            w.minSize = NSSize(width: 440, height: 480)
            w.isReleasedWhenClosed = false
            w.delegate = self
            if let lastFrame {
                w.setFrame(lastFrame, display: false)
            } else {
                w.center()
            }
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
        guard window != nil else { return }
        viewModel.readings = rows
        viewModel.settings = settings
        viewModel.notificationsDenied = notificationsDenied
    }

    func windowWillClose(_ notification: Notification) {
        if let closedWindow = notification.object as? NSWindow, closedWindow === window {
            lastFrame = closedWindow.frame
            closedWindow.delegate = nil
            window = nil
            viewModel.readings = []
            viewModel.settings = nil
            viewModel.onSettingsChanged = nil
        }
    }
}

@MainActor
private final class SettingsViewModel: ObservableObject {
    @Published var readings: [ConnectionReading] = []
    @Published var settings: InferSettingsStore?
    @Published var notificationsDenied: Bool = false
    var onSettingsChanged: ((_ needsRefresh: Bool) -> Void)?

    func update(
        rows: [ConnectionReading],
        settings: InferSettingsStore,
        notificationsDenied: Bool,
        onSettingsChanged: @escaping (_ needsRefresh: Bool) -> Void
    ) {
        self.readings = rows
        self.settings = settings
        self.notificationsDenied = notificationsDenied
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
    let onChanged: (_ needsRefresh: Bool) -> Void
    @State private var dropTargetID: String?

    private var orderedRows: [ConnectionReading] {
        let byID = Dictionary(uniqueKeysWithValues: readings.map { ($0.id, $0) })
        let order = QuotaPresentation.normalizedOrder(settings.providerOrder, knownIDs: readings.map(\.id))
        return order.compactMap { byID[$0] }
    }

    var body: some View {
        Form {
            providersSection
            notificationsSection
            generalSection
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, minHeight: 480)
    }

    private var providersSection: some View {
        Section {
            HStack(spacing: 8) {
                Text("Провайдер")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Порядок")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .center)
                Text("В списке")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .center)
                Text("В строке")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .center)
            }

            ForEach(Array(orderedRows.enumerated()), id: \.element.id) { index, row in
                providerRow(row, index: index, total: orderedRows.count)
            }
        } header: {
            Text("Провайдеры")
        } footer: {
            Text("Перетаскивайте строки или используйте стрелки ↑↓, чтобы задать порядок в строке меню и списке. «В списке» включает отслеживание; «В строке» выводит компактный блок.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func providerRow(_ row: ConnectionReading, index: Int, total: Int) -> some View {
        let isTracked = settings.enabledProviderIDs.contains(row.id)
        let isInMenuBar = settings.menuBarProviderIDs.contains(row.id) && isTracked
        let visibleIDs = orderedRows.map(\.id)

        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .help("Перетащите для изменения порядка")

            ProviderIconView(providerID: QuotaPresentation.iconID(for: row.id), size: 15)
                .opacity(row.installed == false ? 0.45 : 1.0)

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
                        .frame(width: 22, height: 20)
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
                        .frame(width: 22, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index >= total - 1)
                .help("Опустить ниже")
            }
            .frame(width: 52)

            Toggle("", isOn: Binding(
                get: { isTracked },
                set: { newValue in
                    settings.setEnabled(newValue, for: row.id)
                    onChanged(newValue)
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .frame(width: 64, alignment: .center)

            Toggle("", isOn: Binding(
                get: { isInMenuBar },
                set: { newValue in
                    settings.setInMenuBar(newValue, for: row.id)
                    onChanged(false)
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .disabled(!isTracked)
            .frame(width: 64, alignment: .center)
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
                "5-часовые лимиты",
                isOn: Binding(
                    get: { settings.alertSettings.sessionEnabled },
                    set: { newValue in
                        settings.alertSettings.sessionEnabled = newValue
                        onChanged(false)
                    }
                )
            )

            Toggle(
                "Недельные лимиты",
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

            if notificationsDenied {
                HStack(spacing: 6) {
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
                        ? "Постоянно показывает ряд выбранных провайдеров (верх — 5 ч, низ — неделя)."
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
