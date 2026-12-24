import AppKit
import QuotaCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    private let defaults = UserDefaults.standard
    private let indicator = MenuBarIndicator()
    private let quotaMenu = QuotaMenu()
    private let connections = ConnectionsWindow()
    private lazy var enabled = Set(defaults.stringArray(forKey: "enabledProviders") ?? QuotaEngine.providerIDs)
    private lazy var engine = QuotaEngine(enabledIDs: enabled)
    private var refreshTask: Task<Void, Never>?
    private var timer: Timer?
    private var dirty = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        indicator.item.menu = quotaMenu.menu
        render(engine.readings)
        refreshAction()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshAction() }
        }
    }
    func applicationWillTerminate(_ notification: Notification) { timer?.invalidate(); refreshTask?.cancel() }
    @objc func refreshAction() {
        guard refreshTask == nil else { dirty = true; return }
        refreshTask = Task { [weak self] in
            guard let self else { return }
            let rows = await engine.refresh()
            guard !Task.isCancelled else { return }
            render(rows); refreshTask = nil
            if dirty { dirty = false; refreshAction() }
        }
    }
    @objc func showConnections() {
        connections.show(engine.readings) { [weak self] id, isEnabled in
            guard let self else { return }
            if isEnabled { enabled.insert(id) } else { enabled.remove(id) }
            defaults.set(Array(enabled).sorted(), forKey: "enabledProviders")
            engine.setEnabledIDs(enabled); render(engine.readings); refreshAction()
        }
    }
    @objc func quit() { NSApplication.shared.terminate(nil) }
    private func render(_ rows: [ConnectionReading]) {
        indicator.update(rows); quotaMenu.update(rows, target: self); connections.update(rows)
    }
}
