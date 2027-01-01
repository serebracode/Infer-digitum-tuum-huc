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
    var runner: any ProcessRunning = SystemProcessRunner()
    var findExecutable: @Sendable () -> String? = { AntigravityCLIClient.installedExecutable() }

    func snapshot(planName: String? = nil, now: Date) async -> AntigravityCLIOutcome {
        let client = self
        return await Task.detached(priority: .utility) {
            client.readSnapshot(planName: planName, now: now)
        }.value
    }

    func readSnapshot(planName: String? = nil, now: Date) -> AntigravityCLIOutcome {
        guard let executable = findExecutable() else { return .unavailable }
        // A failed probe is an interruption, not evidence that the CLI is absent
        // or that the user signed out. A successful old version is unavailable.
        let version: ProcessResult
        do {
            version = try runner.run(executable: executable, arguments: ["--version"],
                                     environment: [:], timeout: 3)
        } catch { return .failure(Self.readFailed) }
        guard version.succeeded else { return .failure(Self.readFailed) }
        guard Self.supportsUsageVersion(version.stdout) else { return .unavailable }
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
