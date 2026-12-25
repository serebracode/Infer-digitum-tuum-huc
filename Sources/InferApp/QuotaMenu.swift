import AppKit
import QuotaCore

/// Pure AppKit dropdown menu surface (zero SwiftUI / AttributeGraph / Metal overhead):
/// provider card on top (icon + name left, aligned 5h / 7d quota columns right),
/// gray non-interactive last-updated status, Settings, and Quit (no hotkeys).
@MainActor
final class QuotaMenu {
    let menu = NSMenu()
    private static let rowWidth: CGFloat = 336
    private static var timestampFormatters: [String: DateFormatter] = [:]

    private var latestItems: [ProviderDisplayItem] = []
    private var latestUpdated: Date?
    private var latestLanguage: AppLanguage = .en
    private var latestQuitArmed = false
    private weak var latestTarget: AppController?
    private var isOpen = false

    func update(
        items: [ProviderDisplayItem],
        lastUpdated: Date?,
        language: AppLanguage,
        quitArmed: Bool = false,
        target: AppController
    ) {
        latestItems = items
        latestUpdated = lastUpdated
        latestLanguage = language
        latestQuitArmed = quitArmed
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

        let updatedTitle: String = if let latestUpdated {
            "\(L10n.t("Updated", "Обновлено", lang: lang)) \(Self.formatTimestamp(latestUpdated, language: lang))"
        } else {
            L10n.t("Updating…", "Обновление…", lang: lang)
        }
        let updatedItem = NSMenuItem(title: updatedTitle, action: nil, keyEquivalent: "")
        updatedItem.isEnabled = false
        menu.addItem(updatedItem)
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: L10n.t("Settings…", "Настройки…", lang: lang),
            action: #selector(AppController.showConnections),
            keyEquivalent: ""
        )
        settingsItem.target = latestTarget
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitTitle = L10n.t("Quit", "Выход", lang: lang)
        let quitItem = NSMenuItem(
            title: quitTitle,
            action: #selector(AppController.quit),
            keyEquivalent: ""
        )
        if latestQuitArmed {
            let quitHint = L10n.t("Click again", "Нажмите ещё раз", lang: lang)
            let paragraph = NSMutableParagraphStyle()
            paragraph.tabStops = [NSTextTab(textAlignment: .right, location: Self.rowWidth - 32)]
            let attributedQuit = NSMutableAttributedString(
                string: quitTitle,
                attributes: [
                    .font: NSFont.menuFont(ofSize: 0),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: paragraph
                ]
            )
            attributedQuit.append(
                NSAttributedString(
                    string: "\t\(quitHint)",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12, weight: .regular),
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: paragraph
                    ]
                )
            )
            quitItem.attributedTitle = attributedQuit
        }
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
        let view = DropdownProvidersCardNSView(
            frame: NSRect(x: 0, y: 0, width: Self.rowWidth, height: totalHeight),
            items: items,
            language: language,
            rowHeight: rowHeight
        )
        menuItem.view = view
        return menuItem
    }

    private static func formatter(format: String, localeID: String) -> DateFormatter {
        let key = "\(localeID)|\(format)"
        if let existing = timestampFormatters[key] {
            return existing
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: localeID)
        formatter.dateFormat = format
        timestampFormatters[key] = formatter
        return formatter
    }

    private static func formatTimestamp(_ date: Date, language: AppLanguage) -> String {
        let localeID = language == .ru ? "ru_RU" : "en_US_POSIX"
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return formatter(format: "HH:mm", localeID: localeID).string(from: date)
        } else if calendar.isDateInYesterday(date) {
            let label = L10n.t("Yesterday", "вчера", lang: language)
            return "\(label) \(formatter(format: "HH:mm", localeID: localeID).string(from: date))"
        } else {
            let fmt = language == .ru ? "d MMM HH:mm" : "MMM d HH:mm"
            return formatter(format: fmt, localeID: localeID).string(from: date)
        }
    }
}

/// Pure AppKit CoreGraphics view rendering the providers card inside the dropdown menu
/// without instantiating SwiftUI or Metal.
private final class DropdownProvidersCardNSView: NSView {
    private static let nameFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    private static let unitFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    private static let statusFont = NSFont.systemFont(ofSize: 12, weight: .regular)

