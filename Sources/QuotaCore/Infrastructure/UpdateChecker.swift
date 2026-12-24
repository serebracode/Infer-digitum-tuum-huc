import Foundation

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(currentVersion: String, latestVersion: String, checkedAt: Date)
    case updateAvailable(
        currentVersion: String,
        latestVersion: String,
        releaseURL: URL,
        downloadURL: URL?,
        checkedAt: Date
    )
    case failed(message: String)
}

/// Lightweight read-only GitHub Releases update checker (no Sparkle, stateless ephemeral session).
public struct UpdateChecker: Sendable {
    public static let defaultLatestReleaseAPI = URL(
        string: "https://api.github.com/repos/serebracode/Infer-digitum-tuum-huc/releases/latest"
    )!
    public static let defaultReleasesPage = URL(
        string: "https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest"
    )!
    /// Automatic background check cadence: once every 6 months (180 days).
    public static let automaticCheckInterval: TimeInterval = 180 * 86_400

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
        lastCheckedAt: Date?,
        now: Date = Date()
    ) -> Bool {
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
        let releaseURL = (root["html_url"] as? String).flatMap(URL.init(string:))
            ?? defaultReleasesPage

        let downloadURL: URL? = {
            guard let assets = root["assets"] as? [[String: Any]] else { return nil }
            for asset in assets {
                guard let name = asset["name"] as? String,
                      name.lowercased().hasSuffix(".dmg"),
                      let urlString = asset["browser_download_url"] as? String,
                      let url = URL(string: urlString)
                else {
                    continue
                }
                return url
            }
            return nil
        }()

        if isNewer(latestVersion, than: currentNormalized) {
            return .updateAvailable(
                currentVersion: currentNormalized,
                latestVersion: latestVersion,
                releaseURL: releaseURL,
                downloadURL: downloadURL,
                checkedAt: now
            )
        }
        return .upToDate(
            currentVersion: currentNormalized,
            latestVersion: latestVersion,
            checkedAt: now
        )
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
            let l = index < lhs.count ? lhs[index] : 0
            let r = index < rhs.count ? rhs[index] : 0
            if l != r {
                return l > r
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
