---
bug_id: c7d4e2
date: 2026-12-01
batch: coach-parity-l3b
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a
  user. The coach's snapshot told the model numbers the app does not show.
  (1) The streak was a stored copy (or `weeks * 7` without one), not Home's
  streak walk. (2) Streak freezes defaulted to 0 (Home shows 1 on a fresh
  install) and were never clamped to the cap (a restored 8 was sent as 8;
  Home shows 3). (3) The nutrition targets were raw profile reads: a profile
  with no stored pack but BMR inputs sent 0 kcal (or the maintenance `tdee`)
  while every screen showed the recomputed target; a profile with nothing to
  compute from sent 0s while the screens show a placeholder; the values were
  not rounded as every screen rounds them. (4) The 7-day trend summed per-row
  truncated values, so today's trend bucket could differ from
  `today_nutrition`; the meal list truncated each meal and dropped a meal with
  no type (the card shows it under Snacks); `yesterday_calories` and the meal
  list used the real clock, not the app's wall clock; the fiber target was a
  fixed 30 g. (5) `personal_records` was a top-5 map of the heaviest weights,
  not the PR list Home and Train show (reps, time and km PRs were missing).
  (6) `this_week_workouts` counted `wlog_` rows and `type == 'workout'` rows,
  not the days Home's strip draws (a rest hybrid counted as planned, a done
  day with no `wlog_` row as not done), and sent an invented 4 for an empty
  week. (7) The coach did not know what this build sells (a no-purchase build
  still let it talk of upgrading). (8) `today_steps` fell back to legacy keys
  Home does not read. (9) `latest_weight` read only `weight_log` rows with a
  box-order tie-break; Home's chart counts any row with a `weight_kg`.
  (10) Today's and yesterday's workout were read on the real clock while Home
  reads the wall clock. Also found: PRO was read up to four times per build.
concept: >
  A second derivation of numbers the app already computes. Each snapshot key
  had its own read of the same Hive rows; the fix makes each key call the
  screen's own function (or a function the screen now shares), so the coach
  and the screen cannot disagree. Two app-vs-app copies found on the way were
  folded into the same functions: the weight-log sheet and the promotion
  stat snapshot each had their own "latest weight" rule, and the Profile
  service record had its own freeze default (0) and cap.
sot_registry_entry: >
  streak_freezes_shown (new: shownStreakFreezes / streakFreezeCap), today_steps
  (new: todayStepsOf), weight_entries (new: weightEntriesOf), meal_card_slot
  (new: mealCardSlotOf), strip_training_day (stripWeek added), and the
  ai_snapshot_building entry citing each shared function it calls.
writers:
  - { file: lib/core/services/health_write_service.dart, method: "logWeight — weight_<istDate> rows {type: weight_log, date, weight_kg, updated_at_ms, created_at}", line: 165 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "logMeal — nlog_ rows with whole-number totals; the restore (sync_nutrition.dart) copies cloud totals as they are, the only fractional source", line: 91 }
  - { file: lib/core/services/health_sync_service.dart, method: "syncToHive — step_<istDate> {type: step_log} plus the legacy steps_today / steps_date keys in the same write", line: 400 }
  - { file: lib/core/services/streak_progress_service.dart, method: "the freeze writer: refill and consume, both clamped to streakFreezeCap", line: 175 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "buildAiContext — one isPro(), one currentStreak(), one resolveNutritionTargets", line: 109 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_getThisWeekWorkouts — stripWeek counts", line: 762 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_getTodayNutrition / _getMealsToday / _getNutritionTrend7d — totalMacrosForDate, mealCardSlotOf, rounded", line: 814 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_getLatestWeight — weightEntriesOf", line: 912 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "_getPersonalRecords — loadAllExercisePRs, up to 8", line: 927 }
  - { file: lib/features/home/providers/home_provider.dart, method: "StreakFreezeNotifier / streakFreezeMaxProvider / CalendarWeekNotifier / WeightHistoryNotifier / TodayStepsNotifier call the shared functions", line: 279 }
  - { file: lib/features/home/widgets/weight_log_sheet.dart, method: "_loadLastWeightData — the latest entry of weightEntriesOf", line: 51 }
  - { file: lib/features/nutrition/widgets/todays_meals_card.dart, method: "TodaysMealsCard.build — mealCardSlotOf", line: 83 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "DailyNutritionNotifier.build — fiberTargetOf", line: 330 }
  - { file: lib/features/profile/widgets/rank_service_record_sheet.dart, method: "the FREEZES LEFT tile — shownStreakFreezes / streakFreezeCap (was ?? 0, unclamped, its own cap)", line: 208 }
  - { file: lib/core/services/health_read_service.dart, method: "latestWeightKg — delegates to weightEntriesOf", line: 32 }
  - { file: lib/core/services/stat_snapshot_service.dart, method: "_latestWeight — latestWeightKg (was the row written last by created_at)", line: 429 }
hive_key_prefix: "nlog_, weight_, step_, schedule_, exlog_, userBox progress"
hive_key_formula: "Unchanged: nlog_<computeLogKey>, weight_<istDate>, step_<istDate>, schedule_<istDate>, exlog_<istDate>_<uuid5 hash>; userBox['progress'] map."
sync_methods: none changed (the pushed daily snapshot spreads buildAiContext and so carries the new values and keys).
restore_methods: none changed.
cloud_table: user_daily_snapshots.snapshot_json (carries the snapshot; no column change).
cloud_columns: none changed.
contract_test_path: test/contracts/coach_snapshot_numbers_behavioral_test.dart
related_bugs: [5b8e3d, c2a4e8, f8c1a5, f3c8d1, 83e031, 4f9b2e]
recurrence: >
  The initiative's class (a coach value must use the app's own rule; founder
  rule 2026-11-30), not a recurrence of one fixed bug. Nearest priors: c2a4e8
  made Home and Nutrition share one target resolver (the snapshot kept its
  own read, `_dietStrategyTargets`); f8c1a5 clamped freezes on Home's read
  (the snapshot and the Profile record kept unclamped reads); f3c8d1 moved the
  snapshot from `tdee` to `daily_calories` but kept a raw read (so a profile
  with only BMR inputs still sent 0); 83e031 removed Train's second PR reader
  (the snapshot was a third). The known-good fix of each is applied here:
  call the one function.
