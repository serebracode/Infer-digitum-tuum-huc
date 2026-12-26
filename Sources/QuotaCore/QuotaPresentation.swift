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
    public static let iconSize: Double = 21
    public static let warningIconSize: Double = 14
    public static let compactIconWidth: Double = 15.0
    public static let compactIconHeight: Double = 15.0
    public static let compactWidth: Double = 24
    public static let minimumWidth: Double = 33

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
        showPercentSign: Bool = true,
        measureDual: (String) -> Double,
        measureSingle: (String) -> Double,
        measureLoading: () -> Double
    ) -> Result {
        if items.isEmpty {
            let totalWidth = compactWidth
            let compactMarkX = (totalWidth - compactIconWidth) / 2.0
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
                    measureDual(session.formattedValue(showPercentSign: showPercentSign)),
                    measureDual(weekly.formattedValue(showPercentSign: showPercentSign))
                ))
            case let .single(metric):
                metricWidth = ceil(measureSingle(metric.formattedValue(showPercentSign: showPercentSign)))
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
    /// Human-readable period label for the dropdown menu (e.g. "5h", "Weekly").
    public let periodLabel: String?
    /// Rounded percentage bounded to 0...100.
    public let percent: Int
    /// True when the underlying quota is genuinely exhausted (0% remaining).
    public let isExhausted: Bool
    /// Optional reset timestamp for hover countdown (days, hours, minutes).
    public let resetsAt: Date?

    public init(
        prefix: String?,
        periodLabel: String? = nil,
        percent: Int,
        isExhausted: Bool,
        resetsAt: Date? = nil
    ) {
        self.prefix = prefix
        self.periodLabel = periodLabel
        self.percent = min(max(percent, 0), 100)
        self.isExhausted = isExhausted
        self.resetsAt = resetsAt
    }

    public var compactText: String {
        "\(percent)%"
    }

    public func formattedValue(showPercentSign: Bool) -> String {
        showPercentSign ? "\(percent)%" : "\(percent)"
    }

    /// Formats remaining time until `resetsAt` as `(value, unit)` pairs (e.g. [("3", "h"), ("40", "m")]).
    public func resetCountdownParts(now: Date = Date(), isRussian: Bool) -> [(value: String, unit: String)]? {
        guard let resetsAt else { return nil }
        let interval = resetsAt.timeIntervalSince(now)
        guard interval > 0 else { return nil }

        let totalMinutes = Int(interval / 60.0)
        if totalMinutes < 1 {
            return [("<1", isRussian ? "м" : "m")]
        }

        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            let dayUnit = isRussian ? "д" : "d"
            let hourUnit = isRussian ? "ч" : "h"
            if hours > 0 {
                return [(String(days), dayUnit), (String(hours), hourUnit)]
            }
            return [(String(days), dayUnit)]
        }
        if hours > 0 {
            let hourUnit = isRussian ? "ч" : "h"
            let minUnit = isRussian ? "м" : "m"
            if minutes > 0 {
                return [(String(hours), hourUnit), (String(minutes), minUnit)]
            }
            return [(String(hours), hourUnit)]
        }
        return [(String(minutes), isRussian ? "м" : "m")]
    }

    public func formattedResetCountdown(now: Date = Date(), isRussian: Bool) -> String? {
        guard let parts = resetCountdownParts(now: now, isRussian: isRussian) else { return nil }
        return parts.map { "\($0.value)\($0.unit)" }.joined(separator: " ")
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
    public let iconID: String
    public let name: String
    public let connection: String
    public let stale: Bool
    public let fetchedAt: Date?
    public let content: ProviderDisplayContent

    public init(
        id: String,
        iconID: String? = nil,
        name: String,
        connection: String,
        stale: Bool,
        fetchedAt: Date?,
        content: ProviderDisplayContent
    ) {
        self.id = id
        self.iconID = iconID ?? id
        self.name = name
        self.connection = connection
        self.stale = stale
        self.fetchedAt = fetchedAt
        self.content = content
    }
}

public enum QuotaPresentation {
    /// Virtual display entry backed by Antigravity's built-in Claude pool (`claudePool` / `claudePoolWeekly`).
    public static let antigravityClaudeID = "antigravity.claude"

