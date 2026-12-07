# OI-638 unit 2: the two server "almost at your goal weight" pushes ask the app's rule

Status: built (two review rounds, both converged; diagnose `a91d4f`). Deploys wait for the founder's go. Execution: inline, worktree `oi638-server-lines` (base `main`
`4c1e87b92`, which holds unit 1, PR 464). Tier: L (two Edge Functions; a deploy each on the
founder's own go). Closes OI-638.

## 1. Symptom, writers, readers

Unit 1 (`docs/plans/oi638-target-reached-one-rule.md`, diagnose `7c2e9b`) made the app's
`targetReached` (`lib/features/onboarding/target_weight_check.dart`) the one rule of "target
weight reached": within 0.5 kg short of the target or anywhere past it in the goal's direction
(`lose_fat`, `build_muscle`); any other goal key within 0.5 kg on either side; inclusive, in
integer tenths (`weightGapTenths`: `((target - current) * 10).round()`, Dart's round, half
away from zero).

Two server pushes still tell a user who HAS reached the target that they are close to it:

| Push | Code | Condition today |
|---|---|---|
| morning alert, free text: "..., you're within 2kg of your goal weight! So close. ..." | `supabase/functions/morning-alert/message.ts:105-106` (`generateFreeAlert`) | `weight && targetWeight && Math.abs(weight - targetWeight) < 2` |
| streak reminder: title "Almost at your goal weight!", "You're within 2kg of your target. ..." | `supabase/functions/streak-guardian/message.ts:48-50` (`pickStreakMessage`) | the same expression |

Readers of the inputs: `generateFreeAlert(name, snapshotJson, facts, yesterdayIST)` takes
`snap.current_weight_kg` / `snap.target_weight_kg` from yesterday's `user_daily_snapshots`
row (`morning-alert/index.ts:263-271, 294`); `streak-guardian/index.ts:404-436` takes the same
two fields from the user's newest snapshot row and passes them to `selectStreakMessage`
(`message.ts:62`, which calls `pickStreakMessage`). Writer of the snapshot: the app's
`ai_snapshot_builder.dart` (top-level aliases `current_weight_kg`, `target_weight_kg` at
`:213-214`; the goal only inside `profile.primary_goal`, `:150`). Live check 2026-12-07
(read-only): of 68 snapshot rows of the last 14 days, the 29 with a target above 0 all carry a
text `profile.primary_goal` (`build_muscle`, `general_fitness`, `lose_fat`, `strength`); 6 rows
are within 2 kg of their target.

Bug history: the same family as unit 1 (`7c2e9b`), OI-191 (`b5d2e8`) and OI-518 (`8b48f1`):
a reader with its own copy of a weight / target rule. The 2 kg number itself is an invented
milestone with no app rule and stays on OI-607 (rows 193-194 of
`docs/architecture/coach-one-rule.md`); this unit does not change or defend it.

## 2. The change

### 2.1 The port (`supabase/functions/_shared/target_reached.ts`, new, pure)

```ts
export const TARGET_REACHED_WINDOW_KG = 0.5;
/** Dart's `double.round()`: half away from zero (JS `Math.round` sends -2.5 to -2). */
export function roundHalfAwayFromZero(x: number): number
export function weightGapTenths(current: number, target: number): number   // (target - current) * 10, rounded as above
export function targetReached(goal: unknown, latest: unknown, target: unknown): boolean
```

`targetReached`: false unless `latest` and `target` are finite numbers and `target > 0`; a
`goal` that is not a string is the no-direction arm; then exactly the app's three arms. Typed
`unknown` because the callers hand it raw snapshot JSON.

### 2.2 The fixture (rule 25)

`supabase/functions/_shared/testdata/target_reached_fixture.json`, hand-written:
`cases: [{goal, latest, target, reached}]` (both sides of 5 and 6 tenths for `lose_fat`,
`build_muscle`, `general_fitness`, `strength`, `''`, `lose_weight`; far past; target 0 with a
latest of 0.3; a negative target; the float pair 78.3 / 77.8) and
`gaps: [{current, target, tenths}]` including halves that are exact in binary and negative
(78.25 against 78: Dart -3, a naive `Math.round` port -2; 78.75 against 78: -8 against -7).

- Deno: `supabase/functions/_shared/target_reached_test.ts` imports the port, reads the
  fixture, asserts every case and gap, plus the non-JSON inputs (NaN, Infinity, a string
  weight, a null goal).
- Dart: `test/contracts/server_target_reached_parity_test.dart` calls the app's
  `targetReached` and `weightGapTenths` on the same fixture.

### 2.3 The two call sites

- `morning-alert/message.ts`: the near-goal line also requires
  `!targetReached(goal, weight, targetWeight)`, with
  `goal = (snap.profile as { primary_goal?: unknown } | undefined)?.primary_goal`. When the
  target counts as reached the line is skipped and the function falls through to its next
  branch, exactly as for a user 5 kg away. No new sentence is written (no "you reached it"
  push: that would be a new message type and a product decision).
- `streak-guardian/message.ts`: `StreakInput` gains `goal?: unknown`; the near-goal branch
  gets the same extra condition; `index.ts` passes
  `goal: (snap?.profile as { primary_goal?: unknown } | undefined)?.primary_goal`.
- A snapshot with no `profile.primary_goal` (older builds) uses the no-direction arm: the line
  is skipped only within 0.5 kg on either side. Stated, accepted.

No kill switch: the change removes a wrong sentence for a subset of users and adds no send, no
query and no new text; rollback is a redeploy of the previous build.

### 2.4 Tests of the call sites (Deno)

`morning-alert/index_test.ts` and `streak-guardian/index_test.ts`, for each function:
- today's fixture (70 against 71, no goal) keeps the line (1 kg away on the no-direction arm);
- a Cut 1 kg PAST its target (77 / 78, `lose_fat`): no line; a Cut 1 kg short (79 / 78): line;
- a Build 1 kg past (76 / 75): no line; 1 kg short (74 / 75): line;
- exactly 0.5 kg short: no line; 0.6 kg short: line;
- no goal, 0.4 kg away either side: no line;
- the goal read from `profile.primary_goal`, not from a top-level key (a snapshot with the
  goal only at top level behaves as no goal);
- streak-guardian's existing "11 families" tables still pass unchanged (their near-goal input
  has no goal and is 1 kg away).
