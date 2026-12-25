import AppKit
import QuotaCore

/// Pure AppKit menu bar surface (zero SwiftUI / NSHostingView overhead at rest):
/// - In `.alwaysExpanded`: shows the strip of selected providers (5-hour top, weekly bottom; single limit centered).
/// - In `.compactHover`: shows only the vertical filled mandorla at rest and expands horizontally
///   in place on hover without flicker or a separate hover window.
@MainActor
final class MenuBarIndicator {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private var stripView: MenuBarStripNSView?
    private var trackingView: HoverTrackingView?
    private var selectedItems: [ProviderDisplayItem] = []
    private var displayMode: MenuBarDisplayMode = .alwaysExpanded
    private var showPercentSign = true
    private var lastUpdated: Date?
    private var language: AppLanguage = .en
    private var isHoverExpanded = false
    private var isMenuOpen = false
    private var collapseWorkItem: DispatchWorkItem?
    private var hoverWatchdogTimer: Timer?
    private var animationTimer: Timer?
    private var animationStartTime: CFTimeInterval = 0
    private var animationStartProgress: Double = 0
    private var animationTargetProgress: Double = 0
    private var expansionProgress: Double = 0
    private var hasRenderedInitialState = false

    private static let collapseDelay: TimeInterval = 0.20
    private static let watchdogInterval: TimeInterval = 0.25
    private static let animationDuration: TimeInterval = 0.24

    init() {
        item.button?.title = ""
        item.button?.toolTip = "Inferro"
        installViewsIfNeeded()
        update([], mode: .alwaysExpanded, showPercentSign: true)
    }

    func update(
        _ items: [ProviderDisplayItem],
        mode: MenuBarDisplayMode,
        showPercentSign: Bool = true,
        lastUpdated: Date? = nil,
        language: AppLanguage = .en
    ) {
        if hasRenderedInitialState
            && selectedItems == items
            && displayMode == mode
            && self.showPercentSign == showPercentSign
            && self.lastUpdated == lastUpdated
            && self.language == language {
            return
        }
        hasRenderedInitialState = true
        selectedItems = items
        displayMode = mode
        self.showPercentSign = showPercentSign
        self.lastUpdated = lastUpdated
        self.language = language

        if mode == .alwaysExpanded || items.isEmpty {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
            stopHoverWatchdog()
            stopExpansionAnimation()
            isHoverExpanded = false
            expansionProgress = mode == .alwaysExpanded && !items.isEmpty ? 1.0 : 0.0
        }

        applyVisualState()
    }

