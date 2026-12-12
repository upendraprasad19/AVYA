# Landing 3b plan v4: the coach's numbers are the screens' numbers (OI-538 ruling (c), OI-536)

Branch `coach-parity-l3b`, based on Landing 3a (`coach-parity-l3a` at c3a366cd, not yet merged; it adds
`lib/core/utils/calendar_day_status.dart`, and its amendment makes the visible strip `WeeklyCalendar` draw it). Client only: no Edge Function, no migration,
no deploy. `SB` = `lib/features/ai_coach/services/ai_snapshot_builder.dart` (line numbers on c3a366cd).

## Round 3 folded (v3 -> v4)

Round 3: converged (no P0 / P1); 5 P2 folded: N4 `meals_today` groups a null or empty `meal_type` under `snacks`
(the list the user sees does that: the row is shown, so the coach sees it too) and keeps no `nlog_` prefix filter
of its own (it reads the same rows `totalMacrosForDate` reads); N7 `purchase_literal_inventory_test.dart:52` counts
one more `PurchaseMode.current` reader (3 -> 4, with the snapshot named); N9's tie-break is `updated_at_ms`, then
`created_at`, then the Hive key (box order is not an order); the weight-log sheet (`weight_log_sheet.dart:58`) calls
the same `weightEntriesOf`; `todayStepsOf` and `weightEntriesOf` live in `lib/core/utils/` (no core -> features
import); OI-548's note names the contradiction the coach sees today (`recent_pr_*` from the weight-only `is_pr` vs
the new `personal_records` list).

## Round 2 folded (v2 -> v3)

Round 2: no P0 / P1; 7 P2, 4 P3 and an uncovered-keys list. Folded: the fourth PRO read (`dietSupplementsActive`) and
why `isPro()` (section 1); N8's day and dropped legacy branch; N3's balanced-on-fallback pin; N4's citations and
named raw facts; N6's `rowFor` identity and two test cases; N2's cast and test lines; `targets_are_default` in the
keep set; and two new items from the uncovered list, N9 (`latest_weight`) and N10 (clock). Open questions answered
by the author: the kill-switch path enforces the same way; the provider's schedule service is the singleton; a
saved-meal row is written with no `date` (`nutrition_write_service.dart:895-918`).

## Round 1 folded (v1 -> v2)