- `streak-guardian/index.ts` passing the goal: the existing handler-level test harness if one
  drives `selectStreakMessage` through the handler; otherwise a source pin (comments stripped,
  needle presence asserted) that the call passes `goal:` read from `profile`.

Mutation proof (rule 21), each applied once and confirmed: port window 0.5 to 0.2; half
rounding replaced by `Math.round`; Cut and Build arms swapped; `target > 0` to `>= 0`; each
call site's `!targetReached(...)` removed; each call site passing a hard-coded goal; the
morning alert reading the goal from the top level; `index.ts` of streak-guardian not passing
the goal.

## 3. Docs in the same commit

- `docs/architecture/coach-one-rule.md`: two new rows, `fn:morning-alert` and
  `fn:streak-guardian`, "target weight reached (the near-goal line is not sent)", App rule
  `lib/features/onboarding/target_weight_check.dart` `targetReached`, Port
  `supabase/functions/_shared/target_reached.ts` `targetReached`, the fixture, `pinned`. Rows
  193-194 (the 2 kg number) keep OI-607. `test/contracts/coach_one_rule_registry_test.dart`
  run.
- Diagnose doc (full template), `closes-diagnose:` and `closes-oi: OI-638`; the OI entry moves
  to `docs/audit/closed_issues.md` by append.
