# Provider contracts

This document records the narrow external contract used by Inferro. It is
intentionally limited to quota windows that can be fetched from credentials
the supported tools already store locally.

The original adapter reference was OpenUsage and the donor implementation
listed in NOTICE. The undocumented quota endpoints may change; fixture tests
protect the currently known behavior. Antigravity uses the official CLI only.

## Claude Code

Credential source order:

1. macOS Keychain current-user item
2. macOS Keychain legacy service-only item
3. `$CLAUDE_CONFIG_DIR/.credentials.json`, otherwise
   `~/.claude/.credentials.json`

The production Keychain service is `Claude Code-credentials`. With
`CLAUDE_CONFIG_DIR`, the app first tries the service suffixed with the first
eight lowercase SHA-256 characters of the normalized directory, then the
production service.

`CLAUDE_CODE_OAUTH_TOKEN` is not a live-usage credential and is never selected.
A stored non-empty `scopes` array must contain `user:profile`; absent or empty
scope metadata is treated as unknown and allowed.

Usage request:

- `GET https://api.anthropic.com/api/oauth/usage`
- `Authorization: Bearer <access token>`
- `anthropic-beta: oauth-2025-04-20`
- `User-Agent: claude-cli/2.1.318 (external, cli)`

Claude is read at most every 15 minutes. Anthropic budgets this endpoint per
account, shared with Claude Code and any other app reading it, and answers
frequent reads with `429`s for up to an hour. Refreshes in between, Refresh
included, show the last reading with the time it was read; a new login is read
at once.

At most once an hour, the same read adds `?cedar_ember=1`, which also returns
Claude Code's banked usage-limit reset grants in `cedar_ember`. Anthropic
throttles this variant on its own when it is polled, so it replaces the plain
read instead of adding a request. A `429` on it postpones only the grants by an
hour: the usage is read again without them in the same refresh, and the card
keeps the last grants it had. Claude's cooldown starts only when that plain
read is limited too. Anthropic shows grants only to a recent Claude Code on its CLI surface;
`ineligible_reason` `surface` or `cli_version` is treated as unknown, while
`no_grant` is a known zero.

Mapped fields:

| JSON field | UI row |
| --- | --- |
| `five_hour.utilization` | Session |
| `seven_day.utilization` | Weekly |
| `seven_day_sonnet.utilization` | Sonnet |
| `limits[kind=weekly_scoped, scope.model.display_name=Fable].percent` | Fable |

Every row reads `resets_at`, accepting ISO-8601 with variable fractions and no
timezone (assumed UTC), epoch seconds, or epoch milliseconds.

A grant contributes `resets_left` resets until `ends_at`; a null `ends_at`
never expires, and expired grants are not counted. `extra_usage` reports
`used_credits` and `monthly_limit` in minor units of `currency` with
`decimal_places` digits, defaulting to US cents.

Inferro never renews Claude's login. Renewing rotates the refresh token, which
retires the one Claude Code holds and logs Claude Code out, so the login is
left to Claude Code. Past `expiresAt` (epoch milliseconds) the token is not
sent, and a usage `401` or `403` turns the login down: the card keeps its last
reading and notes that the desktop app doesn't renew the login and to run
`claude` in Terminal. Only a terminal `claude` CLI request renews the
`Claude Code-credentials` Keychain item (Claude Code sessions in the Claude
desktop app and local-only checks such as `claude auth status` do not update
it). A login that was turned down is sent again only after the same 15 minutes,
and a new login in the Keychain or the credentials file is read at once. A login without
a refresh token can't be renewed, so once it expires the card asks you to log
in again. The last reading and the `429` backoff belong to the login in use:
an expired or turned-down copy in another source doesn't restart them, and
when no login can be read, the first source's reason is shown. The exception is a
`403` whose `error.details.error_code` is `oauth_not_allowed_for_organization`:
the organization doesn't allow OAuth sign-ins, and the card says why. A `429`
honors `Retry-After` (seconds or HTTP date) up to an hour, and always waits at
least the backoff: five minutes, doubling with each consecutive `429` up to an
hour. The cooldown applies to manual refreshes too, because Anthropic budgets
this endpoint per account and keeps its own penalty.

The display plan follows Anthropic's names: `max` with a `20x` or `ultra`
`rateLimitTier` is **Ultra**, other `max` plans are **Max**, and other plans
are title-cased `subscriptionType` plus an `Nx` fragment from `rateLimitTier`.

## Codex

Credential source order:

1. `$CODEX_HOME/auth.json`, when `CODEX_HOME` is set
2. otherwise `~/.config/codex/auth.json`
3. then `~/.codex/auth.json`
4. macOS Keychain service `Codex Auth`

