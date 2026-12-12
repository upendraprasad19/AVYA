# Streak freeze: the server decides (OI-674, closes OI-448)

> **Refund rule superseded (2026-12-12):** the refund step described here ("any week", "owed until paid") is replaced by `docs/plans/streak-freeze-refund-replay.md`: a wrong spend is refunded only for this week or last week, and only when no later missed day of last week went without cover. The text below is the record of the first build.

Status: v7, 2026-12-11. CONVERGED for build after six independent review rounds (section 9): round 6 found no
way the built system is wrong beyond the stated residuals, one mechanical P1 (a self-contradiction in the
request rule) and mechanical P2s, all applied here. Founder decisions 2026-12-11: "go wider scope" (incl. OI-448) and, after two review
rounds did not converge on a client-side design, "Server decides". v1 / v2 and their reviews: section 9. Tier L
(schema + sync + streak + subscription). Execution mode: INLINE, one worktree (`stale-tab-freeze-spend`). No live
write and no migration apply without a separate founder go.

## 1. What went wrong (measured)

Founder account, web 1.0.0+51. `client_errors` 2026-12-10 18:30:20Z (00:00 IST Dec 11):
`streak_freeze_consume_done before=1 after=0 newly=2026-12-10 walk_start=2026-12-11`. Dec 10 was completed on the
phone at 04:28:55Z (`workout_schedule_completions.created_at` 04:29:03Z). Cloud `user_progress` now: available 0,
last refill 2026-12-07, version 337, plain `2026-12-10` in the ledger, no refund marker.

| Role | Where |
|---|---|
| Trigger | `day_rollover_service.dart:476` midnight timer -> `_checkAndRollover` :92 -> `_doRolloverWithRef` :307 |
| Gate | `workout_repository.dart:352` `reckonStreakDecayAndPersist`: `SyncService.restoreSettledForCurrentUser` (`sync_service.dart:2169`; in-memory, set once per process, never aged) + `_hasAnyScheduleRow` |
| Walk | `workout_repository.dart:437` `_calculateStreak`: local `schedule_<date>` rows only; fresh miss :578. The read-only walk SIMULATES the cover (`consume` gates only `commitConsume`, :602) |
| Spend writer | `streak_progress_service.dart:260` `commitConsume` -> Hive + `syncFreezes` |
| Count merge | `streak_progress_service.dart:494` `mergeFreezeProgress` (LOWER within a week, UNION of the ledger): `_restoreFreezes`, the push conflict retry, `user_repository.dart` `_mergeFreezeFamily` |

Writers of the count today, all on the device: `commitRefill` (:68), `commitConsume` (:260), `settleRescueRefunds`
(:145), `grantFirstProFreezes` (:399), `resetToFreeCapOnLapse` (:431), `resetFreezesAfterGap` (:466),
`streak_freeze_clamp_migrator.dart`, and the three merges.

The spending session was an older web tab (last settled restore Dec 9 16:35Z): a page loaded at 06:49:24Z Dec 10
either restored (then Dec 10 would be `completed`, `sync/sync_workout.dart:1366`) or did not settle (then its
reckon is gated off). A web tab never re-reads what another tab wrote to a Hive box.

Why two designs failed review (section 9): a device decides from local rows; the restore merges that would refresh
those rows do not adopt a cloud `completed` or an unstamped day change (`plan_integrity_reconciler.dart`
`mergeScheduleEntry` :102-146); devices then reconcile counts by LOWER + UNION, which can cover two days with one
freeze and cannot carry a refund across a Monday.

## 2. Design: one function owns the freeze row

The cloud row (`user_progress`: `streak_freezes_available`, `streak_freezes_used_dates`,
`streak_freezes_last_refill`, `streak_freezes_first_pro_grant_done`, `streak_progress_version`) is the truth. ONE
Postgres function changes it. A device asks the function to settle and stores the answer as a cache. A device
never computes a new count.

Two landings (round 3 F18): **A** = the migration and its SQL harness (nothing calls the function; no behaviour
change); **B** = the device code. Each has its own PR, CI and B-pass. This plan specifies both; B is not built
before A is applied live.

### 2.1 `public.settle_streak_freezes(p_client_ist_date date, p_candidates jsonb, p_gap_start date default null) returns jsonb`

`SECURITY DEFINER`, `search_path = ''` with schema-qualified names, user = `auth.uid()` (NULL -> exception).
After CREATE: `REVOKE ALL ... FROM PUBLIC, anon`, `GRANT EXECUTE ... TO authenticated`; the apply steps check
`has_function_privilege` for the three roles live. One transaction, `SELECT ... FOR UPDATE` on the user's
`user_progress` row. Order: the config check and step 0 come FIRST and write nothing; only then is an absent
row inserted with defaults and locked.

`p_candidates`: array of `{d: 'YYYY-MM-DD', local_newer: bool}`. Validation: NULL or non-array -> empty; NULL /
malformed members dropped; duplicates collapsed (a `local_newer` true wins); more than 60 -> exception; dates
outside `[v_today - 365, v_today)` dropped (no signup bound: the device's own anchor stop already limits what
it sends, and the local docker harness has no `auth.users`).
`local_newer` = the device holds a change of that day's WEEK the cloud has not confirmed (2.3).

The cloud day row of D (round 4 F1), read in ONE place (`_streak_cloud_day(uid, D)`, a private SQL helper):
`user_schedule_weeks.days -> 'schedule_<D>'` of the row whose `week_start` is the IST Monday of D, and only when
that Monday is listed in the manifest `user_workout_plan.weeks`, the manifest is at most 65536 bytes and the
week's `days` is a jsonb object of at most 262144 bytes (the bounds and the manifest rule of `schedule_day_rows`,
migration 196, which itself cannot be reused: service-role only, and it drops `arranged_at_ms` /
`rescued_into`). Anything else (no row, unlisted, oversized, not an object, no such key, value not an object) =
NO CLOUD EVIDENCE for D, never "not a workout day".

