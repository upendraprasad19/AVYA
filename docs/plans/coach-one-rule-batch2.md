# Coach one-rule, Batch 2: read tools and function inputs vs the app's rules

Plan v3 (review #1: 4 P1, 2 P2; review #2: 4 P1, 12 P2; all taken. Review #2's P1s are tests and docs the plan
had not listed, no design change, so the unit stays one PR, built and tested one unit at a time; see "Size").

Branch `coach-one-rule-b2`. Rule: root `CLAUDE.md` §4.4 rule 25. Board items: OI-602, OI-603, OI-605, OI-613,
OI-614 (all re-read against `main` at `7ba5ef4d3` on 2026-12-17: each still true).

Execution mode: **inline** (one session, one worktree). Tier: **L** (Edge Functions and the AI prompt). Five items, so a
closure ledger `docs/audit/coach-one-rule-batch2.closure.yaml` (Gate 40) and one diagnose doc per item.

Deploys after merge (no schema change, no migration): `ai-proxy` (it bundles the three tools and the captain manual),
`evaluate-rank-promotions`, `assess-body-composition`, and every other function that bundles a changed `_shared/` file
(found by import closure at deploy time, see "Deploy"). The app halves (613 snapshot key, 614 request) ship with the
next APK; the server halves are correct for old and new builds, as stated per item.

## Unit A. OI-602: `getProgressSummary.pr_count` counts PR rows, not PR days

**Writer / reader.** Writer of the cloud flag: the app's exercise-log push stamps `workout_log_exercises.is_pr` from
the app's one PR rule (`prFlagsOf`, `lib/features/train/services/exercise_pr_flags.dart`: one flagged row per exercise
name per day). Reader today: `supabase/functions/_shared/tools/progress/getProgressSummary.ts:361-365,413` builds a
`Set` of DAYS that hold a live `is_pr` row and returns its size. The app's count (`ai_snapshot_builder.dart`
`_rulePrTimelineSummary` `total_prs`; `lib/features/train/CLAUDE.md` row `exercise_personal_records`: "every PR COUNT
elsewhere ... means `isPr`") is the number of flagged ROWS. Two exercises with a PR on one day: the tool says 1, the
app says 2. `getPRTimeline` and `getExerciseHistory` already count rows.

**Fix.**
1. New `_shared/pr_count.ts`: `export function countPrRows(rows: Array<{ isPr: boolean; nameKey: string; day:
   string | null }>): number`: the number of DISTINCT (name key, day) pairs among the flagged rows with a day. The
   app's rule flags one row per name per day, so the count is the app's by construction even if two flagged cloud
   rows of one name ever resolve to one day (review #1 could not rule out a missing-date-bucket row doing that,
   `live_exercise_rows.ts:42-52`). Pure.
