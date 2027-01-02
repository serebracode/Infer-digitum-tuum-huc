import AppKit
import Foundation
import QuotaCore

@main
@MainActor
struct Entry {
    static func main() async {
        let args = CommandLine.arguments
        // This explicitly local mode must return before creating an engine,
        // probing auth or starting AppKit. Do not combine it with live --json.
        if args.contains("--local-codex-observation") {
            guard args.count == 2, isatty(STDIN_FILENO) == 0 else {
                FileHandle.standardError.write(Data("Supply one finite JSONL stream on stdin.\n".utf8))
                exit(2)
            }
            do {
                let report = try LocalCodexObservation.read(from: .standardInput)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                encoder.dateEncodingStrategy = .iso8601
                print(String(decoding: try encoder.encode(report), as: UTF8.self))
                exit(report.buckets.contains { bucket in
                    bucket.windows.contains { $0.usedPercent != nil && $0.windowMinutes != nil }
                } ? 0 : 3)
            } catch {
                // Do not leak raw JSON, paths, IDs or arbitrary Error text.
                FileHandle.standardError.write(Data("Local observation could not be read safely.\n".utf8))
                exit(1)
            }
        }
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