Server switch (round 3 F8): `public.streak_settle_config` (one row, `enabled boolean`; RLS on, no policy, all
privileges revoked from anon and authenticated; read only by the two SECURITY DEFINER functions). `enabled =
false` -> the function returns `{status:'disabled'}` and changes nothing, and `update_streak_progress` behaves
exactly as before this migration. Seeded `true`.

Steps when enabled, in this order:

0. `v_today := (now() at time zone 'Asia/Kolkata')::date`; `v_monday` := its IST Monday. If `p_client_ist_date
   <> v_today`: return `{status:'clock_mismatch', server_ist_date}`, change nothing.
1. `v_pro` := exists `subscriptions` row with `status = 'active' AND end_date > now()` (migration 193's
   predicate; measured 2026-12-11: every row has an `end_date`, referral trials are rows of this table, so a
   trial is PRO here as on the device). `v_cap := 3 if v_pro else 1`.
2. Lapse clamp, NON-destructive during a lag (round 3 F5): only when NOT `v_pro` AND no `subscriptions` row of
   the user with status `active` or `expired` has `end_date > now() - interval '72 hours'` AND none (any status)
   was created in the last 72 hours (the status filter was added by the code review of PR 501: a `cancelled` or
   `refunded` row with months left held the clamp back until its end date):
   `available := least(available, 1)`. (A purchase whose row the webhook has not written yet, a renewal a few
   minutes late or a RevenueCat mirror lag never clamps. Every "+1" below is `least(available + 1,
   greatest(v_cap, available))`: a count above the cap is never lowered by a credit or a refund, as
   `settleRescueRefunds` does today.)
3. First-PRO grant: `v_pro` and the flag false: `available := greatest(available, 3)`, flag true. (Wider than the
   device's "on the free->PRO transition" on purpose: the flag false means the cloud never recorded a grant; the
   one user-visible difference is a grant the old merge "ate" (`user_repository.dart` `_mergeFreezeFamily`,
   `grantEaten`) being paid once. Lapsed-then-repurchased: flag already true, no re-grant.)
4. Refunds. For each plain ledger date D, `D < v_today`, with no `refund:D` marker, oldest first:
   - not missed: a `workout_schedule_completions` row for D with `completed_at` in `[D 00:00 IST, D+1 06:00
     IST)` (measured: 48 rows on the day, 2 before 06:00 next day, 14 older rows stamped at push time, none in
     the last 30 days; an unresolved `completed_at` is the push time, `sync_workout.dart:887-900`, and earns
     nothing unless pushed inside the window);
   - moved away in time: the cloud day row of D is `type` rest / off or `status` moved / dropped and its
     `arranged_at_ms` is PRESENT and before D+1 00:00 IST (a row with no stamp earns nothing: a regenerate or
     hold-week rewrite writes none, `regenerate_plan_planner.dart` `_restEntry`);
   - rescued: `D >= v_monday`, the cloud day row is `type = rest` with `rescued_into` later than D in D's week
     (the rule of `settleRescueRefunds`, incl. its current-week window).
   Paid only while `available < v_cap`: `available + 1` and the marker `refund:D`. Not paid (at the cap): NO
   marker, the date stays owed and a later call pays it when there is room (the existing rescue rule, B-pass F6a).
5. Gap reset: `p_gap_start` not null and (`streak_freezes_last_gap_reset` is null or `< p_gap_start`): store
   `p_gap_start`; and `available := 0` unless a credit was stamped after the gap began (`last_refill >
   p_gap_start`: the reset arrived late from a device that was offline; freezes earned since are kept). A replay of the same or an older gap does nothing (round 3 F14).
6. Stamp facts (parity with `_calculateStreak`, `workout_repository.dart:474-487`): `stamp := last_refill`;
   `credit_due := stamp is null or stamp < v_monday`; `horizon_on := stamp is not null and stamp <= v_monday`
   (a future stamp unfunds nothing and no credit is due until it passes, as today);
   The CUTOFF of the walk is what the passes of step 7 implement.