ist_handling: >
  Every day the snapshot reads is now from nowWall() / istTodayStr(): today's
  and yesterday's workout, yesterday's calories, today's meals, the week
  (stripWeek: istMidnight / mondayOfIst of nowWall()). Was DateTime.now() at
  five sites, which ignored the dev / year-sim clock.
cross_account_guard: >
  Unchanged. Every read goes through the user-scoped boxes (HiveService
  getters) via the same services the screens use.
provider_invalidations: >
  None added. The providers return the same values through the shared
  functions; the snapshot is built per request.
telemetry_op_types: none added.
forbidden_patterns_checked: >
  New maps are literals (Gate 19); no widget reads Hive; core/utils files
  import no feature file (stripWeek takes the schedule read as an argument);
  one isPro() per build (source pin). No kill switch: the old values are the
  defect, a revert is the rollback, and every key a server job reads keeps its
  name and type (daily_calorie_target and daily_targets become null only where
  the screens show a placeholder; both server readers treat null as no target:
  protein-gap-alert/index.ts `typeof === "number"`, morning-alert/message.ts a
  falsy check).
proposed_fix: >
  N1 current_streak_days = currentStreak() (once, reused by the rank block).
  N2 shownStreakFreezes / streakFreezeCap (new lib/core/utils/streak_freezes.dart)
  for Home, the Profile record, the freeze writer and the snapshot, plus
  streak_freezes_max. N3 resolveNutritionTargets, rounded; on its last resort
  daily_targets and daily_calorie_target are an explicit null and
  targets_are_default true (always emitted: the server merges key by key);
  fiberTargetOf. N4 totalMacrosForDate for today, yesterday and each trend
  day, rounded once; meals grouped by mealCardSlotOf. N5 personal_records =
  up to 8 {exercise, value: formattedValue, date?} from loadAllExercisePRs.
  N6 this_week_workouts from stripWeek. N7 subscription.purchase_mode and, in
  razorpay mode, list_price_inr. N8 todayStepsOf. N9 weightEntriesOf (also the
  weight sheet, latestWeightKg and the stat snapshot). N10 nowWall() for today
  and yesterday. One isPro() per build.