An auth document uses `tokens.access_token`, `refresh_token`, `id_token`, and
`account_id`, plus top-level `last_refresh`. A document containing only
`OPENAI_API_KEY` produces “Usage not available for API key.”

Usage request:

- `GET https://chatgpt.com/backend-api/wham/usage`
- `Authorization: Bearer <access token>`
- optional `ChatGPT-Account-Id`

The main `rate_limit.primary_window` and `secondary_window` objects use
`used_percent`. Response headers `x-codex-primary-used-percent` and
`x-codex-secondary-used-percent` are fallbacks.

Windows are classified by `limit_window_seconds`:

- `18000`: Session
- `604800`: Weekly
- unknown or missing duration: primary/secondary slot fallback

The first `additional_rate_limits` entry whose `limit_name` or
`metered_feature` contains `spark` case-insensitively is mapped through the
same classifier to Spark and Spark Weekly.

Reset time uses epoch-seconds `reset_at`, then relative
`reset_after_seconds`. The display plan uses OpenAI's published names:
`prolite` is `Pro 100`, `pro` is `Pro 200`, `promax` is `Pro 500`,
`self_serve_business_prolite` is `Business Premium`, and other
underscore-separated values are title-cased.

Credits come from `credits.balance`, then `x-codex-credits-balance`. When
`credits.has_credits` or `x-codex-credits-has-credits` is false, no Credits row
is shown.

Banked rate-limit resets are counted from `rate_limit_reset_credits.available_count`
on every read. Their expirations come from
`GET https://chatgpt.com/backend-api/wham/rate-limit-reset-credits` with the same
bearer and account headers plus `OpenAI-Beta: codex-1` and
`originator: Codex Desktop`. Only `available` entries are listed. The list is
read only while resets exist: hourly, or after five minutes when its
`available_count` no longer matches the usage count. A list that disagrees with
the current count never supplies expirations. Nothing is redeemed.

Shared Codex files and Keychain entries are read-only. Only the separate Inferro profile can rotate tokens. Its refresh request:

- `POST https://auth.openai.com/oauth/token`
- `application/x-www-form-urlencoded`
- client ID `app_EMoamEEZ73f0CkXaXp7hrann`

JWT `exp` is the primary refresh clock with five minutes of slack. Only when
`exp` cannot be decoded does `last_refresh` older than eight days trigger a
refresh. With neither value, no proactive refresh occurs. Before proactive
refresh, the exact credential source is re-read so a token already rotated by
the Codex CLI is adopted.

The recognized refresh failures are `refresh_token_expired`,
`refresh_token_reused`, and `refresh_token_invalidated`. A usage `401` or `403`
causes at most one refresh and one retry.

## Additional providers

| Provider | Local credential source | First-party usage contract | Mapped metrics |
| --- | --- | --- | --- |
| Cursor | Cursor state SQLite database while its login is readable, then the Cursor CLI's `cursor-access-token` and `cursor-refresh-token` Keychain items | `api2.cursor.sh` DashboardService Connect RPCs | Total, Auto, API, personal on-demand spend |
| Antigravity | Existing official CLI login | Official `agy usage --json` | Gemini session/weekly, Argon weekly, Claude session/weekly |
| GitHub Copilot | Copilot editor config, GitHub CLI config, then `gh:github.com` Keychain item | `api.github.com/copilot_internal/user` | Credits, Chat, Completions |
| Devin | `~/.local/share/devin/credentials.toml`, then Devin state SQLite database | Codeium SeatManagement Connect RPC | Daily, Weekly |
| Grok | `~/.grok/auth.json` | Grok CLI billing and settings APIs | Weekly |
| Kiro | `~/.aws/sso/cache/kiro-auth-token.json` (or `-cli.json`), then `KIRO_API_KEY` | `q.<region>.amazonaws.com/getUsageLimits` | Credits, Free Trial |
| Z.ai | `ZAI_API_KEY`, Claude Code `settings.json` pointed at Z.ai, then OpenCode `auth.json` | `GET /api/monitor/usage/quota/limit` on `api.z.ai` or `open.bigmodel.cn` | Session, Weekly, Web Searches |
| Command Code | `COMMAND_CODE_API_KEY`, then `~/.commandcode/auth.json` | `api.commandcode.ai` `/alpha/whoami` and `/alpha/billing/credits`, the CLI's `/usage` endpoints | Session (five-hour), Weekly |
| Token Harbor | `TOKENHARBOR_API_KEY`, `~/.tokenharbor/config.json`, then Claude Code `settings.json` pointed at Token Harbor | `GET https://tokenharbor.ai/api/cli/free-tier` (documented) | Weekly |

