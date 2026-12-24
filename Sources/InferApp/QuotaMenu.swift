import AppKit
import QuotaCore
import SwiftUI

/// Native dropdown menu surface modeled after macOS Wi-Fi menu:
/// circular icon badge + provider name on the left, regular tabular quota values on the right,
/// Refresh with right-aligned gray Updated timestamp, Settings, and Quit (no hotkeys).
@MainActor
final class QuotaMenu {
    let menu = NSMenu()
    private static let rowWidth: CGFloat = 312

    private var latestItems: [ProviderDisplayItem] = []
    private var latestUpdated: Date?
    private var latestIsRefreshing = false
    private var latestShowPercentSign = true
    private var latestLanguage: AppLanguage = .en
    private weak var latestTarget: AppController?
    private var isOpen = false

    func update(
        items: [ProviderDisplayItem],
        lastUpdated: Date?,
        isRefreshing: Bool,
        showPercentSign: Bool,
        language: AppLanguage,
        target: AppController
    ) {
        latestItems = items
        latestUpdated = lastUpdated
        latestIsRefreshing = isRefreshing
        latestShowPercentSign = showPercentSign
        latestLanguage = language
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
        let lang = latestLanguage

        if latestItems.isEmpty {
            let empty = NSMenuItem(
                title: L10n.t("No connected providers", "Нет подключённых провайдеров", lang: lang),
                action: nil,
                keyEquivalent: ""
            )
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for item in latestItems {
                menu.addItem(
                    makeProviderMenuItem(
                        item,
                        showPercentSign: latestShowPercentSign,
                        language: lang
                    )
                )
            }
        }

        menu.addItem(.separator())
        menu.addItem(makeRefreshMenuItem(language: lang))
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: L10n.t("Settings…", "Настройки…", lang: lang),
            action: #selector(AppController.showConnections),
            keyEquivalent: ""
        )
        settingsItem.target = latestTarget
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.t("Quit", "Выход", lang: lang),
            action: #selector(AppController.quit),
            keyEquivalent: ""
        )
        quitItem.target = latestTarget
        menu.addItem(quitItem)
    }

    private func makeProviderMenuItem(
        _ item: ProviderDisplayItem,
        showPercentSign: Bool,
        language: AppLanguage
    ) -> NSMenuItem {
        let menuItem = NSMenuItem()
        let view = NSHostingView(
            rootView: DropdownProviderRowView(
                item: item,
                showPercentSign: showPercentSign,
                language: language,
                width: Self.rowWidth
            )
        )
        view.frame = NSRect(x: 0, y: 0, width: Self.rowWidth, height: 34)
        menuItem.view = view
        return menuItem
    }

    private func makeRefreshMenuItem(language: AppLanguage) -> NSMenuItem {
        let menuItem = NSMenuItem()
        let title = latestIsRefreshing
            ? L10n.t("Refreshing…", "Обновление…", lang: language)
            : L10n.t("Refresh", "Обновить", lang: language)
        let trailing: String? = latestUpdated.map {
            let prefix = L10n.t("Updated", "Обновлено", lang: language)
            return "\(prefix) \(Self.formatTimestamp($0, language: language))"
        }
        let isEnabled = !latestIsRefreshing
        let target = latestTarget
        let menuRef = menu

        let view = NSHostingView(
            rootView: DropdownRefreshRowView(
                title: title,
                trailingText: trailing,
                isEnabled: isEnabled,
                width: Self.rowWidth
            ) {
                menuRef.cancelTracking()
                target?.refreshAction()
            }
        )
        view.frame = NSRect(x: 0, y: 0, width: Self.rowWidth, height: 26)
        menuItem.view = view
        return menuItem
    }

    private static func formatTimestamp(_ date: Date, language: AppLanguage) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .ru ? "ru_RU" : "en_US_POSIX")
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: date)
        } else if calendar.isDateInYesterday(date) {
            formatter.dateFormat = "HH:mm"
            let label = L10n.t("Yesterday", "вчера", lang: language)
            return "\(label) \(formatter.string(from: date))"
        } else {
            formatter.dateFormat = language == .ru ? "d MMM HH:mm" : "MMM d HH:mm"
            return formatter.string(from: date)
        }
    }
}

private struct DropdownRefreshRowView: View {
    let title: String
    let trailingText: String?
    let isEnabled: Bool
    let width: CGFloat
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(
                    !isEnabled ? Color.secondary : (isHovered ? Color.white : Color.primary)
                )

            Spacer(minLength: 8)

            if let trailingText {
                Text(trailingText)
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(isHovered && isEnabled ? Color.white.opacity(0.85) : Color.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isHovered && isEnabled ? Color.accentColor : Color.clear)
        )
        .padding(.horizontal, 5)
        .frame(width: width, height: 26)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            guard isEnabled else { return }
            onTap()
        }
    }
}

private struct DropdownProviderRowView: View {
    let item: ProviderDisplayItem
    let showPercentSign: Bool
    let language: AppLanguage
    let width: CGFloat

    private var primaryTitle: String {
        item.id == QuotaPresentation.antigravityClaudeID ? "Claude" : item.name
    }

    private var subtitle: String? {
        item.id == QuotaPresentation.antigravityClaudeID ? "Antigravity" : nil
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.45))
                ProviderIconView(providerID: item.iconID, size: 14)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 0) {
                Text(primaryTitle)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            switch item.content {
            case let .dual(session, weekly):
                HStack(spacing: 10) {
                    metricCluster(
                        label: L10n.periodLabel(session.periodLabel ?? "5h", lang: language) ?? "5h",
                        value: session.formattedValue(showPercentSign: showPercentSign)
                    )
                    metricCluster(
                        label: L10n.periodLabel(weekly.periodLabel ?? "Weekly", lang: language) ?? "Weekly",
                        value: weekly.formattedValue(showPercentSign: showPercentSign)
                    )
                }

            case let .single(metric):
                HStack(spacing: 4) {
                    if let label = L10n.periodLabel(metric.periodLabel, lang: language) {
                        Text(label)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(.secondary)
                    }
                    Text(metric.formattedValue(showPercentSign: showPercentSign))
                        .font(.system(size: 13, weight: .regular).monospacedDigit())
                        .foregroundStyle(.primary)
                }

            case let .warning(reason):
                HStack(spacing: 5) {
                    ProviderWarningIcon(size: 13)
                    Text(L10n.warningReason(reason, lang: language))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

            case .loading:
                Text(L10n.t("Refreshing…", "Обновление…", lang: language))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: width, height: 34, alignment: .leading)
    }

    private func metricCluster(label: String, value: String) -> some View {
        HStack(spacing: 3.5) {
            Text(label)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .regular).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(minWidth: 34, alignment: .leading)
        }
    }
}