7. Passes (round 4 F5), always NEWEST FIRST within a pass:
   - `credit_due` false: ONE pass over all candidates; no credit.
   - `credit_due` true and `stamp is null`: pass 1 = all candidates (a null stamp has no cutoff: this week's
     misses are settled before the first credit, as the device does today); then the credit; pass 2 = the
     candidates with `D >= v_monday` that pass 1 left `no_stock` or `beyond_break`, judged again (the device's
     second reckon pays them from the new credit).
   - `credit_due` true and stamp not null: pass 1 = candidates with `D < v_monday` (old stock); then the credit;
     pass 2 = candidates with `D >= v_monday`.
   Pass 2 runs however pass 1 ended (a chain broken last week does not stop this week's misses being paid from
   the credit: the device's second reckon does the same). HORIZON in pass 2 uses the stamp as it stood when the
   call began.
8. Credit (when due): `+1` (capped as in step 2's note), `last_refill := v_monday`, prune ledger entries whose
   date (a marker's own date) is older than 365 days.
9. Verdict of a candidate, first match wins:
   - `covered`: D is a plain date of the ledger.
   - `completed`: a completion row exists for D (any `completed_at`: the device's own walk counts a completed
     row whenever it was completed), or the cloud day row's `status` is `completed` (then the returned completion
     is built from the day row: `completed_at` from its `completed_at_ms` when present).
   - `unknown`: `local_newer` is true AND the cloud day row is absent or disagrees with a workout miss (it says
     rest / off / moved / dropped). The device holds something the cloud has not seen: no spend; the pass STOPS
     (an older day is never paid before a newer unresolved one); later candidates get `after_unknown`. It resolves
     when the device's own push lands (2.3), so it cannot stall for good on the server's side.
   - `not_workout`: `local_newer` false and the cloud day row's `type` is rest / off or its `status` is rest,
     moved or dropped.
   - `unfundable`: `horizon_on` and `D <` the stamp as it stood when the call began. The pass stops; later
     candidates get `beyond_break`.
   - else a MISS (the cloud day row says a not-completed workout day, OR there is no cloud evidence and
     `local_newer` is false: the device's row is then the only record and is trusted, as today): `available > 0`
     -> `spent` (available - 1, D appended); else `no_stock`, the pass stops, later candidates `beyond_break`.
10. Every `ok` call leaves the row `streak_freezes_server_owned = true` (the first one takes ownership even when
    nothing else changed). `streak_progress_version + 1` when anything changed, the ownership flip included.
11. Return `{status:'ok', server_ist_date, row:{available, used_dates, last_refill, grant_done, version},
    verdicts:[{d, verdict}], spent_now:[...], refunded_now:[...], credited, granted, clamped, gap_reset,
    completions:[{scheduled_date, completed_at, duration_seconds, workout_name}]}` (one per `completed` candidate; `UNIQUE(user_id, scheduled_date)`, migration 009:55), and
    `row.last_gap_reset`. `verdicts` holds ONE entry per candidate: the last judgment (pass 2's replaces pass
    1's for a date judged twice). `spent_now` / `refunded_now` = the dates this call acted on. An inserted row
    answers in the same shape.

Parity note: the gap stop and the anchor stop of the walk depend on local rows and stay on the device (it simply
sends no candidate older than its own stop); the server's signup bound is a floor, not the anchor. `is_hold`,
`type: logged` and template days are ordinary day rows: the verdict reads only `type` and `status`.

### 2.2 Migration (one file; number from `scripts/mint_migration.sh`; header with `Rollback strategy`)

- Columns on `user_progress`: `streak_freezes_server_owned boolean not null default false`,
  `streak_freezes_last_gap_reset date`.
- Table `streak_settle_config` + seed.
- `settle_streak_freezes`.
- `ALTER TABLE` under `SET LOCAL lock_timeout = '5s'` (hot table).
- `update_streak_progress` (same signature, `CREATE OR REPLACE`; `SECURITY DEFINER` and `SET search_path`
  restated; `prosecdef`, `proconfig`, `proacl` read before and after and pinned in the harness, per
  `supabase/migrations/CLAUDE.md`): when settle is enabled AND the
  row is `server_owned`, it changes nothing and returns NULL (the version-mismatch answer old builds handle: up to
  3 rounds of re-read and retry, then `sync_freezes_retry_dropped`; no loop). Otherwise the CURRENT body
  unchanged: the text `pg_get_functiondef` returns live, which is migration 115's (`115_...:264-345`: the
  `::date` casts, `ON CONFLICT (user_id) DO NOTHING`), NOT 096's (096's body raises 42804). ACL as today
  (PUBLIC revoked; `authenticated`, `service_role`).
- Rollback block (commented, literal): `update streak_settle_config set enabled = false` (instant, no release);
  full: re-create `update_streak_progress` with the pre-migration text saved in the rollback block (115's), `update user_progress set streak_freezes_server_owned =
  false`, drop the function, table and columns.
- `backups/applied_migrations.json`, `backups/live_schema_columns.json` in the apply commit.
- Apply steps: draft under `test/sql/`; `test/sql/streak_settle_local.sh` (6.1) green in the local docker
  Postgres; contracts that scan `supabase/migrations/` run against a copy; founder go; apply; live checks
  (function ACL, table ACL with the anon key answering nothing, one `BEGIN ... ROLLBACK` call as a real user with
  `request.jwt.claims` set). Applying it changes nothing until a device calls it.

### 2.3 Device: `StreakSettle` (new, `lib/core/services/streak_settle.dart`, ref-free) — Landing B

`request(trigger)`: fire-and-forget, never throws; one run at a time per user; a request during a run sets
`again` and ONE more run follows. A run happens when OWED, or when the last `ok` run is older than 10 minutes (staleness wins over an unchanged
digest: this is what lets the 15-minute tick and a resume pick up a refund caused by another device).
OWED = the last run did not end `ok`, OR the digest of (IST today, candidate list with flags, cached stamp before
this Monday, `freeze_gap_reset_owed`) differs from the digest stored with the last `ok` answer. A date answered
`unfundable`, `no_stock` or `beyond_break` stays in the digest unchanged, so an old broken streak is not OWED and costs no call inside the 10 minutes, and no retry timer (round 3
F12). The digest's stamp term is the boolean "the cached stamp is before this IST Monday", read at request time. Not-`ok` retry timer: 20 s, 1, 5, 15 min (capped; cancelled
on user change; a hidden web tab retries at the next visibility event, which is what `_onAppResumed` receives).
A visible app also calls `request('tick')` every 15 minutes, so a completion pushed by another device (which
changes nothing local) still reaches step 4's refund without a resume (round 4 F12).

`run`:
1. Guards before any await: new mode on (2.6), not `pausedForSimulation`, Hive owner open and == live user. Owner
   captured. `restoreSettledForCurrentUser` is not a guard, it is SENT (changed twice by the code review of PR
   501). This step first said the marker did not matter, on the reasoning that a device with few local rows only
   sends fewer candidates. That holds for the spend and not for the credit: an empty-handed Monday call credits
   and stamps the new week, and last week's miss, sent after the restore, is then beyond the stamp for good. The
   first fix made the marker a guard; the delta review showed that this also stops what never needed device
   history (a new user who buys PRO in the first session got no grant until the next start). So: while the
   marker is unset the device sends no candidates and `p_history_ready: false`; the function then judges no
   day and gives no weekly credit, and still clamps, grants, refunds and resets a gap. The flag is in the digest,
   so the post-restore reckon runs in full at once.)
2. `ensureFreshToken()`.
3. Candidates = the fresh misses the READ-ONLY walk itself visits (round 4 F10): `_calculateStreak` gains one
   optional collector argument. The if / else-if chain is one statement, so the fresh-miss condition (not
   completed, not today, not in the ledger) is evaluated once into locals just before the chain, the collector
   is called there, and the chain's own branches read the same locals. The walk's branches, order and result
   are untouched (a fixture test runs it with and without the collector and
   compares every output); no second copy of its predicates exists. The walk stops where it stops today (gap,
   anchor, an unfunded miss, the local HORIZON); a stale cached stock or stamp can only shorten the list, and the
   adopted answer changes the next walk and so the digest, which requests the next run. Each date carries
   `local_newer` = it is in `SchedUnpushedSwaps` OR the skip index HOLDS an entry for its week and that entry
   differs from the local week (ONE shared function `SchedWeekRows.weekFingerprint(box, weekStart)` =
   `SyncFingerprint.of(groupByWeek(collectSchedules(box.keys, box.get)).byWeek[weekStart])`, which
   `_pushScheduleWeeks` is changed to call too, so the push and the helper cannot fingerprint different row
   sets; compared with `SyncSkipIndex.readIndex(schedWeek)[weekStart]`). NO entry (never confirmed, index cleared,
   hash-skip kill switch on) = false: a positive marker, never an absence, the rule of
   `sched_unpushed_swaps.dart:8-11`; (
   round 4 F4: a regenerate, template assign, hold week or edit of a pushed week is unpushed in exactly this
   sense). Dates the
   not-workout memory (step 5) still hides are not sent. Before coding: grep and repoint the source-window tests
   on `_calculateStreak` (CLAUDE.md 4.9).
4. ONE call `settle_streak_freezes(istTodayStr(), candidates, gapStart)`, bounded 15 s, `.retry` off. Any error,
   PGRST202 included = `failed` (nothing changes; owed).
5. After the answer, synchronously: owner unchanged (`ownerChangedSince`) else drop the answer.
   - `disabled` -> this session uses the old bodies (2.6) from now on.
   - `clock_mismatch` -> owed (LOW event once per session).
   - `ok` -> `adoptServerRow` (2.4); completions of `completed` verdicts to the local rows through the existing
     writer (`_restoreScheduleCompletions(preFetched:)`, public wrapper, owner checked before each put, the
     check added inside the writer, two lines); `not_workout` dates into the local-only map
     `settle_not_workout_dates` (`userBox['progress']`; date -> the fingerprint of the local row at the time of
     the answer; pruned at 365 days). The walk itself (at its `isInvisibleToStreak` line, only in new mode, so the old
     path's walk is untouched) treats a date as invisible ONLY while its local row still has that fingerprint
     (round 4 F2): a later swap back or assignment changes the row, the entry stops applying and
     the day is a candidate again. An `unknown` verdict fires `pushWorkoutPlanForSyncDomain()` once per digest
     and leaves the run owed; it clears when that push is confirmed (`local_newer` turns false). A push that
     keeps failing keeps the run owed at the 15-minute step: no spend, no stall of other accounts, stated.
6. Repaint: a dedicated `freezeCacheTick` (ValueNotifier on `StreakProgressService`) that `streakProvider`,
   `streakFreezeProvider` and Home's freeze-notice check follow; `bumpRestoreCompleted()` only when completion
   rows were written.
7. One LOW event per outcome CHANGE: `streak_settle outcome=... trigger=...`.

### 2.4 Device cache and the ONE replace rule

`replaceFreezeKeysFromCloud(local, cloudRow)` (pure, `streak_progress_service.dart`): the five keys become the
cloud's values exactly (the cloud column `streak_freezes_used_dates` maps to the local key
`streak_freeze_used_dates`); the stored version is `max(local, cloud)`. Used by `adoptServerRow` and by EVERY site
that merges today (round 3 F10), which in new mode call it instead of `mergeFreezeProgress`:
`_restoreFreezes` (`sync_restore_completeness.dart:390`), `_retrySyncFreezesOnceAfterConflict` (:128; unreachable
in new mode since nothing pushes, kept for the old path), the progress merge `_mergeFreezeFamily`
(`user_repository.dart`), and the single-call restore's freezes projection (same `_restoreFreezes`; the
projection needs no new column: new mode always replaces).

`adoptServerRow` also owns the notice keys: `spent_now` non-empty -> flag true and count += its length;
`refunded_now` -> count lowered by its length, flag cleared at 0 (the rule of `settleRescueRefunds`, :181-197).

In new mode:
- `reckonStreakDecayAndPersist`: read-only count, `_persistCurrentStreakDays(count)`, `StreakSettle.request`.
  The persist site inside `_calculateStreak` (`consume && freezeConsumedThisCalc`) refuses in new mode, so
  `consumeMissedDayIfFreezeAvailable` cannot bypass.
- `refillIfNewWeek`, `grantFirstProFreezes`, `resetToFreeCapOnLapse`, `settleRescueRefunds`: `request` only.
- `resetFreezesAfterGap({gapDays})`: stores `freeze_gap_reset_owed = <IST date of the new phase start>` and
  `request`; the run sends it as `p_gap_start`; cleared when an `ok` answer's `row.last_gap_reset >=` it. A restore replaces only the five keys it reads and
  leaves this flag alone (round 4 F7).
- `syncFreezes`: no RPC, no flag upsert. `StreakFreezeClampMigrator`: does not run.
- The shown streak keeps simulating the cover from the cached stock; the chip shows the cached stock.

### 2.5 Triggers

Every existing call site (rollover incl. the midnight timer, post-restore heal, completion bookkeeping, rescue
after its plan push, phase advance, subscription write, lapse) reaches `request` through the methods above. New:
`_onAppResumed` (`sync_service.dart:325`) -> `request('resume')`.

### 2.6 Switches (CLAUDE.md 4.6)

- Server: `streak_settle_config.enabled`. False = old RPC behaviour and `disabled` answers; devices then run the
  old bodies and their pushes are accepted again: the old path is genuinely reachable, account-wide, without a
  release.
- Device: `configBox['disable_server_freeze_settle']` (absent / unreadable = NEW mode) and `pausedForSimulation`
  select the old bodies locally. With the server switch on, a device on the old bodies cannot push a
  `server_owned` row (debug / simulation use only; stated).
- Removal of the old bodies, the merges and both switches: its own OI after the founder's device checks.

### 2.7 Stated behaviour (founder to read)

- Offline or cloud unreachable: nothing is spent, credited, granted or refunded; the chip shows the last known
  stock and the streak keeps its simulated cover. It lands, in order, at the first reachable trigger. The coach
  reads the same cached number.
- The Monday credit is earned in a week in which the app reached the cloud at least once.
- PRO lapse: the stock is cut to 1 only once the subscription has been over for 72 hours. In those 72 hours
  the chip already shows at most 1 (it clamps by the device's tier), while a miss is still paid from the banked
  stock; a Monday in that window stamps the week without adding a freeze (as any credit at the cap does today).
- A PRO purchase right after a blank gap of 7+ days ends at 0 freezes (the grant, then the gap reset), as the
  order of events gives today.
- A day whose spend was refunded stays covered: if it later becomes a missed workout again it costs nothing.
- A wrong spend at the cap is given back when there is room again, not lost.
- A phone on build +51 or older keeps computing locally and retries its pushes (3 short requests and one
  `sync_freezes_retry_dropped` event per local freeze change); it cannot change the cloud count after the
  account's first settle, and may show its own number until updated. Testers only (pre-launch).
- OI-448 ends: no new-build device grants locally.

## 3. Holes closed

| Hole | How |
|---|---|
| Day completed elsewhere (the founder's case) | verdict `completed` |
| Day no longer a workout day elsewhere, stamped or not | verdict `not_workout`; a later-seen move is refunded (step 4) |
| This device holds a newer unpushed change | `local_newer` -> `unknown`, no spend until pushed |
| Stale stock; two tabs at once | row lock; every device adopts the same row |
| Device clock wrong | step 0 |
| The other device was offline when this one settled | step 4 refund when its completion arrives, any week |
| Refund across a Monday; refund at the cap | no merge; owed until paid |
| Phantom first-PRO grant (OI-448) | step 3 only |
| Shown streak stale on a long-open session | resume trigger, completions applied, `not_workout` set |

Residual, stated: a workout done on a device that never syncs stays a miss; a device that never reaches the cloud
never settles; a workout finished after 06:00 the next morning, or pushed with no completion time after that
hour, is `completed` (never spent on once known) but a spend already made for it is not refunded.

Out of scope, filed as a new OI at build time (pre-existing, round 3 F16): RLS `user_progress_update_own` lets a
user PATCH their own freeze columns, the `server_owned` flag included (self-serving API tampering, not reachable
from the app); closing it needs column privileges or a trigger on a table every progress writer touches.

## 4. Rule 25 (coach and app one rule)

The coach reads `streak_freezes_available` from the client snapshot (`ai_snapshot_builder.dart:273`,
`shownStreakFreezes`) = the cached server row: one rule, on the server; before a device's first settle the
number is the last restored one. `coach_one_rule_registry_test` enumerates coach tools and Edge Function
directories; an SQL function is neither: verify at build and record the result in the plan-review record.

## 5. The founder's Dec 10 freeze

Step 4 gives it back at the first settle after Landing B is deployed: the completion row for 2026-12-10 has
`completed_at` 2026-12-10 04:28:55Z (09:58 IST, inside the window); test S19 pins this exact shape. The manual
UPDATE (separate go) is only for having it back earlier; it is compatible (same marker).

## 6. Tests

### 6.1 SQL, local docker (`test/sql/streak_settle_local.sh`), each case a fresh user in `BEGIN ... ROLLBACK`

S1 miss + stock -> `spent`. S2 completion (any time) -> `completed`. S3 cloud day rest / moved, unstamped, `local_newer` false ->
`not_workout`. S4 `local_newer` true: cloud day rest or absent -> `unknown`, pass stops, older `after_unknown`;
cloud day a planned workout -> `spent` (the cloud confirms it).
S5 two misses, one freeze -> newest `spent`, next `no_stock`, older `beyond_break`. S6 Monday, Saturday miss,
credit due -> Saturday spent with old stock, then +1. S7 Monday miss, credit due, stock 0 -> credit, then spent.
S8 null stamp -> all candidates in pass 1, then credit (parity F1). S9 future stamp -> nothing `unfundable`, no
credit (parity F2). S10 `D <` stamp -> `unfundable`, stop. S11 clock mismatch -> no change. S12 refund not-missed:
on the day; 00:20 next day; 07:00 next day -> none; second call no change. S13 refund at the cap: no marker, no
+1; then a spend; then the refund is paid and marked (F3). S14 refund for a moved day by `arranged_at_ms` before /
after the day's end. S15 rescue refund current week only, `D < today`. S16 grant once; flag true -> none; trial
row -> PRO; lapsed + re-purchase -> no re-grant. S17 clamp: lapsed 80 h -> 1; lapsed 10 h -> untouched; no
active row but one created 1 h ago -> untouched (F5). S18 gap reset applied once; replay / older date ignored;
after an intervening credit the replay does not zero (F14); a FIRST delivery
that arrives after a later credit stores the date and does not zero; a `disabled` or `clock_mismatch` call
inserts no row. S19 the founder's row shape -> refunded. S20 free
cap. S21 anon / service role without uid -> exception; another user's rows never read. S22
`update_streak_progress`: owned + enabled -> NULL, row unchanged; not owned -> old behaviour; owned + disabled ->
old behaviour. S23 config disabled -> `disabled`, no change. S24 two sessions calling concurrently, one crossing
a Monday -> one credit, one debit. S25 input: NULL, non-array, NULL member, duplicates, 61 members, dates in the
future / today / older than 365 days. S26 ledger with plain dates and markers pruned by date across the 365-day
line. S27 no `user_progress` row -> inserted, then settled; count never outside 0..3 (CHECK of migration 072).
S28 grant + gap reset in one call -> 0, flag true. S29 the unique key `(user_id, scheduled_date)` on completions exists (the function relies on it). S30 a refund and a spend in one call at stock 0. S31 cloud day evidence: unlisted week, oversized
week, `days` not an object, day value not an object -> a MISS when `local_newer` false, `unknown` when true; never
`not_workout`. S32 no credit due, an older fundable miss and a newer miss, stock 1 -> the NEWER is spent. S33
candidate `D = today` -> dropped. S34 count above the cap (3 with cap 1): a credit and a refund leave 3. S35 cloud
day `status completed` without a completions row -> `completed`, entry built from the day row. S36 lapsed 10 h,
stock 3, a miss -> spent from 3 (S17b). S37 60 candidates accepted, 61 refused. S38 `update_streak_progress`
`prosecdef` / `proconfig` / `proacl` equal before and after; its not-owned path still inserts a fresh row and
updates an existing one. S39 null stamp, two misses both this week, stock 1 -> newer spent in pass 1, credit,
older spent in pass 2. S40 pass 1 ends `no_stock` last week, credit, pass 2 still pays this week's miss.
S41 a rest row with no `arranged_at_ms` -> no refund.

### 6.2 Dart behavioral (`test/contracts/streak_settle_behavioral_test.dart`, stub RPC) — Landing B

D1 the founder's case: local Dec 10 `planned`, answer `completed` -> no local debit, row `completed`, cache =
answer. D2 `not_workout` -> walk skips the date. D3 `spent` -> cache, notice after the tick; `refunded_now`
lowers the notice count. D4 RPC error / PGRST202 / timeout -> cache untouched, owed, retry timer. D5
`clock_mismatch`, then ok. D6 single flight + `again`. D7 owner change before the answer -> dropped; completions
writer puts nothing for a changed owner. D8 not owed (unchanged digest, old broken streak included): no call inside 10 min, one call
after; digest change: call at once; the push and the helper give the same week fingerprint. D9 `settleCandidates` equals the misses of the real walk over a fixture
(shared predicates; gap stop, anchor, terminal rows, ledger dates and the not-workout set excluded;
`local_newer` from the swap marker or a differing confirmed week). D10 new mode: none of consume / refill / grant / lapse / gap /
rescue / clamp migrator / `syncFreezes` writes a freeze key or sends the old RPC (request log). D11 all four
merge sites replace in new mode (one case each); version = max. D12 device switch and simulation: old bodies.
D13 `disabled` answer -> old bodies for the session, pushes sent. D14 gap date sent until acknowledged.
D15 bookkeeping stores the read-only count. D16 `unknown` -> ONE plan push per digest, owed; `ok` after the push is confirmed. D17 a settle lands between a
snapshot push and its conflict retry -> the retry succeeds, `current_streak_days` intact. D18 a `not_workout`
entry stops applying when the local row changes (swap back) and the day is sent again. D19 `local_newer` true for
an unconfirmed week with no swap marker (regenerate, template assign), false once confirmed. D20 the walk with
and without the collector over the fixture set: identical count, spends and telemetry. D21 the 15-minute tick
requests; a hidden tab does not. D22 restore in new mode leaves `freeze_gap_reset_owed`. D23 no index entry for the week (cleared index, kill
switch on, never pushed) and no swap marker -> `local_newer` false. D24 a not-workout date is hidden in the
walk in new mode and not in old mode.

The ~21 existing files (about 65 call sites) that pin the synchronous spend / credit keep pinning the OLD path:
their setup engages the device switch through one helper (`test/helpers/legacy_freeze_path.dart`); none is
loosened. They test a path that ships off; their value moves to the removal OI. Gates expected: schema column
refs + `live_schema_columns.json`, migration reservation + ledger hash, public API snapshot, sole-writer test
(allowlist change for `_mergeFreezeFamily`), SoT citations (identifiers only), Gate 42 behavioral path, the
derived tier scan.

Mutations (rule 21). SQL: drop each verdict check; swap pass 1 and the credit; remove `FOR UPDATE` (S24); remove
each cap `least`; write the marker when unpaid; remove the marker-exists test; widen the completion window;
invert the clock test; make the clamp unconditional; run pass 1 first when no credit is due; drop the manifest
check; treat no cloud evidence as `not_workout`; replace `greatest(v_cap, available)` by `v_cap`; drop the
`D < v_today` bound; let a plain `local_newer` give `unknown` although the cloud row agrees; skip pass 2 after
a stopped pass 1; refund a rest row with no stamp; remove the gap-date comparison; remove the `server_owned`
and the `enabled` branch of the old RPC. Dart: let `commitConsume` run in new mode; merge instead of replace at
each of the four sites; drop the owner check; drop single flight; add HORIZON or CUTOFF to `settleCandidates`;
ignore `settle_not_workout_dates`; honour a not-workout entry whose row changed; drop `local_newer`; derive
`local_newer` from the swap marker only; read a missing index entry as newer.

## 7. Tasks

Landing A: 1. migration draft + SQL harness green + SQL mutations. 2. records for A (migration header, ledger
entries prepared). 3. gate loop, PR, CI, B-pass, merge. 4. founder go -> apply -> live checks.
Landing B: 5. device code (2.3-2.6). 6. Dart tests + mutations; legacy helper. 7. records: diagnose doc (full
template; related `9c4a17`, `a8f3d1`, `b4e7a1`, `e5c9b1`, `c9d2f6`), SoT registry, `lib/core/services/CLAUDE.md`,
bug-class entry, `docs/architecture/sync.md`, closure ledger; OI-448 closed; new OIs (old-path removal,
`update_streak_progress` retirement, the RLS column gap). 8. gate loop, PR, CI, B-pass, merge. Web deploy, APK
and device checks: the founder's.

## 8. Risks

- A SECURITY DEFINER function over money-like state: `auth.uid()` only; by lying about candidates or the gap a
  user can only spend or zero their OWN freezes; no call sequence raises a count (grant, credit and refunds come
  from server rows; each date refunds once; deleting an own completion row only removes a `completed` verdict).
- The cloud week rows are pushed by the plan push only: `unknown` until a device pushes; an unpushed change on
  ANOTHER device (or its week not yet listed in the manifest) can still let this device spend on a day that
  moved; step 4 refunds it once that push lands, when the move was a swap or a rescue (stamped). A day turned
  into rest by a regenerate or a hold week on another device carries no stamp: that spend stays (residual).
- Old builds: 2.7. Transition: the first settle adopts the cloud row; an unpushed old local change on a device at
  that moment is lost (testers only).
- Landing A alone is inert; Landing B without A applied ends every run `failed` (no accounting), hence the order.

## 9. Review history

v1 (confirm-then-spend, one plan), round 1: NOT CONVERGED. P0: pending spend vs credit vs HORIZON undefined; P0:
dropping the refund date bound over-refunds (R spends D in W1; L, already credited, unions D without debiting it
and spends E; R credits and refunds D; bound dropped gives 3, ideal 2). P1: `scheduled_workouts` lags a swap (a
swap pushes week rows only); per-date confirm can fund an unconfirmed older date; refund window / cap / first
release undefined; ownership around private writers; no resume refresh. P2: split; matrix gaps.

v2 (refresh local rows, then the old accounting), round 2: NOT CONVERGED. P1: the week-row merge never adopts a
cloud `completed` and adopts a day change only when stamped; `since` bound wrong for a future stamp, kill
switches, early completion; simulation and the public consume bypass; request policy; silent-success reads (stale
token -> empty 200); date-string clock guard fails at the midnight trigger. P2: `_restoreFreezes` before the walk
(unpushed spend not pushed; grant "count lost, flag true"); two tabs still cover two days with one freeze; ~21
test files / 65 call sites; offline surfaces.

v3 answers these by removing the mechanism they all sit in (local decision + count merge).

v3 (server decides), round 3: NOT CONVERGED on the specification; architecture kept. P0: the lapse clamp from the
`subscriptions` row alone destroys banked freezes during a webhook / renewal lag -> 72 h rule (2.1 step 2). P1:
null and future stamp parity -> step 6; marker written at the cap loses the refund -> owed (step 4); refund window
vs late-night finish and push-time stamps -> `[D, D+1 06:00)` measured; cloud week row older than the device ->
`local_newer`; `unknown` ordering -> stops the pass; the switch was a one-way door -> server switch + rollback
block; old-build retry volume stated; four merge sites -> one replace rule; the owed rule called the server
forever -> digest; one landing too large -> A (SQL) then B (device). P2: gap reset not idempotent -> gap date;
grant wider than the device's -> stated; HORIZON server-only, candidates a separate pass; guard on the restore
marker dropped; narrower repaint tick; ACL and input validation; RLS column gap -> OI.

v4, round 4: NOT CONVERGED (no P0; the seven traces (a)-(g) match the Dart walk). P1: the cloud day row's read
contract (manifest, bounds) unspecified -> 2.1; the not-workout memory could hide a later real miss -> keyed by
the row fingerprint; `unknown` could stall for good -> only with `local_newer`, no evidence otherwise = trust the
device; `local_newer` from the swap marker only -> any unconfirmed week; pass order with no credit due -> step 7;
`CREATE OR REPLACE` pins and `lock_timeout` -> 2.2. P2: gap flag across a restore; lapse window stated; grant +
gap stated; candidates from the walk's own collector (no extraction); version race test; 15-minute tick;
duplicate completion rows.

v5, round 5: NOT CONVERGED on one mechanical P1 (the replaced `update_streak_progress` must keep the LIVE body,
migration 115's, not 096's) -> 2.2. P2: a missing skip-index entry must read as not newer; pass 2 for a null
stamp and after a stopped pass 1 (parity with the second reckon); a rest row with no stamp earns no refund,
stated as residual; the collector's exact placement; the not-workout hide inside the walk, new mode only; no
`auth.users` in the harness -> signup bound dropped; stale test wording. Confirmed this round: the verdict order
handles the incident, `local_newer` is false on a stale unchanged tab, traces (c), (d), (h), (i) match.

v6, round 6 (convergence check): claims (a)-(f) verified; no wrong-for-the-user sequence beyond the stated
residuals. One mechanical P1: the request rule contradicted itself (digest vs the 10-minute staleness) ->
staleness wins. P2: the completions table HAS a unique key on the date (009:55; round 4 was wrong) -> clause and
S29 corrected; one verdict per candidate; one shared week-fingerprint function for the push and the helper; the
config and clock checks before the row insert; `cutoff_on` removed; a late first gap reset keeps credits earned
since. Applied in v7; no further round.

## 10. Build notes (2026-12-11; where the build differs from sections 2 to 6, and why)

Landing A (the function), as built in `test/sql/streak_settle_draft.sql` (now `supabase/migrations/207_streak_settle.sql`, applied live 2026-12-11 21:54 IST on the founder's go):

- The rule lives in `_settle_streak_freezes_at(p_uid, p_now, ...)`; the public `settle_streak_freezes` only passes
  `auth.uid()` and `now()`. The inner function, `_streak_cloud_day` and `_streak_try_date` are revoked from
  PUBLIC, anon and authenticated (harness S21f, S21g), so no caller can choose the user or the clock; the split
  exists so the harness can pin "now".
- Step 10: every `ok` call leaves the row server-owned, also when nothing else changed (S27b).
- Harness: 93 checks at the first commit (this line first said 88), 116 after the code review. Mutation run (first build): 60 mutants; 59 red; 1 equivalent (`greatest(available, 3)` against a flat 3:
  the CHECK keeps the count at 3 or below). Two first-run survivors became tests: the row lock (S24c/d: the first
  session is held INSIDE the function by a sleeping BEFORE UPDATE trigger, so only the lock taken at the read
  serialises the two) and the marker-exists test with room left (S12d, second call). One flaky check (S37) was two
  statements whose stdout and stderr interleaved; it is two cases now.

Landing B (the device), as built:

- Local state lives in ONE user-scoped key `userBox['streak_settle_state']` (`digest`, `owed`, `ok_at_ms`,
  `not_workout`, `gap_owed`), not inside `userBox['progress']`: a write to the progress map fires a snapshot push
  (`updateProgress`) and every restore merge rewrites that map. A restore therefore cannot touch the gap date or
  the not-workout memory at all (D22).
- "ONE more run follows" is: after a run, another follows at once when the adopted answer REVEALED a date or flag
  the server has not judged (the adopted stock let the walk reach further back), or when a request arrived during
  the run and the digest then differs. At most 5 back-to-back runs. The stored digest is the one computed AFTER
  the adoption, so a `spent` or `completed` verdict (which removes its own candidate) costs no confirming call.
- Triggers whose cause is on the server run even on a fresh answer: `pro_grant` (only while the cached flag is
  unset, so a PRO boot is silent afterwards) and `lapse` (only while the cached count is above 1).
- A rescued day: the device computes the same "rescue owed" set as before (`rescueRefundsOwed`, extracted from
  `settleRescueRefunds`), puts it in the digest and stays owed on the retry ladder until the refund arrives (the
  server sees the rescued row only after the swap's plan push). The swap sheet's "freeze given back" toast no
  longer appears at the tap; the count rises when the answer lands. Stated to the founder.
- The gap date sent is the IST day the reset was decided (the function ignores a future date).
- `reckonStreakDecayAndPersist` in server mode stores the read-only count under the same two gates as before
  (restore settled, a schedule row exists); the request needs neither, it says whether the first holds (code
  review, below).
- The 15-minute tick is a periodic timer owned by `DayRolloverObserver` (beside its midnight timer).
- Old-path tests: 19 files register `setUp(useLegacyFreezePath)` (`test/helpers/legacy_freeze_path.dart`), which
  sets `SyncFlags.serverFreezeSettleOverrideForTests` (the getter the device switch feeds) because those files
  open Hive in their own, later setUps. The real `configBox` switch is exercised in the new file (D12, D24, D11c).

Code review of PR 501 (B-pass, 2026-12-11; four seats, record in `docs/reviews/`), what changed:

- Function: a millisecond stamp outside 1970..2100 is no stamp (`to_timestamp` raised on a huge number; the
  refund loop revisits a ledger date on every call, so one bad day row made every later call of that account
  fail); the lapse clamp's lag guard reads only `active` / `expired` rows by their end date.
- Function, from the delta review: a fourth argument `p_history_ready boolean DEFAULT true` on the wrapper and
  the inner function (S47a to S47d, S21k).
- Device: an unready device says so and names no day (step 1 above); a session reset detaches a call that is still out
  (a generation counter: its answer is dropped and the next user's first request runs at once); the answer is
  not adopted when the mode changed while the call was out, and `adoptServerRow` refuses outside server mode;
  the run limit ending a chain with something still to ask stays owed and arms the first ladder step; the
  "a freeze was used" notice also counts a spend of this device's own call whose answer was lost (the dates of
  a failed call are kept in `streak_settle_state.unanswered` until the next adoption; a bare ledger difference
  is not used, it would announce another device's spends); the cache
  tick moves only when something the walk reads changed; a failure's telemetry carries the PostgREST code.
- Kept as decided: a missing function is a failure, never a fall back to local spending (W3).