Cursor and Grok refresh expiring access tokens using the refresh credential
already stored by the corresponding tool. Kiro does the same, but only with
the client registration Kiro itself stored. Antigravity's CLI manages its own
login; Inferro does not handle Google OAuth credentials. A Cursor CLI access
token renewed from its login is kept in memory only, while its refresh token
is unchanged.

Devin omits a zero `*QuotaRemainingPercent` in proto3 JSON, so a window with a
reset time and no share is fully used. Grok answers `412` with "no personal
team" for team accounts, which have no personal quota. GitHub sends rate limits
as `429` or as `403` with `x-ratelimit-remaining: 0` or `Retry-After`; those
wait until `x-ratelimit-reset` instead of reporting a rejected token. Cursor's
`spendLimitUsage` is shown as extra usage only for a personal limit or personal
spend, never for a team's shared pool.

### Cursor

The editor keeps its login in `cursorAuth/accessToken` and
`cursorAuth/refreshToken` of
`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`. Cursor
3.27 and later seal both values: `cursor-safe-storage:v1:` followed by
ciphertext from Electron's safe storage, whose key is the `Cursor Safe Storage`
Keychain item that only trusts Cursor. Inferro does not open that item or
decrypt the values. A sealed login is recognized by its prefix, is never used
as a token or sent in a request, and nothing is written back beside it.

The Cursor CLI keeps its own login in the `cursor-access-token` and
`cursor-refresh-token` Keychain items after `agent login`. It is used when the
editor's login is sealed or absent and, as before, when the editor is signed
in to a free account and the CLI to a different one. Those items are only
read: when the CLI's access token has expired, Inferro renews one with the
CLI's refresh token and keeps it in memory. Cursor's answer carries no new
refresh token, so there is nothing to write back.
With a sealed editor login and no CLI login, the card asks for `agent login`.
An expired CLI session asks for the same, because signing in to the editor
again does not renew it.

### Kiro

Kiro and `kiro-cli` keep their AWS SSO token in
`~/.aws/sso/cache/kiro-auth-token.json` (`kiro-auth-token-cli.json` for
`kiro-cli`). Only Kiro's own client registration is read: the `*.json` file
named by the record's `clientIdHash`. Other files in that directory belong to
whatever else signed in through `aws sso login` on the Mac, and their client
secrets are never sent in a refresh. When no token file exists, `KIRO_API_KEY`
is read through `LoginShellEnvironment` and used directly as the bearer token.
Kiro documents that variable, and that it may be unset to sign out, in the
CLI's bundled `features/api-key-authentication` guide (`kiro-cli login --help`,
`kiro-cli logout`). Inferro never asks for credentials.

`GET https://q.<region>.amazonaws.com/getUsageLimits?origin=AI_EDITOR&resourceType=AGENTIC_REQUEST`
returns a `usageBreakdownList`. A `CREDIT` entry with a `usageLimit` is
Credits, the only limit a live account has been seen to report; any other
entry is left out rather than given a label Kiro never used. An active
`freeTrialInfo` on an entry adds a Free Trial window, with its own limit and
`freeTrialExpiry`, beside that entry's Credits. Each window appears once, so a
repeated entry cannot collide with another on one window id. The plan is
`subscriptionInfo.subscriptionTitle` without the leading "Kiro", so
`KIRO PRO+` reads as Pro+. Without a title there is no plan: a missing
subscription is not evidence of Free, and `type` is an internal identifier
such as `Q_DEVELOPER_STANDALONE_STUDENT`. An enabled `overageConfiguration`
adds on-demand spend from `overageCharges`, capped by `overageCap × overageRate`
only when Kiro reports both. No rate is assumed.

A `401`/`403` refreshes the token once through
`https://oidc.<region>.amazonaws.com/token` and writes the rotated access and
refresh tokens back into the same file, preserving unknown fields. Because Kiro
refreshes the same token, the store re-reads the file before writing and
abandons the write when `refreshToken` changed since the state was loaded.
`region` comes from the token file and is interpolated into both hosts, so it is
accepted only when it matches an AWS region name
(`^[a-z]{2}(-[a-z]+)+-\d+$`); anything else falls back to `us-east-1`. A `5xx`
from the OIDC endpoint is a transient failure, not a sign-out. A rejected
`KIRO_API_KEY` is reported as the key's rejection, since there is no sign-in to
renew. A `429` honors `Retry-After`.

### Antigravity

Inferro uses only the official Antigravity CLI, version 1.5.22 or later:
`agy --log-file /dev/null usage --json`. The user signs in with `agy login`.
The CLI manages its own credentials. Inferro neither extracts Google OAuth
credentials nor interrogates IDE processes or private Cloud Code endpoints.