regression_test_planned: >
  test/contracts/coach_snapshot_numbers_behavioral_test.dart (new; real Hive,
  the app's writers, the test clock on a day the real clock is not; each case
  compares the snapshot with the app's provider or shared function AND a
  literal the old code did not produce), test/core/streak_freezes_test.dart
  (new), supabase/functions/_shared/snapshot_merge_test.ts (a placeholder push
  replaces a real one and the reverse). Repointed, none loosened: listed in
  the body. MUTATIONS: see the body.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "ai_snapshot_builder.dart, home_provider.dart, five new core/utils files, weight_log_sheet.dart, todays_meals_card.dart, nutrition_provider.dart, rank_service_record_sheet.dart, streak_progress_service.dart, health_read_service.dart, stat_snapshot_service.dart; flutter analyze --no-fatal-infos on the whole project (plan-review record)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Read only. The behavioural test writes rows through logMeal, logWeight, logExercise and upsertScheduled and compares the snapshot with Home's providers over the same boxes." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No table or column touched." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "user_daily_snapshots.snapshot_json gains streak_freezes_max, targets_are_default and two subscription fields at the next push; daily_targets / daily_calorie_target may be null. Server readers checked: protein-gap-alert reads daily_targets.protein with a typeof number guard; morning-alert reads daily_calorie_target with a falsy guard; no server code reads personal_records, this_week_workouts, latest_weight or the new keys (grep over supabase/functions, tests excluded)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function changed (the server texts that name personal_records keys are Landing 3d). snapshot_merge_test.ts gains a test of the unchanged merge." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "morning-alert and protein-gap-alert read the targets with null-safe guards (above); streak-guardian reads the column, not the snapshot." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None touched." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The snapshot body changes shape for personal_records (a list) and may carry null targets; docs/snapshot_contract.yaml and the manifest in ai_coach_repository.dart updated; the contract gate passes." }
impact_analysis: >
  Platform tier (scripts/blast_radius_from_diff.dart over the changed paths:
  streak_freezes.dart is reached by the sync engine through the freeze writer,
  so it carries a platform rule).
---

# c7d4e2: the coach is told the numbers the app shows

## What was wrong

Each number in `AiSnapshotBuilder.buildAiContext` had its own read of the Hive
rows the screens read through their own functions. Where the two reads
differed, the coach quoted a number no screen showed. The symptom list above
names each one; the plan (`docs/plans/coach-parity-l3b.md`, items N1 to N10)
names the screen function each key now calls.

## The rule applied

A snapshot number comes from the screen's own function, or is a raw fact
named as one (founder rule 2026-11-30, ruling (c)). Where the screen's rule
was inline in a provider, it moved into a pure function under
`lib/core/utils/` that the provider and the snapshot both call:
`shownStreakFreezes` / `streakFreezeCap`, `todayStepsOf`, `weightEntriesOf`,
`mealCardSlotOf`, `fiberTargetOf`, `stripWeek`.

One deliberate difference from the screen: when the target resolver is on its
hard-coded last resort (2400 / 184 / 280 / 80), the screens show that
placeholder, while the snapshot sends no target (`null`) and
`targets_are_default: true`. The coach must not present a placeholder as the
user's target, and the two server jobs must not act on it (a protein alert
against 184 g, "you nailed your calorie target"). Landing 3d's manual line
tells the coach what the flag means.

Merge safety: the server merges a day's pushes key by key
(`{...existing, ...incoming}`, `snapshot_merge.ts`), so a key the client
omits keeps an earlier push's value. Every key this landing may blank is
therefore always emitted: `targets_are_default` is `true` or `false` on every
push and is in `trimSnapshotToBudget`'s keep set; the targets are an explicit
`null`. The new prices are nested in `subscription`, which the merge replaces
whole.

