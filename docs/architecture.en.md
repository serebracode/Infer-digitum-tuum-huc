# Developer & Architecture Guide

[Русская версия](architecture.md) · [README](../README.md) · [User Guide](USER-GUIDE.en.md) · [Upstream Provider Contracts](upstream-provider-contracts.md)

## Architecture Map

The package defines two Swift 6 targets (`Package.swift`, `.macOS(.v14)`):

### `QuotaCore` (library, no AppKit/SwiftUI dependency)
- `QuotaEngine` (`@MainActor`) — public facade returning UI-neutral `ConnectionReading` and `QuotaReading` values (no credentials, raw HTTP bodies, or secret logs). Connection states (`connected`, `notDetected`, `signInRequired`, `stale`, `error`, `waiting`, `refreshing`, `disabled`) are strictly separated; last successful fetch timestamp is never mixed with errors.
- `UsageStore` — concurrent refresh deduplication and retention of last confirmed snapshots.
- `AdaptiveRefreshSchedule` — independent deadlines for each real provider, shared between both Antigravity display rows. Codex, Antigravity and Z.ai use a conservative 120-second floor when consumption changes or remaining quota falls below 20%; otherwise 300 seconds. Claude Code preserves the existing 900-second minimum. Other providers use at least 300 seconds. The menu may advance an idle deadline only to the same floor. Login, transport and other non-rate-limit failures retry at the provider minimum interval; explicit rate limits alone use exponential backoff. All provider retry deadlines are honored; missing providers are rediscovered after 900 seconds. These are client-side defaults, not asserted upstream rate limits.
- `QuotaPresentation` — pure presentation projection (`dual`, `single`, `warning`, `loading`), pure horizontal layout math (`MenuBarStripLayout`), and hover transition logic (`MenuBarExpansionLogic`).
- `QuotaAlertTracker` — tracks 5-hour (`.session`) and weekly (`.weekly`) thresholds (default ≤ 20% remaining and `0%`), deduplicates per reset cycle, ignores `stale`/error states.
- `Infrastructure/HTTPClient.swift` — single shared stateless `URLSession` (`.ephemeral`, `urlCache = nil`, `httpCookieStorage = nil`, `httpShouldSetCookies = false`) across all providers.
- `Infrastructure/ProcessRunner.swift` — timeout-bounded subprocess execution for local CLIs.

### `InferApp` (macOS app, binary `Infer`, bundle `Inferro.app`)
- Bundle ID: `com.serebracode.infer`, `CFBundleExecutable = Infer`, `LSUIElement = true`, `NSApplication.setActivationPolicy(.accessory)`.
- `MenuBarIndicator.swift` + `ProviderIconDrawing.swift` — pure AppKit/CoreGraphics indicator (`NSView.draw(_:)`), zero `SwiftUI`/`NSHostingView` at rest; renders the vertical mandorla, 11 monochrome provider marks, tabular system digits, and warning triangle; handles hover-expand and click.
- `QuotaMenu.swift` — lazy native `NSMenu`: builds `NSHostingView` rows in `menuWillOpen(_:)` and releases them in `menuDidClose(_:)`.
- `ConnectionsWindow.swift` — lazy SwiftUI Settings window: releases on `windowWillClose(_:)` while preserving `lastFrame`.
- `AppController.swift` — wires engine, refresh timer, `QuotaAlertTracker`, `NotificationService` (`UNUserNotificationCenter`), and UI surfaces.
- `AppSettings.swift` — `InferSettingsStore` (`UserDefaults` in app domain) and optional launch at login (`SMAppService`).
- `Entry.swift` — GUI and read-only CLI (`--json`) entry point.

## 11 Providers and Verification Status

Detailed upstream contracts are recorded in [upstream-provider-contracts.md](upstream-provider-contracts.md). Live verification is not claimed for all 11 accounts:

