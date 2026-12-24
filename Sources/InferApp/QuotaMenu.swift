import AppKit
import QuotaCore
import SwiftUI

/// Native dropdown menu surface modeled after macOS Wi-Fi menu:
/// circular icon badge + provider name on the left, regular tabular quota values on the right,
/// Refresh with right-aligned gray Updated timestamp, Settings, and Quit (no hotkeys).
@MainActor
final class QuotaMenu {
    let menu = NSMenu()
    private static let rowWidth: CGFloat = 336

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
            menu.addItem(makeProvidersCardMenuItem(latestItems, language: lang))
        }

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

    private func makeProvidersCardMenuItem(
        _ items: [ProviderDisplayItem],
        language: AppLanguage
    ) -> NSMenuItem {
        let menuItem = NSMenuItem()
        let rowHeight: CGFloat = 30
        let cardVerticalPadding: CGFloat = 5
        let outerTopPadding: CGFloat = 2
        let outerBottomPadding: CGFloat = 4
        let totalHeight = CGFloat(items.count) * rowHeight
            + cardVerticalPadding * 2
            + outerTopPadding
            + outerBottomPadding
        let view = NSHostingView(
            rootView: DropdownProvidersCardView(
                items: items,
                language: language,
                width: Self.rowWidth,
                rowHeight: rowHeight
            )
        )
        view.frame = NSRect(x: 0, y: 0, width: Self.rowWidth, height: totalHeight)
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

private struct DropdownProvidersCardView: View {
    let items: [ProviderDisplayItem]
    let language: AppLanguage
    let width: CGFloat
    let rowHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                DropdownProviderRowView(item: item, language: language, height: rowHeight)
            }
        }
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
        )
        .padding(.horizontal, 6)
        .padding(.top, 2)
        .padding(.bottom, 4)
        .frame(width: width)
    }
}

private struct DropdownProviderRowView: View {
    let item: ProviderDisplayItem
    let language: AppLanguage
    let height: CGFloat

    var body: some View {
        HStack(spacing: 10) {
            ProviderIconView(providerID: item.iconID, size: 21)

            let parts = QuotaPresentation.splitDisplayName(id: item.id, name: item.name)
            HStack(spacing: 4) {
                Text(parts.primary)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.primary)
                if let parent = parts.parent {
                    Text(parent)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)

            Spacer(minLength: 10)

            switch item.content {
            case let .dual(session, weekly):
                HStack(spacing: 12) {
                    valueWithUnit(
                        value: session.formattedValue(showPercentSign: true),
                        unit: shortUnit(for: session.periodLabel ?? "5h")
                    )
                    .frame(width: 56, alignment: .trailing)

                    valueWithUnit(
                        value: weekly.formattedValue(showPercentSign: true),
                        unit: shortUnit(for: weekly.periodLabel ?? "Weekly")
                    )
                    .frame(width: 56, alignment: .trailing)
                }
                .fixedSize(horizontal: true, vertical: false)

            case let .single(metric):
                let unit = metric.periodLabel.map(shortUnit(for:))
                if unit == "5h" {
                    HStack(spacing: 12) {
                        valueWithUnit(
                            value: metric.formattedValue(showPercentSign: true),
                            unit: unit
                        )
                        .frame(width: 56, alignment: .trailing)
                        Spacer().frame(width: 56)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                } else if unit == "7d" {
                    HStack(spacing: 12) {
                        Spacer().frame(width: 56)
                        valueWithUnit(
                            value: metric.formattedValue(showPercentSign: true),
                            unit: unit
                        )
                        .frame(width: 56, alignment: .trailing)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                } else {
                    valueWithUnit(
                        value: metric.formattedValue(showPercentSign: true),
                        unit: unit
                    )
                    .fixedSize(horizontal: true, vertical: false)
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
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .frame(height: height, alignment: .leading)
    }

    private func valueWithUnit(value: String, unit: String?) -> some View {
        HStack(spacing: 2.5) {
            Text(value)
                .font(.system(size: 13, weight: .regular).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
            if let unit {
                Text(unit)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func shortUnit(for raw: String) -> String {
        switch raw {
        case "5h": return "5h"
        case "Weekly": return "7d"
        default: return raw
        }
    }
}
