---
reviewed_at: 2026-12-23T20:37:23+05:30
staged_against: feaaea7c86b4f0c99744a32c50d24611700b03f0
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, unawaited_no_error_sink, guard_without_its_mirror, test_vacuity, flag_off_identity]
findings_count: 14
verdict: accepted
verdict_note: accepted by the author under the founder's delegation, after a second seat on 072d87027 and with every finding terminal
---

# Code Review — feaaea7c8 (AS4b-3, N3 protein meal, PR 618), base 39fd79156

0 P0, 0 P1, 0 P2, 10 P3. Nothing found that breaks the switch-off, the memory, the accept or the generator. Every item below is a wording, test-gap, doc or stale-read issue.

## Finding 1 — P3 — writer_reader_drift
- **file:line:** lib/core/copy/proposal_copy.dart:n3Reason; lib/features/nutrition/services/protein_meal.dart:38-47
- **claim:** The card picks the meal by `proteinShortFact` (lowest average over ALL full days) but prints the grams averaged over the days the meal was EATEN. Probed (seat copy, `shortMealToPlan` on 7 full days, target 130 g; breakfast eaten 4 of 7 days at 17.5 g, lunch 40 g, dinner 12 g every day): the result is `(slot: breakfast, averageG: 17.5)` and `slotProteinAverages` is breakfast 10, lunch 40, dinner 12. The card then reads "Breakfast is your lowest-protein meal, with about 18 g on average." while the user's dinner is 12 g on every day. The plan's "Limits" names the two bases but the card's sentence hides it.
- **verification:** `test/nutrition/cr_probe_test.dart` in the seat copy prints `PROBE meal=(averageG: 17.5, slot: breakfast) avgs={breakfast: 10.0, lunch: 40.0, dinner: 12.0, snacks: 0.0}`.
- **suggested-fix:** word the reason as "on the days you have it" (or print the all-days average the History bar shows).
- **status:** fixed (the card says `Over your full days, breakfast gives you the least protein: about 18 g when you eat it.`)

## Finding 2 — P3 — test_vacuity
- **file:line:** lib/features/nutrition/providers/nutrition_history_provider.dart:122-131 (`recentNutritionDays`, `toDay: todayKey`)
- **claim:** Mutant 2 (toDay = yesterday, so today's judged day and its target leave the card's days): `protein_meal_test.dart` and the contract test both stay GREEN. The plan says today "brings today's target" and the Captain's Log's `recentDays` keeps it, so the log and the card can judge "the day is under 90% of the target" against two different targets on a day the target changed. No test pins today's day in the card's list.
- **verification:** mutant 2 below.
- **suggested-fix:** one case where today's history target differs from yesterday's and the two readers must agree.
- **status:** fixed (test `a target raised today counts today, as in the log`; mutant 2 now red)

## Finding 3 — P3 — test_vacuity
- **file:line:** lib/features/profile/widgets/proposal_cards.dart:138 (`if (!record()) return false;`)
- **claim:** Mutant 3 (call `record()` and ignore its result) survives the contract test. With the guard gone, a tap whose record was refused (account switched or flag turned off between draw and tap) would still show "A new plan that aims for more protein at dinner" and open the plan with nothing remembered. Shared with N4, but N3's accept path (the `n3Done` branch) is new here.
- **suggested-fix:** one widget case with `decide` refused (token changed) asserting no snackbar and no navigation.
- **status:** no change needed: `_openNewPlan` is shared with N4, whose test `signed out behind the card or the line: nothing is recorded, said or opened` holds it; mutant 3 run against that file is red

## Finding 4 — P3 — flag_off_identity
- **file:line:** lib/features/dev/dev_panel_screen.dart:364
- **claim:** Mutant 9 (remove `ref.invalidate(proteinMealCandidateProvider)`) survives both test files. Debug-only toggle, but nothing pins that the dev panel refreshes this card (the one flip the founder uses to see the card).
- **status:** accepted: a debug-only panel; its sibling lines are not pinned either, and the switch works after a restart without it

