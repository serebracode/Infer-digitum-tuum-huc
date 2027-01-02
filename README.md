# Inferro

A native macOS menu bar quota monitor for AI services

**English** | [Русский](README.ru.md)

[User Guide](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md) · [Releases](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest)

[![Inferro in the macOS menu bar over Caravaggio — The Incredulity of Saint Thomas](docs/images/inferro-hero.jpg)](<https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg>)

*Caravaggio, The Incredulity of Saint Thomas, c. 1601–1602* · [Wikimedia Commons](<https://commons.wikimedia.org/wiki/File:The_Incredulity_of_Saint_Thomas-Caravaggio_(1601-2).jpg>) · [Public Domain Mark 1.0](https://creativecommons.org/publicdomain/mark/1.0/)

*Infer digitum tuum huc* — “Put your finger here” (John 20:27), a reference to Caravaggio’s *The Incredulity of Saint Thomas*: the app shows the latest reported quota values of connected AI services directly in the macOS menu bar.

**Inferro** (*Infer digitum tuum huc*) is a local, read-only macOS menu bar quota monitor for AI services. No model generations, no local server, no web UI, no charts, and no telemetry.

Inferro was created because existing quota monitors often do more than necessary, while a simple, native macOS tool is surprisingly hard to find. The idea is to see the essential information at a glance, without opening another app or navigating a dashboard. Its approach is deliberately austere: just what is needed, right in the menu bar.

## Installation (macOS 14+, Apple Silicon)

1. Download `Inferro.dmg` from the [latest release](https://github.com/serebracode/Infer-digitum-tuum-huc/releases/latest), open it, and drag `Inferro.app` to `Applications`.
2. **First launch (ad-hoc signed, no Apple Developer ID yet):** because Inferro is not yet notarized with an Apple Developer ID, macOS may block the first launch with an unverified developer warning. Open `Inferro.app` once, dismiss the warning, then go to **System Settings → Privacy & Security → Security**, click **Open Anyway** next to Inferro, and confirm.
3. **Platform:** built and verified on Apple Silicon (`arm64`, macOS 14+). Intel builds are not claimed.
4. **Build from source:** `swift test -j 2`, `./scripts/build-app.sh`, `./scripts/build-dmg.sh` (see [docs/architecture.en.md](docs/architecture.en.md)).

In **Settings → General**, click **Check Now** to the left of the automatic update switch to check for updates even when automatic checks are off. This does not install anything.

## Highlights

- **Low resource usage:** pure AppKit/CoreGraphics menu bar strip and dropdown, with the Settings window released on close. On Apple Silicon, a short idle measurement was **13.2 MiB** physical footprint; a later 1.0.6 run measured **39.6 MiB** after 11h 24m, with **0.0% CPU** at the sampled instant. [Memory measurements](docs/architecture.en.md#memory-metrics-apple-silicon-macos).
- **Two menu bar modes:** *Expanded* strip with native-sized (21 pt) monochrome brand logos and left-aligned stacked figures (top = 5-hour, bottom = weekly, optional `%` sign), or *Compact* mandorla that expands inline on hover. Hovering shows the last-updated timestamp in the tooltip; clicking opens the dropdown with aligned `5h` / `7d` columns, in-place reset countdowns (days, hours, minutes) on row hover, and non-interactive last-updated status.
- **Antigravity and Claude pools:** shown as **Antigravity** and **Claude** (with Antigravity as the secondary provider label), with independent ordering and visibility. The Claude label represents Antigravity’s provider-reported third-party quota pool; the quota mapping is unchanged.
- **Honest error states:** quota values are rounded to whole percentages; network, auth, or `stale` states show a warning triangle rather than an invented `0%` or `100%`.
- **Native 3-tab Settings (General, Providers, About) & alerts:** English / Russian UI, auto-detects installed tools (only active providers appear; add/configure others inline with optional macOS Keychain API key storage), drag-and-drop reordering, optional `%` sign in menu bar, Remaining/Used mode, adaptive per-provider refresh, optional Launch at Login (`SMAppService`), GitHub Releases update checker, and localized per-cycle macOS notifications for low 5-hour and weekly quotas.
- **Documentation:** [User Guide (EN)](docs/USER-GUIDE.en.md) · [Developer & Architecture Guide (EN)](docs/architecture.en.md) · [Upstream Provider Contracts](docs/upstream-provider-contracts.md).

## How fresh are the quota readings?

Inferro displays the latest successful snapshot returned by each provider, not a live meter of every request. Consumption can change between checks, and providers may not make their latest usage available immediately. A displayed balance is therefore not a guarantee that another run will fit within the limit.

- **Codex, Antigravity and Z.ai:** normally checked about every 5 minutes, or as often as every 2 minutes after observed consumption changes, near exhaustion or an approaching reset. Opening the menu can request an eligible update, never bypass the minimum interval or retry cooldown. Both Antigravity pools are read by one `agy usage --json` invocation.
- **Claude Code:** regular usage checks are at least 15 minutes apart. Its OAuth usage endpoint is undocumented; [users have reported HTTP 429 responses](https://github.com/anthropics/claude-code/issues/77477), including when multiple sessions poll it. This interval is Inferro’s conservative choice, not a rate limit guaranteed by Anthropic. The Claude pool shown under Antigravity is separate from Claude Code and is checked through Antigravity.
- **Other providers:** normally at least 5 minutes apart. After network or authentication errors, Inferro retries at the provider’s regular minimum interval. Only repeated explicit rate limits receive 15–60-minute backoff; any provider-supplied retry deadline is honored. Unavailable or stale readings are marked with a warning.

`Updated` is the most recent successful fetch across tracked providers, not the timestamp of every row. The individual fetch times are available in the provider card tooltip. Notifications also depend on successful checks and can arrive after the actual threshold is crossed.

These intervals are client-side defaults, not a promise of real-time accuracy or provider-guaranteed polling rates. For a critical remaining balance, check the provider’s own usage view (for example, [Claude Settings → Usage](https://support.claude.com/en/articles/9797557-usage-limit-best-practices)). See [provider contracts](docs/upstream-provider-contracts.md) for technical details.
