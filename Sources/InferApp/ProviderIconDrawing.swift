import AppKit
import CoreGraphics

/// Pure AppKit / CoreGraphics vector drawing for monochrome provider marks,
/// the vertical filled mandorla app mark, and the yellow warning triangle.
/// Expects a flipped (top-left origin) coordinate space.
@MainActor
enum ProviderIconDrawing {
    private struct WarningCacheKey: Hashable {
        let size: CGFloat
        let isDark: Bool
    }

    private static var warningImageCache: [WarningCacheKey: NSImage] = [:]

    static func draw(
        providerID: String,
        in context: CGContext,
        rect: CGRect,
        color: CGColor,
        applyOpticalScale: Bool = true
    ) {
        if providerID != "infer" {
            let drawRect: CGRect
            if applyOpticalScale && providerID == "antigravity" {
                // Optical compensation: -5% scale centered inside the menu bar slot.
                let insetX = rect.width * 0.025
                let insetY = rect.height * 0.025
                drawRect = rect.insetBy(dx: insetX, dy: insetY)
            } else {
                drawRect = rect
            }
            if ProviderIconLoader.drawTemplateMask(
                for: providerID,
                in: context,
                rect: drawRect,
                color: color
            ) {
                return
            }
        }

        context.saveGState()
        defer { context.restoreGState() }

        let s = min(rect.width, rect.height)
        let cx = rect.midX
        let cy = rect.midY
        let stroke = max(1.25, s * 0.115)

        context.setFillColor(color)
        context.setStrokeColor(color)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch providerID {
        case "claude":
            let rOuter = s * 0.44
            let rInner = s * 0.14
            context.setLineWidth(max(1.4, s * 0.13))
            context.beginPath()
            for i in 0..<8 {
                let angle = Double(i) * .pi / 4.0
                let dx = CGFloat(cos(angle))
                let dy = CGFloat(sin(angle))
                context.move(to: CGPoint(x: cx + dx * rInner, y: cy + dy * rInner))
                context.addLine(to: CGPoint(x: cx + dx * rOuter, y: cy + dy * rOuter))
            }
            context.strokePath()
            context.fillEllipse(in: CGRect(x: cx - s * 0.13, y: cy - s * 0.13, width: s * 0.26, height: s * 0.26))

        case "codex":
            let petalR = s * 0.21
            let orbit = s * 0.21
            context.setLineWidth(max(1.15, s * 0.10))
            for i in 0..<6 {
                let angle = Double(i) * (.pi / 3.0) - .pi / 6.0
                let px = cx + CGFloat(cos(angle)) * orbit
                let py = cy + CGFloat(sin(angle)) * orbit
                context.strokeEllipse(in: CGRect(x: px - petalR, y: py - petalR, width: petalR * 2, height: petalR * 2))
            }

        case "antigravity":
            context.setLineWidth(max(1.7, s * 0.155))
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.36, y: cy + s * 0.36))
            context.addQuadCurve(
                to: CGPoint(x: cx, y: cy - s * 0.38),
                control: CGPoint(x: cx - s * 0.14, y: cy - s * 0.08)
            )
            context.addQuadCurve(
                to: CGPoint(x: cx + s * 0.36, y: cy + s * 0.36),
                control: CGPoint(x: cx + s * 0.14, y: cy - s * 0.08)
            )
            context.strokePath()