    func invalidate() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        stopHoverWatchdog()
        stopExpansionAnimation()
    }

    func setMenuOpen(_ open: Bool) {
        isMenuOpen = open
        if open {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
        } else if MenuBarExpansionLogic.shouldCollapseAfterDelay(
            mode: displayMode,
            isHoverExpanded: isHoverExpanded,
            isMenuOpen: false,
            isPointerInside: isPointerInsideStatusItem()
        ) {
            scheduleCollapse()
        }
    }

    private func installViewsIfNeeded() {
        guard let button = item.button else { return }

        if stripView == nil {
            let view = MenuBarStripNSView(frame: button.bounds)
            view.autoresizingMask = [.width, .height]
            button.addSubview(view)
            stripView = view
        }

        let needsHoverTracking = (displayMode == .compactHover && !selectedItems.isEmpty)
        if needsHoverTracking {
            if trackingView == nil {
                let tracker = HoverTrackingView(frame: button.bounds)
                tracker.autoresizingMask = [.width, .height]
                tracker.onMouseEntered = { [weak self] in
                    self?.handleMouseEntered()
                }
                tracker.onMouseExited = { [weak self] in
                    self?.handleMouseExited()
                }
                button.addSubview(tracker)
                trackingView = tracker
            }
        } else if let existing = trackingView {
            existing.disableTracking()
            existing.removeFromSuperview()
            trackingView = nil
        }
    }

    private func handleMouseEntered() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil

        guard MenuBarExpansionLogic.shouldExpandOnMouseEnter(
            mode: displayMode,
            hasItems: !selectedItems.isEmpty,
            isHoverExpanded: isHoverExpanded
        ) else { return }

        isHoverExpanded = true
        animateExpansion(to: 1.0)
        startHoverWatchdog()
    }

    private func handleMouseExited() {
        guard MenuBarExpansionLogic.shouldScheduleCollapseOnMouseExit(
            mode: displayMode,
            isHoverExpanded: isHoverExpanded,
            isMenuOpen: isMenuOpen
        ) else { return }
        scheduleCollapse()
    }

    private func scheduleCollapse() {
        collapseWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.collapseWorkItem = nil
                guard MenuBarExpansionLogic.shouldCollapseAfterDelay(
                    mode: self.displayMode,
                    isHoverExpanded: self.isHoverExpanded,
                    isMenuOpen: self.isMenuOpen,
                    isPointerInside: self.isPointerInsideStatusItem()
                ) else { return }
                self.isHoverExpanded = false
                self.stopHoverWatchdog()
                self.animateExpansion(to: 0.0)
            }
        }
        collapseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.collapseDelay, execute: work)
    }

    private func animateExpansion(to target: Double) {
        stopExpansionAnimation()
        let clampedTarget = min(max(target, 0.0), 1.0)
        if abs(expansionProgress - clampedTarget) < 0.001 {
            expansionProgress = clampedTarget
            applyVisualState()
            return
        }
        animationStartTime = CACurrentMediaTime()
        animationStartProgress = expansionProgress
        animationTargetProgress = clampedTarget
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stepExpansionAnimation()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
        stepExpansionAnimation()
    }

    private func stepExpansionAnimation() {
        let elapsed = CACurrentMediaTime() - animationStartTime
        let rawT = min(max(elapsed / Self.animationDuration, 0.0), 1.0)
        let easedT: Double
        if animationTargetProgress > animationStartProgress {
            // Delicate ease-out cubic on reveal.
            easedT = 1.0 - pow(1.0 - rawT, 3.0)
        } else {
            // Smooth ease-in-out cubic on collapse.
            easedT = rawT < 0.5
                ? 4.0 * rawT * rawT * rawT
                : 1.0 - pow(-2.0 * rawT + 2.0, 3.0) / 2.0
        }
        expansionProgress = animationStartProgress + (animationTargetProgress - animationStartProgress) * easedT
        applyVisualState()

        if rawT >= 1.0 {
            expansionProgress = animationTargetProgress
            stopExpansionAnimation()
            applyVisualState()
        }
    }

    private func stopExpansionAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
    }

    private func startHoverWatchdog() {
        stopHoverWatchdog()
        hoverWatchdogTimer = Timer.scheduledTimer(withTimeInterval: Self.watchdogInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.displayMode == .compactHover, self.isHoverExpanded else {
                    self.stopHoverWatchdog()
                    return
                }
                guard !self.isMenuOpen else { return }
                if !self.isPointerInsideStatusItem() && self.collapseWorkItem == nil {
                    self.scheduleCollapse()
                }
            }
        }
    }

    private func stopHoverWatchdog() {
        hoverWatchdogTimer?.invalidate()
        hoverWatchdogTimer = nil
    }

    private func isPointerInsideStatusItem() -> Bool {
        guard let window = item.button?.window else { return false }
        let paddedFrame = window.frame.insetBy(dx: -4, dy: -4)
        return paddedFrame.contains(NSEvent.mouseLocation)
    }

    private func applyVisualState() {
        guard let button = item.button else { return }
        installViewsIfNeeded()
        guard let stripView else { return }

        let effectiveProgress: Double
        if selectedItems.isEmpty {
            effectiveProgress = 0.0
        } else if displayMode == .alwaysExpanded {
            effectiveProgress = 1.0
        } else {
            effectiveProgress = expansionProgress
        }

        let compactLayout = stripView.computeLayout(for: [], showPercentSign: showPercentSign)
        let expandedLayout = selectedItems.isEmpty
            ? compactLayout
            : stripView.computeLayout(for: selectedItems, showPercentSign: showPercentSign)

        let interpolatedWidth = compactLayout.totalWidth
            + (expandedLayout.totalWidth - compactLayout.totalWidth) * effectiveProgress
        let width = CGFloat(interpolatedWidth.rounded())
        let height = button.bounds.height > 0 ? button.bounds.height : 22
        let frame = NSRect(x: 0, y: 0, width: width, height: height)

        if item.length != width {
            item.length = width
        }
        if stripView.frame != frame {
            stripView.frame = frame
        }
        if trackingView?.frame != frame {
            trackingView?.frame = frame
        }
        stripView.update(
            layout: effectiveProgress > 0.001 ? expandedLayout : compactLayout,
            compactMarkX: compactLayout.compactMarkX,
            showPercentSign: showPercentSign,
            revealProgress: effectiveProgress
        )
        trackingView?.updateTrackingAreas()

        let updatedTooltip = Self.formatUpdatedTooltip(lastUpdated, language: language)
        button.toolTip = updatedTooltip

        if selectedItems.isEmpty {
            button.setAccessibilityTitle("Inferro")
        } else if displayMode == .compactHover && !isHoverExpanded {
            button.setAccessibilityTitle("Inferro — AI service quotas")
        } else {
            let names = selectedItems.map(\.name).joined(separator: " · ")
            button.setAccessibilityTitle("Inferro: \(names)")
        }
    }

    private static var timestampFormatters: [String: DateFormatter] = [:]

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

    private static func formatUpdatedTooltip(_ date: Date?, language: AppLanguage) -> String {
        guard let date else {
            return "Inferro"
        }
        let prefix = L10n.t("Updated", "Обновлено", lang: language)
        let localeID = language == .ru ? "ru_RU" : "en_US_POSIX"
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "\(prefix) \(formatter(format: "HH:mm", localeID: localeID).string(from: date))"
        } else if calendar.isDateInYesterday(date) {
            let label = L10n.t("Yesterday", "вчера", lang: language)
            return "\(prefix) \(label) \(formatter(format: "HH:mm", localeID: localeID).string(from: date))"
        } else {
            let fmt = language == .ru ? "d MMM HH:mm" : "MMM d HH:mm"
            return "\(prefix) \(formatter(format: fmt, localeID: localeID).string(from: date))"
        }
    }
}

