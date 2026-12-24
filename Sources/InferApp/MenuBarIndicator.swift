import AppKit
import QuotaCore

/// Placeholder only: Denis owns the final typography, icons and visual language.
@MainActor
final class MenuBarIndicator {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    init() { item.button?.title = "AI"; item.button?.toolTip = "Infer — AI quotas" }
    func update(_ rows: [ConnectionReading]) {
        let readings = rows.filter { $0.enabled && !$0.stale && $0.connection == "connected" }
        let remaining = readings.flatMap { $0.quotas.filter { $0.id == "weekly" }.map(\.remainingPercent) }
        item.button?.title = remaining.min().map { "AI \(Int($0.rounded()))%" } ?? "AI"
        item.button?.toolTip = "Lowest confirmed weekly quota remaining; open for details"
    }
}
