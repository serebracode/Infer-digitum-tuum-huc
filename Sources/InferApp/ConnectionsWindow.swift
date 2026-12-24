import AppKit
import QuotaCore

/// Functional, unstyled connection editor; no new API keys or actions are generated.
@MainActor
final class ConnectionsWindow: NSObject {
    private var window: NSWindow?
    private let stack = NSStackView()
    private var onToggle: ((String, Bool) -> Void)?
    func show(_ rows: [ConnectionReading], onToggle: @escaping (String, Bool) -> Void) {
        self.onToggle = onToggle
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 480),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Connections"; w.isReleasedWhenClosed = false
            stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12
            stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
            let scroll = NSScrollView(frame: w.contentView!.bounds)
            scroll.autoresizingMask = [.width, .height]; scroll.hasVerticalScroller = true
            scroll.documentView = stack; w.contentView = scroll
            window = w; w.center()
        }
        update(rows)
        window?.makeKeyAndOrderFront(nil); NSApplication.shared.activate(ignoringOtherApps: true)
    }
    func update(_ rows: [ConnectionReading]) {
        guard window != nil else { return }
        for v in stack.arrangedSubviews { stack.removeArrangedSubview(v); v.removeFromSuperview() }
        let header = NSTextField(labelWithString: "Accounts are detected automatically. Enable the providers you use.")
        header.lineBreakMode = .byWordWrapping; header.maximumNumberOfLines = 0
        stack.addArrangedSubview(header)
        for row in rows {
            let checkbox = NSButton(checkboxWithTitle: "\(row.name) — \(row.connection)", target: self, action: #selector(toggle(_:)))
            checkbox.state = row.enabled ? .on : .off; checkbox.identifier = NSUserInterfaceItemIdentifier(row.id)
            stack.addArrangedSubview(checkbox)
        }
        stack.layoutSubtreeIfNeeded(); stack.frame.size = stack.fittingSize
    }
    @objc private func toggle(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        onToggle?(id, sender.state == .on)
    }
}