## Finding 5 — P3 — writer_reader_drift (docs)
- **file:line:** docs/sot_registry.yaml:26604
- **claim:** concept `protein_meal_in_diet_plan` lists `cloud.columns: [code, key, kind]`. The table `user_proposal_decisions` has no column `key`; it is `proposal_key` (`backups/live_schema_columns.json`; migration 218 line 25). The N4 concept lists `[code, kind]`.
- **suggested-fix:** `[code, proposal_key, kind]`.
- **status:** fixed

## Finding 6 — P3 — stale_read
- **file:line:** lib/features/profile/providers/proposals_provider.dart:156 (`ref.watch(dietPlanProvider)`)
- **claim:** `DietPlanNotifier` watches the token, the food type, the strategy and the supplements state, but not `restoreCompletedTickProvider`; nothing invalidates it after a restore (`grep dietPlanProvider lib` finds one `invalidate`, in `_savePlan`). If the provider was built before the restore settled (Nutrition tab opened early) the card judges against a saved plan that was not there yet: a restored plan with enough protein does not take the card away. Narrow, and the same cache feeds the meal hints today. The restore case is not in the tests.
- **suggested-fix:** watch the restore tick in the candidate and `ref.invalidate(dietPlanProvider)` there, or add the tick to `DietPlanNotifier`.
- **status:** fixed (dietPlanProvider watches the restore tick; diagnose 9e27c4, its test and its mutant)

