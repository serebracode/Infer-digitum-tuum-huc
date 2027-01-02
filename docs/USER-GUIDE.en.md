# Inferro User Guide

[Русская версия](USER-GUIDE.md) · [README](../README.md) · [Developer & Architecture Guide](architecture.en.md)

## Requirements and Installation

- **OS:** macOS 14.0 or later.
- **Architecture:** locally built and verified on Apple Silicon (`arm64`). Intel builds and Apple notarization are not verified or claimed.
- **Footprint:** the menu bar and dropdown use AppKit; the Settings window is released on close. Short idle baseline: **13.2 MiB** physical footprint; 1.0.6 after 11h 24m: **39.6 MiB**, **0.0% CPU** at the sampled instant. See [measurements](architecture.en.md#memory-metrics-apple-silicon-macos).
- **Installing from DMG:**
  1. Open `Inferro.dmg`.
  2. Drag `Inferro.app` into `Applications`.
  3. Launch `Inferro.app`. The app runs as a menu bar utility (`LSUIElement`) without a Dock icon.
  4. **First launch without an Apple Developer ID:** because the app is currently ad-hoc signed (not yet notarized with an Apple Developer ID), macOS may show an unverified developer warning. Dismiss it, open **System Settings → Privacy & Security → Security**, click **Open Anyway** next to Inferro, and confirm. Alternatively, you can build from source directly on your Mac.
- Existing third-party quota apps (such as AI Usage) are left untouched.

## Menu Bar

Inferro provides two menu bar display modes (configured in Settings):

- **Always expanded** (`Постоянно`) — continuously shows the strip of selected providers.
- **Compact** (`Компактный`) — shows only a vertical filled mandorla template icon at rest (automatically adapts to macOS Light and Dark appearance). Hovering expands the strip inline; moving the pointer away collapses it. The compact mark is also shown when no providers are selected for the menu bar.

Reading menu bar values (system font with tabular digits):

| State | Menu bar appearance |
|---|---|
| Dual limits (5-hour + weekly) | Compact `S` (top = 5-hour) and `W` (bottom = weekly) labels next to the monochrome provider logo |
| Single limit | One percentage vertically centered next to the logo |
| Genuine exhaustion | `0%` (remaining mode) or `100%` (used mode) |
| Error, sign-in required, or `stale` | Yellow warning triangle (unknown states are never rendered as `0%` or `100%`) |
| Initial fetch | `…` |

## Dropdown Menu (Click)

Clicking the menu bar item opens the full list of tracked providers:

- Each row shows the provider icon and aligned `5h` and `7d` columns. Hovering over a provider row swaps its column values in place to show the remaining time until reset (days, hours, minutes).
- On network failure, expired auth, or stale data, a yellow warning triangle and short status reason are shown.
- **Last updated** shows the timestamp of the latest successful fetch (kept separate from failures).
- **Refresh (`⌘R`)** triggers a manual refresh; **Settings (`⌘,`)** opens the Settings window; **Quit (`⌘Q`)** exits the app.

## Settings

### Providers
- On first launch, Inferro auto-detects installed local services and adds only those found on your Mac.
- Drag-and-drop rows or use the up/down arrows to change the display order for both the dropdown menu and the menu bar strip.
- When Antigravity reports its built-in Claude / GPT pool, it appears as a separate **Claude / GPT Antigravity** entry with independent visibility and ordering.
- **In menu bar («В строке»)** toggles the compact block in the menu bar.
- Use **`+ Add…`** to add other supported services, or **`−`** on a row to remove a provider from tracking and the menu bar.

### Notifications
- Separate toggles for **5-hour** and **weekly** limits (both enabled by default).
- **Warning threshold (remaining):** `10%`, `15%`, `20%` (default), `25%`, `30%`.
- Fires one macOS notification per reset cycle when remaining headroom reaches the threshold, and once at `0%`. No alerts fire on `stale` or error states.
- If macOS notifications are denied, a shortcut button opens System Settings.

### General
- **Menu bar mode:** Always expanded or Compact (hover).
- **Quota value mode:** Remaining `%` (default) or Used `%`.
- **Auto-refresh:** automatic, per provider; the menu requests fresh data only when eligible. Active or near-limit Codex, Antigravity and Z.ai readings use a conservative 2-minute minimum; idle readings use 5 minutes. Claude Code retains its 15-minute minimum. Errors and rate limits increase the delay; stale data is marked.
- **Launch at login:** optional `SMAppService` toggle, available only when running from `Inferro.app` (disabled by default).

## Privacy and Scope

- Read-only quota queries only: no generation requests, no credit spending, no reset purchases.
- Antigravity uses only the official `agy usage --json` CLI (`1.5.22+`).
- No credentials are created, migrated, or mutated; no browser cookies; HTTP requests use a stateless `.ephemeral` session with no `URLCache` or cookie storage.
