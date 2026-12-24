import AppKit
import QuotaCore
import SwiftUI

/// Native dropdown menu surface:
/// monochrome provider rows with clear period labels (or single value / warning triangle),
/// last successful update timestamp, Refresh, Settings, and Quit.
@MainActor
final class QuotaMenu {
    let menu = NSMenu()
    private static let rowWidth: CGFloat = 276

    private var items: [ProviderDisplayItem] = []
    private var lastUpdated: Date?
    private var isRefreshing = false
    private weak var target: AppController?
    private var isOpen = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMM, HH:mm"
        return formatter
    }()

    func update(
        items: [ProviderDisplayItem],
        lastUpdated: Date?,
        isRefreshing: Bool,
        target: AppController
    ) {
        self.items = items
        self.lastUpdated = lastUpdated
        self.isRefreshing = isRefreshing
        self.target = target

        if isOpen {
            rebuildItems()
        }
    }

    func prepareForOpen() {
        isOpen = true
        rebuildItems()
    }

    func releaseAfterClose() {
        isOpen = false
        menu.removeAllItems()
    }

    private func rebuildItems() {
        menu.removeAllItems()

        if items.isEmpty {
            let empty = NSMenuItem(title: "Нет подключённых провайдеров", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for item in items {
                menu.addItem(makeProviderMenuItem(item))
            }
        }

        menu.addItem(.separator())

        let statusTitle: String
        if isRefreshing && lastUpdated == nil {
            statusTitle = "Обновление…"
        } else if let lastUpdated {
            statusTitle = "Обновлено: \(Self.formatTimestamp(lastUpdated))"
        } else {
            statusTitle = "Ещё не обновлялось"
        }
        let updatedItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        updatedItem.isEnabled = false
        menu.addItem(updatedItem)

        let refreshItem = NSMenuItem(
            title: isRefreshing ? "Обновление…" : "Обновить",
            action: #selector(AppController.refreshAction),
            keyEquivalent: "r"
        )
        refreshItem.target = target
        refreshItem.isEnabled = !isRefreshing
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Настройки…",
            action: #selector(AppController.showConnections),
            keyEquivalent: ","
        )
        settingsItem.target = target
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Выход",
            action: #selector(AppController.quit),
            keyEquivalent: "q"
        )
        quitItem.target = target
        menu.addItem(quitItem)
    }

    private func makeProviderMenuItem(_ item: ProviderDisplayItem) -> NSMenuItem {
        let menuItem = NSMenuItem()
        let view = NSHostingView(rootView: DropdownProviderRowView(item: item))
        view.frame = NSRect(x: 0, y: 0, width: Self.rowWidth, height: 28)
        menuItem.view = view
        return menuItem
    }

    private static func formatTimestamp(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "сегодня, \(timeFormatter.string(from: date))"
        } else if calendar.isDateInYesterday(date) {
            return "вчера, \(timeFormatter.string(from: date))"
        } else {
            return dateTimeFormatter.string(from: date)
        }
    }
}

private struct DropdownProviderRowView: View {
    let item: ProviderDisplayItem

    var body: some View {
        HStack(spacing: 10) {
            ProviderIconView(providerID: item.iconID, size: 15)
                .help(item.name)

            switch item.content {
            case let .dual(session, weekly):
                HStack(spacing: 14) {
                    metricCluster(label: session.periodLabel ?? "5 ч", percent: session.percent)
                    metricCluster(label: weekly.periodLabel ?? "Неделя", percent: weekly.percent)
                }
                Spacer(minLength: 0)

            case let .single(metric):
                HStack(spacing: 5) {
                    if let label = metric.periodLabel {
                        Text(label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text("\(metric.percent)%")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(.primary)
                }
                Spacer(minLength: 0)

            case let .warning(reason):
                HStack(spacing: 6) {
                    ProviderWarningIcon(size: 13)
                    Text(reason)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)

            case .loading:
                Text("Обновление…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 276, height: 28, alignment: .leading)
        .help(item.name)
    }

    private func metricCluster(label: String, percent: Int) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("\(percent)%")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(minWidth: 38, alignment: .leading)
                .lineLimit(1)
        }
    }
}