- `supabase/functions/CLAUDE.md`, `docs/operations/CRON_REGISTRY.md` rows of both functions,
  `docs/naming_conventions.md` (the port), `docs/sot_registry.yaml` (the
  `goal_target_weight_agreement` description names the port; recomputed line cites of
  `morning-alert/message.ts`, `streak-guardian/message.ts`, `streak-guardian/index.ts`).
- The weight photo board and the unit 1 plan get the pointer.

## 4. Gates, review, deploy

`deno check --node-modules-dir=none` on both `index.ts` and the whole `supabase/functions/`
tree including tests; `deno test` of `_shared/target_reached_test.ts`, `morning-alert/`,
`streak-guardian/`; the Dart parity test and the registry test; whole-project
`flutter analyze --no-fatal-infos`; the pre-commit loop; PR; `land_pr --ci-only`; B-pass;
record; land.

After the merge, ASK-POINT: the founder's go for each of the two deploys (deploy protocol:
rollback source found by the file-for-file comparison first, payload saved, deploy from a
clean clone, `verify_jwt` as live, the files proven equal to `main`). Proof after: for
morning-alert one `{"mode":"deliver","dry_run":true}`; streak-guardian is checked only by its
unauthenticated smoke and its next scheduled `cron_call_log` row unless it has a dry-run mode
(read at build; never invoked with the cron secret otherwise).

## 5. Round 1 folds (binding; wins over sections 1 to 4 where they differ)

Round 1 (context-blind): converged, no P0 / P1; 4 P2, 3 P3. Confirmed against the code: every
section 1 citation and call chain; no other caller or copy in `supabase/functions/` (a sweep
for goal / target / "within 2" / "almost at"; `applyTone` only prefixes); the stored snapshot
keeps `profile` (`daily-snapshot/index.ts` merges `{...existing, ...incoming}`, no allowlist,
no cap); a 0 weight or target fails `weight && targetWeight` before the port is asked.

**5.1 Tier and flag, stated (P2-1).** Both functions are `platform` tier
(`docs/blast_radius.yaml:107, 111`), which names a feature flag. None here, by decision: the
change is template text only, adds no send, query or write, and removes one sentence for a
subset of users. So: the full two review rounds and `bpass: accepted` in the plan-review
record; rollback = the previous live build of each function, whose payload is rebuilt and
saved BEFORE each deploy (the file-for-file comparison finds the commit the live build
equals), deployed with the live `verify_jwt`.

**5.2 What pins the rounding (P2-2).** (78 - 78.25) * 10 is exactly -2.5 and (78 - 78.75) * 10
exactly -7.5: Dart gives -3 and -8, `Math.round` -2 and -7. Neither changes `reached`, so no
`case` can tell the two roundings apart; the `gaps` list asserted through `weightGapTenths`
on BOTH sides is the protection, and the `Math.round` mutant must redden there. A pair whose
gap lands exactly on 5.5 tenths is searched for by running code at build (two-decimal
weights); if one exists it becomes a `case`, if none does the diagnose doc says the boundary
is reachable only through that float coincidence.

**5.3 Handler-level tests, no source pin (P2-3; replaces the last bullet of 2.4 and the last
sentence of section 4).** `streak-guardian/index_test.ts` has an end-to-end
`handler(req, fakeDeps)` harness with a `user_daily_snapshots` table and a recorded `sent[]`:
seed `snapshot_json: {current_weight_kg, target_weight_kg, profile: {primary_goal}}`, run the
handler, assert the title and message of the push (a Cut past its target: not the near-goal
title; a Cut 1 kg short: the near-goal title). `morning-alert/handler_test.ts` seeds
`snapshot_json` too: one generate-mode case that a Cut past its target gets no near-goal
line through the handler. Streak-guardian HAS a dry-run mode (`index.ts:14, 144, 438`), which
returns counts and never the text: after its deploy one dry run proves boot and counts; the
line itself is proven by the tests and the live files equal to `main`.

