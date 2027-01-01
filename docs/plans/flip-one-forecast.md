# Switch on: one sentence about the goal date (flip of `enable_one_forecast`)

Programme: Captain's Log, wave 1 (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS1b). OI-711. Built dark by `docs/plans/athlete-state-as1b3.md`, whose Design 6 holds the first deletion list; the ledger's note (`docs/ship_dark_pending_review.yaml`, `enable_one_forecast`) holds the same one. Status: v3 (reviews 1 and 2 taken in, sections 7 and 8). Tier account. App only: no server change, no migration, no stored or synced value. Execution: inline, one worktree.

**One sentence.** Every place where the app works out when the goal is reached prints the ONE sentence of `goalForecastProvider`, the switch and the six older projections are deleted, and on the Profile tab the sentence stands once, on MY TARGETS. The Predictions text, written by the model for PRO users, stays a second forecast until AS6f; `athlete-state.md` says so.

**Goes in only after** `enable_goal_change_stamp` has flipped (the trend restarts on the day that stamp records) and the founder's word on the sentences (page "Captain's Log Switch-On", part 2, decision 2 and the Reports line of D5). The answer, on 2026-12-25: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page." Built and reviewed before that; merged after it.

## 1. What a user sees
| Place | Today | After |
|---|---|---|
| Nutrition, calorie card | "On track to hit 72kg by Mar 14 (~11 wks)", from the pace setting alone | the one sentence |
| Profile, MY TARGETS and its sheet | "At this pace, you'll reach 72 kg on Mar 14 (~11 weeks)" | the one sentence; the arrow and the tap only while a Cut or a Build is not reached |
| Profile, YOUR JOURNEY | "At this rate: ~6 weeks to goal", from the first and the last weigh-in ever | no line about the future (decision 2); "Lost 2.0kg in 4 weeks" stays |
| Reports, under the weight graph | a line judged on the weigh-ins inside the chosen range | the one sentence, whatever range is chosen |
| Photo viewer | the Journey card's line | the one sentence |
| Home, weight graph | "You've reached your goal weight!" by the graph's own rule | by the forecast: hidden for Maintain away from the target; the graph's own rule where there is no forecast and for Maintain on target |

New user, day 1: the date follows the chosen pace ("At your chosen pace you'll reach ..."). From two weeks of weigh-ins on, the sentence follows the real rate. Free and PRO alike.

## 2. Facts (main at 24910640e)
- F1 The switch is read in eight files under `lib/` beside its own: `dev_panel_screen.dart`, `home_weight_trend_card.dart`, `nutrition_screen.dart`, `weight_projection_callout.dart`, `nutrition_targets.dart`, `journey_timeline.dart`, `photo_timeline_viewer.dart`, `subscription_section.dart` (the tap of MY TARGETS).
- F2 `journeyTrajectory` answers `(trajectoryText, etaText)`. After the change nothing reads `etaText`: the Journey card draws `trajectoryText` only, the viewer drew `etaText` only.
- F3 `projectionCalloutKind`, `ProjectionCalloutKind` and `journeyEtaAllowed` have no reader but the callout and `journeyTrajectory`. `canProjectGoalDate` keeps one: `goal_forecast.dart`. `BmrCalculator.projectGoalDate` keeps one: the same file.
- F4 `ReportWeightTrendCard` hands `reportProjectionEntries(inRange)` to `WeightProjectionLine`; nothing else reads that function.
- F5 `forecastReachedOverride` (`goal_forecast_view.dart:118`) is true for reached, null for no forecast and for Maintain on target (the graph then asks `targetReached` itself) and false for every other kind, Maintain away from the target included.
- F6 The six places watch the provider only from their own build; the provider is rebuilt at the day rollover (`day_rollover_service.dart`), by the profile, the weigh-ins, the restore tick and the account.

