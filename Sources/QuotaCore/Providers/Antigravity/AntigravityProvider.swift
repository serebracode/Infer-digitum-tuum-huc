import Foundation

/// Only Google's documented quota command is allowed. No direct Cloud Code,
/// desktop credential extraction, or private loopback endpoint fallback.
actor AntigravityProvider: UsageProvider {
    nonisolated let id = ProviderID.antigravity
    private let cliClient: AntigravityCLIClient
    private let dateProvider: any DateProviding

    init(cliClient: AntigravityCLIClient = AntigravityCLIClient(),
         dateProvider: any DateProviding = SystemDateProvider()) {
        self.cliClient = cliClient
        self.dateProvider = dateProvider
    }

    func fetch() async throws -> ProviderSnapshot {
        switch await cliClient.snapshot(now: dateProvider.now()) {
        case .snapshot(let snapshot): return snapshot
        case .unavailable:
            throw ProviderFailure(.authentication, "Install/update Antigravity CLI (agy 1.5.22 or newer).")
        case .signedOut:
            throw ProviderFailure(.authentication, "Run agy login to sign in.")
        case .failure(let failure): throw failure
        }
    }
}
