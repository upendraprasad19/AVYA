---
reviewed_at: 2026-12-21T22:48:00+05:30
staged_against: e1fd407b2 (diff ce7a88134..e1fd407b2, PR 589)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink]
findings_count: 5
verdict: accepted
---

# Code Review — as2b2-weight-direction (e1fd407b2)

No P0, no P1. One P2 (tone, already on the founder's list, blocks the flip, not the merge), four P3.

## Finding 1 — P2 — tone / false comfort on the two fast lines
- **file:line:** lib/core/copy/captains_log_copy.dart (`weightFastDownDetail`, `weightFastUpDetail`, ~lines 62 to 68); shown by lib/features/profile/services/captains_log_text.dart `_noPattern` weightDirection arm.
- **claim:** A reading is fast only with a usable trend (at least 4 weigh-ins in each half, two or more weeks) and a rate above 1.5% of weight a week. "Often water or a change of scale." is a claim the data cannot support for a rate held across two halves, and it comforts before it cautions. The app takes sign-ups from age 13 (`lib/core/utils/age_floor.dart:8`) and the entry has no age, BMI or underweight gate. Concrete input: a 14 year old at 45 kg, 8 weigh-ins, down 0.8 kg a week reads "Down more than 1.5% of your weight a week. Often water or a change of scale. If it goes on, check that you are eating enough." Beside a known "Going down about 0.6 kg a week" (a rate just under the limit) the gold STRONG READING chip can read as endorsement of the loss.
- **verification:** read the copy and the text arms; `grep -rn "kMinAgeYears" lib`; no `age`, `bmi` or `underweight` in captains_log*.dart or the provider (`grep -n` over the diff). Not run on a device.
- **suggested-fix:** keep it dark; the plan already lists these words under OQ-AS2. Before the flip: drop "Often water" from the fast-down line (keep the plain fact and the eating line) or gate the weight entry on age and BMI; decide whether the quality chip should show on "Going down" for an underweight profile.
- **status:** fixed. Both fast lines lost "Often water or a change of scale"; down keeps the eating line, up says how weigh-ins compare best. The entry stays a plain reading of the user's own weigh-ins without an age or BMI gate: it proposes nothing, and the gates of the design belong to proposals (AS4a). Whether the quality chip may stand beside "Going down" for an underweight or under-18 profile is a founder question on the word list, asked before `enable_captains_log` flips.

## Finding 2 — P3 — writer_reader_drift (comment) — a stated rule the diff made false
- **file:line:** lib/features/profile/services/one_forecast_flag.dart:15-16 ("While OFF every forecast site ... never creates `goalForecastProvider`").
- **claim:** With `enable_captains_log` ON and `enable_one_forecast` OFF the provider IS created (captains_log_provider.dart:73; the diff's own test `test/profile/captains_log_profile_row_test.dart:133` asserts `c.exists(goalForecastProvider)` is true). The plan's D1.3 listed this file ("~16, ~20") as a place to change; the diff does not touch it. The same plan list named `coach-one-rule.md` ("gets a `none:` note"); that file is not in the diff either (athlete-state.md carries the sentence instead).
- **verification:** `git grep -n "never creates" e1fd407b2 -- lib` shows the line; `git diff --stat ce7a88134 e1fd407b2` has neither file.
- **suggested-fix:** reword the flag file header to "every forecast SITE ... the Captain's Log (its own flag) reads the trend only"; add the `none:` row or drop it from the plan.
- **status:** fixed. The flag's header names the Captain's Log and its own flag. The plan's `none:` note is replaced by a sentence in athlete-state.md, because coach-one-rule.md has rows for tools and functions only.

## Finding 3 — P3 — a line that is incomplete for an input that reaches it
- **file:line:** lib/core/copy/captains_log_copy.dart `weightNeedsMore`; the cause is lib/core/utils/weight_trend.dart (the centre-gap test, `gap < kWeightTrendMinCentreGapDays`).
- **claim:** At windows of 20 to 22 days (goal set 20 to 22 days ago) a user who meets all three stated bars still gets "Needs weigh-ins spread over the last 21 days: four days in the first half, four in the second, one in the last week." Input (ran it): window 21, a weigh-in every day except the last 3 days: early 10, late 8, last weigh-in 3 days old, centre gap 9.0, confidence `low`. The unstated cause is the 10 day gap between the two middle days.
- **verification:** a probe test in the seat folder (`test/seat/probe_test.dart`), output `A conf=low early=10 late=8 gap=9.0 [Needs weigh-ins spread ...]`. Daily weigh-ins miss the bar only inside these windows (at 24 days the same pattern gives gap 10.5).
- **suggested-fix:** none needed to merge; the next weigh-ins fix it within 1 to 3 days. Say "spread across" is the closest the text gets; optionally widen the text for windows under 23 days.
- **status:** fixed. The line now says "spread well" and "at least": the three bars are needed, not always enough.

## Finding 4 — P3 — comment overstated (no wrong output)
- **file:line:** lib/features/profile/services/captains_log.dart (`windowTooShort`, doc: "Under this many days not even daily weigh-ins give a usable trend: the two halves' middle days are half the window apart"), and athlete-state.md "Under a window of 20 days ... not even daily weigh-ins".
- **claim:** True for daily weigh-ins, but the gap is between MEDIAN weigh-in days, so bunched weigh-ins reach a usable trend in a 14 day window. Input (ran it): window 14, 4 weigh-ins on the first 4 days and 4 on the last 4: confidence `medium`, gap 10.0, rate -0.7, line "Going down about 0.7 kg a week ... over the last 14 days". Nothing printed is false; "about three weeks" is a typical wait, not a floor.
- **verification:** same probe, line `B conf=medium gap=10.0 rate=-0.7`.
- **suggested-fix:** none, or word the comment "daily weigh-ins".
- **status:** fixed. The comment and athlete-state.md speak of daily weigh-ins and name the bunched case.

## Finding 5 — P3 — behaviour change on an arm the type allows but nothing reaches
- **file:line:** lib/features/profile/services/captains_log_text.dart `_noPattern` (proteinMeal arm).
- **claim:** Base: any non-training, non-logging noPattern fell to `foodsNoPattern`. Now `proteinMeal` returns `proteinNoneShort`. `proteinMealEntry` (captains_log.dart) never returns noPattern, so no input reaches it. Also `entry.reading! as LoggingDaysReading` is safe only because `loggingDaysEntry` sets a reading for every noPattern (it does).
- **verification:** read both functions.
- **suggested-fix:** none.
- **status:** no change. The arm is unreachable and its comment says so; the exhaustive switch needs a value, and the entry's own sentence is the least wrong one.

## Founder triage notes
The same seat read the fixes (`32029fbe2`, head `c7fb17573`, GitHub green on it, the plan-generator sweeps included): no new finding, no false sentence for any input that reaches it, advice to accept. It read; it ran no test on the fixes. Accepted by the author under the founder's delegation (2026-12-16). Open for the founder before `enable_captains_log` flips, not before this merge: the quality chip beside "Going down" for an underweight or under-18 profile.

## Tuning entry
- **2026-12-21** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none (a stated-rule sweep of the comments that name a provider's creation rule, one_forecast_flag.dart, was the one miss the plan's own list had caught).

## Seat notes

Result lines:
- C1 PASS with notes. `captainsLogProvider` (autoDispose) watches `goalForecastProvider` (keepAlive), which watches token, profile, `weightHistoryProvider`, restore tick; the rollover observer invalidates it (day_rollover_service.dart:482). Followed: weigh-in (via `weightHistoryProvider`, same invalidators as Home), goal change (profile; `goalChangeDayKey`), units (the `select`, mutant 4 dies), account switch (token, test), new day (observer). `retryCaptainsLog` invalidates weigh-ins, forecast, history, log: mutant 5 dies. Staleness of a weigh-in written by a path that never invalidates `weightHistoryProvider` (health import with Home unmounted) is the existing Home-chart behaviour, not new.
- C2 PASS. With `enable_captains_log` OFF nothing in the diff is reachable: `captainsLogProvider` is read only by the screen (grep), the screen is behind the flag. With it ON and `enable_one_forecast` OFF, the six sites still ask the flag before any `ref.watch(goalForecastProvider)` (read each: one_forecast_line, subscription_section, nutrition_targets, home_weight_trend_card, journey/nutrition/viewer through `oneForecastOr`). The one visible change: the view record now carries `trend`, so with the forecast flag ON the readers also rebuild when only the trend moves (dark path). The provider stays alive after the Log closes (Finding 2 is the stale comment).
- C3 PASS with notes. `weightMovementOf`: order unknown, fast, steady, down, up; `> limit` fast, `<= 0.1` steady, so a value equal to either limit takes the calmer name; toward the goal this matches `goalForecast` (`<=` at goal_forecast.dart:212-213), tests pin it. NaN or infinite cannot reach it: `weightTrend` drops non-finite weights and the gap is positive. The floor is 0.1 kg a week (the brief says 0.05; the code and the plan say 0.1). Rate is rounded to 3 decimals, so a down or up rate is at least 0.101 kg: prints 0.1 kg or 0.2 lbs, never "0.0". lbs: 0.4 kg is 0.9 lbs, no contradiction found. Findings 3 and 4 are the only sentence issues; the fast lines say "of your weight", true for the trend line's weight.
- C4 PASS. goal_change_patch.dart only loses a const and gains an import plus `export ... show kLbsPerKg`; `goalChange`, `resolveFieldKg`, the stamp rule and the coach's switch path are not in the diff. The two other users of the symbol (lines 106, 112) read the same value.
- C5 FINDING 1 (P2). No target, date or verdict anywhere on the entry (grep of the copy). Under 18, underweight, fast loss: see Finding 1.
- C6 PASS with note. One new definition (`weight_units.dart`, 2.20462, the value that was in goal_change_patch.dart); the only new use is captains_log.dart:221. No site was replaced. Second copies remain, by the plan's design, at target_weight_check.dart:300, goal_change_copy.dart:15, edit_profile_screen.dart:307 and 313, body_stats.dart:12, same number today, no gate holds them equal.
- C7 DONE, see mutants below. No wrong-reason green found in the files I mutated; the one soft spot: the provider test's "restore" step invalidates `weightHistoryProvider` itself next to the tick bump (it proves the chain through Home's invalidation, as its comment says, not the tick alone).
- C8 PASS with Findings 2 and 5. `docs/sot_registry.yaml` has no `line_range` on any file the diff changes (greps by file name; the one edit is a prose `semantic:`); no cite of the form `<changed file>:<line>` exists outside plans, closed issues and old diagnoses. Naming rows, ship-dark entry, profile CLAUDE.md, athlete-state.md, OI-299/OI-705 text read and consistent with the code, except Finding 2 and the plan's unfulfilled `coach-one-rule.md` note. Rule 25: no coach tool or function states a weekly weight rate (grep of supabase/functions for kg-per-week phrases found none). Repository pattern: the provider reads `UserRepository.instance`. No new font or widget. Days are IST (trend keys).

Mutants (in the seat copy only; each restored from the worktree after its run):
1. captains_log.dart `windowDays: to.difference(from).inDays + 1` -> `... .inDays` : captains_log_test.dart 5 red.
2. captains_log.dart `windowDays < 2 * kWeightTrendMinCentreGapDays` -> `<=` : captains_log_test.dart 1 red.
3. captains_log_text.dart deleted the `CaptainsLogState.noPattern when entry.kind == weightDirection => null` chip arm : captains_log_test.dart plus captains_log_screen_test.dart, 2 red in total (two screen tests were the names I saw; I did not separate which file held which).
4. captains_log_provider.dart deleted the `ref.watch(userProfileProvider.select(...))` line : captains_log_provider_behavioral_test.dart 1 red.
5. captains_log_provider.dart deleted `ref.invalidate(goalForecastProvider);` from `retryCaptainsLog` : captains_log_screen_test.dart 1 red.
6. captains_log.dart `roundChange(rate.abs() * ...)` -> `roundChange(rate * ...)` : captains_log_test.dart 4 red.
7. (beyond the cap of 6, disclosed) weight_trend.dart: steady test moved before the fast test : weight_trend_test.dart and goal_forecast_test.dart all green. Equivalent for any trend weight above 6.7 kg (1.5% of it is then above 0.1), so not a coverage gap.
Baselines before mutating: weight_trend_test.dart 34 pass; captains_log_screen_test.dart 11 pass.

Not done:
- No run of `flutter analyze`, the gate loop, the full suite, or the contract tests other than the six files named above (brief allows no other dart/flutter command).
- Did not run `athlete_state_registry_test.dart`, `one_forecast_flag_off_identity_test.dart`, `goal_forecast_view_test.dart`, `captains_log_profile_row_test.dart`, the signed-out rebuild test (read only; GitHub is green on e1fd407b2).
- Did not check the blast-radius tier of the new files (`weight_units.dart`, `weight_trend.dart`) against `docs/blast_radius.yaml` (no dart allowed; read the glob list only).
- Did not verify on a device or with a real Hive restore; no test of Health Connect weigh-in arrival while Home is unmounted.
- Did not read `docs/plan-reviews/as2b2-weight-direction.md` beyond its header, nor the test diffs of `captains_log_test.dart`, `goal_forecast_test.dart`, `goal_forecast_view_test.dart` line by line.
- Did not check `supabase/` Deno tests (no server change in the diff).