            context.setLineWidth(max(1.2, s * 0.105))
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.18, y: cy + s * 0.14))
            context.addLine(to: CGPoint(x: cx + s * 0.18, y: cy + s * 0.14))
            context.strokePath()

        case "zai":
            context.setLineWidth(max(1.7, s * 0.155))
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.32, y: cy - s * 0.34))
            context.addLine(to: CGPoint(x: cx + s * 0.32, y: cy - s * 0.34))
            context.addLine(to: CGPoint(x: cx - s * 0.32, y: cy + s * 0.34))
            context.addLine(to: CGPoint(x: cx + s * 0.32, y: cy + s * 0.34))
            context.strokePath()

        case "cursor":
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.28, y: cy - s * 0.38))
            context.addLine(to: CGPoint(x: cx + s * 0.36, y: cy + s * 0.02))
            context.addLine(to: CGPoint(x: cx + s * 0.02, y: cy + s * 0.10))
            context.addLine(to: CGPoint(x: cx - s * 0.14, y: cy + s * 0.38))
            context.closePath()
            context.fillPath()

        case "copilot":
            context.setLineWidth(stroke)
            let outer = CGPath(
                roundedRect: CGRect(x: cx - s * 0.40, y: cy - s * 0.26, width: s * 0.80, height: s * 0.52),
                cornerWidth: s * 0.20,
                cornerHeight: s * 0.20,
                transform: nil
            )
            context.addPath(outer)
            context.strokePath()

            let leftEye = CGPath(
                roundedRect: CGRect(x: cx - s * 0.24, y: cy - s * 0.09, width: s * 0.14, height: s * 0.18),
                cornerWidth: s * 0.05,
                cornerHeight: s * 0.05,
                transform: nil
            )
            let rightEye = CGPath(
                roundedRect: CGRect(x: cx + s * 0.10, y: cy - s * 0.09, width: s * 0.14, height: s * 0.18),
                cornerWidth: s * 0.05,
                cornerHeight: s * 0.05,
                transform: nil
            )
            context.addPath(leftEye)
            context.addPath(rightEye)
            context.fillPath()

        case "grok":
            context.setLineWidth(stroke)
            context.strokeEllipse(in: CGRect(x: cx - s * 0.32, y: cy - s * 0.32, width: s * 0.64, height: s * 0.64))
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.36, y: cy + s * 0.36))
            context.addLine(to: CGPoint(x: cx + s * 0.36, y: cy - s * 0.36))
            context.strokePath()

        case "devin":
            context.setLineWidth(stroke)
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.26, y: cy - s * 0.34))
            context.addLine(to: CGPoint(x: cx - s * 0.26, y: cy + s * 0.34))
            context.addLine(to: CGPoint(x: cx + s * 0.02, y: cy + s * 0.34))
            context.addCurve(
                to: CGPoint(x: cx + s * 0.02, y: cy - s * 0.34),
                control1: CGPoint(x: cx + s * 0.42, y: cy + s * 0.34),
                control2: CGPoint(x: cx + s * 0.42, y: cy - s * 0.34)
            )
            context.closePath()
            context.strokePath()

        case "kiro":
            context.setLineWidth(max(1.5, s * 0.14))
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.26, y: cy - s * 0.34))
            context.addLine(to: CGPoint(x: cx - s * 0.26, y: cy + s * 0.34))
            context.move(to: CGPoint(x: cx + s * 0.28, y: cy - s * 0.34))
            context.addLine(to: CGPoint(x: cx - s * 0.20, y: cy + s * 0.02))
            context.addLine(to: CGPoint(x: cx + s * 0.30, y: cy + s * 0.34))
            context.strokePath()

        case "commandCode":
            context.setLineWidth(max(1.4, s * 0.13))
            context.beginPath()
            context.move(to: CGPoint(x: cx - s * 0.34, y: cy - s * 0.22))
            context.addLine(to: CGPoint(x: cx - s * 0.06, y: cy))
            context.addLine(to: CGPoint(x: cx - s * 0.34, y: cy + s * 0.22))
            context.move(to: CGPoint(x: cx + s * 0.04, y: cy + s * 0.22))
            context.addLine(to: CGPoint(x: cx + s * 0.36, y: cy + s * 0.22))
            context.strokePath()

        case "tokenHarbor":
            context.setLineWidth(stroke)
            context.beginPath()
            context.move(to: CGPoint(x: cx, y: cy - s * 0.38))
            context.addLine(to: CGPoint(x: cx + s * 0.34, y: cy))
            context.addLine(to: CGPoint(x: cx, y: cy + s * 0.38))
            context.addLine(to: CGPoint(x: cx - s * 0.34, y: cy))
            context.closePath()
            context.strokePath()
            context.fillEllipse(in: CGRect(x: cx - s * 0.10, y: cy - s * 0.10, width: s * 0.20, height: s * 0.20))

        default:
            // Vertical filled mandorla (vesica piscis): two symmetrical circular arcs
            // meeting at sharp top and bottom points, no border.
            let halfHeight = s * 0.44
            let halfWidth = halfHeight / sqrt(3.0)
            let radius = halfWidth * 2.0

            context.beginPath()
            context.addArc(
                center: CGPoint(x: cx - halfWidth, y: cy),
                radius: radius,
                startAngle: -.pi / 3.0,
                endAngle: .pi / 3.0,
                clockwise: false
            )
            context.addArc(
                center: CGPoint(x: cx + halfWidth, y: cy),
                radius: radius,
                startAngle: 2.0 * .pi / 3.0,
                endAngle: 4.0 * .pi / 3.0,
                clockwise: false
            )
            context.closePath()
            context.fillPath()
        }
    }

    static func warningTriangleImage(size: CGFloat = 13, isDark: Bool = false) -> NSImage? {
        let key = WarningCacheKey(size: size, isDark: isDark)
        if let cached = warningImageCache[key] {
            return cached
        }
        guard let fillBase = NSImage(
            systemSymbolName: "exclamationmark.triangle.fill",
            accessibilityDescription: "Ошибка или нет связи"
        ) else {
            return nil
        }

        let fillColor = isDark
            ? NSColor(srgbRed: 1.0, green: 0.71, blue: 0.11, alpha: 1.0)
            : NSColor(srgbRed: 0.90, green: 0.52, blue: 0.0, alpha: 1.0)
        let outlineColor = isDark
            ? NSColor(srgbRed: 0.30, green: 0.16, blue: 0.0, alpha: 0.45)
            : NSColor(srgbRed: 0.55, green: 0.28, blue: 0.0, alpha: 0.85)

        let fillConfig = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.black, fillColor]))
        let configuredFill = fillBase.withSymbolConfiguration(fillConfig) ?? fillBase

        let outlineImage: NSImage? = NSImage(
            systemSymbolName: "exclamationmark.triangle",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [outlineColor]))
        )

        let canvasSize = configuredFill.size
        guard canvasSize.width > 0, canvasSize.height > 0 else {
            warningImageCache[key] = configuredFill
            return configuredFill
        }

        let composed = NSImage(size: canvasSize, flipped: false) { bounds in
            configuredFill.draw(
                in: bounds,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            outlineImage?.draw(
                in: bounds,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            return true
        }
        warningImageCache[key] = composed
        return composed
    }
}
