import Foundation

/// Whether displayed percentages show remaining headroom or consumed usage.
public enum QuotaValueMode: String, CaseIterable, Codable, Equatable, Sendable {
    case remaining
    case used
}

/// How the menu bar item behaves at rest and on hover.
public enum MenuBarDisplayMode: String, CaseIterable, Codable, Equatable, Sendable {
    /// Always show the full strip of selected providers (5-hour top, weekly bottom).
    case alwaysExpanded
    /// Show only the compact Inferro icon at rest; expand horizontally on hover.
    case compactHover
}

/// Pure state helper deciding whether the menu bar renders the compact icon or provider strip.
public enum MenuBarExpansionLogic {
    public static func visibleItems(
        from selectedItems: [ProviderDisplayItem],
        mode: MenuBarDisplayMode,
        isHoverExpanded: Bool
    ) -> [ProviderDisplayItem] {
        guard !selectedItems.isEmpty else { return [] }
        switch mode {
        case .alwaysExpanded:
            return selectedItems
        case .compactHover:
            return isHoverExpanded ? selectedItems : []
        }
    }

    public static func shouldExpandOnMouseEnter(
        mode: MenuBarDisplayMode,
        hasItems: Bool,
        isHoverExpanded: Bool
    ) -> Bool {
        mode == .compactHover && hasItems && !isHoverExpanded
    }

    public static func shouldScheduleCollapseOnMouseExit(
        mode: MenuBarDisplayMode,
        isHoverExpanded: Bool,
        isMenuOpen: Bool
    ) -> Bool {
        mode == .compactHover && isHoverExpanded && !isMenuOpen
    }

    public static func shouldCollapseAfterDelay(
        mode: MenuBarDisplayMode,
        isHoverExpanded: Bool,
        isMenuOpen: Bool,
        isPointerInside: Bool
    ) -> Bool {
        mode == .compactHover && isHoverExpanded && !isMenuOpen && !isPointerInside
    }
}

/// Pure, AppKit-free horizontal layout calculation for the menu bar indicator.
public enum MenuBarStripLayout {
    public static let horizontalPadding: Double = 6
    public static let itemSpacing: Double = 10
    public static let iconMetricSpacing: Double = 4
    public static let iconSize: Double = 15
    public static let warningIconSize: Double = 13
    public static let minimumWidth: Double = 26

    public struct Block: Equatable, Sendable {
        public let item: ProviderDisplayItem
        public let x: Double
        public let width: Double
        public let iconX: Double
        public let metricX: Double
        public let metricWidth: Double
    }

    public struct Result: Equatable, Sendable {
        public let totalWidth: Double
        public let showsCompactMarkOnly: Bool
        public let compactMarkX: Double
        public let blocks: [Block]
    }

    public static func compute(
        items: [ProviderDisplayItem],
        measureDual: (String) -> Double,
        measureSingle: (String) -> Double,
        measureLoading: () -> Double
    ) -> Result {
        if items.isEmpty {
            let totalWidth = max(minimumWidth, ceil(horizontalPadding * 2 + iconSize))
            let compactMarkX = (totalWidth - iconSize) / 2.0
            return Result(
                totalWidth: totalWidth,
                showsCompactMarkOnly: true,
                compactMarkX: compactMarkX,
                blocks: []
            )
        }

        var cursorX = horizontalPadding
        var blocks: [Block] = []
        blocks.reserveCapacity(items.count)

        for (index, item) in items.enumerated() {
            if index > 0 {
                cursorX += itemSpacing
            }
            let iconX = cursorX
            let metricX = iconX + iconSize + iconMetricSpacing
            let metricWidth: Double
            switch item.content {
            case let .dual(session, weekly):
                metricWidth = ceil(max(
                    measureDual("\(session.percent)%"),
                    measureDual("\(weekly.percent)%")
                ))
            case let .single(metric):
                metricWidth = ceil(measureSingle("\(metric.percent)%"))
            case .warning:
                metricWidth = warningIconSize
            case .loading:
                metricWidth = ceil(measureLoading())
            }
            let blockWidth = iconSize + iconMetricSpacing + metricWidth
            blocks.append(Block(
                item: item,
                x: cursorX,
                width: blockWidth,
                iconX: iconX,
                metricX: metricX,
                metricWidth: metricWidth
            ))
            cursorX += blockWidth
        }

        let totalWidth = max(minimumWidth, ceil(cursorX + horizontalPadding))
        return Result(
            totalWidth: totalWidth,
            showsCompactMarkOnly: false,
            compactMarkX: horizontalPadding,
            blocks: blocks
        )
    }
}

public struct QuotaMetricValue: Equatable, Sendable {
    /// Short prefix ("S" for 5-hour, "W" for weekly, or nil for non-S/W single quotas).
    public let prefix: String?
    /// Human-readable period label for the dropdown menu (e.g. "5 ч", "Неделя").
    public let periodLabel: String?
    /// Rounded percentage bounded to 0...100.
    public let percent: Int
    /// True when the underlying quota is genuinely exhausted (0% remaining).
    public let isExhausted: Bool

    public init(prefix: String?, periodLabel: String? = nil, percent: Int, isExhausted: Bool) {
        self.prefix = prefix
        self.periodLabel = periodLabel
        self.percent = min(max(percent, 0), 100)
        self.isExhausted = isExhausted
    }

    public var compactText: String {
        "\(percent)%"
    }
}