All eleven round-1 findings checked against the code; each is folded below. F2 (the visible strip is `WeeklyCalendar`,
which had its own chain) was a defect of Landing 3a: 3a's amendment (commit c3a366cd, reviewed as 3a's round 6) makes the widget draw `calendarWeekProvider`'s status
(and the rule now follows Train's week list: a past, not-done, non-rest day is missed whatever its status), so in 3b "Home's strip" is the one rule for the
banner, the visible strip and the coach.

## 0. Scope and what is NOT here

Ruling (c): a snapshot number comes from the screen's own function, or is a raw fact named as one. Not here:
- `cadence.*`, `current_rank.total_workouts`, `next_rank.*`, `eta_next_promotion`: the rank ETA; rulings (e)/(f)
  change the rank rule: Landing 4.
- Server texts (`captain_manual.ts`; `getExerciseHistory.ts:10,89` and `getPRTimeline.ts:112` say
  "snapshot.personal_records keys"): Landing 3d, right after 3b. Until then an old text reading the new List still
  sees each PR's `exercise` name in every element, so it names real exercises; it can no longer read a kilo value
  off a key, which is the point.
- `recent_pr_*` / `pr_timeline_summary` follow the stored weight-only `is_pr`: OI-548. Reports' sliding week: OI-547.

## 1. One PRO read (F4)
`buildAiContext` reads PRO ONCE at the top: `final isPro = SubscriptionService.instance.isPro();` (it runs
`_enforceEntitlementInvariants` once, then returns `proStateSnapshot()`, the value `subscriptionInfoProvider.isPro`
reads, `profile_provider.dart:605-607,623`). That one value is passed to N2, N3, `_getSubscriptionState` (`tier`) and
`_getSwapsLeftForLookahead`, and to `dietSupplementsActive` (SB:171-176, today a second `proStateSnapshot()`, r2 F1);
`_dietStrategyTargets`' `proStateSnapshot()` read goes with N3. Source pin: the builder contains exactly one
`isPro()` and no `proStateSnapshot()`. Why `isPro()` and not the provider's `proStateSnapshot()` (r2 F8): the builder
runs once per coach message and used to enforce in its tier read; enforcing once first and then reading keeps that,
and every key then agrees on the post-enforcement value. With the kill switch closed `isPro()` takes the legacy path,
which applies the same enforcement inline (`subscription_service.dart:414-419`).

## 2. Merge-safe keys (F1)
The daily push is merged on the server with `{...existing, ...incoming}` (`daily-snapshot/index.ts:734`,
`snapshot_merge.ts:22-27`), so a key the client OMITS keeps the same day's earlier value. Every key this landing
adds or may blank is therefore always EMITTED: `targets_are_default` is `true` or `false` on every push; on fallback
`daily_targets` and `daily_calorie_target` are an explicit `null` (both server readers treat `null` as no target:
`protein-gap-alert/index.ts:226-233` `typeof === "number"`, `morning-alert/message.ts:66` falsy). Test: run the
pushed maps through a Dart mirror of the merge (fallback push, then a real push; and the reverse) and assert the
stored row's targets and flag. (A Deno test of `mergeSnapshotJson` with the two literal shapes as well.)

## 3. Items

### N1. `current_streak_days` = Home's streak
- Today: SB:212-213, stored value, else `weeks * 7`. There is no `progress.current_streak_days` (F11).
- Home: `StreakNotifier.build` -> `WorkoutRepository.instance.currentStreak()` (pure, `consume: false`).
- Change: call `currentStreak()` ONCE in `buildAiContext` and reuse it wherever the builder needs the streak
  (it already calls it at ~SB:1674 for the rank block: one walk, one value). `weeks * 7` goes.
- Reader: `morning-alert/message.ts:18` (yesterday's push: the number Home showed then). `streak-guardian` reads the
  column, not the snapshot (`index.ts:132,308`).

### N2. Streak freezes = Home's badge (F3, F10)
- New pure `lib/core/utils/streak_freezes.dart`: `int streakFreezeCap({required bool isPro})` (3 / 1) and
  `int shownStreakFreezes(Map? progress, {required bool isPro})` (`(progress?['streak_freezes_available'] as int?) ?? 1`,
  `clamp(0, cap)`: the same `as int?` cast as Home, r2 F9).
- `StreakFreezeNotifier.build` calls it with `ref.watch(subscriptionInfoProvider).isPro` (the literal watch stays in
  the class, so `reactive_subscription_three_sites_test.dart` H-3a/H-3b keep passing); `streakFreezeMaxProvider`
  calls `streakFreezeCap(isPro: ref.watch(subscriptionInfoProvider).isPro)`.
- The Profile record sheet (`rank_service_record_sheet.dart:205-211`, `?? 0`, unclamped, its own cap) calls the same
  function: one rule on both screens that show freezes (app-vs-app, but the function is being made here; one line).
- Snapshot: `streak_freezes_available = shownStreakFreezes(progress, isPro: isPro)`, new `streak_freezes_max`.
- Repoint (never loosen): `streak_freeze_value_clamped_on_read_test.dart:41-71` pins the clamp and cap in the pure
  function AND that the notifier calls it; new `test/core/streak_freezes_test.dart` (fresh 1, PRO 3, restored 8 ->
  3, lapse 3 -> 1, negative -> 0). `snapshot_keys_test.dart:372-395`: the stored-2 free case becomes 1; "progress missing" (`:384-387`)
  and "key absent" (`:390-393`) become 1.

### N3. Nutrition targets = the one resolver (F1, F5, F6, F7)
- `final t = resolveNutritionTargets(profile, strategyEnabled: DietStrategyFlags.enabled, pro:
  DietStrategyFlags.enabled && isPro)` (Home: `home_provider.dart:613-626`).
- Not fallback: `daily_targets = {calories, protein, carbs, fat}` each `.round()` (every screen rounds all four:
  `today_workout_card.dart:106-109`, `nutrition_screen.dart:337,441,448`, `diet_plan_screen.dart:531-534`);
  `daily_calorie_target = t.calories.round()`; `targets_are_default: false`.
- Fallback (no complete pack and no recompute inputs, including a PARTIAL pack with no inputs): `daily_targets:
  null`, `daily_calorie_target: null`, `targets_are_default: true`. A DELIBERATE difference from the screen, which
  shows the 2400 / 184 / 280 / 80 placeholder: the coach must not present a placeholder as the user's target, and
  the two server jobs must not act on it (protein alert against 184 g; "you nailed your calorie target"). 3d's
  manual line: `targets_are_default` true = the app shows a generic placeholder because the profile is incomplete;
  ask them to finish it. Named in `docs/snapshot_contract.yaml` and `lib/features/ai_coach/CLAUDE.md`.
- `profile.diet_strategy` / `diet_strategy_label` from `t.strategy` (flag on only; on fallback `t.strategy` is
  balanced, as today's incomplete-pack branch gives, pinned by a test). `_dietStrategyTargets` deleted. Age in the
  recompute uses `DateTime.now()` in the resolver, for Home and the snapshot alike.
- `today_nutrition.fiber_target_g` = the Nutrition provider's rule, extracted as `fiberTargetOf(profile)`
  (`(profile['fiber_grams'] as num?)?.toDouble() ?? 30`) next to the resolver, called by
  `nutrition_provider.dart:330` and the snapshot (rounded).
- Repoints: `diet_strategy_targets_writer_to_reader_test.dart:181-316` (key set kept, values rounded; the
  fractional-pack case expects rounded), `:478-498` (partial pack, no inputs: `daily_targets` is null and the flag
  true; the Map cast goes); `diet_strategy_raw_target_reader_pin_test.dart:36` (drop the builder's allow-list
  entry); `ai_snapshot_builder_only_test.dart:196-228,272-295` (tdee-only profile: fallback -> null + flag; the
  `weeks*7` case goes); `docs/sot_registry.yaml:1962` and `scripts/check_hive_map_field_drift.dart:366` comments
  that cite `_dietStrategyTargets`. `snapshot_contract_consolidated_test.dart:337-343` greps the literal keys: they
  stay literal in the map.

### N4. Nutrition totals = the screens' sum and rounding (F10, F11)
- `today_nutrition` and `yesterday_calories`: `NutritionReadService.instance.totalMacrosForDate(day)` (skips
  `is_saved_meal`), `.round()`, days from `nowWall()` (yesterday used `DateTime.now()`).
- `nutrition_trend_7d`: each day's bucket = `totalMacrosForDate(day)` rounded (was a sum of per-row `.toInt()`, so
  today's bucket could differ from `today_nutrition` by a few kcal; the history screen rounds the sum).
- `meals_today`: per-meal `.round()` (the list the user sees: `todays_meals_card.dart:149`; history:
  `history_day_sheet.dart:142`) and the day from `nowWall()`. A row with a null or empty `meal_type` goes under
  `snacks`, as the card shows it (r3); no `nlog_` prefix filter of its own.
- Fiber, carbs, fat and protein come from `totalMacrosForDate` with calories; `water_ml` reads the same
  `water_ml_<day>` key the Nutrition provider reads (`nutrition_provider.dart:409`) and `urine_status` is a raw fact.
- Re-run and repoint where the rounding shows: `ai_snapshot_building_behavioral_test.dart:43-147`,
  `nutrition_trend_7d_snapshot_test.dart`, `coach_vs_screen_meal_log_parity_test.dart:530`.
- A real saved-meal row carries no `date` (`nutrition_write_service.dart:901-915`, `sync_nutrition.dart:989`), so
  the saved-meal skip is latent today: the test seeds a synthetic dated saved-meal row and says so; the rounding and
  the trend/today agreement are the tests that fail on today's code with real rows.

### N5. Personal records = the PR list (F9)
- `personal_records` = up to 8 `{exercise, value, date?}` from `WorkoutRepository.instance.loadAllExercisePRs()`
  (newest day first; Home shows 4 and "SEE ALL"): `value` = `pr.formattedValue`; `date` = `YYYY-MM-DD` from the
  DateTime's own y/m/d (it was parsed from an IST day string as a local date), omitted for the `DateTime(2020)`
  no-day sentinel (a real 2020-01-01 log is indistinguishable; acceptable, the app has no 2020 data).
- Map -> List: `docs/snapshot_contract.yaml:170-176` (type list), the manifest in
  `ai_coach_repository.dart` `_snapshotContractKeyManifest` (`check_snapshot_contract.dart:60-79`), fixtures in
  `ai_snapshot_budget_trim_test.dart`, `snapshot_compaction_test.dart`, `hold_snapshot_block_behavioral_test.dart:217`
  stay valid (they only trim / compact); `exercise_personal_records_writer_to_reader_test.dart:84-93` repointed.
  The trimmer halves a List like a Map (`SB:424-435`).

### N6. `this_week_workouts` = Home's week strip (F2, F8)
- Extract the strip's week loop into a pure `stripWeek(Map<String, dynamic>? Function(DateTime) rowFor, DateTime
  now)` in `calendar_day_status.dart` (a function argument, so core/utils does not import a service; F11).
  `CalendarWeekNotifier.build` maps it to `CalendarDayData` (behaviour pinned by the provider test and 3a's widget
  test).
- `planned_this_week` = days with `isStripTrainingDay`; `completed_this_week` = days `completed`; `completed_today`
  = today's day `completed` (one rule in one snapshot; was a raw `workout_log` check, F8;
  `getContextualPrompts` (`ai_coach_repository.dart:211-218`) follows). `today_exercises` stays a raw fact. No
  invented 4.
- `rowFor` is `WorkoutScheduleService.instance.getScheduleForDate` in both (the provider's
  `workoutScheduleServiceProvider` returns that instance, `service_providers.dart:106-109`). Tests add today as an
  unfinished planned day and a Sunday/Monday boundary on the test clock.
- Repoints: `ai_snapshot_builder_only_test.dart:237-271` (fixtures to planned rows, expect the strip counts, 0 not
  4), `ist_now_double_shift_behavioral_test.dart:109-127,140-160` (schedule rows instead of bare `wlog_` rows; the
  IST window assertion kept).

### N7. What this build sells (F11)
`subscription.purchase_mode` = `PurchaseMode.current.wireName`; `razorpay` only: `subscription.list_price_inr =
{monthly, yearly}` from `AppConstants` (the paywall's base before any promo code). Nested in `subscription`, which
the merge replaces whole, so the omission is merge-safe. A web push and an Android push on one day overwrite each
other's `purchase_mode` in the stored row; the live chat body is always the current build's.
`purchase_literal_inventory_test.dart:52` gains the snapshot as a named reader (3 -> 4, r3).

### N8. `today_steps` = Home's steps (F10)
`TodayStepsNotifier.build` (`home_provider.dart:861-881`): the `step_log` row for `istTodayStr()`, else 0. The
snapshot adds the legacy `steps_today` / `steps_date` fallback and `DateTime.now()`. Extract
`todayStepsOf(Iterable healthValues, String todayStr)` into `lib/core/utils/today_steps.dart`; Home and the snapshot call it. The legacy keys are written in
the same health-sync write as the `step_log` row (`health_sync_service.dart:396-409`), so the fallback never changes
today's number in practice; Profile's biometric card keeps its own fallback (`profile_provider.dart:730-737`),
equal in practice for the same reason (noted, not an OI).

### N9. `latest_weight` = Home's weight history (r2 uncovered list)
- Today (SB `_getLatestWeight`): `type == 'weight_log'` rows only; the latest date wins on a strict `>`, so a
  same-date pair keeps the FIRST row in box order; `previous_kg` is whichever weight was latest before the last
  replacement in box order, not the second-newest entry.
- Home: `WeightHistoryNotifier.build` (`home_provider.dart:~660-680`): rows with `type == 'weight_log'` OR a
  `weight_kg`, non-empty date, sorted by date with `List.sort`, which Dart does NOT guarantee stable, so a same-date
  pair's order is undefined today; the chart's latest point is the last entry.
- Change: extract `weightEntriesOf(Iterable healthValues)` into `lib/core/utils/weight_entries.dart` (the provider's
  filter; sort by date, then `updated_at_ms`, then `created_at`, then the Hive key, so the later-written row of a
  same-date pair is last: the tie-break is now defined, r3); the provider, the weight-log sheet
  (`weight_log_sheet.dart:58`) and the snapshot call it. `current_kg` = last entry, `previous_kg` = the entry before it,
  `date` = the last entry's date; 0 / '' when absent, as today.
- Readers: `morning-alert/message.ts` reads the top-level `current_weight_kg` (the profile value, unchanged), not
  `latest_weight`; no server reader of `latest_weight` (verify at build).

### N10. The schedule reads use the wall clock seam
`_getTodayWorkout`, `_getYesterdayWorkout` (SB ~1197-1230) use `DateTime.now()`; Home and the strip use `nowWall()`.
Same instant in production; the test clock (and so every behavioural test) sees two different days. Change to
`nowWall()`. The 28-day / 7-day server-job windows (SB ~1156-1200) stay as they are: no screen shows them.

### Raw facts, named (r2 uncovered list)
- `total_workouts_done` (top level and `progress`): the stored count, the same key Profile and Train read
  (`profile_provider.dart:510`, `train_provider.dart:2977`): equal by construction.
- `current_streak_weeks`: stored, no screen shows it: a raw fact.
- `cadence.plan_target` (`days_per_week ?? 4`): Landing 4 with the rest of `cadence`.
- `targets_are_default` joins `trimKeepKeys` (r2 F4) so a trim can never drop it and let the merge keep an old flag.
- `personal_records` stays trimmable: for one day an old build's Map and a new build's List can both reach the stored
  row through the merge; no server code parses it.

## 4. Docs and manifests
`docs/snapshot_contract.yaml` and `_snapshotContractKeyManifest` (every new / changed key: `streak_freezes_max`,
`targets_are_default`, `personal_records` list, `subscription.purchase_mode` / `list_price_inr`),
`docs/naming_conventions.md`, `docs/sot_registry.yaml` (readers of the resolver, `currentStreak`,
`totalMacrosForDate`, `loadAllExercisePRs`, the freeze rule, the steps rule; ranges by script),
`lib/features/ai_coach/CLAUDE.md`, `lib/features/home/CLAUDE.md`, `lib/features/nutrition/CLAUDE.md` (fiber rule),
diagnose doc, closure yaml, plan-review record.

## 5. Size
New: `streak_freezes_max`, `targets_are_default` (~30 chars), `purchase_mode` / `list_price_inr` (~80),
`personal_records` 8 x ~70 (~560, trimmable). Measured again on 3a's heavy week.

## 6. Tests (behavioural, real Hive, each able to fail on today's code)
`test/contracts/coach_snapshot_numbers_behavioral_test.dart`: N1 (stored 9, walk 3 -> 3, equal to
`currentStreak()`); N2 (the five freeze cases + max); N3 (pack rounded, recompute, fallback null + flag, partial
pack no inputs, keto + PRO, flag off); merge (fallback then real, real then fallback); N4 (rounding: two rows of
0.6 kcal -> 1 in today, trend and today agree; synthetic saved meal skipped); N5 (reps, km and kg PRs with screen
text, newest first, 9 -> 8, no-day row without `date`, `jsonEncode` succeeds); N6 (moved, hybrid, completed, missed,
empty week -> 0; `completed_today` from the strip); N7 (each mode); N8 (legacy keys alone -> 0, equal to Home);
one PRO read (a source pin); N9 (a same-date pair: the later box row wins; a `weight_kg` row without the
type is counted; `previous_kg` is the second-newest); N10 (test clock on a day where `DateTime.now()` differs).
Mutants per item including mirror sides (fallback emits 0 / omits instead of null; the clamp removed; the cap
swapped; rounding removed; the saved-meal skip removed; Map shape kept; invented 4 restored; the flag omitted when
false).

## 7. Execution
Inline, one worktree (`coach-parity-l3b`, from `coach-parity-l3a` after its amendment commit), one writer.
