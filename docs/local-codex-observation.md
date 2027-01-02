# Local Codex observations (offline diagnostic)

Inferro's live quota reads and cache are unchanged. This optional, one-shot
command consumes one finite, user-selected Codex rollout JSONL stream through
stdin. It never searches session directories, reads credentials, checks
accounts, starts a subprocess, opens a connection, enables a daemon or writes
a cache. It returns before either the quota engine or AppKit is initialized.

```sh
# A synthetic example; no real session content is needed.
printf '%s\n' '{"type":"event_msg","timestamp":"2027-01-02T10:00:00Z","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"used_percent":11,"window_minutes":300,"resets_at":1798891200}}}}' \
  | .build/debug/Infer --local-codex-observation
```

From a built Inferro binary, pass **one** chosen rollout via stdin only if you
want to inspect its local recorded values. Do not pipe multiple files, use a
live tail, or run this automatically. A stream with multiple session metadata
headers is rejected; the parser cannot otherwise prove that a headerless
stream is from one session. Input is capped at 16 MiB, 1 MiB per line, 100,000
lines, 16 distinct buckets. Empty lines and CRLF are accepted; malformed
records or exceeded bounds fail with a fixed message and no partial report.
No arbitrary path argument is accepted. Do not combine with live `--json`
or provider flags.

## Output semantics

- Top-level `historical: true`, `accountBinding: "unverified"`. Even a
  recent observation is *not* a current account reading. A resumed session
  may have a different payer; session creator identifiers do not establish it.
- Each bucket retains only the latest concrete `event_msg/token_count`
  rate-limit object by event timestamp (last record wins on identical time).
  An empty or incomplete new object replaces the prior windows, rather than
  filling gaps from older samples. Token-only events do not renew quota age.
  Buckets with omitted labels stay separate from explicitly named ones.
- Bucket names are not emitted: only one-based stream-local ordinals and
  fixed kinds `codex`, `other`, `unlabeled`; these are not stable identifiers.
  No plans, paths, prompts, account/session IDs, arbitrary strings or raw
  records are retained in the output.
- Windows have the reported slot, duration in minutes, valid used and
  remaining percentages, reset date and freshness. A 300-minute window
  denotes five hours, a 10080-minute window seven days; no duration or
  percentage is invented when a field is invalid. No percentages are summed.
- `recentHistorical` means a nonfuture sample at most 5 minutes old
  whose reset is known and still in the future, with valid duration and usage.
  Other states are `stale`, `resetPassed`, `resetUnknown`,
  `futureObservation`, or `unavailable`. Passed resets do not refill a
  historical observation; its recorded values are retained as history.
  Five minutes is a local freshness policy, not a provider guarantee.
- If the most recent timestamped token event includes a valid nonnegative
  integral `info.total_token_usage.total_tokens` (up to 2^53−1),
  `latestReportedCumulativeSessionTokens` carries that value with its own
  observation time. No summing cumulative counts or converting them into
  quotas, costs, request counts or per-account usage. A newer event missing
  the count clears the optional field.
- Missing numeric values are absent in JSON, not fabricated as zero.
  Exit 0: at least one reported duration and percentage exists, even if
  historical/stale. Exit 3: no such quota window, but a safe report (possibly
  with cumulative tokens) may still be available. Exit 1: unsafe or malformed
  stream, read or encoding failure. Exit 2: arguments or terminal stdin
  instead of a finite redirected stream. None of these statuses implies a
  current connection or a usable residual quota.

## Source and implementation boundaries

Consulted AgentTelemetry, MIT, copyright 2026 Uttam Deb, pinned commit
[`d487ec62d55744c825ca26a4773521e09ee187d7`](https://github.com/uttamdeb/agent-telemetry/tree/d487ec62d55744c825ca26a4773521e09ee187d7):
[accounts.py](https://github.com/uttamdeb/agent-telemetry/blob/d487ec62d55744c825ca26a4773521e09ee187d7/accounts.py)
and [account-limits.md](https://github.com/uttamdeb/agent-telemetry/blob/d487ec62d55744c825ca26a4773521e09ee187d7/docs/account-limits.md).
The source documents the event schema and the separation between
account-wide historical observations and authenticated live limits. The
Swift implementation here is independent and uses a narrower input/output
boundary; no Python source, dashboard, credential handling, profile paths,
ledger, network lookup or runner was copied or installed.

Existing `QuotaSnapshotCache` already caps provider snapshots at 24 hours,
persists only quota windows and fetch times, restores them as stale pending
live verification, and never infers a reset. `UsageStore` already removes
last-good on auth/storage failures. This new report has a different type
from `ProviderSnapshot` and cannot enter that cache or the live UI.

Verification uses only synthetic data. The local log format is a
best-effort observation contract, not a stable provider API. A real user
rollout and live account are intentionally not inspected.

## Local verification, 2027-01-02

Eight synthetic reader regression tests and the complete 189-test suite
passed with `swift test -j 2` on Apple Silicon. Checked the built debug CLI
via redirected synthetic stdin: reported 89% remaining when the fixture
explicitly used 11%, labelled historical/unverified; empty data exited 3,
malformed data exited 1 without leaking its contents to stdout/stderr,
combined live/local flags exited 2 before the live engine. No real session
file, current provider account, network or GUI was accessed by this test.
