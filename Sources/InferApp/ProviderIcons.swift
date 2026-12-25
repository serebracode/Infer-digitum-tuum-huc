import AppKit
import QuotaCore
import SwiftUI

/// Loads real monochrome template SVG logos from app/module resources with caching.
/// All marks render as templates so macOS light and dark appearances adapt automatically.
@MainActor
enum ProviderIconLoader {
    private struct RasterKey: Hashable {
        let iconKey: String
        let pixelWidth: Int
        let pixelHeight: Int
    }

    private static var cache: [String: NSImage] = [:]
    private static var cgMaskCache: [RasterKey: CGImage] = [:]

    static func image(for providerID: String) -> NSImage? {
        let iconKey = QuotaPresentation.iconID(for: providerID)
        if let cached = cache[iconKey] {
            return cached
        }

        let candidates: [URL?] = [
            Bundle.main.url(forResource: iconKey, withExtension: "svg", subdirectory: "Icons"),
            Bundle.main.resourceURL?.appendingPathComponent("Icons/\(iconKey).svg"),
            Bundle.module.url(forResource: iconKey, withExtension: "svg", subdirectory: "Icons")
        ]

        for candidate in candidates {
            guard let url = candidate,
                  FileManager.default.fileExists(atPath: url.path),
                  let image = NSImage(contentsOf: url)
            else {
                continue
            }
            image.isTemplate = true
            cache[iconKey] = image
            return image
        }
        return nil
    }

    /// Draws a cached rasterized alpha mask directly into `context` (flipped coordinates)
    /// with zero per-frame `NSImage` allocations.
    static func drawTemplateMask(
        for providerID: String,
        in context: CGContext,
        rect: CGRect,
        color: CGColor
    ) -> Bool {
        let iconKey = QuotaPresentation.iconID(for: providerID)
        let scale = max(1.0, NSScreen.main?.backingScaleFactor ?? 2.0)
        let pxW = max(1, Int((rect.width * scale).rounded()))
        let pxH = max(1, Int((rect.height * scale).rounded()))
        let key = RasterKey(iconKey: iconKey, pixelWidth: pxW, pixelHeight: pxH)

        let cgImage: CGImage?
        if let cached = cgMaskCache[key] {
            cgImage = cached
        } else if let nsImage = image(for: providerID) {
            var proposed = NSRect(origin: .zero, size: rect.size)
            if let rendered = nsImage.cgImage(forProposedRect: &proposed, context: nil, hints: [
                .ctm: AffineTransform(scale: scale)
            ]) {
                cgMaskCache[key] = rendered
                cgImage = rendered
            } else {
                cgImage = nil
            }
        } else {
            cgImage = nil
        }

        guard let mask = cgImage else { return false }

        context.saveGState()
        context.translateBy(x: 0, y: rect.minY + rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: rect, mask: mask)
        context.setFillColor(color)
        context.fill(rect)
        context.restoreGState()
        return true
    }
}

/// Monochrome vector icon for a provider (real brand SVG) or the minimal fallback Infer mark.
struct ProviderIconView: View {
    let providerID: String
    var size: CGFloat = 15

    var body: some View {
        Group {
            if let nsImage = ProviderIconLoader.image(for: providerID) {
                Image(nsImage: nsImage)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(.primary)
            } else {
                InferFallbackMark()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct InferFallbackMark: View {
    var body: some View {
        Canvas { context, canvasSize in
            let color = GraphicsContext.Shading.foreground
            let s = min(canvasSize.width, canvasSize.height)
            let cx = canvasSize.width / 2
            let cy = canvasSize.height / 2
            let stroke = max(1.25, s * 0.115)

            let ring = Path(ellipseIn: CGRect(x: cx - s * 0.36, y: cy - s * 0.36, width: s * 0.72, height: s * 0.72))
            context.stroke(ring, with: color, lineWidth: stroke)
            var needle = Path()
            needle.move(to: CGPoint(x: cx, y: cy))
            needle.addLine(to: CGPoint(x: cx + s * 0.20, y: cy - s * 0.18))
            context.stroke(needle, with: color, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
            let pivot = Path(ellipseIn: CGRect(x: cx - s * 0.09, y: cy - s * 0.09, width: s * 0.18, height: s * 0.18))
            context.fill(pivot, with: color)
        }
    }
}

/// Amber-orange warning triangle with a contrasting outline for both Light and Dark appearances.
struct ProviderWarningIcon: View {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat = 13

    private var fillColor: Color {
        colorScheme == .dark
            ? Color(red: 1.0, green: 0.71, blue: 0.11)
            : Color(red: 0.90, green: 0.52, blue: 0.0)
    }

    private var outlineColor: Color {
        colorScheme == .dark
            ? Color(red: 0.30, green: 0.16, blue: 0.0).opacity(0.45)
            : Color(red: 0.55, green: 0.28, blue: 0.0).opacity(0.85)
    }

    var body: some View {
        ZStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: size, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.black, fillColor)

            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(outlineColor)
        }
        .accessibilityLabel("Ошибка или нет связи")
    }
}
