import CryptoKit
import Foundation

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(currentVersion: String, latestVersion: String, checkedAt: Date)
    case updateAvailable(
        currentVersion: String,
        latestVersion: String,
        releaseURL: URL,
        downloadURL: URL?,
        assetSHA256: String? = nil,
        checkedAt: Date
    )
    case failed(message: String)
}

public enum UpdateDownloadError: Error, Equatable, Sendable {
    case untrustedURL
    case httpStatus(Int)
    case missingDigest
    case checksumMismatch(expected: String, actual: String)
    case imageVerificationFailed(String)
    case ioFailure(String)
}

public struct VerifiedUpdateArtifact: Equatable, Sendable {
    public let fileURL: URL
    public let sha256: String

    public init(fileURL: URL, sha256: String) {
        self.fileURL = fileURL
        self.sha256 = sha256
    }
}

/// Lightweight read-only GitHub Releases update checker & integrity-verifying DMG downloader
/// (no Sparkle, stateless ephemeral session, never weakens Gatekeeper or silently overwrites `.app`).
public struct UpdateChecker: Sendable {
    public static let defaultLatestReleaseAPI = URL(
        string: "https://api.github.com/repos/serebracode/Infer-digitum-tuum-huc/releases/latest"
    )!
    public static let defaultReleasesPage = URL(
        string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest"
    )!
    /// Automatic background check cadence when enabled: once every 24 hours.
    public static let automaticCheckInterval: TimeInterval = 24 * 3_600

