import Foundation
import XCTest
@testable import QuotaCore

final class FallbackProfileTests: XCTestCase {
    func testCodexFallbackUsesOnlyItsOwnAuthFile() {
        let path = NSHomeDirectory() + "/Library/Application Support/Inferro/Profiles/Codex/auth.json"
        let auth = CodexAuth(tokens: CodexTokens(accessToken: "fixture", refreshToken: nil, idToken: nil, accountID: nil))
        let store = CodexAuthStore(environment: MockEnvironment(), files: MemoryFiles([path: encodedJSON(auth)]), keychain: MemoryKeychain())
        XCTAssertTrue(store.loadFileCandidates().isEmpty)
        XCTAssertEqual(store.loadFallbackAuth()?.source, .file(path: path))
    }

    func testClaudeFallbackDoesNotUseUnscopedKeychain() {
        let directory = NSHomeDirectory() + "/Library/Application Support/Inferro/Profiles/Claude"
        let oauth = ClaudeOAuth(accessToken: "fixture", scopes: ["user:profile"])
        let document = encodedJSON(ClaudeCredentialsDocument(claudeAiOauth: oauth))
        let keychain = MemoryKeychain(currentUser: ["Claude Code-credentials": document])
        let store = ClaudeAuthStore(environment: MockEnvironment(), files: MemoryFiles([directory: ""]), keychain: keychain)
        XCTAssertTrue(store.loadFallbackCandidates().isEmpty)
        XCTAssertFalse(keychain.currentUserReads.contains("Claude Code-credentials"))
    }
}
