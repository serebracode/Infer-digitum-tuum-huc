import AppKit
import QuotaCore
import SwiftUI

/// Native dropdown menu surface in English:
/// builds provider rows lazily on `prepareForOpen()` and releases SwiftUI hosting views
/// on `releaseAfterClose()` to keep idle memory footprint minimal.
@MainActor
final class QuotaMenu {
    let menu = NSMenu()
    private static let rowWidth: CGFloat = 264

    private var latestItems: [ProviderDisplayItem] = []
    private var latestUpdated: Date?
    private var latestIsRefreshing = false
    private var latestShowPercentSign = true
    private weak var latestTarget: AppController?
    private var isOpen = false

    func update(
        items: [ProviderDisplayItem],
        lastUpdated: Date?,
        isRefreshing: Bool,
        showPercentSign: Bool,
        target: AppController
    ) {
        latestItems = items
        latestUpdated = lastUpdated
        latestIsRefreshing = isRefreshing
        latestShowPercentSign = showPercentSign
        latestTarget = target

        if isOpen {
            rebuildMenu()
        }
    }

    func prepareForOpen() {
        isOpen = true
        rebuildMenu()
    }

    func releaseAfterClose() {
        isOpen = false
        menu.removeAllItems()
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        if latestItems.isEmpty {
            let empty = NSMenuItem(title: "No connected providers", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for item in latestItems {
                menu.addItem(makeProviderMenuItem(item, showPercentSign: latestShowPercentSign))
            }
        }

        menu.addItem(.separator())

        let refreshTitle: String
        if latestIsRefreshing {
            refreshTitle = "Refreshing…"
        } else if let lastUpdated = latestUpdated {
            refreshTitle = "Refresh · Updated \(Self.formatTimestamp(lastUpdated))"
        } else {
            refreshTitle = "Refresh"
        }
        let refreshItem = NSMenuItem(
            title: refreshTitle,
            action: #selector(AppController.refreshAction),
            keyEquivalent: "r"
        )
        refreshItem.target = latestTarget
        refreshItem.isEnabled = !latestIsRefreshing
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(AppController.showConnections),
            keyEquivalent: ","
        )
        settingsItem.target = latestTarget
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit",
            action: #selector(AppController.quit),
            keyEquivalent: "q"
        )
        quitItem.target = latestTarget
        menu.addItem(quitItem)
    }

    private func makeProviderMenuItem(
        _ item: ProviderDisplayItem,
        showPercentSign: Bool
    ) -> NSMenuItem {
        let menuItem = NSMenuItem()
        let view = NSHostingView(
            rootView: DropdownProviderRowView(item: item, showPercentSign: showPercentSign)
        )
        view.frame = NSRect(x: 0, y: 0, width: Self.rowWidth, height: 28)
        menuItem.view = view
        return menuItem
    }

    private static func formatTimestamp(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: date)
        } else if calendar.isDateInYesterday(date) {
            formatter.dateFormat = "HH:mm"
            return "Yesterday \(formatter.string(from: date))"
        } else {
            formatter.dateFormat = "MMM d, HH:mm"
            return formatter.string(from: date)
        }
    }
}

private struct DropdownProviderRowView: View {
    let item: ProviderDisplayItem
    let showPercentSign: Bool

    var body: some View {
        HStack(spacing: 10) {
            ProviderIconView(providerID: item.iconID, size: 17)
                .help(item.name)

            switch item.content {
            case let .dual(session, weekly):
                HStack(spacing: 14) {
                    metricCluster(
                        label: session.periodLabel ?? "5h",
                        value: session.formattedValue(showPercentSign: showPercentSign)
                    )
                    metricCluster(
                        label: weekly.periodLabel ?? "Weekly",
                        value: weekly.formattedValue(showPercentSign: showPercentSign)
                    )
                }
                Spacer(minLength: 0)

            case let .single(metric):
                HStack(spacing: 5) {
                    if let label = metric.periodLabel {
                        Text(label)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.secondary)
                    }
                    Text(metric.formattedValue(showPercentSign: showPercentSign))
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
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
                Text("Refreshing…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 264, height: 28, alignment: .leading)
        .help(item.name)
    }

    private func metricCluster(label: String, value: String) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(minWidth: 36, alignment: .leading)
        }
    }
}
