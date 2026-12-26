# Scale Phase 2a: one gate for requests, gentler retries (app only)

Status: v3, after review round 2; being built. Tier: platform (sync). Execution: inline. No migration, no Edge Function.
Phase 2 is now three pull requests: **2a** this one, which delays nothing the user wrote; **2b** the delayed push, sign-out flush, web `hidden` and midnight (`docs/plans/scale2b-delayed-push.md`), split off because
round 1 found real ways to lose an unsent edit; **2c** ai-proxy (45 s limit, refund), its own deploy.

## 1. What is wrong (checked in the code and live, 2026-12-23)
- One app opening sent 28 requests within 10 s from one browser (`edge_logs`, 2026-12-22 07:20:50 UTC). The server froze 17:10 to 17:25 IST that day within a second of one opening. Which resource runs out is
  not proven.
- Retries stack: postgrest 2.9.1 re-sends every failed GET three times (503, 520, network error; after 1, 2, 4 s, no jitter); `callFunction` re-sends 502/503/504 after 2, 6, 12 s, a chat turn too, which the server can only
  recognise by its text for 30 s (`client_key` is replayed only with `client_retry`).
- `_attemptSingleCallRestore` answers ANY throw with `null`, so a slow server gets the ~30-read fan-out on top: 16 of 141 restores in 30 days.

## 2. Design
### 2.1 `RequestGate` (`lib/core/services/request_gate.dart`)
An `http.BaseClient` around the platform client, handed to `Supabase.initialize(httpClient:)` with `PostgrestClientOptions(retryEnabled: false)`. Found in the browser check: supabase 2.16 drops that option
for `client.from(..)`, so every read was still sent four times. The gate therefore hands a final failure on in a shape postgrest does not repeat: 503 and 520 as 502 with the same body, errors as an abort that reads like its cause. The Dio paths (`_directHttpCall`, `_directMediaHttpCall`) do not pass it: foreground, unchanged.
- **Background** is a zone flag, `RequestGate.background(body)`, set where the work is STARTED, so no method body changes: the coalescer (every push after a write, the daily summary), the launch `checkAndSync`, the full restore, the retry
  sweep. The three direct `...Now()` calls (onboarding, coach memory, a migrator) stay unmarked: somebody waits for them. Anything unmarked never waits, so a
  forgotten root is harmless. `RequestGate.foreground(body)` clears it where background work wakes the screen (`bumpRestoreCompleted`, the restore-complete stream).
- **At most 4 background reads and writes at once**, first in, first out (`/rest/v1/`), and 2 background functions in a lane of their own, so one hung function cannot hold up the reads. Never gated, also inside the flag: `/auth/v1/` (a refresh inside a waiting request would deadlock), `/storage/v1/`,
  `log-client-error` and `client_errors` (telemetry must not queue behind the trouble it reports).
- **A place is always given back.** `/rest/v1/`: the gate reads the whole body itself (postgrest does so anyway) and gives the place back in `finally`; a read has 45 s from the SEND, a write 150 s, then it is aborted. Functions: given back when
  the headers arrive, at the latest after 150 s, and the request is aborted then. 45 s is today's `restoreOpTimeout`: a single read that took longer failed before too.
- **Waiting**: at most 3 min in the queue, then a `TimeoutException` (outage-shaped already). The caller's own abort trigger removes the entry; app code uses `.timeout()`, which does not, so an abandoned entry
  may still be sent, as an abandoned request is today. An entry whose token belongs to another user than the live one is refused when its turn comes; a token of the same user is replaced by the current one, because it may have run out in line.
- **Retry**: GET and HEAD on `/rest/v1/`, foreground too (it replaces the library's); on 502, 503, 520 or a network error (504 and 524 mean a slow query); at most 2, after a random 0 to 1 s and 0 to 3 s. Not after the time limit (a slow
  query sent again triples the load), not on 429. The place is given back while it waits, and the retry goes to the front of the queue within the same waiting limit. A new `AbortableRequest` with the same url, headers and flags is built for each attempt. `RequestGate.once(body)`: the reachability probe.