Found on the way and folded (app-vs-app copies of the same concept):
`weight_log_sheet.dart` picked the latest weight with its own loop;
`StatSnapshotService._latestWeight` (the promotion snapshot) took the row
written LAST (`created_at`), so a weight back-dated to yesterday became
"latest"; `HealthReadService.latestWeightKg` (the registry's canonical reader)
had a third filter. All three now take the last entry of `weightEntriesOf`.
The one rule also drops a weight of 0 or less (`logWeight` refuses one, so
such a row is never a real weigh-in; the chart used to plot it). The Profile
service record showed freezes with `?? 0`, unclamped, against its own cap.

Raw facts, named: `total_workouts_done`, `current_streak_weeks`,
`today_exercises`, `urine_status`, `water_ml` (the Nutrition provider's own
key). Out of scope and filed: `recent_pr_*` / `pr_timeline_summary` follow the
weight-only `is_pr` flag (OI-548; the coach now sees both that and the real PR
list); Reports' sliding week (OI-547); the rank ETA keys (Landing 4).

## Repointed tests (none loosened)

- `test/contracts/ai_snapshot_builder_only_test.dart`: real goal tokens (the
  resolver asserts on an unknown goal in a debug build, as on Home); the
  streak is the walk (0 with no schedule), not the stored 4 or `weeks * 7`;
  a tdee-only profile sends null targets and the flag.
- `test/contracts/ist_now_double_shift_behavioral_test.dart`: completed
  `schedule_` rows instead of bare `wlog_` rows; the IST window assertions kept
  (run under Asia/Kolkata and UTC).
- `test/contracts/diet_strategy_targets_writer_to_reader_test.dart`: an
  incomplete pack gives null targets and the flag (was "the snapshot's own 0
  default"); the fractional pack test also pins the snapshot's rounded pack.
- `test/contracts/diet_strategy_raw_target_reader_pin_test.dart`: the builder
  left the raw-key allow-list (it no longer reads the keys).
- `test/ai_coach/snapshot_keys_test.dart`: free cap 1 (a stored 2 shows 1); a
  missing stock shows 1.
- `test/contracts/hive_field_name_nlog_writer_to_reader_test.dart`,
  `weight_logs_writer_to_reader_test.dart`, `hive_key_contracts_test.dart`:
  the pinned read moved into the shared function; each pin now asserts the
  call site AND the function's own read.
- `test/contracts/purchase_literal_inventory_test.dart`: the builder's count
  3 -> 4 (the `purchase_mode` key), classified in section 5.2 of
  `docs/plans/2026-11-20-android-play-billing.md`.
- `test/contracts/blast_radius_sync_engine_platform_test.dart`: the engine
  reaches `streak_freezes.dart` through the freeze writer; it got a platform
  rule in `docs/blast_radius.yaml`.

## Mutations (rule 21)

33 mutants, each applied once (marker count 1, the harness refuses otherwise), each run against
`test/contracts/coach_snapshot_numbers_behavioral_test.dart` under Asia/Kolkata, the file restored after each. A
compile error is never counted (none occurred). Mirror sides included: the shared functions themselves
(`streak_freezes.dart`, `today_steps.dart`, `weight_entries.dart`), so a change that moves Home and the coach
together is caught by the literal expectations, not only by the parity ones.

| Mutant | Tests red |
|---|---|
| N1 stored streak | 1 |
| N2 snapshot ?? 0 unclamped | 4 |
| N2 shared clamp removed | 3 |
| N2 shared cap swapped | 5 |
| N2 max key fixed 3 | 3 |
| N3 fallback 0 not null | 3 |
| N3 flag omitted when false | 3 |
| N3 rounding removed | 1 |
| N3 pro ignored | 1 |
| N3 fallback placeholder sent | 3 |
| N4 trend toInt | 1 (after the fixture fix; first run 0) |
| N4 meals toInt | 1 |
| N4 saved skip removed (the shared row predicate `NutritionReadService.loggedRowsForDate`, after the builder's own copy was removed) | 1 |
| N4 no-type row dropped | 1 |
| N4 yesterday real clock | 1 |
| N4 fiber fixed 30 | 1 |
| N4 today real clock | 2 |
| N5 take 5 | 1 |
| N5 sentinel date kept | 1 |
| N5 raw value not formatted | 1 |
| N6 invented 4 | 1 |
| N6 completed_today false | 1 |
| N6 planned = status planned only | 1 |
| N7 price in every mode | 2 |
| N7 mode fixed | 2 |
| N8 shared legacy fallback | 1 |
| N8 snapshot real clock | 1 |
| N9 shared type-only filter | 1 |
| N9 shared tie-break reversed | 1 |
| N9 previous = current | 2 |
| N10 today real clock | 1 |
| N10 yesterday real clock | 1 |
| S1 second PRO read | 1 |

The folded app-side readers, against `test/contracts/health_read_service_test.dart` and
`test/contracts/streak_freeze_tile_rendered_test.dart`:

| Mutant | Tests red |
|---|---|
| W1 `latestWeightKg` back to "the row written last" | 3 |
| W2 the stat snapshot's own rule | 1 (source pin) |
| W3 the weight sheet off the shared list | 1 (source pin) |
| W4 the shared filter type-only | 1 |
| R1 the Profile record tile back to `?? 0`, unclamped | 2 (first run 0: no test rendered a value the old rule gets wrong; two rendered cases added, "a restored 8" and "nothing stored") |

One survived the first run: `N4 trend toInt`. With two restored rows of 100.6 kcal the day sums to 201.2, which
rounds and truncates to the same 201, so the fixture could not tell them apart. The second row is now 100.2 (sum
200.8: rounded 201, truncated 200, and the old per-row truncation 200), and the meal list expects 101 and 100. Re-run:
red, and the meal-rounding mutant stays red.

## B-pass folds (three seats, `docs/reviews/coach-parity-l3b-bpass.md`)

What changed in code:

- `mealCardSlotOf` reads the stored `meal_type` alone. No writer stores a `meal_type_label`
  (the provider adds one for display), so the label branch could only ever disagree with the
  stored type. The Nutrition provider's meal groups (`DailyNutritionNotifier.build`) now call
  the rule too; before, the provider dropped `mid_morning`, `Lunch` (any case) and unknown types
  into snacks while the card and the coach sorted them differently.
- `todayStepLogOf` (same row as `todayStepsOf`, null for "no data") is the Profile biometric
  tile's step read, on `nowWall()`; the tile's own `step_log` loop and its legacy
  `steps_today` / `steps_date` fallback are removed.
- Type guards: `weightEntriesOf`, `shownStreakFreezes`, `fiberTargetOf` and `todayStepLogOf`
  read a value only when it is a number (a decimal stays, a String is "nothing stored");
  before, a cast threw or a decimal was dropped.
- The Diet chart (generation and PDF) reads the fiber target through `fiberTargetOf`. Measured:
  nothing in `lib/` or the cloud schema writes `fiber_grams`, so every profile reads 30 and the
  old `.toInt()` copies agreed on every real value; the change removes a second copy of the
  rule, pinned as presence only.
- `StatSnapshotService.latestWeightForTest` (test seam over `_latestWeight`, which both
  snapshot writers call).

New tests: `test/core/coach_parity_shared_rules_test.dart` (the rules' edges: slot cases, the
strip week across Sunday 23:59 / Monday 00:00 IST and a month end, weight 0 / no date / a String
weight, decimal values; one presence pin for the Diet chart copies), `test/home/weight_last_readers_test.dart`
(the sheet's "LAST:" line rendered, and the stat snapshot's `weight_kg`, on a same-day pair, a 0
weight on a later day and a back-dated weigh-in), and in the snapshot test: the meal groups of the
provider and the coach agree, the Profile tile's steps (today's row; the legacy keys alone are
"no data"), a single-digit PR date is padded, and the trim keeps `targets_are_default`.

Mutations of the folds (each applied once, marker count 1, run against the named files under
Asia/Kolkata, the file restored):

| Mutant | Tests red |
|---|---|
| F01 the label overrides the stored type | 1 |
| F02 the provider's old grouping | 1 |
| F03 the step row read as an int only | 1 |
| F04 the Profile tile on the device clock | 1 |
| F05 the Profile tile's legacy keys back | 1 |
| F06 the freezes read as an int only | 1 |
| F07 a weight read as an int only | 2 |
| F08 a weight of 0 kept | 2 |
| F09 a row with no date kept | 1 |
| F10 the fiber target truncated | 1 |
| F11 the old fiber cast (a String throws) | 1 |
| F12 the Diet chart's own fiber copy | 1 (presence pin) |
| F13 the sheet's old reader | 2 |
| F14 the sheet takes the first entry | 2 |
| F15 the stat snapshot's old `created_at` rule | 2 |
| F16 the strip week starts on Sunday | 2 |
| F17 today on the device's calendar day | 1 |
| F18 a PR date unpadded | 1 |
| F19 `targets_are_default` out of the keep set | 0 on the first run: EQUIVALENT. The trim removes the biggest field and stops once that is under 60 characters, so a bool is never cut. The keep entry stays as a guard against a change to that floor and is pinned as presence (re-run: 1 red) |
| A: the supplements rule given `pro: true` (seat A's question) | 1 (`diet_supplements_writer_to_reader_test.dart`, "every missing clause omits the key", the not-PRO row): verified clean, no change |

Delta seat on the fold commit (a52c8cbd): two more survivors, both closed by tests:

| Mutant | Tests red |
|---|---|
| D01 today's step row with a String count read as 0 (Profile shows "0", not "no data") | 0 on the seat's run; 1 after the test (`coach_parity_shared_rules_test.dart`) |
| D02 the weight sheet's profile weight overriding the latest weigh-in | 0 on the seat's run; 1 after the test (`weight_last_readers_test.dart`) |

Also checked by the delta seat and recorded: the streak walk and the clamp migrator read the freeze stock with `?? 0`
(the stock's own writers' default, b3d8f9) while the shown rule says 1; "nothing stored" lasts only until the first
weekly credit, which fires once the restore settles, and the walk spends nothing before it, so the two defaults never
meet a decision. The Diet chart's fiber read rounds (27.5 -> 28) where it truncated; unreachable today because nothing
writes `fiber_grams`.

The meal-groups test first failed on the provider side for a test reason: the Nutrition tab
shows the SELECTED day (`selectedDateProvider`, real now by default) and the test clock is
another day; the test selects the test day as the date pager would.