**5.4 The registry and the board (P2-4).** The two new `pinned` rows satisfy the registry
test as planned (it reads every top-level non-test `.ts` of the function directory, so the
import in `message.ts` counts). The Dart parity test carries the exact import line
`import 'package:icanbefitter/features/onboarding/target_weight_check.dart';`, names the
fixture file and uses `targetReached` on a code line; the Deno test imports `targetReached`
from the port path and names the fixture. Rows 193-194 ("within 2 kg of the goal weight")
stay on OI-607 with `-` cells: the 2 kg number is OI-607's invented milestone, not a
"reached" statement. Written into the diagnose doc and the OI closure: after this unit a user
0.6 to 1.99 kg short still gets "within 2kg of your goal weight", which is true and is a
different statement from "reached"; OI-638 closes because every surface that says or decides
REACHED asks the one rule and no surface tells a reached user they are still short. The
OI-638 `Surfaces` line gains `streak-guardian/message.ts` when the entry is appended to
`docs/audit/closed_issues.md`.

**5.5 Small (P3).** `StreakInput.goal` is optional, so the "11 families" literals compile
unchanged. `docs/sot_registry.yaml` line cites of `morning-alert/message.ts` (for example
`22-43`), `streak-guardian/index.ts` (`373-376`, `430`) and `streak-guardian/message.ts` are
recomputed from the `git diff -U0 origin/main` hunks. `test/contracts/streak_guardian_eligibility_test.dart`
(greps the near-goal title, checks brace balance) is in the run list.

## 6. Round 2 folds (binding; wins over sections 1 to 5 where they differ)

Round 2 (context-blind, on the post-round-1 plan): converged, no P0 / P1; 3 P2, 4 P3.
Confirmed: what a skipped user gets instead (morning alert: the on-target line or the default
greeting; streak reminder: the standard "Don't break your streak!" family, same partial-day
line); nothing keys on which branch fired (`msgType`, dedup type); no slim snapshot variant
(the weight aliases and `profile` are one map literal; `trimKeepKeys` keeps both); both
handler harnesses can seed a snapshot and show the text; live `verify_jwt` is false for both.

**6.1 The input is the profile weight (P2-1).** The port is asked about the snapshot's
`current_weight_kg` (the profile's current weight), as the 2 kg line always was; the app asks
its rule about the latest weigh-in. An in-app weigh-in writes both; a weigh-in that reaches
the device another way need not update the profile weight. Accepted and stated in the
diagnose doc, the OI closure and the two registry rows: the RULE is shared and pinned, the
input is the snapshot's profile weight. The snapshot is yesterday's row for the morning alert
(a goal changed today is seen tomorrow); no `user_profile` query is added.

**6.2 Deploy proof (P2-2; replaces section 4's and 5.3's dry-run sentences).** morning-alert:
`{"mode":"generate","dry_run":true}` (the mode that calls `generateFreeAlert`; a dry run
returns before the store), reading the error count. streak-guardian: one dry run, which runs
`selectStreakMessage` and the goal read before it skips the send; it shows counts, not text.

**6.3 Goal matching is exact (P2-3).** The app never normalises the goal before asking its
rule; the port does not lowercase or trim. The fixture's `cases` carry `Lose_Fat`,
`LOSE_FAT`, `" lose_fat"`, `strength`, `recompose`, `''` (all the no-direction arm). `null`
and non-text goals cannot pass the app's `String` parameter: Deno-only tests. Recorded
difference: `goalReachedProvider` shows no card for a non-text goal, the server takes the
no-direction arm; the app's snapshot writer emits `primary_goal ?? ''`, so the app cannot
produce one.

**6.4 Small (P3).** The Dart parity test reads numbers as `(x as num).toDouble()`; both test
headers say the fixture is hand-written (no capture script, as `on_target_fixture.json`). The
morning-alert handler case adds `current_weight_kg`, `target_weight_kg` and
`profile.primary_goal` to the harness's yesterday row. One `FAMILIES`-style row in
streak-guardian's tests shows a reached user in the standard family.