public enum ProviderDisplayContent: Equatable, Sendable {
    /// Both 5-hour (S) and weekly (W) limits are confirmed.
    case dual(session: QuotaMetricValue, weekly: QuotaMetricValue)
    /// Only one limit is confirmed — render full height, roughly clock-sized in the menu bar.
    case single(QuotaMetricValue)
    /// Network failure, auth failure, stale reading, or missing quota payload — show warning triangle, never 0%.
    case warning(reason: String)
    /// Initial refresh in progress before any snapshot or failure has arrived.
    case loading
}

public struct ProviderDisplayItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let connection: String
    public let stale: Bool
    public let fetchedAt: Date?
    public let content: ProviderDisplayContent

    public init(
        id: String,
        name: String,
        connection: String,
        stale: Bool,
        fetchedAt: Date?,
        content: ProviderDisplayContent
    ) {
        self.id = id
        self.name = name
        self.connection = connection
        self.stale = stale
        self.fetchedAt = fetchedAt
        self.content = content
    }
}

public enum QuotaPresentation {
    /// Builds display items in the user's preferred order for enabled, detected providers.
    public static func buildItems(
        from readings: [ConnectionReading],
        order: [String],
        mode: QuotaValueMode,
        onlyIDs: Set<String>? = nil
    ) -> [ProviderDisplayItem] {
        let byID = Dictionary(uniqueKeysWithValues: readings.map { ($0.id, $0) })
        let orderedIDs = normalizedOrder(order, knownIDs: readings.map(\.id))

        return orderedIDs.compactMap { id in
            guard let row = byID[id] else { return nil }
            guard row.enabled, row.installed != false else { return nil }
            if let onlyIDs, !onlyIDs.contains(id) { return nil }
            return makeItem(from: row, mode: mode)
        }
    }

    /// Normalizes a stored provider order so every known provider appears exactly once.
    public static func normalizedOrder(_ stored: [String], knownIDs: [String]) -> [String] {
        let knownSet = Set(knownIDs)
        var seen: Set<String> = []
        let kept = stored.filter { knownSet.contains($0) && seen.insert($0).inserted }
        let missing = knownIDs.filter { !seen.contains($0) }
        return kept + missing
    }

    /// Returns the most recent confirmed fetch timestamp across enabled providers.
    public static func latestSuccessfulFetch(in readings: [ConnectionReading]) -> Date? {
        readings
            .filter { $0.enabled && $0.installed != false }
            .compactMap(\.fetchedAt)
            .max()
    }

    public static func makeItem(
        from row: ConnectionReading,
        mode: QuotaValueMode
    ) -> ProviderDisplayItem {
        let content: ProviderDisplayContent

        if row.stale {
            content = .warning(reason: "Нет связи (данные устарели)")
        } else if row.connection == "signInRequired" {
            content = .warning(reason: "Нужен вход")
        } else if row.connection == "error" {
            content = .warning(reason: "Ошибка обновления")
        } else if row.connection == "waiting" || row.connection == "refreshing" {
            if let resolved = resolveConfirmedContent(from: row.quotas, mode: mode) {
                content = resolved
            } else {
                content = .loading
            }
        } else if row.connection == "connected" {
            content = resolveConfirmedContent(from: row.quotas, mode: mode)
                ?? .warning(reason: "Нет данных квот")
        } else {
            content = .warning(reason: "Недоступно")
        }

        return ProviderDisplayItem(
            id: row.id,
            name: row.name,
            connection: row.connection,
            stale: row.stale,
            fetchedAt: row.fetchedAt,
            content: content
        )
    }

    private static func resolveConfirmedContent(
        from quotas: [QuotaReading],
        mode: QuotaValueMode
    ) -> ProviderDisplayContent? {
        guard !quotas.isEmpty else { return nil }

        let sessionQuota = quotas.first(where: { $0.id == "session" })
            ?? quotas.first(where: { $0.category == .session })
        let weeklyQuota = quotas.first(where: { $0.id == "weekly" })
            ?? quotas.first(where: { $0.category == .weekly })

        if let sessionQuota, let weeklyQuota {
            return .dual(
                session: metric(from: sessionQuota, prefix: "S", periodLabel: "5 ч", mode: mode),
                weekly: metric(from: weeklyQuota, prefix: "W", periodLabel: "Неделя", mode: mode)
            )
        }
        if let sessionQuota {
            return .single(metric(from: sessionQuota, prefix: "S", periodLabel: "5 ч", mode: mode))
        }
        if let weeklyQuota {
            return .single(metric(from: weeklyQuota, prefix: "W", periodLabel: "Неделя", mode: mode))
        }
        if let fallback = quotas.first {
            let trimmed = fallback.label.trimmingCharacters(in: .whitespacesAndNewlines)
            return .single(metric(from: fallback, prefix: nil, periodLabel: trimmed.isEmpty ? nil : trimmed, mode: mode))
        }
        return nil
    }

    private static func metric(
        from quota: QuotaReading,
        prefix: String?,
        periodLabel: String?,
        mode: QuotaValueMode
    ) -> QuotaMetricValue {
        let clampedUsed = min(max(quota.usedPercent, 0), 100)
        let rawValue = mode == .remaining ? (100 - clampedUsed) : clampedUsed
        return QuotaMetricValue(
            prefix: prefix,
            periodLabel: periodLabel,
            percent: Int(rawValue.rounded()),
            isExhausted: quota.remainingPercent <= 0
        )
    }
}
