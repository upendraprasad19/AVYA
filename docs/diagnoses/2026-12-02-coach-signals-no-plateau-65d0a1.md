---
bug_id: 65d0a1
date: 2026-12-02
batch: coach-parity-l4d-i
status: fixed
blast_radius: catastrophic
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The server's "plateau" was not
  the app's plateau. compute_coach_signals_for_user scored plateau_risk_score from a 10-day flat body weight plus
  10-day calories over target (1.0 both, 0.5 one); plateau-alert pushed every PRO user at >= 0.7 and the coach prompt
  carried "Risk: plateau_risk=..." at >= 0.5. The app's one plateau definition (founder ruling (g), 2026-11-30) is the
  e1RM scan over compound lifts (plateau_scan.dart). Live 2026-12-02: 42 of 50 coach_memory rows held a score. The
  same function's day windows were UTC dates ((now() - interval 'N days')::date) and days_no_weigh was a fractional
  difference from UTC midnight (P4).
concept: >
  A second derivation of what the app already decides (the initiative's class): a server score named "plateau" built
  from inputs the app's plateau never reads. Landing 4d-i removes it (NULL) so nothing reads a wrong plateau; 4d-ii
  ports the app's scan, 4d-iii rebuilds the push on it.
sot_registry_entry: >
  No new concept: the score has no reader after this change (coach prompt line removed; plateau-alert selects nobody).
  The server port of the app's plateau scan is registered in 4d-ii.
writers:
  - { file: supabase/migrations/197_coach_signals_no_plateau.sql, method: "compute_coach_signals_for_user — plateau column NULL on both returns, IST windows; the score reset UPDATE (reviewed as the draft test/sql/coach_signals_no_plateau_draft.sql, deleted in the commit that adds this file)", line: 29 }
  - { file: supabase/functions/compute-coach-signals/index.ts, method: "computeSignalsForUser — upserts the RPC's three values into coach_memory (unchanged; now writes NULL)", line: 121 }
readers:
  - { file: supabase/functions/_shared/coach_memory.ts, method: "renderCoachMemoryBlock — the plateau line removed; the score is nulled at entry (hermes HD F1)", line: 102 }
  - { file: supabase/functions/plateau-alert/index.ts, method: "handler — reads nothing and sends nothing until 4d-iii (hermes HD F2)", line: 25 }
  - { file: supabase/functions/re-engagement/index.ts, method: "reads dropout_risk_score only (its IST windows shift the inputs)", line: 145 }
  - { file: lib/features/ai_coach/models/coach_memory.dart, method: "CoachMemory.fromJson — model only, no logic reads it", line: 121 }
hive_key_prefix: none
hive_key_formula: "None. A server-only score."
sync_methods: none changed.
restore_methods: none changed.
cloud_table: coach_memory (plateau_risk_score set NULL), and the function's inputs read unchanged (workout_logs, ai_coach_interactions, weight_logs, sleep_logs, subscriptions, user_progress, users).
cloud_columns: none changed (the column stays; its value is NULL).
contract_test_path: test/contracts/coach_signals_no_plateau_migration_test.dart
related_bugs: [4c7e1a, 85e99f]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30),
  not a recurrence of a fixed bug. Nearest priors: 4c7e1a (4c: server nutrition and completion rules moved onto the
  app's) and 85e99f (4a: the evening pushes moved onto the strip rule). Known-good fix: one rule; a server value that
  cannot equal the app's is removed rather than kept beside it.
ist_handling: >
  v_today = (now() at time zone 'Asia/Kolkata')::date; the two workout windows and the sleep window are `v_today - N`
  (dates); days_no_weigh = v_today - max(weight_logs.date) in whole IST days. The 7-day message count stays an instant
  window (created_at is a timestamp).
cross_account_guard: >
  SECURITY DEFINER, SET search_path TO 'public' and EXECUTE for service_role only are restated (CREATE OR REPLACE
  resets the security mode and proconfig otherwise; supabase/migrations/CLAUDE.md); a self-check DO block aborts the
  migration when any of them, the output columns or the missing-user return changed, or a stored score is left.
provider_invalidations: none (server only).
telemetry_op_types: none new.
forbidden_patterns_checked: >
  count(id) on ai_coach_interactions (scripts/check_usage_counter_source.dart passes with no allowlist entry). No user
  id or score in the repo (public): the old scores are not exported; only a count (42 of 50) is recorded. No new Gemini
  call.
proposed_fix: >
  Migration 197 (reviewed as the draft test/sql/coach_signals_no_plateau_draft.sql): compute_coach_signals_for_user
  rewritten from its live body with the plateau block and its nine variables deleted, NULL for the plateau column on
  both returns, IST day windows, count(id); the grants restated; every stored plateau_risk_score set NULL; a
  self-check. The coach prompt's plateau line removed (`_shared/coach_memory.ts`); stale comments in plateau-alert and
  compute-coach-signals and docs/architecture/ai.md updated.
regression_test_planned: >
  supabase/functions/_shared/coach_memory_render_test.ts (behavioral: no plateau text at 0.9, the dropout line kept,
  the renderer source never reads the field); test/contracts/coach_signals_no_plateau_migration_test.dart (presence);
  the local SQL rehearsal test/sql/coach_signals_no_plateau_local.sh (cases against the old live body + mutants).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No app logic reads plateau_risk_score (CoachMemory model only, coach_memory.dart:60,93,131); git grep over lib/ and test/." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The app mirrors the whole coach_memory row into Hive (daily-snapshot/index.ts:820-828 -> sync_service.dart:1367-1368), so a device keeps a stale score until its next daily-snapshot push; the AI snapshot no longer sends the key at all (AiSnapshotBuilder.coachMemoryForContext removes plateau_risk_score, hermes HB F3; test/ai_coach/coach_memory_context_no_plateau_test.dart). No app logic reads it." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "compute_coach_signals_for_user replaced (migration 197); no table or column change; live_schema_columns.json unchanged." }
  - { tier: 4, name: postgres_data, status: fixed_in_this_batch, evidence: "coach_memory.plateau_risk_score set NULL (42 of 50 rows held a score, read-only count 2026-12-02); dropout and upgrade columns untouched (rehearsal C9)." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "Migration 197 applied 2026-12-02 13:10 IST (cloud version 20261202074024), copied byte for byte from the reviewed draft, which is deleted in the same commit as the ledger entry; stored statement md5 = file md5 (section Live apply and deploy record)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "13 deploys from main after the merge: the 12 bundles that include _shared/coach_memory.ts (deno info over every index.ts, 2026-12-02: ai-proxy, compute-coach-signals, daily-snapshot, expiry-reminder, i-see-you-callout, morning-alert, pr-detection, protein-gap-alert, re-engagement, streak-guardian, weekly-recap-ready, workout-window-closing) plus plateau-alert, which no longer includes it (hermes HD F2). Recorded in the section Live apply and deploy record, written at deploy time." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "compute-coach-signals nightly (02:30 IST) and proactive_plateau_alert (19:00 IST) unchanged; the first writes NULL, the second selects nobody. Live search 2026-12-02: no other function, view or materialized view reads plateau_risk." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "No policy touched; the function stays service_role only (self-check + rehearsal C10)." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "OneSignal: plateau-alert stops pushing (it has no client and no sender) until 4d-iii; no other push changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The coach prompt (ai-proxy -> renderCoachMemoryBlock) no longer names a plateau; the app's insight (plateau_scan.dart) is unchanged." }
impact_analysis: >
  Catastrophic tier by the SECURITY DEFINER function. Effects: no plateau push and no plateau prompt line until 4d-iii
  (quieter, never louder: D-1); the dropout score's day windows move from UTC to IST dates and days_no_weigh becomes
  whole days (at the 02:30 IST cron the change is under 0.002; re-engagement reads it with no threshold change); on
  apply day the reset bumps updated_at of the rows that held a score (the nightly compute already bumps every active
  user's row, so only users outside active_users_for_signals see an extra bump).
---

# Coach signals: the old plateau score goes (OI-538 Landing 4d-i)

## What was wrong
`compute_coach_signals_for_user` (live body = migration 028 without comments) called a user "on a plateau" when their
body weight moved less than 0.3 kg over 10 days and they ate more than 100 kcal over target on average. That is not
the app's plateau: the app's coach insight flags a compound lift whose estimated 1RM has stayed within 5 % over at
least 28 days and three sessions (`plateau_scan.dart`). Two server readers acted on the wrong score: `plateau-alert`
(PRO push at >= 0.7) and the coach prompt (`Risk: plateau_risk=...` at >= 0.5). The same function took its day
windows as UTC dates.

## The fix
- Migration 197 (draft `test/sql/coach_signals_no_plateau_draft.sql`): the plateau block and its nine variables are
  gone; the function returns `NULL::real` for `plateau_risk_score` on both returns (the shape is kept, so
  `compute-coach-signals` and the app's model are untouched); the windows are IST dates; `count(id)`; grants restated;
  `UPDATE coach_memory SET plateau_risk_score = NULL WHERE plateau_risk_score IS NOT NULL`; a self-check.
- `_shared/coach_memory.ts`: the plateau line removed from `renderCoachMemoryBlock`, and the score nulled at entry.
- `plateau-alert`: reduced to the cron auth gate and its telemetry row; it reads nothing and sends nothing until 4d-iii
  (`message.ts` deleted).
- The old live body is kept as `test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql` (the rehearsal's old
  function and the rollback).

## Stated divergences and residuals
- No plateau push until 4d-iii (D-1: quieter is acceptable). Until then the PRO "Plateau Check" switch in notification settings
  (`notification_settings_screen.dart`) controls a push that sends nothing, and COACH-19 in
  `docs/architecture/functionality-flow.md` says so (hermes HB F5); 4d-iii brings the push back under the same switch.
- Cleared scores are not restorable from the repo (derived values; the repo is public, so they are not exported).

## Mutations (rule 21)
| Test | Mutation | Result |
|---|---|---|
| `_shared/coach_memory_render_test.ts` | plateau line restored in `renderCoachMemoryBlock` (marker count 1) | 3 of 3 red |
| `_shared/coach_memory_render_test.ts` | the dropout line's `lines.push` replaced by `void` (count 1) | red |
| `test/sql/coach_signals_no_plateau_local.sh` | 21 SQL mutants (plateau back, early return 0, no reset, reset every row, a UTC window, both history edges, today shifted, weigh-in days +1, each dropout weight, the 14-day default, each upgrade edge, the two-gate value, the paid value, INVOKER, no search_path) | 21 killed |
| equivalent, stated | each restated REVOKE (live ACL has no such entry; CREATE OR REPLACE keeps the ACL); `count(id)` vs `count(*)` (id NOT NULL) | pinned by source in `test/contracts/coach_signals_no_plateau_migration_test.dart` |

## B-pass folds (2026-12-02)
Two seats: A (the SQL), B (the TypeScript and the docs). Every finding is folded here; none is left open.

- **A F1 (P2), the missing-user check could not fail on NULL.** `r.x <> 0` is NULL for a NULL score and for no row,
  so neither the case C7 nor the self-check could see a body returning NULL or nothing. Both now use
  `IS DISTINCT FROM` and `NOT FOUND`.
- **A F2 (P2), the IST day was proven only by the container's clock.** Outside 00:00-05:30 IST the UTC date equals the
  IST date, so a UTC `v_today` passed every case. `test/sql/coach_signals_no_plateau_clock_cases.sql` runs on a CLOCKED
  copy of the migration (every `now()` read through a replica `public.test_now()`) at 02:00 IST (the gap) and 12:00 IST,
  with seeds at today-8 / today-7 (workouts and sleep), today-1 / today / today+3 (weigh-ins).
- **A F3 (P2), predicates no case exercised.** Matrix rows M9-M15: 0 < w_now < w_avg (the divisor), an active sub that
  ended 2 h ago, an inactive sub ending later, 10 days of silence (the cap), 70 messages in 7 days plus one 7 days 1 min
  old, 7.5 and 5 trial days left; the sleep window edges are in the clock cases.
- **A F4 (P3)**: the 7-day window pin matched the workout AND the sleep line; each is now pinned with its table, and the
  count of the substring is pinned at 2. **A F5 (P3)**: `statement_timeout` is pinned. **A F6 (P3)**: the self-check
  compares `proconfig` to exactly `{search_path=public}` and `proacl::text` to the live ACL read 2026-12-02
  (`{postgres=X/postgres,service_role=X/postgres}`), so an extra setting or grantee aborts the apply.
- **A F7 (P3, pre-existing, fixed here)**: a weigh-in dated after IST today gave a negative day count, which can push
  the dropout score below 0 and fail `coach_memory`'s CHECK (0..1) on the upsert. First folded as "a future weigh-in
  counts as today"; hermes HA F6 showed that one bad future row then hides a real gap, so the rule is now: a weigh-in
  dated after IST today is left out (`max(date) filter (where date <= v_today)`; none left = NULL, the 14-day
  default).
- **B F1 (P2), the render test let a re-added line through.** A sweep of every score 0..1 (step 0.01) must give the same
  block as no score (F1a); the source pin looks for `plateau_risk`, not the whole name, so a split key is still a read
  (F1b), and comments are stripped first, so a comment naming the field is not a read (F1c).
- **B F2 (P2)**: plateau-alert's `PLATEAU_THRESHOLD = 0.7` and its `.gte` read are pinned until 4d-iii replaces them.
- **B F3 (P3)**: the `notification_prefs` registry note's six import lines were re-derived (:52, :44, :28, :39, :43,
  :53).

| Test | Mutation (marker count 1 each) | Result |
|---|---|---|
| `test/sql/coach_signals_no_plateau_local.sh` | 36 mutants (first written here as 37; the run log has 36, hermes HD F4): the 21 above plus a UTC `v_today` (W6), sleep window -8 / -6 (W7, W7b), the weigh-in clamp removed (W8), the divisor 5.0 (W9), the paid predicate without `status` (S1) or with a day of grace (S2), the silence cap 2.0 (S3), an 8-day message window (S4), the trial gate < 7 (S5) and a 31-day trial (S6), the missing user returning NULLs (P5) or no row (P6), an extra proconfig entry (G3), an extra grantee (G4) | 36 killed (W6, W7, W7b, W8 by the clock cases at 02:00 IST) |
| `test/contracts/coach_signals_no_plateau_migration_test.dart` | the draft's sleep window to -8; `statement_timeout` deleted | red each |
| `plateau-alert/index_test.ts` | `PLATEAU_THRESHOLD = 0.5` | red |
| `_shared/coach_memory_render_test.ts` | a plateau line re-added behind a 0.95 threshold through a split key `"plateau_risk" + "_score"` | 2 of 4 red (the sweep and the source pin; the 0.9 test is green by design, which is why the sweep exists) |

## Hermes folds (2026-12-02)
Two seats at `42acfde0`: HA (the migration; lenses L9, L23, L27, L31, L35, and the SQL fold), HB (the readers and the
records; lenses L1, L21, L37, L41, and the TypeScript fold).

- **HB F1 (P2)**: plateau-alert's two substring pins held with an extra `.or(...)` after the read or a threshold
  shadowed inside the handler (both would push every PRO user). The whole query chain is pinned as one pattern, the
  threshold is assigned once, and no `.or(` / `.filter(` / `.match(` exists in the file.
- **HB F2 (P2)**: a plateau line gated behind another field (`motivation_style`) passed the sweep, which ran over a
  mostly-empty memory. The sweep (-1 to 2, step 0.01, plus NaN, Infinity and a string) runs over a FULLY populated
  memory and the block must equal the no-score block and never say plateau.
- **HB F3 (P2)**: the coach still saw a stale score as snapshot data (the app sends the Hive `coach_memory` row whole,
  and a device keeps the old value until its next daily-snapshot push). `AiSnapshotBuilder.coachMemoryForContext`
  removes `plateau_risk_score` from what the snapshot sends (the Hive row is untouched).
- **HB F4 (P3)**: tiers 5 and 6 read as done before the apply; reworded, and the 4c diagnose's back-reference points at
  the section this diagnose gets at apply time.
- **HB F5 (P3)**: the PRO "Plateau Check" switch now controls a push that sends nothing until 4d-iii; stated above and
  in COACH-19.
- **HB F6 (P3)**: the source pin's comment stripper could eat code (`//` inside a template literal); it now drops only
  whole-line comments and fails on any other "plateau" in the renderer.

| Test | Mutation | Result |
|---|---|---|
| `plateau-alert/index_test.ts` | HB's B: `.or("plateau_risk_score.is.null,plateau_risk_score.gte.0")` after the read | red |
| `plateau-alert/index_test.ts` | HB's C: `const PLATEAU_THRESHOLD = 0;` inside the handler | red |
| `_shared/coach_memory_render_test.ts` | HB's A: a plateau line behind `motivation_style` through `"plat" + "eau_risk_score"` | red |
| `test/ai_coach/coach_memory_context_no_plateau_test.dart` | `coachMemoryForContext` returns `mem.toJson()` unchanged | 1 of 3 red |

HA (the SQL) and its folds:
- **HA F1 (P2)**: the reset could also write another column (e.g. `pro_upgrade_probability = 0`) unseen: the replica
  seeded only two columns and C9 re-read one. Every column of the three seeded rows now holds a value and C9b checks
  them all (mutant R1).
- **HA F2 (P2)**: no row sat between 70 and 75 messages, so the `/ 7.0` divisor could move. M16: 71 messages in 7
  days (mutant M1).
- **HA F3 (P2)**: the missing-user checks read only the first row; a dropped `return;` adds a second. The self-check
  and C7 count the rows (mutant P7).
- **HA F4 (P2)**: the future weigh-in was tested at +3 days only. Clock cases K8 (tomorrow only) and K9 (two days ago
  plus +3: the real one counts).
- **HA F5 (P2)**: a nightly `compute-coach-signals` run (02:30 IST) that computed a user with the OLD body and upserted
  after the migration's commit would write a score back, and plateau-alert (19:00 IST) still reads the column. The
  apply is done outside 02:00-04:00 IST, and a counts-only check (`count(*) WHERE plateau_risk_score IS NOT NULL`)
  runs after the apply and again before 19:00 IST the same day; both are recorded in the apply section. After the
  apply every run of the new body writes NULL, so the window is one run at most.
- **HA F6 (P3)**: folded above (A F7).
- **HA F7 (P3)**: `SET LOCAL` versus a session `SET` is visible only to the contract test's text pin (CI); recorded as
  presence-only (D-4).

| Test | Mutation | Result |
|---|---|---|
| `test/sql/coach_signals_no_plateau_local.sh` | 40 mutants: the earlier set (W8 replaced) plus R1 (the reset writes `pro_upgrade_probability`), M1 (divisor 7.5), P7 (the early `return;` dropped), W10 (a future weigh-in counted), W11 (a future weigh-in read as today) | 40 killed |

## Hermes delta folds (2026-12-02)
One delta seat, HD, at `45783f27` over the HA / HB folds. The two P2s were closed by removing the mechanism, not by
another pin ("remove the mechanism when review rounds chase its symptoms").

- **HD F1 (P2)**: the renderer's guard was a set of pins on how the field could be read; a reader of the field through
  a helper or a spread passed them. `renderCoachMemoryBlock` now replaces `plateau_risk_score` with `null` on entry
  (`const mem = { ...stored, plateau_risk_score: null }`), so no later line can see a score whatever it does. The test
  pins that the body starts with the guard and that line, that `plateau` appears once and the parameter `stored` four
  times, and runs the sweep over a full memory and a dropout x motivation-style grid.
- **HD F2 (P2)**: plateau-alert still read `coach_memory`; a score written back by a racing nightly run (HA F5) or any
  other writer would have pushed. The function is now the cron auth gate, `logCronStart`, a log line, `logCronEnd`
  (`success`, or `failed` with the generic 500 in its catch) and `sent: 0`: no database client, no query, no push
  sender, no network call, and only the `cron_auth` / `cron_telemetry` imports (structural pins in `index_test.ts`).
  `message.ts` is deleted; the `notification_prefs` server-guard test no longer lists plateau-alert as a reader of the
  switch (4d-iii adds it back). The B F2 / HB F1 query-chain pins are gone with the query.
- **HD F3 (P3)**: is there another path by which the stored score reaches the model? Verified clean: the app's
  `AiSnapshotBuilder._getCoachMemoryForContext` is the only sender of the coach memory, and it goes through
  `coachMemoryForContext` (HB F3); no server prompt builder reads `coach_memory` except `renderCoachMemoryBlock`.
- **HD F4 (P3)**: the B-pass table said 37 SQL mutants; the run log has 36. Corrected above.
- **HD F5 (P2, pre-existing, fixed here)**: a message dated in the future (a skewed clock) makes the silence term
  negative, and the dropout score fell below 0, which fails `coach_memory`'s CHECK (0..1) on the nightly upsert. The
  score is floored: `greatest(0, coalesce(v_dropout, 0))`. Clock case K10 (one message 30 days ahead, want 0.0) and
  mutant F1_no_floor (K10 read -1.08571 without the floor).

| Test | Mutation | Result |
|---|---|---|
| `_shared/coach_memory_render_test.ts` | HD m1: a plateau line read from the stored memory through a helper; m2: the nulling line removed | red each |
| `plateau-alert/index_test.ts` | HD m3: the push sender import and a `createClient` read restored | red |
| `plateau-alert/index_test.ts` | the catch's `logCronEnd(logId, "failed"` changed to `"success"` (count 0 after) | red (1 of 2) |
| `test/contracts/coach_signals_no_plateau_migration_test.dart` | the floor line back to `coalesce(v_dropout, 0)::real` (count 0 after) | red (1 test) |
| `test/sql/coach_signals_no_plateau_local.sh` | 41 mutants: the 40 above plus F1_no_floor | 41 killed |

The HB F3 helper moved `return mem.toJson();` out of `_getCoachMemoryForContext`, so the pin in
`test/contracts/coach_extraction_locked_fields_writer_to_reader_test.dart` (the whole memory reaches the AI, never a
hand-picked list) went red in the pre-push contract sweep. It is repointed, not loosened: the method must call
`coachMemoryForContext(CoachMemory.readFromBox(`, and the helper must return `mem.toJson()..remove('plateau_risk_score')`
with exactly one `.remove(`. Mutation: a second `..remove('locked_field_conflicts')` reddens it (1 test).

## Live apply and deploy record

**Migration 197 (2026-12-02).**
- Before: the live `md5(prosrc)` equalled the reviewed fixture's (`6a0700d4…`); prosecdef true, proconfig
  `{search_path=public}`, ACL `{postgres=X/postgres,service_role=X/postgres}`; 42 of 50 `coach_memory` rows held a
  plateau score; 0 dropout scores outside 0..1 (counts only).
- `supabase/migrations/197_coach_signals_no_plateau.sql` = the draft byte for byte (`cmp`), rehearsed once more in the
  local docker image (cases and clock cases green, 41 mutants killed); the draft is deleted in the same commit.
- Applied 13:10:24 IST (cloud version 20261202074024), outside 02:00-04:00 IST (hermes HA F5), via MCP
  `apply_migration` as one transaction; the in-transaction self-check passed.
- After (counts only): the stored statement md5 equals the file's (`d124f71a3117fecbe67a5cd839966e78`); prosecdef,
  proconfig and ACL unchanged; the body has the IST day and the 0 floor; anon and authenticated cannot execute;
  0 of 50 rows hold a plateau score; 0 dropout scores outside 0..1.
- The second counts-only check (before 19:00 IST, hermes HA F5) and the Edge Function deploys are recorded below as
  they happen.

**Merge.** PR #390 merged 2026-12-02 (main `63d0234d`) after CI was green on `fbaad882` with the sweeps run. The
plan-review gate passed at the catastrophic tier, forced by migration 197's SECURITY DEFINER content. The local full
suite on the staged apply tree passed (18,668 tests, 0 failures, 151 min).

**Edge Function deploys (2026-12-02, about 16:20 IST).** The source was the `l4d1-coach-signals` tree, whose
`supabase/functions` equalled `origin/main` `63d0234d` (`git diff` empty). Every deploy used the live `verify_jwt`,
answered HTTP 201, and the smoke call reached the function. All values are `verify_jwt=false` unless marked:

| Function | Version |
|---|---|
| `plateau-alert` | v22 |
| `compute-coach-signals` | v23 |
| `ai-proxy` | v125 |
| `daily-snapshot` (`verify_jwt=true`) | v39 |
| `expiry-reminder` | v32 |
| `i-see-you-callout` | v21 |
| `morning-alert` | v44 |
| `pr-detection` | v26 |
| `protein-gap-alert` | v26 |
| `re-engagement` | v25 |
| `streak-guardian` | v38 |
| `weekly-recap-ready` | v33 |
| `workout-window-closing` | v28 |

`daily-snapshot` was boot-verified with an anon-key Bearer: the module answered `{"error":"Invalid or expired token"}`
(its own 401, not the gateway's), so it boots. The previous payloads are in `backups/edge_function_payloads/`.

**Second counts-only check, 16:22 IST (before the 19:00 IST plateau-alert tick):** 0 of 50 `coach_memory` rows hold a
plateau score.