    /// Expands provider readings by splitting Antigravity's built-in Claude pool into
    /// its own displayable/orderable entry when present.
    public static func expandedReadings(
        from readings: [ConnectionReading],
        enabledDisplayIDs: Set<String>? = nil
    ) -> [ConnectionReading] {
        var result: [ConnectionReading] = []
        result.reserveCapacity(readings.count + 1)

        for row in readings {
            guard row.id == "antigravity" else {
                result.append(row)
                continue
            }

            let claudeQuotas = row.quotas.filter {
                $0.id == "claudePool" || $0.id == "claudePoolWeekly"
            }
            let primaryQuotas = row.quotas.filter {
                $0.id != "claudePool" && $0.id != "claudePoolWeekly"
            }

            let primaryRow = ConnectionReading(
                id: row.id,
                name: "Gemini Antigravity",
                connection: row.connection,
                enabled: row.enabled,
                installed: row.installed,
                plan: row.plan,
                fetchedAt: row.fetchedAt,
                stale: row.stale,
                quotas: primaryQuotas,
                bankedResets: row.bankedResets,
                resetExpirations: row.resetExpirations,
                failureKind: row.failureKind
            )
            result.append(primaryRow)

            if !claudeQuotas.isEmpty {
                let isEnabled = row.enabled && (enabledDisplayIDs?.contains(antigravityClaudeID) ?? true)
                // Nested/hosted model pools use plain space-separated names without parentheses.
                let claudeRow = ConnectionReading(
                    id: antigravityClaudeID,
                    name: "Claude / GPT Antigravity",
                    connection: isEnabled ? row.connection : "disabled",
                    enabled: isEnabled,
                    installed: row.installed,
                    plan: row.plan,
                    fetchedAt: row.fetchedAt,
                    stale: row.stale,
                    quotas: claudeQuotas,
                    bankedResets: nil,
                    resetExpirations: [],
                    failureKind: row.failureKind
                )
                result.append(claudeRow)
            }
        }

        return result
    }

    public static func iconID(for displayID: String) -> String {
        displayID == antigravityClaudeID ? "claude" : displayID
    }

    /// Splits a nested/hosted model display name into primary model name and gray host provider name.
    public static func splitDisplayName(id: String, name: String) -> (primary: String, parent: String?) {
        if id == antigravityClaudeID {
            return ("Claude / GPT", "Antigravity")
        }
        if id == "antigravity" { return ("Gemini", "Antigravity") }
        return (name, nil)
    }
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
            content = .warning(reason: "Offline (stale)")
        } else if row.connection == "signInRequired" {
            content = .warning(reason: "Sign in required")
        } else if row.connection == "error" {
            content = .warning(reason: "Refresh error")
        } else if row.connection == "waiting" || row.connection == "refreshing" {
            if let resolved = resolveConfirmedContent(from: row.quotas, mode: mode) {
                content = resolved
            } else {
                content = .loading
            }
        } else if row.connection == "connected" {
            content = resolveConfirmedContent(from: row.quotas, mode: mode)
                ?? .warning(reason: "No quota data")
        } else {
            content = .warning(reason: "Unavailable")
        }

        return ProviderDisplayItem(
            id: row.id,
            iconID: iconID(for: row.id),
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
                session: metric(from: sessionQuota, prefix: "S", periodLabel: "5h", mode: mode),
                weekly: metric(from: weeklyQuota, prefix: "W", periodLabel: "Weekly", mode: mode)
            )
        }
        if let sessionQuota {
            return .single(metric(from: sessionQuota, prefix: "S", periodLabel: "5h", mode: mode))
        }
        if let weeklyQuota {
            return .single(metric(from: weeklyQuota, prefix: "W", periodLabel: "Weekly", mode: mode))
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
            isExhausted: quota.remainingPercent <= 0,
            resetsAt: quota.resetsAt
        )
    }
}

public struct UpdateMenuItemState: Equatable, Sendable {
    public let version: String
    public let isDownloading: Bool

    public init(version: String, isDownloading: Bool) {
        self.version = UpdateChecker.normalizedVersionString(version)
        self.isDownloading = isDownloading
    }

    public static func from(
        result: UpdateCheckResult?,
        isDownloading: Bool
    ) -> UpdateMenuItemState? {
        guard case let .updateAvailable(_, latestVersion, _, _, _, _) = result else {
            return nil
        }
        return UpdateMenuItemState(version: latestVersion, isDownloading: isDownloading)
    }

    public func title(isRussian: Bool) -> String {
        if isDownloading {
            return isRussian
                ? "Загрузка обновления: v\(version)…"
                : "Downloading update: v\(version)…"
        }
        return isRussian
            ? "Доступно обновление: v\(version)"
            : "Update available: v\(version)"
    }
}

public extension UpdateDownloadError {
    func localizedDescription(isRussian: Bool) -> String {
        switch self {
        case .untrustedURL:
            return isRussian
                ? "Заблокировано: недоверенный адрес загрузки."
                : "Blocked: untrusted download URL."
        case .missingDigest:
            return isRussian
                ? "В метаданных релиза нет контрольной суммы SHA-256."
                : "Missing SHA-256 digest in release metadata."
        case .checksumMismatch:
            return isRussian
                ? "Контрольная сумма SHA-256 не совпала — скачанный файл удалён."
                : "SHA-256 checksum mismatch — downloaded file was discarded."
        case .imageVerificationFailed:
            return isRussian
                ? "Проверка целостности DMG не пройдена."
                : "Disk image verification failed."
        case let .httpStatus(code):
            return isRussian
                ? "Ошибка загрузки (HTTP \(code))."
                : "Download failed (HTTP \(code))."
        case .ioFailure:
            return isRussian
                ? "Не удалось сохранить или проверить обновление."
                : "Could not save or verify the update."
        }
    }
}
