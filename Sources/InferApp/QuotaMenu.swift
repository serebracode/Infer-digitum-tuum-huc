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
    private var latestUpdateItem: UpdateMenuItemState?
    private weak var latestTarget: AppController?
    private var isOpen = false

    func update(
        items: [ProviderDisplayItem],
        lastUpdated: Date?,
        language: AppLanguage,
        updateItem: UpdateMenuItemState? = nil,
        target: AppController
    ) {
        latestItems = items
        latestUpdated = lastUpdated
        latestLanguage = language
        latestUpdateItem = updateItem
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

        if let updateItem = latestUpdateItem {
            let updateMenuItem = NSMenuItem(
                title: updateItem.title(isRussian: lang == .ru),
                action: updateItem.isDownloading ? nil : #selector(AppController.downloadUpdateAction),
                keyEquivalent: ""
            )
            updateMenuItem.target = latestTarget
            updateMenuItem.isEnabled = !updateItem.isDownloading
            menu.addItem(updateMenuItem)
        }

        menu.addItem(.separator())

        menu.addItem(makeQuitMenuItem(language: lang))
    }

    private func makeQuitMenuItem(language: AppLanguage) -> NSMenuItem {
        let menuItem = NSMenuItem()
        let title = L10n.t("Quit", "Выход", lang: language)
        let hint = L10n.t("Click again", "Нажмите ещё раз", lang: language)
        let target = latestTarget
        let menuRef = menu
        let view = DropdownQuitRowNSView(
            frame: NSRect(x: 0, y: 0, width: Self.rowWidth, height: 24),
            title: title,
            confirmHint: hint
        ) {
            menuRef.cancelTracking()
            target?.quit()
        }
        menuItem.view = view
        return menuItem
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
            rowHeight: rowHeight,
            openedAt: Date()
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
    private static let columnWidth: CGFloat = 56
    private static let columnGap: CGFloat = 10
    private static let valueUnitGap: CGFloat = 2.5

    private let items: [ProviderDisplayItem]
    private let language: AppLanguage
    private let rowHeight: CGFloat
    private let openedAt: Date
    private var hoveredRowIndex: Int?
    private var trackingAreaRef: NSTrackingArea?

    init(
        frame: NSRect,
        items: [ProviderDisplayItem],
        language: AppLanguage,
        rowHeight: CGFloat,
        openedAt: Date
    ) {
        self.items = items
        self.language = language
        self.rowHeight = rowHeight
        self.openedAt = openedAt
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        updateHoverRow(from: event)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHoverRow(from: event)
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredRowIndex != nil {
            hoveredRowIndex = nil
            needsDisplay = true
        }
    }

    private func updateHoverRow(from event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let cardTop = Self.outerTopPadding + Self.cardVerticalPadding
        guard bounds.contains(point) else {
            if hoveredRowIndex != nil {
                hoveredRowIndex = nil
                needsDisplay = true
            }
            return
        }
        let relativeY = point.y - cardTop
        let index = Int(floor(relativeY / rowHeight))
        let nextIndex = (index >= 0 && index < items.count) ? index : nil
        if hoveredRowIndex != nextIndex {
            hoveredRowIndex = nextIndex
            needsDisplay = true
        }
    }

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

        let isRussian = language == .ru
        let iconX = cardRect.minX + Self.innerHorizontalPadding
        let nameX = iconX + Self.iconSize + Self.iconNameGap
        let trailingEdge = cardRect.maxX - Self.innerHorizontalPadding
        let col2Right = trailingEdge
        let col1Right = col2Right - Self.columnWidth - Self.columnGap

        for (index, item) in items.enumerated() {
            let rowY = cardRect.minY + Self.cardVerticalPadding + CGFloat(index) * rowHeight
            let isHoveredRow = (index == hoveredRowIndex) && rowHasCountdown(item, isRussian: isRussian)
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
                if isHoveredRow,
                   let parts = session.resetCountdownParts(now: openedAt, isRussian: isRussian) {
                    drawCountdownParts(
                        parts,
                        rightEdge: col1Right,
                        rowY: rowY,
                        valueAttrs: valueAttrs,
                        unitAttrs: unitAttrs
                    )
                } else {
                    drawValueWithUnit(
                        value: session.formattedValue(showPercentSign: true),
                        unit: shortUnit(for: session.periodLabel ?? "5h"),
                        rightEdge: col1Right,
                        rowY: rowY,
                        valueAttrs: valueAttrs,
                        unitAttrs: unitAttrs
                    )
                }

                if isHoveredRow,
                   let parts = weekly.resetCountdownParts(now: openedAt, isRussian: isRussian) {
                    drawCountdownParts(
                        parts,
                        rightEdge: col2Right,
                        rowY: rowY,
                        valueAttrs: valueAttrs,
                        unitAttrs: unitAttrs
                    )
                } else {
                    drawValueWithUnit(
                        value: weekly.formattedValue(showPercentSign: true),
                        unit: shortUnit(for: weekly.periodLabel ?? "Weekly"),
                        rightEdge: col2Right,
                        rowY: rowY,
                        valueAttrs: valueAttrs,
                        unitAttrs: unitAttrs
                    )
                }
                rightContentLeft = col1Right - Self.columnWidth

            case let .single(metric):
                let unit = metric.periodLabel.map(shortUnit(for:))
                let countdownParts = isHoveredRow
                    ? metric.resetCountdownParts(now: openedAt, isRussian: isRussian)
                    : nil
                if unit == "5h" {
                    if let countdownParts {
                        drawCountdownParts(
                            countdownParts,
                            rightEdge: col1Right,
                            rowY: rowY,
                            valueAttrs: valueAttrs,
                            unitAttrs: unitAttrs
                        )
                    } else {
                        drawValueWithUnit(
                            value: metric.formattedValue(showPercentSign: true),
                            unit: unit,
                            rightEdge: col1Right,
                            rowY: rowY,
                            valueAttrs: valueAttrs,
                            unitAttrs: unitAttrs
                        )
                    }
                    rightContentLeft = col1Right - Self.columnWidth
                } else {
                    let drawnWidth: CGFloat
                    if let countdownParts {
                        drawnWidth = drawCountdownParts(
                            countdownParts,
                            rightEdge: col2Right,
                            rowY: rowY,
                            valueAttrs: valueAttrs,
                            unitAttrs: unitAttrs
                        )
                    } else {
                        drawnWidth = drawValueWithUnit(
                            value: metric.formattedValue(showPercentSign: true),
                            unit: unit,
                            rightEdge: col2Right,
                            rowY: rowY,
                            valueAttrs: valueAttrs,
                            unitAttrs: unitAttrs
                        )
                    }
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

    private func rowHasCountdown(_ item: ProviderDisplayItem, isRussian: Bool) -> Bool {
        switch item.content {
        case let .dual(session, weekly):
            return session.resetCountdownParts(now: openedAt, isRussian: isRussian) != nil
                || weekly.resetCountdownParts(now: openedAt, isRussian: isRussian) != nil
        case let .single(metric):
            return metric.resetCountdownParts(now: openedAt, isRussian: isRussian) != nil
        case .warning, .loading:
            return false
        }
    }

    @discardableResult
    private func drawCountdownParts(
        _ parts: [(value: String, unit: String)],
        rightEdge: CGFloat,
        rowY: CGFloat,
        valueAttrs: [NSAttributedString.Key: Any],
        unitAttrs: [NSAttributedString.Key: Any]
    ) -> CGFloat {
        let partGap: CGFloat = 3.5
        let measured = parts.map { part -> (NSString, CGSize, NSString, CGSize) in
            let vNS = part.value as NSString
            let uNS = part.unit as NSString
            return (vNS, vNS.size(withAttributes: valueAttrs), uNS, uNS.size(withAttributes: unitAttrs))
        }
        let totalWidth = measured.enumerated().reduce(CGFloat(0)) { acc, entry in
            let (_, vSize, _, uSize) = entry.element
            return acc + vSize.width + uSize.width + (entry.offset > 0 ? partGap : 0)
        }
        var cursorX = rightEdge - totalWidth
        for (idx, item) in measured.enumerated() {
            if idx > 0 { cursorX += partGap }
            let (vNS, vSize, uNS, uSize) = item
            let valueY = rowY + floor((rowHeight - vSize.height) / 2.0)
            let unitY = rowY + floor((rowHeight - uSize.height) / 2.0) + 0.5
            vNS.draw(at: NSPoint(x: cursorX, y: valueY), withAttributes: valueAttrs)
            cursorX += vSize.width
            uNS.draw(at: NSPoint(x: cursorX, y: unitY), withAttributes: unitAttrs)
            cursorX += uSize.width
        }
        return totalWidth
    }

    private func shortUnit(for raw: String) -> String {
        switch raw {
        case "5h": return "5h"
        case "Weekly": return "7d"
        default: return raw
        }
    }
}

/// Pure AppKit Quit menu row that keeps the menu open on the first click,
/// reveals a right-aligned "Click again" / "Нажмите ещё раз" prompt in place,
/// and terminates on the second click.
private final class DropdownQuitRowNSView: NSView {
    private static let titleFont = NSFont.menuFont(ofSize: 0)
    private static let hintFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    private static let highlightInsetX: CGFloat = 5
    private static let textInsetX: CGFloat = 14

    private let title: String
    private let confirmHint: String
    private let onConfirmQuit: () -> Void
    private var isHovered = false
    private var isArmed = false
    private var trackingAreaRef: NSTrackingArea?
    private var disarmWorkItem: DispatchWorkItem?

    init(
        frame: NSRect,
        title: String,
        confirmHint: String,
        onConfirmQuit: @escaping () -> Void
    ) {
        self.title = title
        self.confirmHint = confirmHint
        self.onConfirmQuit = onConfirmQuit
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            disarmWorkItem?.cancel()
            disarmWorkItem = nil
        }
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }

        if isArmed {
            disarmWorkItem?.cancel()
            disarmWorkItem = nil
            onConfirmQuit()
            return
        }

        isArmed = true
        needsDisplay = true

        disarmWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isArmed = false
                self.disarmWorkItem = nil
                self.needsDisplay = true
            }
        }
        disarmWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: work)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        if isHovered {
            let highlightRect = CGRect(
                x: Self.highlightInsetX,
                y: 1,
                width: bounds.width - Self.highlightInsetX * 2,
                height: bounds.height - 2
            )
            let path = CGPath(
                roundedRect: highlightRect,
                cornerWidth: 5,
                cornerHeight: 5,
                transform: nil
            )
            context.saveGState()
            context.addPath(path)
            context.setFillColor(NSColor.controlAccentColor.cgColor)
            context.fillPath()
            context.restoreGState()
        }

        let titleColor: NSColor = isHovered ? .white : .labelColor
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.titleFont,
            .foregroundColor: titleColor
        ]
        let titleNS = title as NSString
        let titleSize = titleNS.size(withAttributes: titleAttrs)
        let titleY = floor((bounds.height - titleSize.height) / 2.0)
        titleNS.draw(at: NSPoint(x: Self.textInsetX, y: titleY), withAttributes: titleAttrs)

        if isArmed {
            let hintColor: NSColor = isHovered
                ? NSColor.white.withAlphaComponent(0.85)
                : .secondaryLabelColor
            let hintAttrs: [NSAttributedString.Key: Any] = [
                .font: Self.hintFont,
                .foregroundColor: hintColor
            ]
            let hintNS = confirmHint as NSString
            let hintSize = hintNS.size(withAttributes: hintAttrs)
            let hintX = bounds.width - Self.textInsetX - hintSize.width
            let hintY = floor((bounds.height - hintSize.height) / 2.0)
            hintNS.draw(at: NSPoint(x: hintX, y: hintY), withAttributes: hintAttrs)
        }
    }
}