## 3. What is changed
**D1. The switch goes:** `one_forecast_flag.dart` with `oneForecastOr`, the panel's row, button and method.
**D2. Nutrition:** `final projectionLine = ref.watch(goalForecastProvider)?.sentence;`. `_projectionLine` goes; the `profile` parameter of `_buildCalorieCard` stays (`FoodTypeTag` reads it).
**D3. MY TARGETS:** the provider arm alone. `_buildNutritionTargetsInner` loses `currentKg`, `targetKg`, `goal`, `pacePreference` and `_monthAbbr`; the tap gate keeps `targetKg` and `pacePreference` for the sheet and loses `currentKg`; `goal` goes from the sheet, the gate and the call (the sheet never read it). The sheet's `forecast` becomes required; its `projectGoalDate` call and both `forecast == null` arms go.
**D4. YOUR JOURNEY** draws the change so far and no forecast. `journeyTrajectory` becomes `String? journeyChangeSoFar({target, first, last})`, the first half word for word but for "1 weeks", which becomes "1 week", its `target > 0` gate included (a user without a target sees neither line, as today); the goal is no longer asked, so the card loses its `goal` parameter. `journeyEtaAllowed` goes. The empty line becomes "Log your weight to see your change" (the card draws no trajectory any more) and is drawn only while there are no two weigh-ins to compare (`journeyEndsOf` null): somebody who logs every day and holds a steady weight is not told to log. Two weigh-ins less than four days apart: neither line, as intended.
**D5. Reports:** the card's footer is `const OneForecastLine()`; `profile` stays for the graph's target. `weight_projection_callout.dart`, `projectionCalloutKind`, its enum and `report_projection_entries.dart` go. The range no longer changes the sentence: decision 20 ("one sentence on every surface", 2026-12-19) replaces W8 and W9 of 2026-12-07 for this line (`docs/plans/web-obs-reports-weight-graph.md`). What W9 guarded against, a date from a rate over many months, cannot happen: the forecast reads the last 27 days. The founder is asked this in the same answer as the sentences, not only told.
**D6. Photo viewer:** the provider's sentence; the local `ends` goes. The sentence can take two lines, or three on a narrow phone, where the height rule counted one. So the rule is given the real height: `photoTimelineGraphHeight(bodyHeight, sentenceHeight: h)`, where `h` is laid out by a `TextPainter` with the ambient `DefaultTextStyle` merged with the drawn style (it carries the line height; the drawn style alone measures 8 to 30 percent low), the width inside the padding and the phone's text scale, in the `LayoutBuilder` that is there already; 396 becomes 384 (the rows without the sentence, plus the photo's 200) + `h`. No sentence: 0. The painter lives in the viewer's file; `photo_timeline_view.dart` stays arithmetic. The graph's floor of 146 px stays, so the photo is under 200 px on a body below `530 + h`: the comment says that rule instead of "never".
**The block has to fit.** At twice the text size the longest sentence takes four or five lines, and a short body would overflow. The viewer hides the graph and its sentence today on a body under 520 px; that number counts one line of 13 px. It becomes `max(520, 507 + h)`: every further line asks for as much more body. What is hidden is the block that is hidden on a short phone already; the sentence stands on MY TARGETS. The sentence is never cut off in the middle.
**D7. Home:** `reachedOverride` is `forecastReachedOverride(view.forecast.kind)` or null, without the closure. `weight_trend_chart.dart` prints `kGoalReachedSentence` instead of its own copy: the constant moves to `lib/core/copy/weight_callout_copy.dart`, because only the view may import `goal_forecast.dart` (the import scan of `athlete_state_registry_test.dart`).
**D8. Nothing else moves.** After a sign-in on a new phone the sentence follows the pace setting until the weigh-ins are back, then the trend; Nutrition did the same. The sentence, its kinds, its bars and the provider are not touched.

**D9. What the analyzer would stop.** Imports and locals that become unused go with their code: `bmr_calculator` and `target_weight_check` in `nutrition_screen.dart`; `target_weight_check` in `photo_timeline_viewer.dart`; `home_provider` in `dev_panel_screen.dart`; `bmr_calculator` in `profile/screen.dart`; the callout file's `export` of `maintain_as_of.dart`. Comments that speak of the switch or of a deleted function are rewritten: `goal_forecast_provider.dart`, `goal_forecast.dart`, `day_rollover_service.dart`, `one_forecast_line.dart`, `target_weight_check.dart` (also the docs of `canProjectGoalDate` and `targetReached`), `weight_callout_copy.dart`, the Nutrition card's "one-line readout". The test fixture's import of `flutter_test` goes with `useOneForecast`.

## 4. Tests
| File | What happens |
|---|---|
| `one_forecast_flag_off_identity_test.dart`, `one_forecast_legacy_slices.json`, `report_projection_entries_test.dart` | deleted: they hold only code that goes |
| `maintain_weight_callout_behavioral_test.dart` | deleted after its unique proofs have moved: the pure group (`parseDateKeyUtc`, `maintainAsOfSuffix`, the 7 days) and the IST cases to the new `maintain_as_of_test.dart`; the longest Maintain line on a 320 px card to `one_forecast_sites_test.dart`, through `OneForecastLine` |
| `report_weight_trend_card_test.dart` | the three cases of W8 and W9 become one: the same sentence for every range, from the provider; the helpers that read `WeightProjectionLine` go |
| `target_reached_one_rule_test.dart` | group 3 runs the same table through `goalForecast` and `forecastReachedOverride` (reached exactly where the one rule says so); the slices of the deleted functions go |
| `projection_gate_single_source_test.dart`, `journey_trajectory_test.dart`, `target_weight_check_test.dart` | rewritten for `journeyChangeSoFar`: the sweep keeps the change text, loses the date text |
| `one_forecast_sites_test.dart`, `one_forecast_profile_screen_test.dart`, `one_forecast_nutrition_screen_test.dart`, `test/helpers/one_forecast_fixture.dart` | the OFF halves, `useOneForecast` and every line that sets the flag go; the ON halves stay for all states |
| `forecast_sentence_test.dart` | the pin of two literals goes with the second literal; it reads the moved constant |
| `captains_log_provider_behavioral_test.dart` | its flag line goes |
| `athlete_state_registry_test.dart` | the row of the forecast without the switch; a scan for the bare names `projectGoalDate` and `canProjectGoalDate` (as `formulaNameMentions` matches a name: no letter, digit, `_` or `$` beside it, comments stripped), each with its own list of allowed files: its definition and `goal_forecast.dart`. "The scan is live" cases: a call, a tear-off, an alias, a name with a line break before the bracket |
| `photo_viewer_goal_drawing_test.dart` | the height table for a sentence of none, one, two and three lines; the body from which the block is drawn |
| `photo_timeline_viewer_test.dart` | "the prediction uses the real first and last weigh-in" becomes "the prediction is the provider's sentence" (the harness takes the provider's value) |
| `goal_forecast_provider_behavioral_test`, `goal_forecast_view_test`, `captains_log_profile_row_test`, `meals_by_day_on_screen_test` | no change of their own; they import the fixture |

New: on the Profile tab, with a calorie and a protein target stored, each state of `kOneForecastStates` prints its sentence exactly once, and none prints nothing. The viewer, with the longest sentence, in the test font: the graph's height is `640 - 384 - h` with `h` read from the drawn `Text`, at 360 x 640 and 320 x 640 (a photo of 200 px or more, alone, passes with the width measured wrong); at twice the text size, bodies 520 to 800 px high and 320 to 430 wide, nothing overflows, and the block is drawn exactly from `max(520, 507 + h)` on. No scan for the words "you'll reach": any rewording passes it.
The 17 test files that draw one of the six screens run before the push.
Mutants on a copy: each site back to nothing, the tap gate, the reached row, the sentence's height left out or counted as one line, the width without its padding, the empty line of the Journey card, each new row of the scan, the fit rule without `h`, the painter without the ambient style.

## 5. Documents
`athlete-state.md` (the sentences "off until the flip"), the CLAUDE.md files of profile, home, nutrition and onboarding, `sot_registry.yaml` (`goal_target_weight_agreement`, `weekly_report_data`, `weight_logs`, `hold_week_identity` and every cite that moves), `naming_conventions.md`, `blast_radius.yaml` (the flag's rule goes), `functionality-flow.md`, the ledger entry to `resolved:` with its `flip_review_record`, OI-711 closed with what it asked.

## 6. Way back
A revert of the one commit. No stored value depends on it. The panel's switch is gone, so there is no other way back.


## 7. Review 1 (13 points: 0 P0, 4 P1, 6 P2, 3 P3)
| Point | Answer |
|---|---|
| P1-1 the test list was wrong or incomplete | section 4 is a table, file by file |
| P1-2 proofs lost with the callout's test | moved, not deleted |
| P1-3 the photo's height | the rule gets the measured height (D6) |
| P1-4, P2-2 four wrong facts | corrected: F5, D2, D7, the Predictions text |
| P2-1 Reports and W9 | decision 20 replaces it, and the founder is asked (D5) |
| P2-3 unused imports, parameters, comments | D9, D3, D4 |
| P2-4 items of the first deletion list left out | section 4, D9, section 5 |
| P2-5 the Journey card's empty line | D4; the founder's answer is quoted before the merge |
| P2-6 the word scan can be defeated | dropped; the existing scan of the rules takes the two names |
| P3-1, P3-2 | sections 5 and 6 |
| P3-3 "in 1 weeks" | corrected with the line it stands in: "in 1 week" |

## 8. Review 2 (10 points: 0 P0, 1 P1, 4 P2, 5 P3; it built D1 to D9 in a copy)
| Point | Answer |
|---|---|
| P1-1 a red test not in the table | section 4: the viewer's own test, and the four files that only import the fixture |
| P2-1 the painter's style | D6: the ambient style merged |
| P2-2 four or five lines at twice the text size | D6: the block is drawn only where it fits; no cut sentence |
| P2-3 the pin passed with a wrong width | section 4: the exact height, from the drawn text |
| P2-4 the scan could not be built as written | section 4: the bare name, with its own allowed files |
| P3-1 the empty line's words | D4 |
| P3-2 leftovers | D9 |
| P3-3 one number for a rule | D6 |
| P3-4 a painter in a file of plain rules | D6: it stays in the viewer's file |
| P3-5 the plan's date before the restore ends | D8 |
