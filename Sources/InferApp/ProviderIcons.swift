import AppKit
import QuotaCore
import SwiftUI

/// Loads real monochrome template SVG logos from app/module resources with caching.
/// All marks render as templates so macOS light and dark appearances adapt automatically.
@MainActor
enum ProviderIconLoader {
    private static var cache: [String: NSImage] = [:]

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

    static func drawTemplateImage(_ image: NSImage, in rect: CGRect, tintColor: NSColor) {
        let tinted = NSImage(size: rect.size, flipped: false) { bounds in
            image.draw(
                in: bounds,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: true,
                hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]
            )
            tintColor.set()
            bounds.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(
            in: rect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0,
            respectFlipped: true,
            hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]
        )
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