    private static let outerHorizontalPadding: CGFloat = 6
    private static let outerTopPadding: CGFloat = 2
    private static let outerBottomPadding: CGFloat = 4
    private static let cardVerticalPadding: CGFloat = 5
    private static let cardCornerRadius: CGFloat = 10
    private static let innerHorizontalPadding: CGFloat = 12
    private static let iconSize: CGFloat = 21
    private static let iconNameGap: CGFloat = 10
    private static let columnWidth: CGFloat = 54
    private static let columnGap: CGFloat = 8
    private static let valueUnitGap: CGFloat = 2.5

    private let items: [ProviderDisplayItem]
    private let language: AppLanguage
    private let rowHeight: CGFloat

    init(
        frame: NSRect,
        items: [ProviderDisplayItem],
        language: AppLanguage,
        rowHeight: CGFloat
    ) {
        self.items = items
        self.language = language
        self.rowHeight = rowHeight
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        let cardRect = CGRect(
            x: Self.outerHorizontalPadding,
            y: Self.outerTopPadding,
            width: bounds.width - Self.outerHorizontalPadding * 2,
            height: bounds.height - Self.outerTopPadding - Self.outerBottomPadding
        )

        let cardPath = CGPath(
            roundedRect: cardRect,
            cornerWidth: Self.cardCornerRadius,
            cornerHeight: Self.cardCornerRadius,
            transform: nil
        )
        context.saveGState()
        context.addPath(cardPath)
        context.setFillColor(NSColor.controlBackgroundColor.cgColor)
        context.fillPath()
        context.restoreGState()

        let primaryColor = NSColor.labelColor
        let secondaryColor = NSColor.secondaryLabelColor

        let nameAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.nameFont,
            .foregroundColor: primaryColor
        ]
        let parentAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.nameFont,
            .foregroundColor: secondaryColor
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.valueFont,
            .foregroundColor: primaryColor
        ]
        let unitAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.unitFont,
            .foregroundColor: secondaryColor
        ]
        let statusAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.statusFont,
            .foregroundColor: secondaryColor
        ]

        let iconX = cardRect.minX + Self.innerHorizontalPadding
        let nameX = iconX + Self.iconSize + Self.iconNameGap
        let trailingEdge = cardRect.maxX - Self.innerHorizontalPadding
        let col2Right = trailingEdge
        let col1Right = col2Right - Self.columnWidth - Self.columnGap

        for (index, item) in items.enumerated() {
            let rowY = cardRect.minY + Self.cardVerticalPadding + CGFloat(index) * rowHeight
            let iconY = rowY + floor((rowHeight - Self.iconSize) / 2.0)

            ProviderIconDrawing.draw(
                providerID: item.iconID,
                in: context,
                rect: CGRect(x: iconX, y: iconY, width: Self.iconSize, height: Self.iconSize),
                color: primaryColor.cgColor,
                applyOpticalScale: false
            )

            let rightContentLeft: CGFloat
            switch item.content {
            case let .dual(session, weekly):
                drawValueWithUnit(
                    value: session.formattedValue(showPercentSign: true),
                    unit: shortUnit(for: session.periodLabel ?? "5h"),
                    rightEdge: col1Right,
                    rowY: rowY,
                    valueAttrs: valueAttrs,
                    unitAttrs: unitAttrs
                )
                drawValueWithUnit(
                    value: weekly.formattedValue(showPercentSign: true),
                    unit: shortUnit(for: weekly.periodLabel ?? "Weekly"),
                    rightEdge: col2Right,
                    rowY: rowY,
                    valueAttrs: valueAttrs,
                    unitAttrs: unitAttrs
                )
                rightContentLeft = col1Right - Self.columnWidth

            case let .single(metric):
                let unit = metric.periodLabel.map(shortUnit(for:))
                if unit == "5h" {
                    drawValueWithUnit(
                        value: metric.formattedValue(showPercentSign: true),
                        unit: unit,
                        rightEdge: col1Right,
                        rowY: rowY,
                        valueAttrs: valueAttrs,
                        unitAttrs: unitAttrs
                    )
                    rightContentLeft = col1Right - Self.columnWidth
                } else {
                    let drawnWidth = drawValueWithUnit(
                        value: metric.formattedValue(showPercentSign: true),
                        unit: unit,
                        rightEdge: col2Right,
                        rowY: rowY,
                        valueAttrs: valueAttrs,
                        unitAttrs: unitAttrs
                    )
                    rightContentLeft = col2Right - max(Self.columnWidth, drawnWidth)
                }

            case let .warning(reason):
                let text = L10n.warningReason(reason, lang: language) as NSString
                let textSize = text.size(withAttributes: statusAttrs)
                let warnSize: CGFloat = 13
                let gap: CGFloat = 5
                let totalW = warnSize + gap + textSize.width
                let startX = trailingEdge - totalW
                let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                if let warning = ProviderIconDrawing.warningTriangleImage(size: warnSize, isDark: isDark) {
                    let aspect = warning.size.height > 0 ? (warning.size.width / warning.size.height) : 1.0
                    let drawW = min(warnSize, warnSize * aspect)
                    let drawH = aspect > 1.0 ? (warnSize / aspect) : warnSize
                    let drawX = startX + floor((warnSize - drawW) / 2.0)
                    let drawY = rowY + floor((rowHeight - drawH) / 2.0)
                    warning.draw(
                        in: NSRect(x: drawX, y: drawY, width: drawW, height: drawH),
                        from: .zero,
                        operation: .sourceOver,
                        fraction: 1.0,
                        respectFlipped: true,
                        hints: nil
                    )
                }
                let textY = rowY + floor((rowHeight - textSize.height) / 2.0)
                text.draw(at: NSPoint(x: startX + warnSize + gap, y: textY), withAttributes: statusAttrs)
                rightContentLeft = startX

            case .loading:
                let text = L10n.t("Refreshing…", "Обновление…", lang: language) as NSString
                let textSize = text.size(withAttributes: statusAttrs)
                let startX = trailingEdge - textSize.width
                let textY = rowY + floor((rowHeight - textSize.height) / 2.0)
                text.draw(at: NSPoint(x: startX, y: textY), withAttributes: statusAttrs)
                rightContentLeft = startX
            }

            let availableNameWidth = max(20, rightContentLeft - nameX - 10)
            let parts = QuotaPresentation.splitDisplayName(id: item.id, name: item.name)
            let composed = NSMutableAttributedString(string: parts.primary, attributes: nameAttrs)
            if let parent = parts.parent {
                composed.append(NSAttributedString(string: " ", attributes: nameAttrs))
                composed.append(NSAttributedString(string: parent, attributes: parentAttrs))
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            composed.addAttribute(
                .paragraphStyle,
                value: paragraph,
                range: NSRange(location: 0, length: composed.length)
            )
            let textHeight = Self.nameFont.ascender - Self.nameFont.descender
            let nameRect = NSRect(
                x: nameX,
                y: rowY + floor((rowHeight - textHeight) / 2.0),
                width: availableNameWidth,
                height: ceil(textHeight) + 2
            )
            composed.draw(with: nameRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    @discardableResult
    private func drawValueWithUnit(
        value: String,
        unit: String?,
        rightEdge: CGFloat,
        rowY: CGFloat,
        valueAttrs: [NSAttributedString.Key: Any],
        unitAttrs: [NSAttributedString.Key: Any]
    ) -> CGFloat {
        let valueNS = value as NSString
        let valueSize = valueNS.size(withAttributes: valueAttrs)
        if let unit {
            let unitNS = unit as NSString
            let unitSize = unitNS.size(withAttributes: unitAttrs)
            let totalWidth = valueSize.width + Self.valueUnitGap + unitSize.width
            let startX = rightEdge - totalWidth
            let valueY = rowY + floor((rowHeight - valueSize.height) / 2.0)
            let unitY = rowY + floor((rowHeight - unitSize.height) / 2.0) + 0.5
            valueNS.draw(at: NSPoint(x: startX, y: valueY), withAttributes: valueAttrs)
            unitNS.draw(
                at: NSPoint(x: startX + valueSize.width + Self.valueUnitGap, y: unitY),
                withAttributes: unitAttrs
            )
            return totalWidth
        } else {
            let startX = rightEdge - valueSize.width
            let valueY = rowY + floor((rowHeight - valueSize.height) / 2.0)
            valueNS.draw(at: NSPoint(x: startX, y: valueY), withAttributes: valueAttrs)
            return valueSize.width
        }
    }

    private func shortUnit(for raw: String) -> String {
        switch raw {
        case "5h": return "5h"
        case "Weekly": return "7d"
        default: return raw
        }
    }
}
