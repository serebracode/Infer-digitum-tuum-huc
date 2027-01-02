import Foundation

enum AntigravityCLIOutcome: Equatable, Sendable {
    /// `agy` is not installed or is older than 1.5.22.
    case unavailable
    /// `agy` supports `usage` but reports that the account is not signed in.
    case signedOut
    case snapshot(ProviderSnapshot)
    case failure(ProviderFailure)
}

struct AntigravityCLIClient: Sendable {
    let runner: any ProcessRunning
    let findExecutable: @Sendable () -> String?
    private let versionCache = AntigravityVersionProbeCache()

    init(
        runner: any ProcessRunning = SystemProcessRunner(),
        findExecutable: @escaping @Sendable () -> String? = { AntigravityCLIClient.installedExecutable() }
    ) {
        self.runner = runner
        self.findExecutable = findExecutable
    }

    func snapshot(planName: String? = nil, now: Date) async -> AntigravityCLIOutcome {
        let client = self
        return await Task.detached(priority: .utility) {
            client.readSnapshot(planName: planName, now: now)
        }.value
    }

    func readSnapshot(planName: String? = nil, now: Date) -> AntigravityCLIOutcome {
        guard let executable = findExecutable() else {
            versionCache.invalidate()
            return .unavailable
        }
        // Starting the CLI solely for --version is another full process launch.
        // Reuse a successful gate briefly for the same executable identity, but
        // always invoke the documented live usage command. No quota is cached here.
        let identity = AntigravityExecutableIdentity.read(executable)
        let cachedVersion = identity.map { versionCache.isCurrent($0, now: now) } ?? false
        var usageSucceeded = false
        defer { if !usageSucceeded { versionCache.invalidate() } }
        if !cachedVersion {
            versionCache.invalidate()
            // A failed probe is an interruption, not evidence that the CLI is absent
            // or that the user signed out. A successful old version is unavailable.
            let version: ProcessResult
            do {
                version = try runner.run(executable: executable, arguments: ["--version"],
                                         environment: [:], timeout: 3)
            } catch { return .failure(Self.readFailed) }
            guard version.succeeded else { return .failure(Self.readFailed) }
            guard Self.supportsUsageVersion(version.stdout) else { return .unavailable }
        }
        let result: ProcessResult
        do {
            result = try runner.run(
                executable: executable,
                arguments: ["--log-file", "/dev/null", "usage", "--json"],
                environment: [:],
                timeout: 15
            )
        } catch {
            return .failure(Self.readFailed)
        }
        guard result.succeeded else {
            if let failure = Self.transportFailure(stderr: result.stderr, stdout: result.stdout) { return .failure(failure) }
            if Self.isSignedOut(stderr: result.stderr, stdout: result.stdout) {
                return .signedOut
            }
            return .failure(Self.readFailed)
        }
        if let snapshot = AntigravityUsageMapper.cliSummary(
            Data(result.stdout.utf8),
            planName: planName,
            now: now
        ) {
            usageSucceeded = true
            if !cachedVersion, let identity,
               AntigravityExecutableIdentity.read(executable) == identity {
                versionCache.record(identity, now: now)
            }
            return .snapshot(snapshot)
        }
        if let failure = Self.transportFailure(stderr: result.stderr, stdout: result.stdout) { return .failure(failure) }
        if Self.isSignedOut(stderr: result.stderr, stdout: result.stdout) {
            return .signedOut
        }
        return .failure(ProviderFailure(
            .invalidResponse,
            "Antigravity CLI returned no usable quota."
        ))
    }

    /// Antigravity CLI added the `usage` subcommand in 1.5.22.
    static func supportsUsageVersion(_ rawOutput: String) -> Bool {
        let tokens = rawOutput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
        for token in tokens {
            let cleaned = (token.hasPrefix("v") || token.hasPrefix("V"))
                ? token.dropFirst()
                : token[...]
            guard cleaned.first?.isNumber == true else { continue }
            let coreEnd = cleaned.firstIndex { $0 == "-" || $0 == "+" } ?? cleaned.endIndex
            let rawParts = cleaned[..<coreEnd].split(separator: ".")
            let parts = rawParts.compactMap { Int($0) }
            guard rawParts.count >= 2, parts.count == rawParts.count else { continue }
            let version = (parts[0], parts[1], parts.count >= 3 ? parts[2] : 0)
            return version >= (1, 5, 22)
        }
        return false
    }

    private static func isSignedOut(stderr: String, stdout: String) -> Bool {
        let output = "\(stderr)\n\(stdout)".lowercased()
        return output.contains("please sign in")
            || output.contains("not signed in")
            || output.contains("not logged in")
            || output.contains("sign in to view")
            || output.contains("run `agy login`")
            || output.contains("run agy login")
    }

