import AppKit
import Foundation
import QuotaCore

@main
@MainActor
struct Entry {
    static func main() async {
        let args = CommandLine.arguments
        if args.contains("--json") {
            let selected: Set<String>
            if let i = args.firstIndex(of: "--providers"), i + 1 < args.count {
                selected = Set(args[i + 1].split(separator: ",").map(String.init))
                guard !selected.isEmpty, selected.isSubset(of: Set(QuotaEngine.providerIDs)) else {
                    FileHandle.standardError.write(Data("Unknown provider.\n".utf8)); exit(2)
                }
            } else { selected = Set(QuotaEngine.providerIDs) }
            let engine = QuotaEngine(enabledIDs: selected)
            let readings = await engine.refresh().filter { selected.contains($0.id) }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            do { print(String(decoding: try encoder.encode(readings), as: UTF8.self)) }
            catch { FileHandle.standardError.write(Data("Could not encode readings.\n".utf8)); exit(1) }
            if readings.contains(where: { $0.connection != "connected" }) { exit(3) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = AppController()
        app.delegate = controller
        app.run()
        withExtendedLifetime(controller) {}
    }
}