/// Pure AppKit view drawing the menu bar strip directly via CoreGraphics + NSString
/// without SwiftUI hosting, avoiding AttributeGraph/Metal startup cost and layout recursion.
private final class MenuBarStripNSView: NSView {
    private static let dualFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
    private static let singleFont = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .medium)
    private static let loadingFont = NSFont.systemFont(ofSize: 12.0, weight: .medium)

    private static let dualMeasureAttributes: [NSAttributedString.Key: Any] = [.font: dualFont]
    private static let singleMeasureAttributes: [NSAttributedString.Key: Any] = [.font: singleFont]
    private static let loadingMeasureAttributes: [NSAttributedString.Key: Any] = [.font: loadingFont]

    private var showPercentSign = true
    private var revealProgress: Double = 1.0
    private var compactMarkX: Double = (MenuBarStripLayout.compactWidth - MenuBarStripLayout.iconSize) / 2.0
    private var layout = MenuBarStripLayout.compute(
        items: [],
        measureDual: { _ in 0 },
        measureSingle: { _ in 0 },
        measureLoading: { 0 }
    )

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    func computeLayout(
        for items: [ProviderDisplayItem],
        showPercentSign: Bool
    ) -> MenuBarStripLayout.Result {
        MenuBarStripLayout.compute(
            items: items,
            showPercentSign: showPercentSign,
            measureDual: { text in
                Double((text as NSString).size(withAttributes: Self.dualMeasureAttributes).width)
            },
            measureSingle: { text in
                Double((text as NSString).size(withAttributes: Self.singleMeasureAttributes).width)
            },
            measureLoading: {
                Double(("…" as NSString).size(withAttributes: Self.loadingMeasureAttributes).width)
            }
        )
    }

    func update(
        layout: MenuBarStripLayout.Result,
        compactMarkX: Double,
        showPercentSign: Bool,
        revealProgress: Double
    ) {
        self.layout = layout
        self.compactMarkX = compactMarkX
        self.showPercentSign = showPercentSign
        self.revealProgress = revealProgress
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        let primaryColor = NSColor.labelColor
        let secondaryColor = NSColor.secondaryLabelColor
        let iconSize = CGFloat(MenuBarStripLayout.iconSize)
        let iconY = floor((bounds.height - iconSize) / 2.0)

        if layout.showsCompactMarkOnly || revealProgress <= 0.001 {
            let markRect = CGRect(
                x: CGFloat(compactMarkX),
                y: iconY,
                width: iconSize,
                height: iconSize
            )
            ProviderIconDrawing.draw(
                providerID: "infer",
                in: context,
                rect: markRect,
                color: primaryColor.cgColor
            )
            return
        }

        // Cross-fade the compact mandorla out during the first third of expansion.
        if revealProgress < 0.35 {
            let markAlpha = CGFloat(max(0.0, 1.0 - (revealProgress / 0.35)))
            let markRect = CGRect(
                x: CGFloat(compactMarkX),
                y: iconY,
                width: iconSize,
                height: iconSize
            )
            ProviderIconDrawing.draw(
                providerID: "infer",
                in: context,
                rect: markRect,
                color: primaryColor.withAlphaComponent(markAlpha).cgColor
            )
        }

        let contentAlpha = CGFloat(min(1.0, max(0.0, revealProgress * 1.35)))
        let slideOffset = CGFloat((1.0 - revealProgress) * -6.0)
        let activePrimary = primaryColor.withAlphaComponent(contentAlpha)
        let activeSecondary = secondaryColor.withAlphaComponent(contentAlpha)

        let dualAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.dualFont,
            .foregroundColor: activePrimary
        ]
        let singleAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.singleFont,
            .foregroundColor: activePrimary
        ]
        let loadingAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.loadingFont,
            .foregroundColor: activeSecondary
        ]

        context.saveGState()
        context.clip(to: bounds)
        defer { context.restoreGState() }

        for block in layout.blocks {
            let iconRect = CGRect(
                x: CGFloat(block.iconX) + slideOffset,
                y: iconY,
                width: iconSize,
                height: iconSize
            )
            ProviderIconDrawing.draw(
                providerID: block.item.iconID,
                in: context,
                rect: iconRect,
                color: activePrimary.cgColor
            )

            let metricX = CGFloat(block.metricX) + slideOffset

            switch block.item.content {
            case let .dual(session, weekly):
                let topValue = animatedMetricText(session) as NSString
                let bottomValue = animatedMetricText(weekly) as NSString
                let topSize = topValue.size(withAttributes: dualAttrs)
                let bottomSize = bottomValue.size(withAttributes: dualAttrs)
                let lineGap: CGFloat = -1.5
                let totalHeight = topSize.height + bottomSize.height + lineGap
                let startY = floor((bounds.height - totalHeight) / 2.0)

                // Left-aligned stacked tabular figures (5-hour top, weekly bottom).
                topValue.draw(at: NSPoint(x: metricX, y: startY), withAttributes: dualAttrs)
                bottomValue.draw(
                    at: NSPoint(x: metricX, y: startY + topSize.height + lineGap),
                    withAttributes: dualAttrs
                )

            case let .single(metric):
                let valueText = animatedMetricText(metric) as NSString
                let valueSize = valueText.size(withAttributes: singleAttrs)
                let valueY = floor((bounds.height - valueSize.height) / 2.0)
                valueText.draw(at: NSPoint(x: metricX, y: valueY), withAttributes: singleAttrs)

            case .warning:
                let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                if let warning = ProviderIconDrawing.warningTriangleImage(
                    size: CGFloat(MenuBarStripLayout.warningIconSize),
                    isDark: isDark
                ) {
                    let s = CGFloat(MenuBarStripLayout.warningIconSize)
                    let aspect = warning.size.height > 0 ? (warning.size.width / warning.size.height) : 1.0
                    let drawW = min(s, s * aspect)
                    let drawH = aspect > 1.0 ? (s / aspect) : s
                    let drawX = metricX + floor((s - drawW) / 2.0)
                    let drawY = floor((bounds.height - drawH) / 2.0)
                    warning.draw(
                        in: NSRect(x: drawX, y: drawY, width: drawW, height: drawH),
                        from: .zero,
                        operation: .sourceOver,
                        fraction: contentAlpha,
                        respectFlipped: true,
                        hints: nil
                    )
                }

            case .loading:
                let text = "…" as NSString
                let size = text.size(withAttributes: loadingAttrs)
                let y = floor((bounds.height - size.height) / 2.0)
                text.draw(at: NSPoint(x: metricX, y: y), withAttributes: loadingAttrs)
            }
        }
    }

    private func animatedMetricText(_ metric: QuotaMetricValue) -> String {
        if revealProgress >= 0.999 {
            return metric.formattedValue(showPercentSign: showPercentSign)
        }
        let displayed = Int((Double(metric.percent) * revealProgress).rounded())
        return showPercentSign ? "\(displayed)%" : "\(displayed)"
    }
}

/// Transparent overlay that tracks pointer enter/exit across the status item's live bounds
/// while passing all clicks through to the underlying `NSStatusBarButton`.
private final class HoverTrackingView: NSView {
    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?
    private var area: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func disableTracking() {
        if let area {
            removeTrackingArea(area)
            self.area = nil
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        disableTracking()
        guard superview != nil else { return }
        let next = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(next)
        area = next
    }

    override func mouseEntered(with event: NSEvent) {
        onMouseEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        onMouseExited?()
    }
}
