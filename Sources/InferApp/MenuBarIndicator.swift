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
    private var isHoverExpanded = false
    private var isMenuOpen = false
    private var collapseWorkItem: DispatchWorkItem?
    private var hoverWatchdogTimer: Timer?
    private var hasRenderedInitialState = false

    private static let collapseDelay: TimeInterval = 0.20
    private static let watchdogInterval: TimeInterval = 0.25

    init() {
        item.button?.title = ""
        item.button?.toolTip = "Inferro — лимиты AI-сервисов"
        installViewsIfNeeded()
        update([], mode: .alwaysExpanded)
    }

    func update(_ items: [ProviderDisplayItem], mode: MenuBarDisplayMode) {
        if hasRenderedInitialState && selectedItems == items && displayMode == mode {
            return
        }
        hasRenderedInitialState = true
        selectedItems = items
        displayMode = mode

        if mode == .alwaysExpanded || items.isEmpty {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
            stopHoverWatchdog()
            isHoverExpanded = false
        }

        applyVisualState()
    }

    func invalidate() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        stopHoverWatchdog()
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
        applyVisualState()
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
                self.applyVisualState()
            }
        }
        collapseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.collapseDelay, execute: work)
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

        let visibleItems = MenuBarExpansionLogic.visibleItems(
            from: selectedItems,
            mode: displayMode,
            isHoverExpanded: isHoverExpanded
        )
        let layout = stripView.computeLayout(for: visibleItems)
        let width = CGFloat(layout.totalWidth)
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
        stripView.update(layout: layout)
        trackingView?.updateTrackingAreas()

        if selectedItems.isEmpty {
            button.toolTip = "Inferro — откройте меню для просмотра лимитов"
            button.setAccessibilityTitle("Inferro")
        } else if displayMode == .compactHover && !isHoverExpanded {
            button.toolTip = "Inferro — наведите для просмотра, нажмите для списка"
            button.setAccessibilityTitle("Inferro — лимиты AI-сервисов")
        } else {
            let names = selectedItems.map(\.name).joined(separator: " · ")
            button.toolTip = names
            button.setAccessibilityTitle("Inferro: \(names)")
        }
    }
}

/// Pure AppKit view drawing the menu bar strip directly via CoreGraphics + NSString
/// without SwiftUI hosting, avoiding AttributeGraph/Metal startup cost and layout recursion.
private final class MenuBarStripNSView: NSView {
    private static let dualLabelFont = NSFont.systemFont(ofSize: 8.0, weight: .semibold)
    private static let dualFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    private static let singleLabelFont = NSFont.systemFont(ofSize: 8.0, weight: .semibold)
    private static let singleFont = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .medium)
    private static let loadingFont = NSFont.systemFont(ofSize: 12.0, weight: .medium)

    private static let dualMeasureAttributes: [NSAttributedString.Key: Any] = [.font: dualFont]
    private static let singleMeasureAttributes: [NSAttributedString.Key: Any] = [.font: singleFont]
    private static let loadingMeasureAttributes: [NSAttributedString.Key: Any] = [.font: loadingFont]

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

    func computeLayout(for items: [ProviderDisplayItem]) -> MenuBarStripLayout.Result {
        MenuBarStripLayout.compute(
            items: items,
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

    func update(layout: MenuBarStripLayout.Result) {
        self.layout = layout
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        let primaryColor = NSColor.labelColor
        let secondaryColor = NSColor.secondaryLabelColor
        let iconSize = CGFloat(MenuBarStripLayout.iconSize)
        let iconY = floor((bounds.height - iconSize) / 2.0)

        if layout.showsCompactMarkOnly {
            let markRect = CGRect(
                x: CGFloat(layout.compactMarkX),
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

        let dualLabelAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.dualLabelFont,
            .foregroundColor: secondaryColor
        ]
        let dualAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.dualFont,
            .foregroundColor: primaryColor
        ]
        let singleLabelAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.singleLabelFont,
            .foregroundColor: secondaryColor
        ]
        let singleAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.singleFont,
            .foregroundColor: primaryColor
        ]
        let loadingAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.loadingFont,
            .foregroundColor: secondaryColor
        ]

        for block in layout.blocks {
            let iconRect = CGRect(
                x: CGFloat(block.iconX),
                y: iconY,
                width: iconSize,
                height: iconSize
            )
            ProviderIconDrawing.draw(
                providerID: block.item.iconID,
                in: context,
                rect: iconRect,
                color: primaryColor.cgColor
            )

            let metricX = CGFloat(block.metricX)
            let metricWidth = CGFloat(block.metricWidth)

            switch block.item.content {
            case let .dual(session, weekly):
                let topLabel = "S" as NSString
                let bottomLabel = "W" as NSString
                let topValue = "\(session.percent)%" as NSString
                let bottomValue = "\(weekly.percent)%" as NSString
                let topSize = topValue.size(withAttributes: dualAttrs)
                let bottomSize = bottomValue.size(withAttributes: dualAttrs)
                let labelHeight = topLabel.size(withAttributes: dualLabelAttrs).height
                let lineGap: CGFloat = -1.5
                let totalHeight = topSize.height + bottomSize.height + lineGap
                let startY = floor((bounds.height - totalHeight) / 2.0)
                let labelYOffset = floor((topSize.height - labelHeight) / 2.0)

                // Left-aligned S / W micro labels (8pt) + right-aligned tabular percentages (8.5pt).
                topLabel.draw(at: NSPoint(x: metricX, y: startY + labelYOffset), withAttributes: dualLabelAttrs)
                let topValueX = metricX + max(9, metricWidth - topSize.width)
                topValue.draw(at: NSPoint(x: topValueX, y: startY), withAttributes: dualAttrs)

                let bottomY = startY + topSize.height + lineGap
                bottomLabel.draw(at: NSPoint(x: metricX, y: bottomY + labelYOffset), withAttributes: dualLabelAttrs)
                let bottomValueX = metricX + max(9, metricWidth - bottomSize.width)
                bottomValue.draw(at: NSPoint(x: bottomValueX, y: bottomY), withAttributes: dualAttrs)

            case let .single(metric):
                let valueText = "\(metric.percent)%" as NSString
                let valueSize = valueText.size(withAttributes: singleAttrs)
                let valueY = floor((bounds.height - valueSize.height) / 2.0)
                if let prefix = metric.prefix {
                    let prefixText = prefix as NSString
                    let prefixSize = prefixText.size(withAttributes: singleLabelAttrs)
                    let prefixY = floor((bounds.height - prefixSize.height) / 2.0)
                    prefixText.draw(at: NSPoint(x: metricX, y: prefixY), withAttributes: singleLabelAttrs)
                    valueText.draw(at: NSPoint(x: metricX + prefixSize.width + 2.0, y: valueY), withAttributes: singleAttrs)
                } else {
                    valueText.draw(at: NSPoint(x: metricX, y: valueY), withAttributes: singleAttrs)
                }

            case .warning:
                if let warning = ProviderIconDrawing.warningTriangleImage(
                    size: CGFloat(MenuBarStripLayout.warningIconSize)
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
                        fraction: 1.0,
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

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area {
            removeTrackingArea(area)
        }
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