2. `getProgressSummary.ts`: drop the `prDays` set; `pr_count = countPrRows(...)` over the existing deduped,
   in-window list `live` (line 357), each row mapped to `{isPr: r.is_pr === true, nameKey: prNameKey(name), day:
   resolveDay(r, dayMap)}` with `nameKey = prNameKey(r.exercise_name || r.exercise_id)` (`exercise_name` is in
   `SUMMARY_COLUMNS`; a row with no name falls back to its id so two nameless PR rows do not collapse; review #2).
   The new two-names tool test sets distinct `exercise_id`s (the `wle()` helper defaults both to "bench"). The interface comment at line 63 and the comment at 411 say "PR rows (one per exercise per day,
   the app's PR rule)". The description (line 447, "count of PRs hit") names no days: no declaration edit (review #1).
3. Fixture `_shared/testdata/pr_count_fixture.json`: cases of exercise-log rows (`exercise_name`, `date`,
   `logging_type`, `weight_kg`, `reps_completed`, `sets`) with `expected_flags` (per row) and `expected_count`. Cases:
   two names PR on one day (2), one name twice on one day (1, the first walked), a tie with an earlier day (0 new), an
   undated row (never flagged), a first-ever log (1: `isPr`, not `beaten`), empty (0).
4. Deno test `_shared/pr_count_test.ts`: for each case, rows carrying `isPr = expected_flags[i]` give
   `countPrRows == expected_count`, plus a hand case of two flagged rows of ONE name on one day (1). Tool tests in
   the existing `tools/__tests__/getProgressSummary_test.ts`: two PR rows of two names on one day give `pr_count: 2`;
   the existing assertions at `:79` and `:386` stay as they are (they must still pass).
5. Dart test `test/contracts/server_pr_count_parity_test.dart` (no Hive: synthetic `MapEntry('exlog_<n>', row)`
   entries, rows with `exercise_name`, `date`, `logging_type`, `weight_kg`, `reps_completed`, `sets`; it imports
   `exercise_pr_flags.dart` and names the fixture file): for each case, `prFlagsOf(keyed rows)` equals
   `expected_flags` and its true-count equals `expected_count` (the fixture's flags are therefore the app rule's own
   output, not a hand value).
   As built: `prFlagsOf` has one code line in `lib/` (its declaration), so the registry test's T3c refuses it as an
   App symbol; the row names `prFlagDetailsOf`, the same walk and the one the app's PR counts read, and the Dart test
   asserts both.
6. Registry row `tool:getProgressSummary` pr_count: `pinned` (App rule `exercise_pr_flags.dart` `prFlagDetailsOf`, Port
   `_shared/pr_count.ts` `countPrRows`, the fixture).

**Mutation.** `countPrRows` -> distinct days: the Deno fixture case "two names, one day" and the tool test redden.
Dart side: the fixture's count changed by hand: the Dart test reddens.

**What this pins and what it does not (review #1).** The fixture pins the UNIT of the count (rule-flagged rows, one
per name per day). That the cloud flag equals the rule is the existing writer-to-reader guard
`exlog_push_pr_flag_behavioral_test` (the push `_syncExerciseLogs` stamps `exlogTwinPrFlags(prFlagsOf(...))`,
`lib/core/services/sync/sync_workout.dart`), cited in the diagnose doc. The tool's count is over the asked period;
the app's `total_prs` is over all history: same unit, different window, said in the tool's field comment.

**Difference the server cannot close.** A row pushed by a build older than the one-rule push (OI-538 4e-i-b1)
carries that build's flag. It gets its own registry row `own:` (this plan as the doc, the reason as above), not
prose alone.

## Unit B. OI-603: the progression note is the app's journey line

**App rule.** `lib/features/home/widgets/pr_trend_sheet.dart:44` `prJourneyLine(series, pr)`: over the FULL series
(`buildExercisePrSeries`: per workout day the best value in the PR's unit, oldest first), fewer than two points gives
no trend; else `First log <d MMM>: <first point value> · now <the standing PR value>`. "now" is the all-time PR.

**Server today.** `getPRTimeline.ts:78-88` `progressionNote`: first vs latest valued event IN THE WINDOW, "up / down /
unchanged"; also called by `getExerciseHistory.ts:155`. After a dip the tool says "down" while the app shows the PR
rose.

**Fix.**
1. New `_shared/pr_journey.ts`: `export function prJourneyNote(logs: ValuedLog[], pr: PrBest | null): string | null`.
   `logs` are ALL of the exercise's valued logs (`ExerciseValues.logs`, already read over all history by
   `loadExerciseValues`, for the asked name key). Points: logs with a value whose `unit === pr.unit`, grouped by `day`,
   the greatest value per day (first walked on a tie), sorted by day. `pr === null` or fewer than two points: `null`.
   Else `First log ${dayLabel(first.day)}: ${formatPrValue({value: first.value, loggingType: pr.loggingType, unit:
   pr.unit})} · now ${pr.text}` with `dayLabel` = `d MMM` (the app's `prDayLabel`, English month abbreviations). The
   first point is formatted with the PR's `loggingType` and unit, NEVER the first log's own (the app's
   `prValueLabel(first.value, pr)`; a timed first log under a cardio PR would otherwise print in the wrong form,
   review #1).
2. `getPRTimeline.ts` and `getExerciseHistory.ts`: replace the `progressionNote(...)` call with
   `prJourneyNote(values.logs filtered to `prNameKey(args.exerciseId)`, values.pr)` (the read matches by `ilike` on
   the id, so other name keys can be present; the filter is required, review #2); delete `progressionNote`. When
   `values.valuesAvailable` is false no note is added (as today: values are null). The declarations say only "a
   trend note": no declaration edit (review #1).
   - `getPRTimeline.ts` note "Only one PR on record ... Not enough data for trend analysis." (`allCount === 1`)
     would contradict a journey line over all history: it becomes `Only one PR on record for "<name>".`
   - `getExerciseHistory.ts` returns early when the window holds no session (about `:93`), before any note. The app
     shows the journey line whatever range is selected, so the early return adds the journey note too when it is
     not null (and values are available). `getPRTimeline.ts` has the same early return (`live.length === 0`, about
     `:122-140`) and gets the same note (review #2). `notes` is `string[]` in both.
3. Fixture `_shared/testdata/pr_journey_fixture.json` in the CLOUD-ROW shape of `pr_value_fixture.json` (`summaries`
   / `sets` per case, so both sides read it as they read that one) + `name` + `expected_line` (null for no trend):
   rise then dip (the line names the PR, not the last day), one point (null), two logs on one day (one point: null),
   a cardio name with km and seconds rows (only PR-unit rows are points), a name whose first log is `timed` and whose
   PR is cardio seconds (the first point prints in the PR's form). A PR whose own row is undated is not representable
   on the server (every restored log has a day): stated, not a case.
4. Deno test `_shared/pr_journey_test.ts` reads the fixture through `restoredExerciseLogs` + `valueLogs` +
   `exercisePr` + `prJourneyNote` (the chain `pr_value_test.ts` uses).
5. Dart test `test/contracts/server_pr_journey_parity_test.dart`, built like `server_pr_value_parity_test.dart`: a
   `SyncHarness` restore of the case's cloud rows, then `loadAllExercisePRs` (it reads Hive; it is not pure),
   `buildExercisePrSeries` and `prJourneyLine`; a `null` expected line means the app's "Log it again to see your
   trend" (the tool adds no note there).
6. Registry rows `tool:getExerciseHistory` and `tool:getPRTimeline` progression note: `pinned` (App rule
   `pr_trend_sheet.dart` `prJourneyLine`, Port `_shared/pr_journey.ts` `prJourneyNote`, the fixture).
7. The two tests that assert the old text (`getExerciseHistory_test.ts:193`, `getPRTimeline_test.ts:173`) are
   repointed to the new line, never loosened; `progressionNote` has no other importer.

**Mutation.** `prJourneyNote` "now" -> the latest point instead of the PR: the "rise then dip" case reddens. Window
regression: pass the windowed list instead of all logs in `getExerciseHistory`: a tool test with a first log outside
the window reddens (new test).

## Unit C. OI-605: the promotion row and ceremony state the stored workout count

**App rule.** `lib/core/services/rank_service.dart` `RankService.totalWorkoutsDone()`: the stored
`progress['total_workouts_done']`, a number truncated to an int, anything else 0. The app's own promotion write
(`rank_service.dart:122`) and Profile state that number.

**Server today.** `evaluate-rank-promotions/index.ts:346-368` pages every `workout_logs` row of the user (up to 20
pages) and counts distinct dates; that number goes on the promotion row (`trigger_metadata.total_workouts`, `:428`)
and into the ceremony text (`:493`, "you've completed N sessions"). No rank gate reads it. `getPromotionStatus` and
`proactive-coach-promotion` already read `user_progress.total_workouts_done`.

**Fix.**
1. `_shared/rank_engine.ts` (already imported by the function): `export function storedTotalWorkouts(v: unknown):
   number`: a finite number truncated toward zero (`Math.trunc`, with `-0` normalised to `0`), else 0 (Dart
   `num.toInt()` semantics for finite values; a non-finite number is 0 on the server, and the Dart side's `toInt()`
   throws into its own catch and also gives 0; JSON from Postgres cannot carry one).
2. `evaluate-rank-promotions/index.ts`: add `total_workouts_done` to the batch `user_progress` select (line 278);
   `totalWorkouts = storedTotalWorkouts(progressRow?.total_workouts_done)`, placed AFTER `progressRow` is assigned
   (`:374`; today's block sits above it, review #2); delete the per-user `workout_logs` page read and the
   now-unused `countDistinctDates` / `fetchPagesBounded` imports (review #1: both are used only there in this file;
   `distinct_dates.ts` stays used by three other readers). The header comment (`:5-6`) and the blocks at `:266-268`,
   `:337-345` that describe the old read are rewritten. A user with no progress row gets 0, as the app shows; the
   ceremony then says 0 sessions for such a user (`ceremony_text.ts:101,109`), written in the diagnose doc with the
   old number beside it.
   - Failure shape, stated in the diagnose doc: the old read skipped ONE user on its own error; the count now comes
     from the batch `user_progress` pre-fetch, which already fails the whole run for the columns it reads today, so
     no new failure mode is added and one per-user failure mode is removed.
3. `getPromotionStatus.ts:208` uses `storedTotalWorkouts` for this field (review #1: its local `finiteInt` gives
   the same answer for every finite input).
4. Fixture `_shared/testdata/stored_total_workouts_fixture.json`: `[{stored, expected}]` for 0, 12, 12.9, -1.5,
   -0.5 (expects 0, never -0), "12", null, absent, true.
5. Deno test in `_shared/rank_engine_test.ts` (or a new `_shared/stored_total_workouts_test.ts` if that file's shape
   does not fit) reads the fixture; a function-level test (existing `evaluate-rank-promotions` test harness) asserts
   the inserted row's `trigger_metadata.total_workouts` equals the stored count when the user has MORE distinct log
   dates than the stored count, and that no `workout_logs` read is issued.
   - The three existing tests of the removed read are REWRITTEN, not left: `evaluate-rank-promotions/index_test.ts`
     `:309-332` (M24, distinct total and the NULL-date row) becomes "the stored count is stated, whatever the log
     dates"; `:335-346` (M35, one user's `workout_logs` read throws and is skipped) is deleted with the read it
     tested and its reason written in the diagnose doc; the `workout_logs` fake (`:269`) is removed or made to throw
     if read.
   - Docs in the same commit (review #2): `docs/sot_registry.yaml` concept `distinct_dates` (`:21697-21745`,
     `reader_manifest_complete: true`) loses its `evaluate-rank-promotions/index.ts` reader entry and the
     `index_test.ts` additional test if it no longer exercises the concept, and its `class_constraints` 1 is amended
     (the rank job states the stored `total_workouts_done`; the weekly recalc keeps that number at or above the
     distinct-day count through `mergeMonotonicTotal`); `docs/operations/CRON_REGISTRY.md:33` ("Ceremony
     `totalWorkouts` = distinct completed days") is rewritten.
   - A new test asserts no `kRankGates` / `GATES` entry sets `totalWorkoutsAtLeast` (`rank_engine.ts:83`,
     `rank_gates.ts:44` would read the count if one did), so a later gate on the count cannot arrive unnoticed.
6. Dart test `test/contracts/server_stored_total_workouts_parity_test.dart`: seeds `progress` with each `stored`
   value in a temp Hive box and expects `RankService.instance.totalWorkoutsDone() == expected`.
7. Registry row `fn:evaluate-rank-promotions` total workouts: `pinned` (App rule `rank_service.dart`
   `RankService.totalWorkoutsDone`, Port `_shared/rank_engine.ts` `storedTotalWorkouts`, the fixture).

**Mutation.** Restore `countDistinctDates` in the function: the function-level test reddens. `Math.trunc` -> `Math.round`:
the 12.9 case reddens.

**Value-semantics sweep (§4.1.5 point 3).** Before coding: `grep -rn "total_workouts" supabase/functions test lib`
for readers of `trigger_metadata.total_workouts` and of the ceremony's N; each is listed in the diagnose doc with what
it now receives.

## Unit D. OI-613: the coach reads the app's adherence, never a cadence

**App rule.** `WorkoutRepository.getWorkoutAdherence` (planned training days, completed, floor rate, no rate at 0
planned); server port `_shared/adherence.ts`, already `pinned` for `getProgressSummary`.

**Today.** The snapshot's `cadence` (`ai_snapshot_builder.dart:283-286`) is `wlog_` rows / 4 over 28 device-clock days
with `plan_target` defaulting to an invented 4; the captain manual tells the coach to see "adherence dropping" in
`snapshot.cadence + workout_logs_count` (`captain_manual.ts:300`) and lists `cadence` among the snapshot facts to
infer from (`PARITY_MANUAL_NEW.inferFrom`, `:198`).

**Fix.**
1. App: the base snapshot gains `workout_adherence_4w` = `WorkoutRepository.instance.getWorkoutAdherence(days: 28)`
   (`{planned, completed, missed, rate_percent?}`), built in a try/catch that omits the key on a throw (the server's
   key-by-key merge keeps the day's last good one). It joins `trimKeepKeys` UNCONDITIONALLY: a non-keep map is
   halved to its first keys, which would drop `rate_percent` (review #1); it costs about 80 characters against the
   7,500 kept-set limit and the server's 10,000. The measured size before and after goes in the diagnose doc.
   - Why not the existing key: `ai_snapshot_builder.dart:573` already sends `workout_adherence` (90 days), but only
     on a question that contains "progress / how am i / improvement / transformation / results". The why-now signal
     needs a figure on every turn and a recent one; the 90-day key stays as it is. Two keys, two named windows.
   - The key is added to `_snapshotContractKeyManifest` (`ai_coach_repository.dart`, "keep in lock-step") and to
     `docs/snapshot_contract.yaml` (with `cadence`'s entry at `:522` corrected for the nullable `plan_target`).
2. App: `cadence.plan_target` is the stored `days_per_week` or `null` (no invented 4). `workouts_per_week_4w` is
   unchanged (a raw count of logged workouts per week).
3. Server, captain manual: line `:300` is a bare literal today. A key `adherenceSignal` is added to BOTH
   `PARITY_MANUAL_NEW` (`captain_manual.ts:185`) and `PARITY_MANUAL_OLD` (`parity_text_legacy.ts:24`, holding
   today's exact bytes of that line) and interpolated at `:300` (switch `DISABLE_COACH_PARITY_TEXT_RULES`). New
   text: "- adherence dropping (read snapshot.workout_adherence_4w: planned training days and completed ones over
   the last 28 days, the app's own count; snapshot.workout_adherence, when present, is the same count over 90 days;
   when neither is present call getProgressSummary and read adherence_pct; never work adherence out from
   workout_logs_count or from snapshot.cadence, which count logged workouts and not planned days)". Constraints
   from the existing tests (review #1): the text must match exactly once per served variant
   (`parity_text_rules_test.ts:82,94`); it must never contain `snapshot.cadence.` with a dot after it
   (`captain_manual_rank_test.ts:128`), which is why `snapshot.cadence` is followed by a comma.
   - `parity_text_rules_test.ts:81` asserts `PARITY_MANUAL_PAIRS.length == 16`; it becomes 17 with its comment
     extended ("+ adherenceSignal") (review #2). `PARITY_MANUAL_OLD` is `as const`: a missing key is a type error.
   - `NEW.inferFrom` keeps `cadence` (a raw fact) and stays one grammatical noun list, because it is spliced at
     `:557` as "infer from the current ${inferFrom} any answer-gap…": the only change is
     `workout_adherence_4w` added to the list. `OLD.inferFrom` is not touched.
4. Tests: Deno `_shared/captain_manual_adherence_test.ts` (the manual with the switch off holds the new sentence and
   no "you can see it in snapshot.cadence"; with the switch on it holds the old line; the frozen goldens below prove
   the OFF manual is byte-identical). Dart `test/contracts/coach_snapshot_adherence_behavioral_test.dart`:
   a seeded schedule gives `workout_adherence_4w` equal to `getWorkoutAdherence(days: 28)` and to the fixture
   `adherence_fixture.json`'s expectation for the same rows where a 28-day case exists; `plan_target` null without
   `days_per_week`.
   - Existing tests that change (review #1): `test/ai_coach/snapshot_keys_test.dart:620-628` ("plan_target defaults
     to 4 when profile missing") is rewritten to expect null, and its header comment (`:29`);
     `test/contracts/server_text_snapshot_paths_test.dart` resolves every `snapshot.<path>` the manual names against
     a snapshot built through the app's writers, so its fixture must produce `workout_adherence_4w` (and the
     query-time `workout_adherence` if the path resolver needs it: checked at build time, and if that key cannot be
     built there the manual names it without the `snapshot.` prefix form the test resolves). Also run:
     `ai_snapshot_budget_trim_test`, `coach_snapshot_numbers_behavioral_test`,
     `coach_snapshot_schedule_as_shown_behavioral_test` (they iterate `trimKeepKeys`).
5. Registry row `fn:ai-proxy` adherence: `test:` the Deno manual test, with no App or Port symbol in the row; its
   States cell names `supabase/functions/_shared/captain_manual.ts`, and the cited Deno test holds that exact path
   inside a string literal (T4, `coach_one_rule_registry_test.dart:672-686`; an import specifier does not count;
   coach prose is never `pinned`).
6. Ledgers: `coach-parity-l3b.closure.yaml` L3B-CADENCE is already `closed_in_commit` and is left as it is (a hash
   that does not exist yet cannot be written); the OI-613 entries in `coach-parity-close.closure.yaml:353` and
   `coach-parity-l4f.closure.yaml:116` are read and updated only if they state the OI as open.
7. Goldens: `parity_texts_pre_3d_iii.json` and `captain_prompt_chat_pre_3d_v.json` are FROZEN pre-change records
   and are never regenerated: they must pass unchanged, which proves `OLD.adherenceSignal` reproduces today's bytes.
   Only `parity_texts_on_3d_iii.json` (`manual_new`) is re-captured, by `capture_on_3d_iii_golden.ts`, and its diff
   is read: the one sentence and the one added word in `inferFrom`.

**Mutation.** Remove the new manual entry (restore the old literal): the Deno test reddens. Snapshot key computed
with `days: 90`: the Dart test reddens.

**Old app builds.** They send no `workout_adherence_4w`; the manual's "when absent call getProgressSummary" covers
them with the pinned server port.

## Unit E. OI-614: the body-composition estimate is prompted with the user's real stats or "unknown"

**App rule.** Age: `ageYearsOn(dob, now)` (`lib/core/utils/diet_supplements_rule.dart:39`, birthday-aware, null when
unreadable or implausible). Weight, height, gender: the stored profile values; none stored means none.

**Today.** `edit_profile_screen.dart:1925-1931` sends `DateTime.now().year - dob.year` and invents 70 kg, 170 cm,
`male`, 25. The server defaults `gender = "male"`, `age = 25` when the body omits them
(`assess-body-composition/index.ts:127-128`) and prints them in the prompt.

**Fix.**
1. App: new pure `bodyCompositionStatsOf(Map profile, DateTime now)` in
   `lib/features/profile/services/body_composition_stats.dart` returning `{weight_kg?, height_cm?, gender?, age?}`:
   weight / height only when a positive finite number is stored, gender only when a non-empty string, age =
   `ageYearsOn`. The screen calls it; `UserRepository.assessBodyComposition` takes the map (nullable fields) and sends
   only the present keys.
2. Server: no defaults in the destructuring; new `_shared/body_stats_line.ts`
   `export function bodyStatsLine(body)` builds the "User stats: ..." sentence with the existing `sanitizeIdentifier`
   (`fallback: "unspecified"`) and `_num` (moved with it); `index.ts` imports it. An absent field prints as today's
   wording for an absent value (`unspecified` for gender, `unknown` for a number). Nothing else reads the defaults
   (no validation, log or stored result; review #1). The source-grep tests of `index.ts` (`geminiChat`, `lastError`,
   `!rawText`, `retries`) are not touched by the move and are run.
3. Fixture `_shared/testdata/body_composition_stats_fixture.json`: cases `{profile, today, expected_body,
   expected_stats_line}`: full profile with the birthday later this year (age one less than the year difference),
   birthday today, empty profile (no keys, all unknown), zero / negative weight, gender empty, an implausible date of
   birth.
   - `index.ts` keeps `.select("coaching_notes")`, `JSON.parse` and `.upsert(` (pinned by
     `user_preferences_coaching_notes_writer_to_reader_test.dart:31-58`). A source pin is added to
     `assess-body-composition/index_test.ts`: `index.ts` calls `bodyStatsLine(` and holds neither `gender = "male"`
     nor `age = 25` (review #2: without it, a default restored in `index.ts` reddens nothing).
   - The fixture's `expected_stats_line` for the empty profile states the exact wording: `unspecified, unknown years
     old, unknown cm tall, unknown kg.`
   - Age uses `ageYearsOn(dob, DateTime.now())`, as its existing callers do. Weight and height are stored in kg and
     cm (`edit_profile_screen.dart:292`; lbs are display only).
4. Dart test `test/contracts/body_composition_stats_parity_test.dart`: `bodyCompositionStatsOf(profile, today) ==
   expected_body`. Deno test `_shared/body_stats_line_test.ts`: `bodyStatsLine(expected_body) ==
   expected_stats_line`, and a request with no `age` / `gender` never prints `25` or `male`.
5. Registry row: `pinned` (App rule `lib/features/profile/services/body_composition_stats.dart`
   `bodyCompositionStatsOf`, Port `supabase/functions/_shared/body_stats_line.ts` `bodyStatsLine`, the fixture).
6. The one other caller, `test/contracts/body_composition_refusal_behavioral_test.dart:59`, passes the old required
   arguments and is updated to the new signature; `test/profile/edit_profile_save_closed_screen_test.dart:360-399`
   is read and updated if it calls the function.

**Mutation.** Dart: age back to the year difference: the "birthday later this year" case reddens. Server: restore
`age = 25` in `index.ts`'s destructuring: the new source pin reddens; `_num(undefined)` -> `"25"` in the port: the
fixture's empty-profile case reddens.

**Finding for the board (founder's 2026-11-12 rule).** Two other app age functions differ from `ageYearsOn`:
`_calculateAge` (`ai_snapshot_builder.dart:818`, 0 with no date of birth) and `_ageFromDob`
(`stat_snapshot_service.dart:413`, no plausibility check). Outside these five items: filed as OI-692 with
`mint_oi.sh` in this batch and given a registry row.

**Difference the server cannot close.** Old app builds keep sending their invented values until the next APK; the
server cannot tell an invented 70 from a real one. It gets its own registry row `own:` (this plan as the doc), and
the diagnose doc says it.

## Cross-cutting

- **Bug history (§4.1.5).** Recurrence class: `feedback_coach_and_app_must_use_one_rule.md` (every item); each
  diagnose doc cites it and OI-538's 4e/4f docs for the same surface.
- **SoT registry.** New concepts only if a new writer/reader contract appears: `workout_adherence_4w` (writer
  `ai_snapshot_builder.dart`, reader the captain manual) joins the existing `ai_snapshot_building` entry's notes; line
  ranges of every touched file are remapped with the hunk-mapping script, never by hand, after the last code edit.
- **Nested docs.** `lib/features/ai_coach/CLAUDE.md` (`ai_snapshot_building`: the new key, `plan_target` null),
  `lib/features/train/CLAUDE.md` (`exercise_personal_records`: server `pr_count` now counts rows),
  `supabase/functions/CLAUDE.md` if it describes any of the three tools or the two functions.
- **Gate loop.** `deno check --node-modules-dir=none` on every touched function `index.ts` and on the whole
  `supabase/functions` tree's tests; `flutter analyze --no-fatal-infos` (whole project); the pre-commit gate loop;
  targeted Dart tests under `TZ=Asia/Kolkata`; the whole `test/features/ai_coach`, `test/ai_coach`,
  `test/features/profile` and `test/profile` folders (a snapshot key and a screen call change).
- **Kill switches (§4.6).** Unit D's text is behind the existing `DISABLE_COACH_PARITY_TEXT_RULES`. Units A, B, C, E
  correct a stated number or a prompt input with no new code path worth a flag (Batch 1 took the same position): the
  rollback is a redeploy of the previous commit, whose rollback point is found file for file before each deploy.
  `scripts/blast_radius_from_diff.dart` and the gate loop decide whether any gate asks for more.
- **Pins.** `test/contracts/server_constants_parity_test.dart` (`kUseLines`, fingerprints) is run after the edits to
  `assess-body-composition/index.ts` and `captain_manual.ts`; a pin that moves is repointed, never loosened.
- **Reviews.** This plan: two context-blind rounds (#2 on the post-#1 text). Then CI (`land_pr.sh --ci-only`), then a
  staged B-pass by an independent seat. Tier is checked with `blast_radius_from_diff.dart` on the real paths; if any
  path grades catastrophic the hermes pass and a local full suite are added.
- **Deploy.** After the merge, from a throwaway clone pinned to the merge commit: for each changed `_shared/` file,
  the set of function directories that import it (import closure, not a guess) is listed; review #1's reading gives
  at least `ai-proxy`, `ai-media-proxy`, `weekly-report`, `future-prediction`, `proactive-coach-promotion`,
  `evaluate-rank-promotions` and `assess-body-composition`, and the closure computed at deploy time is the list that
  counts. Each is deployed with its current `verify_jwt`, the rollback
  commit found file for file first, live files compared after. Recorded in a records PR.
- **Size.** Review #2 advised a three-way split (A+B, C+E, D). Its four P1s were unlisted tests and docs, not a
  wrong design, and review #1's were the same kind; the plan keeps one PR, built and tested one unit at a time
  (A, B, C, E, D), each unit's targeted tests and mutation proof green before the next starts. As built: the five
  units share the registry, the board and the SoT file, so they land as one fix commit (Batch 1's shape), not five.
- **Closure.** `docs/audit/coach-one-rule-batch2.closure.yaml` lands in a commit AFTER the code commits (its
  `commit:` fields need hashes that exist; Batch 1's ledger did the same), five entries, each `closed_in_commit`; the five OIs
  move to `closed_issues.md` (append) with `closes-oi:` trailers.