    private let endpoint: URL
    private let fetchData: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    public init(
        endpoint: URL = UpdateChecker.defaultLatestReleaseAPI,
        fetchData: (@Sendable (URLRequest) async throws -> (Data, HTTPURLResponse))? = nil
    ) {
        self.endpoint = endpoint
        if let fetchData {
            self.fetchData = fetchData
        } else {
            self.fetchData = { request in
                let config = URLSessionConfiguration.ephemeral
                config.requestCachePolicy = .reloadIgnoringLocalCacheData
                config.urlCache = nil
                config.httpCookieStorage = nil
                config.timeoutIntervalForRequest = 10
                config.timeoutIntervalForResource = 15
                let session = URLSession(configuration: config)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }
                return (data, http)
            }
        }
    }

    public static func shouldRunAutomaticCheck(
        enabled: Bool = true,
        lastCheckedAt: Date?,
        now: Date = Date()
    ) -> Bool {
        guard enabled else { return false }
        guard let lastCheckedAt else { return true }
        return now.timeIntervalSince(lastCheckedAt) >= automaticCheckInterval
    }

    public func checkLatest(
        currentVersion: String,
        now: Date = Date()
    ) async -> UpdateCheckResult {
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Inferro/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await fetchData(request)
            guard (200...299).contains(response.statusCode) else {
                return .failed(message: "HTTP \(response.statusCode)")
            }
            return Self.parseReleasePayload(
                data,
                currentVersion: currentVersion,
                now: now
            )
        } catch {
            return .failed(message: error.localizedDescription)
        }
    }

    public static func parseReleasePayload(
        _ data: Data,
        currentVersion: String,
        now: Date = Date()
    ) -> UpdateCheckResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawTag = root["tag_name"] as? String
        else {
            return .failed(message: "Invalid release response")
        }

        let latestVersion = normalizedVersionString(rawTag)
        let currentNormalized = normalizedVersionString(currentVersion)
        let parsedReleaseURL = (root["html_url"] as? String).flatMap(URL.init(string:))
        let releaseURL = (parsedReleaseURL.flatMap { isTrustedReleaseURL($0) ? $0 : nil })
            ?? defaultReleasesPage

        let dmgAsset: (url: URL, sha256: String?)? = {
            guard let assets = root["assets"] as? [[String: Any]] else { return nil }
            for asset in assets {
                guard let name = asset["name"] as? String,
                      name.lowercased().hasSuffix(".dmg"),
                      let urlString = asset["browser_download_url"] as? String,
                      let url = URL(string: urlString),
                      isTrustedReleaseURL(url)
                else {
                    continue
                }
                let digest = (asset["digest"] as? String).flatMap(normalizedSHA256Digest)
                return (url, digest)
            }
            return nil
        }()

        if isNewer(latestVersion, than: currentNormalized) {
            return .updateAvailable(
                currentVersion: currentNormalized,
                latestVersion: latestVersion,
                releaseURL: releaseURL,
                downloadURL: dmgAsset?.url,
                assetSHA256: dmgAsset?.sha256,
                checkedAt: now
            )
        }
        return .upToDate(
            currentVersion: currentNormalized,
            latestVersion: latestVersion,
            checkedAt: now
        )
    }

    public static func isTrustedReleaseURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else {
            return false
        }
        return host == "github.com"
            || host.hasSuffix(".github.com")
            || host.hasSuffix(".githubusercontent.com")
    }

    public static func normalizedSHA256Digest(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hex: String
        if trimmed.hasPrefix("sha256:") {
            hex = String(trimmed.dropFirst("sha256:".count))
        } else {
            hex = trimmed
        }
        guard hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) else {
            return nil
        }
        return hex
    }

    public static func sha256Hex(forFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Downloads the release DMG from a trusted GitHub HTTPS URL, verifies its SHA-256 digest
    /// (required — refuses unverified binaries) and runs `hdiutil verify` before moving it to
    /// `destinationDirectory`. Never strips quarantine or silently overwrites the running app.
    public static func downloadAndVerifyDMG(
        from url: URL,
        version: String,
        expectedSHA256: String?,
        destinationDirectory: URL,
        verifyDiskImage: @Sendable (URL) async throws -> Void = UpdateChecker.verifyDMGWithHdiutil
    ) async throws -> VerifiedUpdateArtifact {
        guard isTrustedReleaseURL(url) else {
            throw UpdateDownloadError.untrustedURL
        }
        guard let normalizedExpected = expectedSHA256.flatMap(normalizedSHA256Digest) else {
            throw UpdateDownloadError.missingDigest
        }

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.setValue("Inferro/\(normalizedVersionString(version))", forHTTPHeaderField: "User-Agent")

        let (tempURL, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let http = response as? HTTPURLResponse else {
            throw UpdateDownloadError.ioFailure("Invalid HTTP response")
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateDownloadError.httpStatus(http.statusCode)
        }
        if let finalURL = http.url, !isTrustedReleaseURL(finalURL) {
            throw UpdateDownloadError.untrustedURL
        }

        let actualSHA256: String
        do {
            actualSHA256 = try sha256Hex(forFileAt: tempURL)
        } catch {
            throw UpdateDownloadError.ioFailure(error.localizedDescription)
        }

        guard actualSHA256 == normalizedExpected else {
            throw UpdateDownloadError.checksumMismatch(
                expected: normalizedExpected,
                actual: actualSHA256
            )
        }

        try await verifyDiskImage(tempURL)

        let sanitizedVersion = normalizedVersionString(version)
            .filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        let fileName = sanitizedVersion.isEmpty ? "Inferro.dmg" : "Inferro-\(sanitizedVersion).dmg"
        let destinationURL = destinationDirectory.appendingPathComponent(fileName)

        do {
            try FileManager.default.createDirectory(
                at: destinationDirectory,
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: destinationURL)
        } catch {
            throw UpdateDownloadError.ioFailure(error.localizedDescription)
        }

        return VerifiedUpdateArtifact(fileURL: destinationURL, sha256: actualSHA256)
    }

    public static func verifyDMGWithHdiutil(_ fileURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                process.arguments = ["verify", "-quiet", fileURL.path]
                let stderr = Pipe()
                process.standardError = stderr
                process.standardOutput = Pipe()
                do {
                    try process.run()
                    process.waitUntilExit()
                    if process.terminationStatus == 0 {
                        continuation.resume()
                    } else {
                        let data = stderr.fileHandleForReading.readDataToEndOfFile()
                        let message = String(data: data, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            ?? "hdiutil exit \(process.terminationStatus)"
                        continuation.resume(throwing: UpdateDownloadError.imageVerificationFailed(message))
                    }
                } catch {
                    let message = error.localizedDescription
                    continuation.resume(throwing: UpdateDownloadError.imageVerificationFailed(message))
                }
            }
        }
    }

    public static func normalizedVersionString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    public static func isNewer(_ remote: String, than current: String) -> Bool {
        let lhs = numericComponents(remote)
        let rhs = numericComponents(current)
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let leftPart = index < lhs.count ? lhs[index] : 0
            let rightPart = index < rhs.count ? rhs[index] : 0
            if leftPart != rightPart {
                return leftPart > rightPart
            }
        }
        return false
    }

    private static func numericComponents(_ version: String) -> [Int] {
        let cleaned = normalizedVersionString(version)
        let core = cleaned.split(whereSeparator: { $0 == "-" || $0 == "+" }).first ?? cleaned[...]
        return core.split(separator: ".").compactMap { Int($0) }
    }
}
