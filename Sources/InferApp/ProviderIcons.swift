import AppKit
import SwiftUI

/// Monochrome vector icons for providers and the compact Inferro mandorla mark.
/// All marks adapt automatically to macOS light and dark appearances.
struct ProviderIconView: View {
    let providerID: String
    var size: CGFloat = 15

    var body: some View {
        if providerID == "infer" {
            Image(nsImage: Self.mandorlaTemplateImage(size: size))
                .renderingMode(.template)
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Canvas { context, canvasSize in
                let rect = CGRect(origin: .zero, size: canvasSize)
                drawMark(in: context, rect: rect, providerID: providerID)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }
    }

    @MainActor
    private static var mandorlaCache: [CGFloat: NSImage] = [:]

    /// Vertical filled mandorla (vesica piscis): two symmetrical circular arcs
    /// meeting at sharp top and bottom points, no border, template image for auto dark-mode inversion.
    @MainActor
    private static func mandorlaTemplateImage(size: CGFloat) -> NSImage {
        if let cached = mandorlaCache[size] {
            return cached
        }
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = min(rect.width, rect.height)
            let cx = rect.midX
            let cy = rect.midY
            // Classic vesica piscis proportions: half-height a, half-width b = a / sqrt(3), arc radius R = 2b.
            let halfHeight = s * 0.44
            let halfWidth = halfHeight / sqrt(3.0)
            let radius = halfWidth * 2.0

            let path = NSBezierPath()
            // Right arc (circle centered to the left at cx - halfWidth, cy)
            path.appendArc(
                withCenter: NSPoint(x: cx - halfWidth, y: cy),
                radius: radius,
                startAngle: -60,
                endAngle: 60,
                clockwise: false
            )
            // Left arc (circle centered to the right at cx + halfWidth, cy)
            path.appendArc(
                withCenter: NSPoint(x: cx + halfWidth, y: cy),
                radius: radius,
                startAngle: 120,
                endAngle: 240,
                clockwise: false
            )
            path.close()

            NSColor.black.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true
        mandorlaCache[size] = image
        return image
    }

    private func drawMark(in context: GraphicsContext, rect: CGRect, providerID: String) {
        let color = GraphicsContext.Shading.foreground
        let s = min(rect.width, rect.height)
        let cx = rect.midX
        let cy = rect.midY
        let stroke = max(1.25, s * 0.115)

        switch providerID {
        case "claude":
            // 8-ray starburst mark
            var path = Path()
            let rOuter = s * 0.44
            let rInner = s * 0.14
            for i in 0..<8 {
                let angle = Double(i) * .pi / 4.0
                let dx = cos(angle)
                let dy = sin(angle)
                path.move(to: CGPoint(x: cx + dx * rInner, y: cy + dy * rInner))
                path.addLine(to: CGPoint(x: cx + dx * rOuter, y: cy + dy * rOuter))
            }
            context.stroke(
                path,
                with: color,
                style: StrokeStyle(lineWidth: max(1.4, s * 0.13), lineCap: .round)
            )
            let centerDot = Path(ellipseIn: CGRect(x: cx - s * 0.13, y: cy - s * 0.13, width: s * 0.26, height: s * 0.26))
            context.fill(centerDot, with: color)

        case "codex":
            // 6-petal interwoven OpenAI-style blossom
            let petalR = s * 0.21
            let orbit = s * 0.21
            for i in 0..<6 {
                let angle = Double(i) * (.pi / 3.0) - .pi / 6.0
                let px = cx + cos(angle) * orbit
                let py = cy + sin(angle) * orbit
                let circle = Path(ellipseIn: CGRect(x: px - petalR, y: py - petalR, width: petalR * 2, height: petalR * 2))
                context.stroke(circle, with: color, lineWidth: max(1.15, s * 0.10))
            }

        case "antigravity":
            // Sharp ascending chevron / stylized "A"
            var path = Path()
            path.move(to: CGPoint(x: cx - s * 0.36, y: cy + s * 0.36))
            path.addQuadCurve(
                to: CGPoint(x: cx, y: cy - s * 0.38),
                control: CGPoint(x: cx - s * 0.14, y: cy - s * 0.08)
            )
            path.addQuadCurve(
                to: CGPoint(x: cx + s * 0.36, y: cy + s * 0.36),
                control: CGPoint(x: cx + s * 0.14, y: cy - s * 0.08)
            )
            context.stroke(
                path,
                with: color,
                style: StrokeStyle(lineWidth: max(1.7, s * 0.155), lineCap: .round, lineJoin: .round)
            )
            var bar = Path()
            bar.move(to: CGPoint(x: cx - s * 0.18, y: cy + s * 0.14))
            bar.addLine(to: CGPoint(x: cx + s * 0.18, y: cy + s * 0.14))
            context.stroke(bar, with: color, style: StrokeStyle(lineWidth: max(1.2, s * 0.105), lineCap: .round))

        case "zai":
            // Bold geometric Z
            var path = Path()
            path.move(to: CGPoint(x: cx - s * 0.32, y: cy - s * 0.34))
            path.addLine(to: CGPoint(x: cx + s * 0.32, y: cy - s * 0.34))
            path.addLine(to: CGPoint(x: cx - s * 0.32, y: cy + s * 0.34))
            path.addLine(to: CGPoint(x: cx + s * 0.32, y: cy + s * 0.34))
            context.stroke(
                path,
                with: color,
                style: StrokeStyle(lineWidth: max(1.7, s * 0.155), lineCap: .round, lineJoin: .round)
            )

        case "cursor":
            // Geometric pointer triangle
            var path = Path()
            path.move(to: CGPoint(x: cx - s * 0.28, y: cy - s * 0.38))
            path.addLine(to: CGPoint(x: cx + s * 0.36, y: cy + s * 0.02))
            path.addLine(to: CGPoint(x: cx + s * 0.02, y: cy + s * 0.10))
            path.addLine(to: CGPoint(x: cx - s * 0.14, y: cy + s * 0.38))
            path.closeSubpath()
            context.fill(path, with: color)

        case "copilot":
            // Minimal visor frame with two lenses
            let outer = Path(
                roundedRect: CGRect(x: cx - s * 0.40, y: cy - s * 0.26, width: s * 0.80, height: s * 0.52),
                cornerRadius: s * 0.20
            )
            context.stroke(outer, with: color, lineWidth: stroke)
            let leftEye = Path(roundedRect: CGRect(x: cx - s * 0.24, y: cy - s * 0.09, width: s * 0.14, height: s * 0.18), cornerRadius: s * 0.05)
            let rightEye = Path(roundedRect: CGRect(x: cx + s * 0.10, y: cy - s * 0.09, width: s * 0.14, height: s * 0.18), cornerRadius: s * 0.05)
            context.fill(leftEye, with: color)
            context.fill(rightEye, with: color)

        case "grok":
            // Slashed ring
            let ring = Path(ellipseIn: CGRect(x: cx - s * 0.32, y: cy - s * 0.32, width: s * 0.64, height: s * 0.64))
            context.stroke(ring, with: color, lineWidth: stroke)
            var slash = Path()
            slash.move(to: CGPoint(x: cx - s * 0.36, y: cy + s * 0.36))
            slash.addLine(to: CGPoint(x: cx + s * 0.36, y: cy - s * 0.36))
            context.stroke(slash, with: color, style: StrokeStyle(lineWidth: stroke, lineCap: .round))

        case "devin":
            // Geometric D monogram
            var path = Path()
            path.move(to: CGPoint(x: cx - s * 0.26, y: cy - s * 0.34))
            path.addLine(to: CGPoint(x: cx - s * 0.26, y: cy + s * 0.34))
            path.addLine(to: CGPoint(x: cx + s * 0.02, y: cy + s * 0.34))
            path.addCurve(
                to: CGPoint(x: cx + s * 0.02, y: cy - s * 0.34),
                control1: CGPoint(x: cx + s * 0.42, y: cy + s * 0.34),
                control2: CGPoint(x: cx + s * 0.42, y: cy - s * 0.34)
            )
            path.closeSubpath()
            context.stroke(path, with: color, style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))

        case "kiro":
            // Sharp K glyph
            var path = Path()
            path.move(to: CGPoint(x: cx - s * 0.26, y: cy - s * 0.34))
            path.addLine(to: CGPoint(x: cx - s * 0.26, y: cy + s * 0.34))
            path.move(to: CGPoint(x: cx + s * 0.28, y: cy - s * 0.34))
            path.addLine(to: CGPoint(x: cx - s * 0.20, y: cy + s * 0.02))
            path.addLine(to: CGPoint(x: cx + s * 0.30, y: cy + s * 0.34))
            context.stroke(path, with: color, style: StrokeStyle(lineWidth: max(1.5, s * 0.14), lineCap: .round, lineJoin: .round))

        case "commandCode":
            // Terminal prompt ">_"
            var path = Path()
            path.move(to: CGPoint(x: cx - s * 0.34, y: cy - s * 0.22))
            path.addLine(to: CGPoint(x: cx - s * 0.06, y: cy))
            path.addLine(to: CGPoint(x: cx - s * 0.34, y: cy + s * 0.22))
            path.move(to: CGPoint(x: cx + s * 0.04, y: cy + s * 0.22))
            path.addLine(to: CGPoint(x: cx + s * 0.36, y: cy + s * 0.22))
            context.stroke(path, with: color, style: StrokeStyle(lineWidth: max(1.4, s * 0.13), lineCap: .round, lineJoin: .round))

        case "tokenHarbor":
            // Minimal diamond / harbor beacon
            var path = Path()
            path.move(to: CGPoint(x: cx, y: cy - s * 0.38))
            path.addLine(to: CGPoint(x: cx + s * 0.34, y: cy))
            path.addLine(to: CGPoint(x: cx, y: cy + s * 0.38))
            path.addLine(to: CGPoint(x: cx - s * 0.34, y: cy))
            path.closeSubpath()
            context.stroke(path, with: color, style: StrokeStyle(lineWidth: stroke, lineJoin: .round))
            let dot = Path(ellipseIn: CGRect(x: cx - s * 0.10, y: cy - s * 0.10, width: s * 0.20, height: s * 0.20))
            context.fill(dot, with: color)

        default:
            // Vertical filled mandorla fallback
            let halfHeight = s * 0.44
            let halfWidth = halfHeight / sqrt(3.0)
            let radius = halfWidth * 2.0
            var path = Path()
            path.addArc(
                center: CGPoint(x: cx - halfWidth, y: cy),
                radius: radius,
                startAngle: .degrees(-60),
                endAngle: .degrees(60),
                clockwise: false
            )
            path.addArc(
                center: CGPoint(x: cx + halfWidth, y: cy),
                radius: radius,
                startAngle: .degrees(120),
                endAngle: .degrees(240),
                clockwise: false
            )
            path.closeSubpath()
            context.fill(path, with: color)
        }
    }
}

/// Yellow warning triangle used whenever a provider has an error, auth issue, or stale/offline state.
struct ProviderWarningIcon: View {
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: size, weight: .semibold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(Color.black, Color(nsColor: .systemYellow))
            .accessibilityLabel("Ошибка или нет связи")
    }
}
