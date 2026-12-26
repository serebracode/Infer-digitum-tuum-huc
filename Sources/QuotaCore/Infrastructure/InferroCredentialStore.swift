import Foundation
import Security

/// Stores user-entered provider API keys in Inferro's own macOS Keychain service
/// and optional non-secret endpoint overrides in UserDefaults.
/// Keys are never written to UserDefaults, files, logs, or JSON outputs.
public enum InferroCredentialStore {
    private static let keychainService = "com.serebracode.infer.provider-credentials"
    private static let endpointKeyPrefix = "providerCustomEndpoint.v1."

    public enum StoreError: Error, LocalizedError, Sendable {
        case keychainStatus(OSStatus)

        public var errorDescription: String? {
            switch self {
            case let .keychainStatus(status):
                return SecCopyErrorMessageString(status, nil) as String?
                    ?? "Keychain error (\(status))"
            }
        }
    }

    public static func saveAPIKey(_ apiKey: String, for providerID: String) throws {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            deleteAPIKey(for: providerID)
            return
        }
        let encoded = Data(trimmed.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: providerID
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: encoded,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = encoded
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw StoreError.keychainStatus(addStatus)
            }
            return
        }
        throw StoreError.keychainStatus(updateStatus)
    }

    public static func loadAPIKey(for providerID: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: providerID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return nil
        }
        return value
    }

    public static func deleteAPIKey(for providerID: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: providerID
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func hasAPIKey(for providerID: String) -> Bool {
        loadAPIKey(for: providerID) != nil
    }

    public static func saveEndpointURL(
        _ urlString: String?,
        for providerID: String,
        defaults: UserDefaults = .standard
    ) {
        let key = endpointKeyPrefix + providerID
        let trimmed = urlString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(trimmed, forKey: key)
        }
    }

    public static func loadEndpointURL(
        for providerID: String,
        defaults: UserDefaults = .standard
    ) -> String? {
        let key = endpointKeyPrefix + providerID
        guard let value = defaults.string(forKey: key)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return nil
        }
        return value
    }
}

/// Unified setup descriptor for any provider shown in the Settings drill-down view.
public struct ProviderSetupSpec: Equatable, Sendable {
    public let providerID: String
    public let supportsManualAPIKey: Bool
    public let supportsEndpointURL: Bool
    public let defaultEndpointURL: String?
    public let suggestedEndpoints: [String]
    public let hasStoredAPIKey: Bool
    public let storedEndpointURL: String?
    public let cliCommandHint: String?

    public init(
        providerID: String,
        supportsManualAPIKey: Bool,
        supportsEndpointURL: Bool,
        defaultEndpointURL: String?,
        suggestedEndpoints: [String],
        hasStoredAPIKey: Bool,
        storedEndpointURL: String?,
        cliCommandHint: String?
    ) {
        self.providerID = providerID
        self.supportsManualAPIKey = supportsManualAPIKey
        self.supportsEndpointURL = supportsEndpointURL
        self.defaultEndpointURL = defaultEndpointURL
        self.suggestedEndpoints = suggestedEndpoints
        self.hasStoredAPIKey = hasStoredAPIKey
        self.storedEndpointURL = storedEndpointURL
        self.cliCommandHint = cliCommandHint
    }

    /// Optional isolated profile created by the provider's own login command.
    public var fallbackSignInCommand: String? {
        switch providerID {
        case "codex":
            return #"mkdir -p "$HOME/Library/Application Support/Inferro/Profiles/Codex" && CODEX_HOME="$HOME/Library/Application Support/Inferro/Profiles/Codex" codex -c 'cli_auth_credentials_store="file"' login"#
        case "claude":
            return #"mkdir -p "$HOME/Library/Application Support/Inferro/Profiles/Claude" && CLAUDE_CONFIG_DIR="$HOME/Library/Application Support/Inferro/Profiles/Claude" claude auth login"#
        default: return nil
        }
    }

    public static func make(for displayID: String) -> ProviderSetupSpec {
        let engineID = displayID == QuotaPresentation.antigravityClaudeID ? "antigravity" : displayID
        switch engineID {
        case "zai":
            return ProviderSetupSpec(
                providerID: displayID,
                supportsManualAPIKey: true,
                supportsEndpointURL: true,
                defaultEndpointURL: "https://api.z.ai",
                suggestedEndpoints: ["https://api.z.ai", "https://open.bigmodel.cn"],
                hasStoredAPIKey: InferroCredentialStore.hasAPIKey(for: "zai"),
                storedEndpointURL: InferroCredentialStore.loadEndpointURL(for: "zai"),
                cliCommandHint: nil
            )
        case "tokenHarbor":
            return ProviderSetupSpec(
                providerID: displayID,
                supportsManualAPIKey: true,
                supportsEndpointURL: false,
                defaultEndpointURL: "https://tokenharbor.ai",
                suggestedEndpoints: [],
                hasStoredAPIKey: InferroCredentialStore.hasAPIKey(for: "tokenHarbor"),
                storedEndpointURL: nil,
                cliCommandHint: nil
            )
        case "codex":
            return ProviderSetupSpec(
                providerID: displayID,
                supportsManualAPIKey: false,
                supportsEndpointURL: false,
                defaultEndpointURL: nil,
                suggestedEndpoints: [],
                hasStoredAPIKey: false,
                storedEndpointURL: nil,
                cliCommandHint: "codex login"
            )
        case "antigravity":
            return ProviderSetupSpec(
                providerID: displayID,
                supportsManualAPIKey: false,
                supportsEndpointURL: false,
                defaultEndpointURL: nil,
                suggestedEndpoints: [],
                hasStoredAPIKey: false,
                storedEndpointURL: nil,
                cliCommandHint: "agy login"
            )
        case "claude":
            return ProviderSetupSpec(
                providerID: displayID,
                supportsManualAPIKey: false,
                supportsEndpointURL: false,
                defaultEndpointURL: nil,
                suggestedEndpoints: [],
                hasStoredAPIKey: false,
                storedEndpointURL: nil,
                cliCommandHint: "claude"
            )
        default:
            return ProviderSetupSpec(
                providerID: displayID,
                supportsManualAPIKey: false,
                supportsEndpointURL: false,
                defaultEndpointURL: nil,
                suggestedEndpoints: [],
                hasStoredAPIKey: false,
                storedEndpointURL: nil,
                cliCommandHint: nil
            )
        }
    }
}