## Finding 7 — P3 — accessibility
- **file:line:** lib/features/nutrition/widgets/usual_foods_line.dart (`_PlanMemoryRow`)
- **claim:** With both memories on, two TextButtons read "TURN OFF" with no semantic label naming which one (usual foods or the protein meal). A screen reader cannot tell them apart.
- **suggested-fix:** `Semantics(label: ...)` or pass the line text into the button's label.
- **status:** fixed (each button's spoken label holds its line)

## Finding 8 — P3 — copy
- **file:line:** lib/core/copy/proposal_copy.dart:n3Change
- **claim:** One meal is on at a time and an accept of breakfast replaces dinner (`proteinMealOn`, `usual_foods_for_plan.dart:107-118`; pinned in `protein_meal_test.dart` "the memory"). "Your next diet plans put more protein at breakfast" does not say dinner's aim ends. The line on the Diet Plan screen changes to breakfast without a word either.
- **suggested-fix:** one clause, or accept the one-at-a-time rule as a recorded founder call.
- **status:** fixed (`... at breakfast instead of dinner, as far as ...`)

## Finding 9 — P3 — forward_compat
- **file:line:** lib/features/nutrition/services/usual_foods_for_plan.dart:107-118
- **claim:** An accepted N3 event with a key this build does not know (probed: `[(n3:dinner, accepted), (n3:snacks, accepted)]`) gives `on = n3:snacks`, so `proteinMealOn` returns null and dinner's memory is gone. A restore of decisions written by a newer app turns an older app's memory off. The test only checks a single junk key.
- **suggested-fix:** ignore an accepted key that `proteinMealOfKey` does not know, or state it.
- **status:** no change needed, now said in the code and tested: the newer app's accept is the user's latest answer, so the older meal is off on both

## Finding 10 — P3 — consistency
- **file:line:** lib/features/nutrition/providers/nutrition_history_provider.dart:142 vs :189
- **claim:** `nutritionHistoryProvider` now reads `istTodayStr()` (honours the test clock) while `weekOnTargetProvider` in the same file still reads `istDateStr(DateTime.now())`. Identical in release (the override is a no-op there), so no production effect; a debug or year-sim run can show the Reports card and the History screen on two different days.
- **status:** fixed (`istTodayStr()` in both)

## Items checked and found sound (no finding)
- Switch off (flag, proposals flag, curated kill switch): `LearnedDietPlanFlag.enabled` is the single guard for the card (`proposals_provider.dart:147`), the line (`usual_foods_line.dart` ProteinMealLine) and the plan (`proteinMealForPlan`); `_normalised` returns the same object when the meal and the strategy are unchanged, no extra draw; the unknown/empty slot case is byte-identical (test).
- `recentDays` and `recentNutritionDays` give the same days (UTC `parseDayKey`, no DST); a short history differs only by unlogged days, which neither `slotProteinAverages` nor `latestTarget` reads.
- A target of 0 on the screen: `shareG` = 0, `averageG > 0` is false only when the average is 0, and then the saved check `(saved ?? 0) >= 0` returns null. The generator guard `max(1, share)` holds.
- Keys: `n3:<slot>` is 6 to 12 characters, inside the server's 1 to 200 check; `needsWeeklyCheck(n3)` is PRO; the card sorts before N4 and T-cards (`code.index`).

## Seat notes
Result lines:
- C1 The switch off: no difference found. Off = no card, no line, `proteinMeal` null, plan identical (`_normalised` identity, tests). Captain's Log only: the protein entry (fact and sentence) is now over the 28 days before today (and today) instead of the whole history; the detail line says so and every sentence stays true ("Needs three full days of food and a protein target" now counts inside the 28 days). `nutritionHistoryProvider`'s `istTodayStr()` is `istDateStr(DateTime.now())` in release (override is a no-op under `dart.vm.product`); finding 10.
- C2 The rule: every bound checked against code and the pinned tests (7 full days, half the days, 60%, 90% saved); units are grams throughout; target 0 safe; shares equal in all three strategies and pinned by `curated_diet_plan_strategy_test.dart`; unknown meal types are in no slot. Finding 1 (basis of the reason sentence). Observation, acknowledged in the plan: a user who skips a meal altogether (average 0, so it is always "lowest") gets no card even when another meal is short.
- C3 The generator: `_normalised`, the term (2.0 x shortfall share, `max(1, share)` guard), 120 samples, Keto for a vegan, legacy fallback ignoring the meal, both signals on: all as the plan says; nothing found. 120 samples is below the 200 that types with needs already use.
- C4 The memory: `proteinMealOn` correct in every order of answers I walked (accept/accept, accept then another meal's answer, stop and TURN OFF after a stop, resume); per-code 14 days and stop confirmed in `proposal_engine.dart:_heldBack`; Turn on resumes with the last stop's key and brings no memory back (as the plan says). Finding 9 (unknown key), finding 8 (words).
- C5 The card and the accept: order of checks matches the plan; reads `loadHistoryInputs()` (nutrition rows, water, exercise-log days, targets: it needs only the first, third and fifth) on each rebuild, and rebuilds only on the token, restore tick, isPro, today, decisions, protein target and saved plan; a throw hides this card only and is reported (test); midnight, a new target, signed out and account switch are pinned. Stale: finding 6 (restore), finding 2 (today). `proteinMealOfKey(p.key)!` can only throw for an n3 proposal not built by this provider; the existing `proposal_cards_test.dart` had to move from n3 to n5 for that reason. Finding 3.
- C6 The line and TURN OFF: states hidden/shown, both rows (each `Padding(top 8)`, `Expanded` text, 44 x 44 button), narrow phone and large text wrap, no overflow found by reading; snackbar via `showProposalLine` with the context still mounted. Finding 7 (two identical "TURN OFF" labels).
- C7 The tests: 9 mutants of my own, none in the coordinator's file: 1 red, 2 SURVIVED, 3 SURVIVED, 4 red, 5 red, 6 red, 7 red, 8 red, 9 SURVIVED (list below). Not vacuous, not zone- or order-dependent as far as I could run; `protein_meal_test.dart` 20 s and the contract test 8 s here; the sha1 plan fingerprint and the count table depend on the food table and catalog (self-documented). No test sets the curated kill switch for N3 (N4's test covers `LearnedDietPlanFlag.enabled` with it).
- C8 The docs: no false sentence found except the SoT column name (finding 5). Checked line by line: SoT concept and its line-range shifts, functionality flow NUT-23 (says "eaten on half"; the code is "at least half", no harm), athlete-state.md row and N3 paragraph, both CLAUDE.md edits, naming row (`recentNutritionDays` is in providers/, the row says services/), ship-dark entry, design N3 row and AS4a line, OI-706 progress line, plan, record (`bpass: pending` as expected).

Mutants of my own (seat copy only; "NOT in coordinator's file"; I ran NINE, one over the cap of 8):
1. protein_meal.dart: replace `proteinShortFact(days).meal?.slot` with the lowest of the three slot averages, no 90%-of-day gate: red (1 test, protein_meal_test).
2. nutrition_history_provider.dart `recentNutritionDays`: `toDay: todayKey` -> yesterday: SURVIVED both files.
3. proposal_cards.dart `_openNewPlan`: `if (!record()) return false;` -> `record();`: SURVIVED (contract test).
4. usual_foods_line.dart ProteinMealLine: `proteinMealKey(slot)` -> `proteinMealKey('dinner')`: red (1).
5. usual_foods_line.dart ProteinMealLine: `lastAnswerTo(ProposalCode.n3,` -> `ProposalCode.n4`: red (1).
6. proposals_provider.dart: saved plan map `p.protein` -> `p.calories`: red (1).
7. captains_log_provider.dart: `slotProteinLine(days)` -> `slotProteinLine(history.days)` (fact over 28 days, sentence over all): red (1).
8. usual_foods_for_plan.dart `proteinMealForPlan`: `ordered()` -> `ordered().reversed.toList()`: red (1).
9. dev_panel_screen.dart: remove `ref.invalidate(proteinMealCandidateProvider)`: SURVIVED.
Each was applied by an exact-count check (count 1) and restored; the seat copy is identical to the worktree again (`diff -rq lib`).

Not done:
- Did not run the tests under another zone (the wrapper forces TZ=Asia/Kolkata) or the full suite; only the two new test files, the probe and the mutant runs.
- Did not run the changed existing tests (`captains_log_test.dart`, `proposal_cards_test.dart`, `athlete_state_registry_test.dart`, `signed_out_provider_rebuild_behavioral_test.dart`); CI is green on the commit.
- Did not measure plan time on a phone, or the cost of `loadHistoryInputs()` on a large history; both are by reading.
- Did not read the measure files line by line (only sampled the log for the day-protein columns); the counts in the plan are the coordinator's measurement.
- Did not verify any live state (no network, no Supabase).
- No mutant on the Diet Plan screen's layout; the narrow-phone and text-scale review is by reading.

## Second seat (2026-12-23, on 072d87027, the commit with the fixes above)

It got the first seat's "Not done" list and the fixes. 0 P0, 0 P1, 1 P2, 3 P3; the ten answers above hold.

### Finding 11 - P2 - guard_without_its_mirror (layout)
- **file:line:** lib/shared/widgets/wardroom/ward_button.dart:93-111; lib/core/copy/proposal_copy.dart:136
- **claim:** `PLAN MORE PROTEIN` is the longest label of the cards, and `WardButton` never wraps: rendered with DM Sans at twice the text size it is 284 px wide in a button of 254 (320 dp) and 294 (360 dp). The app's own font is wider, so it starts earlier.
- **status:** fixed in the button, for every label of the app (diagnose 4d7b13): one line that shrinks when it does not fit. `test/widgets/wardroom/ward_button_label_fits_test.dart`: the button before the fix reddens 6 of 8.

### Finding 12 - P3 - accessibility
- **file:line:** lib/features/nutrition/widgets/usual_foods_line.dart:116
- **claim:** the spoken name `TURN OFF: <line>` repeats the line that was read just before.
- **status:** no change needed: a screen reader also reaches a button on its own (by control, by touch), and there the name has to say what it turns off

### Finding 13 - P3 - docs
- **claim:** diagnose 9e27c4 cites line 604, the write is at 616; the nutrition CLAUDE.md row names `configBox` and not the restore.
- **status:** fixed (both, and the same wrong box in its troubleshooting row)

### Finding 14 - P3 - cost
- **file:line:** lib/features/profile/providers/proposals_provider.dart:157-163
- **claim:** with ten years of history (21,900 rows) one rebuild of the candidate takes 25 ms on this server; not measured on a phone.
- **status:** no change needed: it runs on a change of day, target, saved plan or answer, never per meal; the History screen reads the same rows the same way, and a user with one year has a tenth of them

Its other lines: the words are true for a meal eaten on some days beside a smaller one eaten every day; the two lines and both buttons never overflow at 320, 360 and 430 dp and twice the text size, the buttons never under 44 px; a plan takes as long with the meal as without (96 to 102 ms against 97); the four test files are green in three time zones; the plan's numbers were counted again from the log. Not done by either seat: a timing on a phone, a render of the whole Diet Plan screen.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-23** - blast-radius account - 14 findings (10, then 4 by a second seat that got the first one's "Not done" list); 0 false_alarm; tuning: none (a reason sentence that combines two averages over different day sets is worth a lens line: "the number printed must be over the same set of days as the choice it explains").
