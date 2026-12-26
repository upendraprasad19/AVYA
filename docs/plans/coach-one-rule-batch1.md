# Coach one-rule, Batch 1: OI-597, OI-598, OI-594, OI-616

Status: v3 (post plan review #2; converged). 2026-12-16.
Branch: `coach-one-rule-b1` (worktree `.claude/worktrees/coach-one-rule-b1`).
Tier: L (touches Edge Functions; root CLAUDE.md §4.12.6). Plan review ×2, B-pass, CI green, founder go per deploy.
Execution mode (§4.12.7): **inline**, one coordinator, one worktree, one PR, four units.
OI-608 was split out by the founder into its own catastrophic-tier batch; NOT in this plan.

Rule applied: root CLAUDE.md §4.4 rule 25. Each server copy reuses ONE rule through a `_shared/` port, pinned by
ONE fixture under `supabase/functions/_shared/testdata/` that a Deno test of the port AND a Dart test of the
app's own code both read; the `docs/architecture/coach-one-rule.md` rows move from `OI-<n>` to `pinned` and
must satisfy `test/contracts/coach_one_rule_registry_test.dart` (T3: a Dart test imports the App file and
names the fixture, a Deno test names the fixture and imports the Port symbol from the Port path; T3b: a
non-test `.ts` file in the surface's own directory imports the Port symbol, or its `kPortAliases` alias; T3c:
the App symbol is used by production code; T7: an `OI-n` row cites an OPEN entry, so rows and the board
closure land in the SAME commit).

Entries re-checked on `main` @ `6723f0f3d`, 2026-12-16; every cited line holds.

## Founder decisions (2026-12-16, in chat)

- **D1 (OI-597):** the expiry push uses the app banner's own words, `PRO expires in 0 days` / `in 1 day` /
  `in N days` (`lib/shared/widgets/subscription_expiry_banner.dart:34`), counted by the app's rule.
- **D2 (OI-598):** the rule changes on BOTH sides. The 8 pm streak reminder and the in-app "streak at risk"
  card both start at a **live streak of 7 days or more** (was: server 2+ finished streak WEEKS, app 3+).
  Reason: both old rules left out new users, when the habit is most fragile.
- **D3 (OI-598):** no new copy beyond what the 7-day audience makes necessary (below). Freeze wording in the
  reminder and the 7/14/30/50/100 milestone texts stay as they are; reviewed in Batch 4 with OI-607.
- **D4 (OI-594):** 8 weeks on both sides. Measured afterwards: a phase writes only 28 days of schedule rows
  (`workout_schedule_read_service.dart:252`, `:445`; later phases are generated when reached), so no user can
  reach a week more than 8 weeks ahead through Train. CORRECTED by review #2: the coach's `scheduleTemplate`
  tool (`tool_dispatcher.dart:1829` -> `schedule_template_planner.dart`, refuses only past dates) and
  `TemplateService.assignTemplateToDate` can write a day at any future date, so the refusal IS reachable
  through a coach-scheduled day. Today such a swap goes through and the server does not count it (a free
  swap). After the fix the app refuses it with one line ("is more than 8 weeks ahead"); no new screen.

---

## U1 — OI-597: expiry push days left and wording

**Writer / reader.** App rule `lib/core/services/subscription_service.dart:1176-1181` `daysUntilExpiry()`
(`expiry.difference(DateTime.now()).inDays`, `< 0` -> 0; null expiry -> -1); readers
`home_provider.dart:529` -> `subscription_expiry_banner.dart:34`
(`'PRO expires in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}'`). Server copy
`supabase/functions/expiry-reminder/index.ts:127-129` (`Math.ceil`) and its own text `:171-176`
(`today` / `tomorrow` / `in N days`).

**Change.**
1. App: pure `int daysUntilExpiryAt(DateTime expiry, DateTime now)` in new
   `lib/core/utils/days_until_expiry.dart` (`expiry.difference(now).inDays`, clamp `< 0` to 0);
   `daysUntilExpiry()` keeps its null branch and calls it. Also pure `String expiryDaysText(int days)`
   returning `in $days ${days == 1 ? 'day' : 'days'}`, used by the banner line (byte-identical banner text).
2. Server: new `_shared/days_until_expiry.ts`: `daysUntilExpiryAt(endMs, nowMs)` =
   `Math.max(0, Math.trunc((endMs - nowMs) / 86_400_000))` (Dart `Duration.inDays` truncates toward zero;
   `Math.max` avoids `-0`), and `expiryDaysText(days)`. `expiry-reminder/index.ts` uses both; the push body
   says `PRO expires ${expiryDaysText(daysLeft)}` in place of `today` / `tomorrow` / `in N days` (read the
   full push body at `:170-185` and keep every other word).
3. Fixture `_shared/testdata/days_until_expiry_fixture.json`: `{end_iso, now_iso, days, text}`, zoned ISO
   strings only (`Z` or `+05:30`): 0 h, +1 ms, 23:59:59.999, 24 h, 36 h, 47:59, 48 h, 60 h, 72 h, -1 h,
   -49 h, and a pair across IST midnight. Dart parses with `DateTime.parse`.

**Tests.** `_shared/days_until_expiry_test.ts` (fixture, and `Object.is(x, 0)` for the -1 h case);
`test/contracts/days_until_expiry_parity_test.dart` (fixture over `daysUntilExpiryAt` + `expiryDaysText`);
a Dart source pin that `expiry-reminder/index.ts` imports both and holds no `Math.ceil(` (no Deno test exists
for that handler). Existing: `expiry_reminder_latest_end_test.dart`, `test/subscription_service_test.dart`
group `daysUntilExpiry logic`, banner tests (`subscription_expiry_banner_behavioral_test.dart`).
Before editing, `grep -rn "tomorrow\|Math.ceil" test/ supabase/functions/expiry-reminder` for pins.
**Mutation.** Port to `Math.ceil`: Deno red. Dart helper rounded up: Dart red.
**Registry row 137** (`fn:expiry-reminder`): Port `_shared/days_until_expiry.ts` `daysUntilExpiryAt`,
App `lib/core/utils/days_until_expiry.dart` `daysUntilExpiryAt`, `pinned`.
**Deploy.** `expiry-reminder` (founder go, after merge).

## U2 — OI-598: streak reminder and in-app card, 7-day streak on both sides (D2)

**Writer / reader.**
- App card: `lib/features/ai_coach/services/pattern_detector.dart:121-150` `_streakRisk`: needs
  `progress['current_streak_weeks'] > 2`, a planned unfinished workout today, after 19:00; text
  `"Your $streakWeeks-week streak is at risk!"`. The app's streak days number is the live walk
  `WorkoutRepository.currentStreak()` (`workout_repository.dart:309`, read-only, synchronous; what Home shows,
  `home_provider.dart:285`; the coach snapshot's `current_streak_days`, `ai_snapshot_builder.dart:129`,
  `:211`). `calculateCurrentStreak` was deleted (OI-44) and `check_cqrs_query_naming.dart` keeps it gone.
- Server reminder: `supabase/functions/streak-guardian/index.ts:177-179` selects
  `.gte("current_streak_weeks", 2).gte("current_streak_days", 1)`, then the freshness guard
  `_shared/streak_fresh.ts` `streakIsCurrent` (sends only when the stored days equal the app's walk today).
  Wording `streak-guardian/message.ts`: milestones by `streakDays` (7/14/30/50/100, %10) and
  `standardVariants(weeks, days)` (`:18-24`), two of which print the WEEKS number.

**Change.**
1. One rule, `kStreakRiskMinDays = 7`, `bool streakRiskEligible(int streakDays)` (`>= 7`) in new
   `lib/features/ai_coach/services/streak_risk_rule.dart`. `_streakRisk` runs its cheap gates
   first (hour >= 19, today's row is an unfinished `workout`), then reads the live walk `_workouts.currentStreak()`
   (`_workouts` is `WorkoutRepository.instance`, `pattern_detector.dart:60`) instead of `current_streak_weeks`,
   asks `streakRiskEligible`, drops the `progress == null` return (progress is no longer read), and says `"Your $streakDays-day streak is at risk!"`
   / `"User's $streakDays-day streak at risk. ..."` (the weeks number is wrong for a 7-day user).
2. Server: new `_shared/streak_risk.ts` exporting `STREAK_RISK_MIN_DAYS = 7` and `streakRiskEligible(d)`.
   `streak-guardian/index.ts` drops the weeks filter and selects `.gte("current_streak_days",
   STREAK_RISK_MIN_DAYS)` (replacing `.gte(..., 1)`), and calls `streakRiskEligible` on each candidate
   before the freshness guard (so the Port symbol is imported by the surface: T3b). Comments at `:4`, `:150`,
   `:155`, `:167-176` and the log text `:188` are updated to say 7 days.
3. Copy made necessary by the new audience (D3 allows only this): the two `standardVariants` lines that print
   `${weeks}` (`message.ts:20`, `:22`) would read "Your 0-week streak" / "0 weeks and counting" for a 7-day
   user whose calendar weeks did not count; they print the DAYS number instead
   (`Your ${days}-day streak is waiting...`, `${days} days and counting!`). Nothing else in `message.ts`
   changes. `streakWeeks` has no other reader, so it is removed: `StreakInput`, `index.ts:351`, `:434`, the
   `.select(...)` column list and every `streakWeeks:` field in `index_test.ts` fixtures.
5. The Deno fake PostgREST in `streak-guardian/index_test.ts:161-162` compares `gte` / `lte` as STRINGS
   (`"12" >= "7"` is false): in the same commit it compares numerically when both sides are numbers, else as
   today; run the whole file and check the candidate counts are unchanged.
4. Fixture `_shared/testdata/streak_risk_fixture.json`: `{min_days: 7, cases: [{days, eligible}]}` for
   0, 1, 6, 7, 8, 14, 365.

**Tests.** Deno `_shared/streak_risk_test.ts`: fixture over `streakRiskEligible`,
`STREAK_RISK_MIN_DAYS === fixture.min_days`. Dart `test/contracts/streak_risk_parity_test.dart`: fixture over
`streakRiskEligible` and `kStreakRiskMinDays`. Behavioural Dart test of `_streakRisk`: a 7-day walk with 0
counted weeks at 19:30 on a planned unfinished day yields the insight with "7-day"; 6 days yields none
(no seam: the test seeds Hive `schedule_<date>` rows and the clock as other detector tests do; add a
mutation-checked assertion that a stored `current_streak_weeks` of 0 does not suppress it).
**Repoint, never loosen:** `test/contracts/streak_guardian_eligibility_test.dart:69-71` (the select list) and
`:78-93` (pins `.gte("current_streak_days", 1)` and `.gte("current_streak_weeks", 2)`; the second test's purpose, "the
weeks gate survives", is replaced by "the days gate uses STREAK_RISK_MIN_DAYS", with a reason naming D2);
`streak-guardian/index_test.ts` and any test pinning the two variant texts. Run
`grep -rn 'current_streak_weeks", 2\|week streak is waiting\|weeks and counting\|streakWeeks <= 2' test/ supabase/ docs/ .claude/`
first and list every hit in the diagnose doc.
**Mutation.** `STREAK_RISK_MIN_DAYS` 7 -> 6: Deno red. Dart `>= 7` -> `> 7`: Dart fixture red. Revert the
detector to the weeks read: the behavioural test red.
**Registry row 94** (`fn:streak-guardian` "who gets the streak push"): Port `_shared/streak_risk.ts`
`streakRiskEligible`, App `streak_risk_rule.dart` `streakRiskEligible`, `pinned`; the row's States text
becomes "who gets the streak push (a 7-day streak, as the app's card)".
Also update the comment at `snapshot_contract_consolidated_test.dart:272-279` (streak-guardian no longer
reads `current_streak_weeks`; morning-alert still does, so the pin stays). Diagnose doc states: the cron now
reaches every user with 7+ stored days (more schedule reads; testing accounts only pre-launch), and a day-7
user at 8 pm gets the existing "1 week strong!" text (D3, Batch 4).
**Docs.** `docs/architecture/business-rules.md` (or wherever the streak reminder is described: grep) and the
`supabase/functions/CLAUDE.md` streak-guardian lines say 7 days.
**Deploy.** `streak-guardian` (founder go, after merge). The app half rides the next APK / web build.

## U3 — OI-594: day swap horizon, silent safety check (D4)

**Writer / reader.** Server `supabase/functions/consume-day-swap/logic.ts:14` `MAX_WEEKS_AHEAD = 8`, applied in
`validateWeekStart` (`:46-85`): `diff = daysBetween(istWeekStartIso(now) date, weekStart)`; `diff < 0` ->
`week_start_in_past`; `diff > 56` -> `week_start_too_far_ahead`. App `swap_service.dart:508-539` `swapDays`
(one entry point) has no horizon; `DaySwapRules.pairRefusal` keeps both dates in one week; `_callServer`
(`day_swap_allowance.dart:~297-309`) drops a non-200, keeping the phone's +1.

**Change.**
1. Fixture `_shared/testdata/day_swap_horizon_fixture.json`: `{max_weeks_ahead: 8, cases: [{now_iso,
   date, result}]}` (`result` in past / ok / tooFar) where `date` is ANY day; the Deno test takes its Monday
   with `_shared/ist_date.ts` `istMondayDateStr` (no second Monday rule) and the app with `mondayOf`: this week, +7, +56
   (allowed), +63 (refused), -7 (refused, past), a mid-week date, `now` at `T00:30+05:30` and
   `T23:30+05:30` (the UTC date differs), a year boundary.
2. App: `DaySwapRules.maxWeeksAhead = 8` and pure `SwapHorizon swapHorizonOf({required String date, required
   String today})`: `d` = `mondayOf(date)` minus `mondayOf(today)` in days; `d < 0` past, `d > 56` tooFar, else
   ok (the server's two refusals, `logic.ts:77-82`).
   New `DaySwapRefusal.tooFarAhead`: `code` `too_far_ahead`, `label` null, `_lockPhrase` (`day_swap_copy.dart:245`)
   and `errorFor` (`:~262`, today a `_` fallthrough to `staleLine`) get explicit arms; the phrase is
   "is more than 8 weeks ahead" (reachable only through a coach-scheduled day; no new screen). `swapDays` returns it right after
   `pairRefusal`, before the week lock (nothing written, nothing counted); `preview` applies it in the same
   order (pair, then horizon, before allowance and locks). The app check refuses ONLY the far side
   (`> 56` days): a past week stays with the existing `past` lock and its wording. So the pure rule returns
   an enum `SwapHorizon {past, ok, tooFar}` (the fixture covers all three, the server's two refusals);
   `swapDays` / `preview` refuse only `tooFar`. Not added to `weekStates` / the picker: a coach-scheduled far
   day still shows; the confirm refuses with the one line (accepted, D4).
3. Server: no code change. `logic_test.ts` gains one test running the fixture through `validateWeekStart`
   (`now` injected); `MAX_WEEKS_AHEAD` is already pinned at `logic_test.ts:94`.
   `test/contracts/server_constants_parity_test.dart` gains `tsConst(logic, 'MAX_WEEKS_AHEAD') ==
   DaySwapRules.maxWeeksAhead` (its existing reader, `:437-441`).
4. Coach: `tool_dispatcher.dart:~1160` goes through `swapDays`, so it gets the refusal through `errorFor`.
   The snapshot's `swap_block` (`ai_snapshot_builder.dart:1385-1432`) reads `weekStates` over 7 days and is
   unaffected.

**Tests.** Dart fixture test over `swapHorizonOf`; behavioural: `swapDays` for a date 9 Mondays ahead
returns `DaySwapRefused(tooFarAhead)`, writes no schedule row and never calls the allowance seam
(`swap_service.dart:245`); 8 Mondays ahead swaps. Deno fixture test.
**Mutation.** `<= 56` -> `< 56`: fixture red. Remove the `swapDays` check: behavioural red.
**Registry row 136** (`fn:consume-day-swap`): Port `consume-day-swap/logic.ts` `validateWeekStart`, App
`day_swap_rules.dart` `swapHorizonOf`, `pinned` (check T3b: `consume-day-swap/index.ts` imports
`validateWeekStart`).
**Deploy.** None (server code unchanged).

## U4 — OI-616: partial-day count, one fixture

**Writer / reader.** App: `lib/features/train/services/coach_day_completion.dart` `decideCoachDay` (`:60-82`),
`plannedExercisesOf`, `loggedPlannedExerciseCount` (counts `loggedNameForPlannedExercise(date, ex) != null`),
`loggedNameForPlannedExercise` (`:~108-140`: blank-name check, current `exercise_name` then `swapped_from`,
Hive lookup by `WorkoutWriteService.exlogKey`, which lower-cases and trims, `workout_write_service.dart:2058`;
optional `accept`). Terminal set `WorkoutScheduleReadService.isTerminalScheduleRow` = {moved, dropped}.
Server port `_shared/partial_day_count.ts` `countPartialDay`, called only by `_shared/partial_day_loader.ts:23`;
the pushes import `loadPartialDays` / types / `partialDayWorkoutName`.

**Change.**
1. App: extract the lookup. `String? plannedExerciseLoggedName(Map ex, bool Function(String name) hasLog)`
   (blank check, current name then `swapped_from`) is the pure core; `loggedNameForPlannedExercise` calls it
   with a `hasLog` that does the Hive read plus the `accept` test, so the chat snapshot keeps its semantics.
   Byte-identical.
2. Fixture `_shared/testdata/partial_day_count_fixture.json`: cases `{plan_row, logged_names, app: {planned,
   logged, decision}, server: {planned, logged, left} | null, relation}` where `relation` is `equal` or
   `quieter:<reason>` with reason in a closed list {`all_logged`, `stale_plan_guard`, `empty_plan`}.
   "App partial" means `decision == askToComplete && 0 < logged < planned`. `equal` = the server's answer is
   non-null with the app's planned / logged exactly when the app is partial, and null exactly when it is
   not. Cases: plain partial (equal); none logged (equal: neither is partial); rest row; `completed`, `moved`,
   `dropped`; empty `exercises` (`quieter:empty_plan` only if the app calls it partial, else equal); a
   `swapped_from` hit; mixed case and padded names; all logged (app `completeNow`, equal); an off-plan log
   on a partial day (`quieter:stale_plan_guard`). `all_logged` is kept in the list only if a case needs it.
   No non-string status or name (the app throws on `as String?`; out of scope, stated in the diagnose doc).
3. Server: no logic change. `_shared/partial_day_count_test.ts` gains one fixture test.
4. Registry rows 192-193 become `test: test/contracts/partial_day_count_parity_test.dart`, not `pinned`;
   Fixture column `supabase/functions/_shared/testdata/partial_day_count_fixture.json` (T6: a two-sided
   fixture must be some row's Fixture) and the States text quotes `supabase/functions/_shared/partial_day_count.ts`,
   which the Dart test holds in quotes (T4).
   Checked: both surfaces import `loadPartialDays` from `_shared/partial_day_loader.ts`
   (`streak-guardian/index.ts:34`, `workout-window-closing/index.ts:48`), never `countPartialDay` from
   `_shared/partial_day_count.ts`, and T3b matches the import PATH as well as the name, so a
   `kPortAliases` entry cannot satisfy it. The registry test is not changed.

**Tests.** `test/contracts/partial_day_count_parity_test.dart`: for each case, `plannedExercisesOf`, the
logged count through `plannedExerciseLoggedName` (`hasLog` = membership in the lower-cased trimmed logged
set) and `decideCoachDay` (dateStr = istToday) equal `app`. Both directions: a `relation: equal` case with
0 < logged < planned and no off-plan name must have a non-null `server` with the same planned / logged; a
non-null `server` requires app `askToComplete`. The Deno test checks `server` and `relation` against
`countPartialDay`.
Also a test of the `accept` path: a non-Map value with `accept` set counts as not logged (keep
`value is Map && accept(value)` exactly).
**Mutation.** Drop the `swapped_from` arm in `plannedExerciseLoggedName`: Dart red. Drop it in the TS port:
Deno red.
**Deploy.** None.

---

## Docs and closure

- `docs/architecture/coach-one-rule.md` rows 94, 136, 137, 192, 193 as above, in the SAME commit as the board
  closure (T7).
- `docs/sot_registry.yaml`: concepts `days_until_expiry_rule`, `streak_risk_rule`, `day_swap_horizon`,
  `partial_day_count_rule` (read `docs/naming_conventions.md` first; append new domain terms), each with
  `behavioral_test_path:` (Gate 42).
- Diagnose doc per OI (full template; grep each new id in `docs/diagnoses/` first), each with
  `touched_layers_checked`; U2's names D2 and the pattern_detector gates the server replaces (hour, planned
  day) with the strip and freshness rules.
- `docs/audit/coach-one-rule-batch1.closure.yaml`, four `closed_in_commit` entries.
- Board: `closes-oi:` trailers; entries archived to `docs/audit/closed_issues.md` by append.
- `lib/core/services/CLAUDE.md` `day_swap_engine` row (horizon refusal); `supabase/functions/CLAUDE.md`
  (two new `_shared/` ports; streak-guardian is 7 days).
- After each deploy: the archive `backups/edge_function_payloads/<fn>/v<N>_<sha>.json` written by
  `.claude/emit_payload.js` (deploy skill); a post-deploy record, not a gate.
- `errorFor`'s `_ =>` fallthrough: the explicit `tooFarAhead` arm gets a copy test (a missing arm would be silent).
- No migration.

## Gate loop and landing

`flutter analyze --no-fatal-infos` (whole project); `deno check --node-modules-dir=none` over the changed
functions AND the new `_shared/*_test.ts` (CI type-checks tests); `deno test --no-check --allow-all
--node-modules-dir=none supabase/functions/` (whole tree); targeted `flutter test` with `TZ=Asia/Kolkata`;
pre-commit gates; PR; `sh scripts/land_pr.sh <pr> --ci-only`; B-pass; plan-review record; merge; deploys of
`expiry-reminder` and `streak-guardian`, each with its own founder go.
