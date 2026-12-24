import AppKit
import QuotaCore

/// Native text-only menu. Replace this view without touching the quota engine.
@MainActor
final class QuotaMenu {
    let menu = NSMenu()
    func update(_ rows: [ConnectionReading], target: AppController) {
        menu.removeAllItems()
        let detected = rows.filter { $0.enabled && $0.installed != false }
        if detected.isEmpty { menu.addItem(withTitle: "No connected providers", action: nil, keyEquivalent: "") }
        for row in detected {
            let group = row.quotas.map { "\($0.label) \(Int($0.remainingPercent.rounded()))%" }.joined(separator: " · ")
            let content = group.isEmpty ? row.connection : group + (row.stale ? " (stale)" : "")
            menu.addItem(withTitle: "\(row.name)   \(content)", action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        for (title, action, key) in [("Refresh", #selector(AppController.refreshAction), "r"), ("Connections…", #selector(AppController.showConnections), ","), ("Quit", #selector(AppController.quit), "q")] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target; menu.addItem(item)
        }
    }
}