    private static func transportFailure(stderr: String, stdout: String) -> ProviderFailure? {
        let output = "\(stderr)\n\(stdout)".lowercased()
        let limiting = ["http 429", "status code 429", "too many requests", "resource_exhausted", "rate limit exceeded"]
        if limiting.contains(where: { output.contains($0) }) {
            return ProviderFailure(.rateLimited, "Antigravity quota request was rate limited.")
        }
        let transport = ["connection reset", "connection refused", "connection closed", "connection timed out",
                         "i/o timeout", "deadline exceeded", "no such host", "network is unreachable",
                         "temporary failure in name resolution", "econnreset", "econnrefused", "etimedout",
                         "err_network_changed", "err_connection_closed", "proxy connect", "dial tcp"]
        if transport.contains(where: { output.contains($0) }) { return readFailed }
        return nil
    }

    private static let readFailed = ProviderFailure(
        .transient,
        "Antigravity CLI couldn't read quota. Run `agy usage` in Terminal to check."
    )

    private static func installedExecutable() -> String? {
        let defaultPath = expandHome("~/.local/bin/agy")
        if isExecutable(defaultPath) { return defaultPath }

        let searchPaths = [
            LoginShellEnvironment.shared.value(for: "PATH"),
            ProcessInfo.processInfo.environment["PATH"]
        ]
        for searchPath in searchPaths {
            guard let searchPath, !searchPath.isEmpty else { continue }
            for directory in searchPath.split(separator: ":") {
                let absolutePath = expandHome(String(directory))
                guard absolutePath.hasPrefix("/") else { continue }
                let candidate = URL(fileURLWithPath: absolutePath)
                    .appendingPathComponent("agy").path
                if isExecutable(candidate) { return candidate }
            }
        }
        return nil
    }

    private static func isExecutable(_ path: String) -> Bool {
        let files = FileManager.default
        var isDirectory = ObjCBool(false)
        return files.fileExists(atPath: path, isDirectory: &isDirectory) &&
            !isDirectory.boolValue && files.isExecutableFile(atPath: path)
    }
}

/// Verify identity for a native Mach-O executable or the exact known Homebrew
/// cask wrapper. Unknown scripts/indirection cannot safely reuse a version gate.
private struct AntigravityExecutableIdentity: Equatable, Sendable {
    private struct FileIdentity: Equatable, Sendable {
        let path: String
        let device: UInt64
        let inode: UInt64
        let size: UInt64
        let modified: Date

        static func read(_ executable: String) -> Self? {
            let path = URL(fileURLWithPath: executable).resolvingSymlinksInPath().path
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let device = attributes[.systemNumber] as? NSNumber,
                  let inode = attributes[.systemFileNumber] as? NSNumber,
                  let size = attributes[.size] as? NSNumber,
                  let modified = attributes[.modificationDate] as? Date else { return nil }
            return Self(path: path, device: device.uint64Value, inode: inode.uint64Value,
                        size: size.uint64Value, modified: modified)
        }

        func prefix(_ count: Int) -> Data? {
            guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else { return nil }
            defer { try? handle.close() }
            return try? handle.read(upToCount: count)
        }

        var isMachO: Bool {
            guard let magic = prefix(4) else { return false }
            return [Data([0xcf, 0xfa, 0xed, 0xfe]), Data([0xfe, 0xed, 0xfa, 0xcf]),
                    Data([0xca, 0xfe, 0xba, 0xbe]), Data([0xca, 0xfe, 0xba, 0xbf])].contains(magic)
        }
    }

    private let executable: FileIdentity
    private let wrapperTarget: FileIdentity?

    static func read(_ executable: String) -> Self? {
        guard let file = FileIdentity.read(executable) else { return nil }
        if file.isMachO { return Self(executable: file, wrapperTarget: nil) }
        let wrapperDirectory = URL(fileURLWithPath: file.path).deletingLastPathComponent()
        guard wrapperDirectory.lastPathComponent == ".homebrew-command-wrappers",
              file.size <= 1024 else { return nil }
        let target = wrapperDirectory.deletingLastPathComponent().appendingPathComponent("antigravity").path
        let expected = "#!/bin/bash\nAGY_CLI_DISABLE_AUTO_UPDATE=\"true\" exec \"\(target)\"  \"$@\"\n"
        guard file.prefix(1025) == Data(expected.utf8),
              let binary = FileIdentity.read(target), binary.isMachO else { return nil }
        return Self(executable: file, wrapperTarget: binary)
    }
}

/// Shared by the client's value copies. Only a successful version and usage
/// pair can populate the cache; a failed refresh immediately clears it.
private final class AntigravityVersionProbeCache: @unchecked Sendable {
    private static let maximumAge: TimeInterval = 10 * 60
    private let lock = NSLock()
    private var verified: (AntigravityExecutableIdentity, Date)?

    func isCurrent(_ identity: AntigravityExecutableIdentity, now: Date) -> Bool {
        lock.withLock {
            guard let (previous, date) = verified else { return false }
            let age = now.timeIntervalSince(date)
            return previous == identity && age >= 0 && age < Self.maximumAge
        }
    }

    func record(_ identity: AntigravityExecutableIdentity, now: Date) {
        lock.withLock { verified = (identity, now) }
    }

    func invalidate() {
        lock.withLock { verified = nil }
    }
}
