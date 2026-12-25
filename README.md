# Inferro

### A native macOS menu bar quota monitor for AI services

**English** | [Русский](README.ru.md)

[User Guide](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md) · [Releases](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest)

[![Caravaggio — The Incredulity of Saint Thomas](docs/images/caravaggio-incredulity-of-saint-thomas.jpg)](<https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg>)

*Caravaggio, The Incredulity of Saint Thomas, c. 1601–1602* · [Wikimedia Commons](<https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg>) · [Public Domain Mark 1.0](https://creativecommons.org/publicdomain/mark/1.0/)

*Infer digitum tuum huc* — “Put your finger here” (John 20:27), a reference to Caravaggio’s *The Incredulity of Saint Thomas*: the app reveals the actual quotas of connected AI services directly in the macOS menu bar.

**Inferro** (*Infer digitum tuum huc*) is a local, read-only macOS menu bar quota monitor for AI services. No model generations, no local server, no web UI, no charts, and no telemetry.

Inferro was created because existing quota monitors often do more than necessary, while a simple, native macOS tool is surprisingly hard to find. The idea is to see the essential information at a glance, without opening another app or navigating a dashboard. Its approach is deliberately austere: just what is needed, right in the menu bar.

## Installation (macOS 14+, Apple Silicon)

- **Prebuilt DMG:** download `Inferro.dmg` from the [latest release](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest), open it, and drag `Inferro.app` to `Applications`.
- **Platform & signing:** built and verified on Apple Silicon (`arm64`, macOS 14+) with local ad-hoc signing. Intel builds and Apple notarization are not claimed.
- **Build from source:** `swift test -j 2`, `./scripts/build-app.sh`, `./scripts/build-dmg.sh` (see [docs/architecture.en.md](docs/architecture.en.md)).

## Highlights

- **Minimal memory footprint:** pure AppKit/CoreGraphics menu bar strip and dropdown (zero SwiftUI overhead at rest), with the Settings window released on close. Uses **~15 MB** physical memory (`phys_footprint`), **0% CPU**, and zero leaks at rest on Apple Silicon.
- **Two menu bar modes:** *Expanded* strip with native-sized (21 pt) monochrome brand logos and left-aligned stacked figures (top = 5-hour, bottom = weekly, optional `%` sign), or *Compact* vertical mandorla that expands inline on hover. Hovering shows the last-updated timestamp in the tooltip; clicking opens the full dropdown with aligned `5h` / `7d` columns and non-interactive last-updated status.
- **Antigravity built-in Claude pool:** automatically surfaced as a separate **Claude Antigravity** entry (with gray parent label) and independent ordering/visibility.
- **Honest error states:** genuine exhaustion renders as `0%`; network, auth, or `stale` states show a yellow warning triangle rather than `0%` or `100%`.
- **Native 3-tab Settings (General, Providers, About) & alerts:** English / Russian UI, auto-detects installed tools (only active providers appear; add/configure others inline with optional macOS Keychain API key storage), drag-and-drop reordering, optional `%` sign in menu bar, Remaining/Used mode, 5–30 min auto-refresh, optional Launch at Login (`SMAppService`), GitHub Releases update checker, and localized per-cycle macOS notifications for low 5-hour and weekly quotas.
- **Documentation:** [User Guide (EN)](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide (EN)](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md).

---

## Attribution and provenance

- **Author and visual design:** Denis Serebryakov.
- **Provider adapters and monochrome SVG logos:** derived from [AI Usage v0.7.0](https://github.com/burakgon/ai-usage-menubar/tree/v0.7.0), commit `8bb56860c05fddb0200d60d2e9c43ef33b3e67a2` (MIT). Original attribution (including OpenUsage and CodexBar) is retained in [LICENSE](LICENSE) and [NOTICE](NOTICE). The original UI, charts, Sparkle, sharing, and CI were not imported.
- **Application icon (`Inferro.app`):** a square crop of Caravaggio's *The Incredulity of Saint Thomas* (1601–1602). Source: [Wikimedia Commons](<https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg>) (**Public Domain Mark 1.0**); asset: [Resources/Icons/Inferro-Caravaggio-square-1024.jpg](Resources/Icons/Inferro-Caravaggio-square-1024.jpg).
