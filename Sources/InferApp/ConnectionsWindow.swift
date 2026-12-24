import AppKit
import QuotaCore
import SwiftUI

/// Native macOS Settings window with three standard tabs:
/// General, Providers, and About.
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
            w.title = "Inferro Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.setContentSize(NSSize(width: 480, height: 470))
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
            SettingsTabContainer(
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

private struct SettingsTabContainer: View {
    let readings: [ConnectionReading]
    @ObservedObject var settings: InferSettingsStore
    let notificationsDenied: Bool
    let onTestNotification: () -> Void
    let onChanged: (_ needsRefresh: Bool) -> Void

    var body: some View {
        TabView {
            GeneralSettingsTab(
                settings: settings,
                notificationsDenied: notificationsDenied,
                onTestNotification: onTestNotification,
                onChanged: onChanged
            )
            .tabItem {
                Label("General", systemImage: "gearshape")
            }

            ProvidersSettingsTab(
                readings: readings,
                settings: settings,
                onChanged: onChanged
            )
            .tabItem {
                Label("Providers", systemImage: "square.stack.3d.up")
            }

            AboutSettingsTab()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .frame(width: 480, height: 470)
    }
}

private struct GeneralSettingsTab: View {
    private static let thresholdOptions: [Int] = [10, 15, 20, 25, 30]

    @ObservedObject var settings: InferSettingsStore
    let notificationsDenied: Bool
    let onTestNotification: () -> Void
    let onChanged: (_ needsRefresh: Bool) -> Void

    var body: some View {
        Form {
            Section("Menu Bar") {
                VStack(alignment: .leading, spacing: 4) {
                    Picker(
                        "Display mode",
                        selection: Binding(
                            get: { settings.menuBarDisplayMode },
                            set: { newValue in
                                settings.menuBarDisplayMode = newValue
                                onChanged(false)
                            }
                        )
                    ) {
                        Text("Always expanded").tag(MenuBarDisplayMode.alwaysExpanded)
                        Text("Compact (hover)").tag(MenuBarDisplayMode.compactHover)
                    }
                    .pickerStyle(.segmented)

                    Text(
                        settings.menuBarDisplayMode == .alwaysExpanded
                            ? "Always shows the strip of selected providers (5-hour top, weekly bottom)."
                            : "Shows only the compact mark at rest; expands inline on hover."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Picker(
                    "Quota values",
                    selection: Binding(
                        get: { settings.valueMode },
                        set: { newValue in
                            settings.valueMode = newValue
                            onChanged(false)
                        }
                    )
                ) {
                    Text("Remaining").tag(QuotaValueMode.remaining)
                    Text("Used").tag(QuotaValueMode.used)
                }
                .pickerStyle(.segmented)

                Toggle(
                    "Show % sign",
                    isOn: Binding(
                        get: { settings.showPercentSign },
                        set: { newValue in
                            settings.showPercentSign = newValue
                            onChanged(false)
                        }
                    )
                )
            }

            Section("Refresh & Startup") {
                Picker(
                    "Auto-refresh",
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
                        "Launch at login",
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

            Section {
                Toggle(
                    "5-hour limits",
                    isOn: Binding(
                        get: { settings.alertSettings.sessionEnabled },
                        set: { newValue in
                            settings.alertSettings.sessionEnabled = newValue
                            onChanged(false)
                        }
                    )
                )

                Toggle(
                    "Weekly limits",
                    isOn: Binding(
                        get: { settings.alertSettings.weeklyEnabled },
                        set: { newValue in
                            settings.alertSettings.weeklyEnabled = newValue
                            onChanged(false)
                        }
                    )
                )

                Picker(
                    "Warn when remaining reaches",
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
                        Text("Notifications are disabled in macOS System Settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    } else {
                        Text("Send a test notification")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Test") {
                            onTestNotification()
                        }
                        .controlSize(.small)
                        .disabled(!settings.isRunningFromAppBundle)
                    }
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Sends one macOS notification per reset cycle when remaining headroom hits the threshold or 0%.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
            Section {
                if activeRows.isEmpty {
                    Text("No active providers. Click Add… below to connect a service.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    HStack(spacing: 8) {
                        Text("Provider")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Order")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .center)
                        Text("Menu bar")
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
                                let suffix = candidate.installed == true ? " · detected" : ""
                                Text("\(candidate.name)\(suffix)")
                            }
                        }
                    } label: {
                        Label("Add…", systemImage: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(availableToAdd.isEmpty)

                    Spacer()
                }
                .padding(.top, 2)
            } header: {
                Text("Active Providers")
            } footer: {
                Text("Services found on this Mac are added automatically. Drag rows or use ↑↓ to reorder; toggle Menu bar to show or hide in the top strip.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                .help("Drag to reorder")

            ProviderIconView(providerID: QuotaPresentation.iconID(for: row.id), size: 16)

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
                .help("Move up")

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
                .help("Move down")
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
            .help("Remove provider")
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

    private func statusText(for row: ConnectionReading) -> String {
        switch row.connection {
        case "connected":
            if let plan = row.plan, !plan.isEmpty {
                return "Connected · \(plan)"
            }
            return "Connected"
        case "notDetected":
            return "Not detected"
        case "signInRequired":
            return "Sign in required"
        case "stale":
            return "Offline (stale)"
        case "error":
            return "Error"
        case "refreshing":
            return "Refreshing…"
        case "waiting":
            return "Waiting…"
        case "disabled":
            return "Disabled"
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

private struct AboutSettingsTab: View {
    private var versionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(short) (\(build))"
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

            Text("Local, read-only macOS menu bar monitor for AI service quotas. No model generations, no telemetry, no local server.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Divider()
                .frame(maxWidth: 320)

            VStack(spacing: 6) {
                Text("Design & Product: Denis Serebryakov")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("License: MIT · Built with QuotaCore")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                HStack(spacing: 16) {
                    Link(
                        "GitHub Repository",
                        destination: URL(string: "https://github.com/serebracode/Infer-digitum-tuum-huc")!
                    )
                    Link(
                        "Releases",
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
