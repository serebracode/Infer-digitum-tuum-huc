// Offline, non-activating comparison of two representative settings surfaces.
import AppKit
import Darwin
#if SWIFT_UI
import SwiftUI
#endif

func sample(_ stage: String, _ implementation: String) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard status == KERN_SUCCESS else { fatalError("task_info: \(status)") }
    print("\(implementation),\(stage),\(info.phys_footprint),\(info.resident_size)")
}

@MainActor
func drain() {
    RunLoop.current.run(until: Date().addingTimeInterval(0.10))
}

#if SWIFT_UI
private struct GeneralFixture: View {
    @State private var language = "English"
    @State private var view = "Expanded"
    @State private var value = "Remaining"
    @State private var percent = true
    @State private var launch = false
    @State private var update = true
    @State private var session = true
    @State private var weekly = true
    @State private var threshold = 20

    var body: some View {
        Form {
            Section("Menu Bar") {
                Picker("Language", selection: $language) {
                    Text("English").tag("English"); Text("Russian").tag("Russian")
                }.pickerStyle(.menu)
                Picker("View", selection: $view) {
                    Text("Expanded").tag("Expanded"); Text("Compact").tag("Compact")
                }.pickerStyle(.radioGroup).horizontalRadioGroupLayout()
                Picker("Quota values", selection: $value) {
                    Text("Remaining").tag("Remaining"); Text("Used").tag("Used")
                }.pickerStyle(.radioGroup).horizontalRadioGroupLayout()
                Toggle("Show % sign in menu bar", isOn: $percent)
            }
            Section("Refresh & Startup") {
                Toggle("Launch at login", isOn: $launch)
                HStack {
                    Text("Check for updates automatically"); Spacer()
                    Button("Check Now") {}
                    Toggle("Check for updates automatically", isOn: $update).toggleStyle(.switch).labelsHidden()
                }
            }
            Section("Notifications") {
                LabeledContent("Notify on") {
                    HStack { Toggle("5-hour", isOn: $session); Toggle("Weekly", isOn: $weekly) }.toggleStyle(.checkbox)
                }
                Picker("Warning threshold", selection: $threshold) {
                    ForEach([10, 15, 20, 25, 30], id: \.self) { Text("\($0)%").tag($0) }
                }.pickerStyle(.menu)
                LabeledContent("Test notification") { Button("Test") {} }
            }
        }.formStyle(.grouped).frame(width: 500, height: 520)
    }
}
#else
@MainActor
private func popUp(_ choices: [String], selected: Int = 0) -> NSPopUpButton {
    let control = NSPopUpButton(frame: .zero, pullsDown: false)
    control.addItems(withTitles: choices)
    control.selectItem(at: selected)
    return control
}

@MainActor
private func horizontal(_ views: [NSView]) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 12
    return stack
}

@MainActor
private func toggled(_ title: String, on: Bool) -> NSButton {
    let button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
    button.state = on ? .on : .off
    return button
}

@MainActor
private func radio(_ a: String, _ b: String) -> NSStackView {
    let aa = NSButton(radioButtonWithTitle: a, target: nil, action: nil)
    let bb = NSButton(radioButtonWithTitle: b, target: nil, action: nil)
    aa.state = .on
    return horizontal([aa, bb])
}

@MainActor
private func row(_ title: String, _ controls: NSView) -> NSStackView {
    let label = NSTextField(labelWithString: title)
    label.setContentHuggingPriority(.init(100), for: .horizontal)
    return horizontal([label, controls])
}

@MainActor
private func vertical(_ views: [NSView]) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 12
    return stack
}

@MainActor
private func section(_ title: String, _ rows: [NSView]) -> NSBox {
    let box = NSBox()
    box.title = title
    let contents = vertical(rows)
    contents.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
    box.contentView = contents
    return box
}

@MainActor
private func appKitFixture() -> NSViewController {
    let switchControl = NSSwitch()
    switchControl.state = .on
    let update = horizontal([NSButton(title: "Check Now", target: nil, action: nil), switchControl])
    let groups = vertical([
        section("Menu Bar", [row("Language", popUp(["English", "Russian"])), row("View", radio("Expanded", "Compact")), row("Quota values", radio("Remaining", "Used")), toggled("Show % sign in menu bar", on: true)]),
        section("Refresh & Startup", [toggled("Launch at login", on: false), row("Check for updates automatically", update)]),
        section("Notifications", [row("Notify on", horizontal([toggled("5-hour", on: true), toggled("Weekly", on: true)])), row("Warning threshold", popUp(["10%", "15%", "20%", "25%", "30%"], selected: 2)), row("Test notification", NSButton(title: "Test", target: nil, action: nil))])
    ])
    groups.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 520))
    groups.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(groups)
    NSLayoutConstraint.activate([
        groups.topAnchor.constraint(equalTo: root.topAnchor),
        groups.leadingAnchor.constraint(equalTo: root.leadingAnchor),
        groups.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        groups.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor)
    ])
    let controller = NSViewController()
    controller.view = root
    return controller
}
#endif

@main
struct SettingsFootprint {
    @MainActor static func main() {
        #if SWIFT_UI
        let implementation = "SwiftUI"
        #else
        let implementation = "AppKit"
        #endif
        // The app is prohibited from activation, and no window is ordered front.
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        drain()
        sample("baseline", implementation)
        for i in 1...5 {
            autoreleasepool {
                #if SWIFT_UI
                let controller: NSViewController = NSHostingController(rootView: GeneralFixture())
                #else
                let controller = appKitFixture()
                #endif
                let window = NSWindow(contentViewController: controller)
                window.styleMask = [.titled, .closable, .resizable]
                window.isReleasedWhenClosed = false
                window.setContentSize(NSSize(width: 500, height: 520))
                let toolbar = NSToolbar(identifier: "fixture.toolbar")
                window.toolbar = toolbar
                let view = controller.view
                view.frame = NSRect(x: 0, y: 0, width: 500, height: 520)
                view.layoutSubtreeIfNeeded()
                // Offscreen render, identical operation for either implementation.
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { fatalError("no bitmap") }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                drain()
                sample("opened\(i)", implementation)
                window.toolbar = nil
                window.contentViewController = nil
                window.close()
            }
            drain()
            sample("closed\(i)", implementation)
        }
        drain()
        sample("final", implementation)
    }
}