- **Slow mode instead of a circuit breaker.** A bucket of 3, +0.1 per answered request (any status but a gateway's) and +1 per minute, one per retry or read that hit the time limit. Empty means slow mode: no retry and ONE background request at a time, until the bucket holds 1
  again. Nothing is refused, so an offline phone, one broken table or a wrong guess costs time, not data, and neither the 1c retry nor `SyncRetryController` needs to know. This is the founder's 10 % budget and cool-down.
- **`Retry-After`** on 503 or 429 from any gated request: no background request is sent before it, capped at 30 s. On the web the header is visible only if the server exposes it; absent means no pause.
- `ValueNotifier<bool> slow` feeds `SyncBanner`: "Slow connection. Your data is safe." Only while a request waits in slow mode, below the queued and paused states.
### 2.2 The ceiling of `_safeRestoreOp`
45 s from the start of the op would now include the queue. For background work with the gate on it is a backstop of 5 min: each request has its own limit and its own waiting limit. `restoreOpTimeout`
stays 45 s for the switch.
### 2.3 `callFunction`
- `daily-snapshot`, `restore-user-snapshot`, `verify-subscription`, `get-community-review-items`: at most 2 re-sends, random 0 to 1 s and 0 to 3 s. In the background
  they obey `Retry-After` by waiting at the gate; functions_client does not hand the header to the caller. `admin-dashboard-data` keeps its cap of one.
- Chat, photo turns and predictions: `maxColdStartRetries: 1` (new for them; the food calls have it since OI-428): one re-send after 12 s, none when the handler itself answered. A cold start took up to 20 s (c01d57), so the wait stays long. Same in `retryHttpColdStart`.
- `create-razorpay-order`, `redeem-referral`, `delete-account`, the weekly report, `log-client-error`: one send.
- Unchanged, and the default for anything not named: `verify-payment` (the money is taken: 2, 6, 12 s), every `spendsQuotaPerCall`, the food, scan and cart cap, the custom-food estimate, the storage race.
### 2.4 No fan-out on a slow server
Only the FETCH decides. Server trouble is a `TimeoutException`, or a `FunctionException` with status 0 (functions_client wraps every network error so), 408, 429 or 500 and more: `RestoreResult.failed`, so 1c's banner and careful
retry take over. With no local workout history (`_hasLocalWorkoutHistory`) a server that is merely slow or failing still gets the small reads, inside the gate, because Home would otherwise be empty; with status 0 nothing answers at all, so `failed`. 404, a bad shape, no session and a throw while applying rows: `null` as today.
### 2.5 Kill switches (configBox, only a literal `true`)
`disable_request_gate` (2.1, 2.2), read ONCE when Supabase starts because the library's retry is fixed there: off means no wrapper and the library's own retry; `disable_gentle_function_retry` (2.3) and `disable_restore_no_fanout` (2.4) at
call time.

## 3. Tests
Fake clock and a loopback server. Never more than 4; order; unmarked, auth, storage and telemetry pass a full gate; no place leaks on an error, an abort, a caller that gave up, a body never read, a closed account; the limit counts from the
send; the 60 s wait; retry by method, path, status, time limit, once; slow mode in and out; `Retry-After`; the switch. `callFunction` per class. Restore: a dead server with history: no fan-out; without history: fan-out through the gate on 5xx and time-out, none on status 0. Pins to change: `retry_loop_guard_test`, `edge_function_cold_start_retry_behavioral_test`, `edge_function_503_retry_test`, `restore_completeness_test`, `call_function_timeout_behavioral_test`, `coach_call_budget_test`, `probe_backend_reachable_test`, and the source scans `sched_restore_unpushed_swap_test`, `sched_week_restore_test`, `custom_food_lock_restore_arms_test`; the
rows in `lib/core/services/CLAUDE.md`. Every rule is broken once.
Before and after on one stub server: requests and the most at once, for one opening and for one dead-server opening.

### Measured (2026-12-23, stub server)
| | before | after |
|---|---|---|
| legacy restore, at once | 16 | 5 |
| restore with history, every answer 503 | 117 requests | 5 |
| web, one opening, dead server | 223 requests (gate without the 2.16 fix) | 74 |
| web, one opening, slow server | 21 requests in one second | at most 4 reads, 2 functions |

Seen, not caused here (the same with the gate off): with a server that holds reads for 60 s the opening screen stays for over a minute. Phase 4.

## 4. Risks
A place that leaks stops all background sync until a restart: hence the hard limits. A healthy opening takes longer in wall time, because reads run 4 at a time; measured before and after.

## 5. Review log
**Round 1 (2026-12-23, two seats, needs changes).** Taken: hard release of every place; abandoned entries leave the queue; time limits are not retried; telemetry and auth outside; the switch read at start; chat re-sent once at most; cold starts
keep a long wait; only the fetch decides about the fan-out; `foreground` at the wake-up points; the delayed push split off. Replaced: the cool-down that refused requests, by slow mode, which removes four findings. Kept against the
advice to cut: the budget and `Retry-After`, both asked for by the founder. Wrong: `RestoreResult.failed` does exist.

**Round 2 (2026-12-23, one fresh seat, needs changes).** Taken: status 0 counts as server trouble; a function lane; refusal of another user's entry; longer waiting and a 5 min backstop, because a healthy server at 30 s per read would have lost
reads that succeed today; a smaller set of retried statuses; refill over time; `Retry-After` at most 30 s; the correction about chat; the unnamed tests. Not taken: giving up at once on a new phone when the single call times out, because
that call is the heaviest one (max 75 s measured) and small reads often still work; dropping the banner, which the founder asked for.

**Code review (2026-12-23, two seats on the built change, no P0 or P1).** Taken: a write has 150 s and does not count against the server (cut at 45 s it would be sent again whole, for ever, on a slow line); every kind of failure leaves
wrapped, a TLS failure too; the longer ceiling only for background work; a queue that a timer fired early for wakes up again; the weekly report is sent once; tests for the banner, the foreground marks, the coach cap, 408, 429 and the wait.
Removed: the shorter wait in slow mode, which could never matter. Not taken: a longer wait before the reload function is called again (no cold start of it in 30 days of logs, and 1c's retry follows). Telemetry's `error_code` now reads
GateTimeout or GateException for reads and writes; no alert is keyed on the old names.