Only successful usage reports, with zero model turns and usable quota windows,
are accepted. Gemini and third-party (Claude / GPT) pools remain distinct;
Argon Weekly is shown only when reported. One invocation reads both display
rows. CLI errors are mapped to authentication or transient failures as
appropriate; missing quota is never invented.

### Z.ai

Inferro first checks a manually configured key in its own Keychain item, if supplied.
Otherwise it reuses the first GLM Coding Plan key it finds: `ZAI_API_KEY`; Claude Code `settings.json` whose
`env.ANTHROPIC_BASE_URL` points at `api.z.ai` or `open.bigmodel.cn`, with
`ANTHROPIC_AUTH_TOKEN` or `ANTHROPIC_API_KEY`; or OpenCode's
`~/.local/share/opencode/auth.json` entries `zai-coding-plan`, `zai`,
`zhipuai-coding-plan`, and `zhipuai`. Zhipu keys go only to `open.bigmodel.cn`,
the others only to `api.z.ai`. Z.ai is shown only while such a key exists.

`CREDIT_LIMIT` and `TOKENS_LIMIT` entries become windows from `unit` (3 hours,
4 days, 6 weeks) times `number`: shorter than a day is Session, shorter than a
week Daily, and shorter than four weeks Weekly. `percentage` is the used share
and `nextResetTime` is epoch milliseconds. `TIME_LIMIT` is Web Searches,
`currentValue` of `usage`. `data.level` is the plan.

### Command Code

The Command Code CLI saves a long-lived API key as `apiKey` in
`~/.commandcode/auth.json` after `cmd login`; `COMMAND_CODE_API_KEY` overrides
it, as it does for the CLI. Usage follows the CLI's `/usage`:
`GET https://api.commandcode.ai/alpha/whoami?limits=1` names the organization,
then `GET https://api.commandcode.ai/alpha/billing/credits` (with `orgId` for an
organization) returns `windowLimits.fiveHour` and `windowLimits.weekly`, each
`used` of `cap` resetting at `resetAt`. They become Session and Weekly; a plan
without caps shows no windows. `credits.planId` is the plan. A `401` or `403`
asks for `cmd login` again.

### Token Harbor

Token Harbor has no app to detect: it counts as installed while a key exists.
Inferro reuses `TOKENHARBOR_API_KEY`, the `key` that `tokenharbor connect`
saved in `~/.tokenharbor/config.json`, or the `ANTHROPIC_AUTH_TOKEN` of a Claude
Code `settings.json` whose `ANTHROPIC_BASE_URL` points at `tokenharbor.ai`. The
key is sent only to the documented allowance endpoint
`GET https://tokenharbor.ai/api/cli/free-tier`. On a Pass the Weekly window is
`plan_used_pct`, otherwise the free models' `used_pct`, from
`period_started_at` to `reset_at`. A `403` with `email_verification_required`
asks to verify the account's email.

OpenCode is intentionally not included: its current limits require scanning
local usage databases and are machine-local estimates, which conflicts with
Inferro's no-background-log-scanning design. OpenRouter is also excluded
because it requires users to add an API key instead of reusing a local agent
login.

## Persistence and failure policy

Rotated credentials are persisted only to the source from which they were
loaded. Claude's login is never written: Inferro only reads it. Codex compares
the exact source before writing. This prevents an in-flight refresh from
overwriting a new CLI login.

Temporary network failures, `429`, server errors, denied Antigravity quota, a
Claude login waiting for Claude Code to renew it, and invalid response shapes
preserve the last-good in-memory snapshot and mark it stale. Authentication and storage failures clear that provider's snapshot.
Every `Retry-After` is honored for at most an hour.

The GUI caches only reported quota windows and their original fetch timestamp
locally for up to 24 hours. Every restored reading is stale until a successful
live fetch. No secrets, raw payloads, account IDs, billing details or reset
grants are cached. Authentication/storage failures and explicit credential
changes clear the applicable cache. No automatic reset to 0% or 100% occurs.

## Optional independent CLI profiles

Codex and Claude can be signed in through a separate official CLI profile
under `~/Library/Application Support/Inferro/Profiles/`. The commands are
shown in Settings. Sign in to the same subscription as the primary login.
Ordinary local credentials have precedence; the separate profile is tried
only after missing or rejected authentication, never on a rate limit or
network failure. Codex renews its isolated file login through its existing
refresh mechanism. Claude's CLI still owns renewal; rerun the separate login
command if it expires. No borrowed OAuth client registration or new
inference scope is introduced.