| ID | Provider | Data source | Verification status |
|---|---|---|---|
| `claude` | Claude Code | Keychain / local credentials + OAuth usage | Unit & fixture tests |
| `codex` | Codex | Local `auth.json` / Keychain + usage endpoint | Unit/fixture tests + local CLI check |
| `cursor` | Cursor | Local client data | Unit & fixture tests |
| `antigravity` | Antigravity | **Official `agy usage --json` CLI (1.5.22+) only**; donor private Cloud Code OAuth & loopback clients removed | Unit/fixture tests + local CLI check |
| `copilot` | GitHub Copilot | Local client data / Keychain | Unit & fixture tests |
| `devin` | Devin | Local credentials | Unit & fixture tests |
| `grok` | Grok | Local credentials | Unit & fixture tests |
| `kiro` | Kiro | Local credentials | Unit & fixture tests |
| `zai` | Z.ai / GLM | Coding Plan key from supported local sources | Unit/fixture tests + local CLI check |
| `commandCode` | Command Code | Local client data | Unit & fixture tests |
| `tokenHarbor` | Token Harbor | Local client data | Unit & fixture tests |

A full audit of each credential source and token refresh flow is required before any public release.

## Build, Tests, and Read-Only CLI

All checks run locally on Apple Silicon (`arm64`, macOS 14+), one heavy build/test at a time, with no GitHub Actions:

```sh
# 1. Local unit tests (154/154 passed)
swift test -j 2

# 2. Release app bundle dist/Inferro.app (ad-hoc signed, icon Resources/Icons/Inferro.icns)
./scripts/build-app.sh

# 3. Installer image dist/Inferro.dmg (UDZO, /Applications symlink, .VolumeIcon.icns, hdiutil verify)
./scripts/build-dmg.sh

# 4. Read-only CLI quota check (no model generation)
.build/release/Infer --json --providers codex,antigravity,zai
```

CLI `--json` exit codes: `0` when all requested providers are `connected`; `2` on unknown provider ID; `3` when any provider is not connected (`signInRequired`, `error`, `stale`, etc.), never substituting `0%`/`100%` for failures.

## Memory Metrics (Apple Silicon, macOS)

Measured via `footprint` / `vmmap` on local `Inferro.app` before and after replacing the always-alive `NSHostingView` menu bar strip with pure AppKit `NSView.draw(_:)`, lazy `QuotaMenu`/`ConnectionsWindow`, and a shared stateless `URLSession`:

| Metric | Before (`NSHostingView` in menu bar, 11 `URLSession`s) | After (pure AppKit indicator, uptime `8:28`) |
|---|---|---|
| Physical footprint | `19.9 MB` | **`13.2 MB`** |
| Peak (`phys_footprint_peak`) | `70.2 MB` | **`13.9 MB`** |

Additional measurement on 2027-01-02: 1.0.6 (7), uptime 11h 24m, physical footprint 39.6–39.7 MiB, lifetime peak 99.9 MiB, 0.0% CPU at the sampled instant. This is not a controlled A/B or a leak/no-leak finding. [Audit and proposed next experiment (RU)](research/MEMORY-AUDIT-2027-01-02.md).

## Open Items and Verification Boundaries

- **Visual acceptance:** live visual verification of all UI states (Light/Dark menu bar, mandorla, provider marks, hover-expand, dropdown, Settings window, Finder/Dock icon) is not confirmed by automated tooling and remains open for owner review.
- **AppKit `_NSDetectedLayoutRecursion` warning:** confirmed in fresh logs of the AppKit-only build (once at startup). A call stack is needed to locate the cause. The main thread waits for events, and background quota refreshes succeed; actual interactive responsiveness remains unverified.
- **Distribution:** Intel builds, Apple notarization, public distribution, and CI/GitHub Actions are not performed or claimed.

## Provenance

- **Adapter donor:** `burakgon/ai-usage-menubar` v0.7.0 (`8bb56860c05fddb0200d60d2e9c43ef33b3e67a2`), MIT. Original [LICENSE](../LICENSE) and [NOTICE](../NOTICE) (including OpenUsage and CodexBar attributions) are preserved.
- **App icon:** [Resources/Icons/Inferro-Caravaggio-square-1024.jpg](../Resources/Icons/Inferro-Caravaggio-square-1024.jpg) and derived [Resources/Icons/Inferro.icns](../Resources/Icons/Inferro.icns) — square crop of Caravaggio's *The Incredulity of Saint Thomas* (1601–1602), [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg), **Public Domain Mark 1.0**.
