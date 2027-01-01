---
reviewed_at: 2026-12-23T10:38:20+05:30
staged_against: 62b5a65e79b260daba2dc820ad662591f5544216 (base origin/main 92124b9fd)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, guard_without_its_mirror, unawaited_no_error_sink]
findings_count: 11
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding closed; CI green on the reviewed commit, and again on the fixed one before the merge
---

# Code Review — AS5c-1 swap card (62b5a65e7)

No P0 and no P1. By reading and by running the real tests, the rule, the walk, the memory and the generator read are correct for every input I could build. What is wrong is mostly what the tests do not hold: 4 of my 10 source mutants stayed green, and one test branch never runs.

## Finding 1 — P2 — function_exception_swallow
- **file:line:** lib/shared/repositories/plan_engine/training_history_analyzer.dart:421-427 (test gap: test/contracts/swap_away_card_behavioral_test.dart)
- **claim:** the plan and the SoT row say `putLastExercises()` is in "a `try` of its own: a failure costs only the new names". No test makes it throw. Mutant 2 (the try and catch replaced by the bare call) leaves all 17 tests of the behavioral file green. Without the try a throw would leave `demotedExercises()` and break `_pickCoreList` (exercise_selector.dart:124), i.e. the plan build. What can throw: `ExerciseRepository.instance.getById` with the exerciseBox closed (put_last_exercises.dart:64).
- **verification:** apply mutant 2 in a scratch copy and run the file: `+17: All tests passed`.
- **suggested-fix:** a test that closes the exerciseBox (or injects a throw) with an accept in force and asserts the coach's swap names still come back.
- **status:** fixed: a test closes the exercise box with an accept in force; the coach's swap stays and the failure is reported. The mutant reddens.

## Finding 2 — P2 — guard_without_its_mirror (test never runs the branch it names)
- **file:line:** test/contracts/swap_away_card_behavioral_test.dart:507-512 and :492-498
- **claim:** the test "every sequence of three answers over two lifts: ... a stop ends it for both" ends with `if (card() != null) { answer(stop) ... }`. The last of the 27 sequences is (accepted, accepted, accepted): both lifts are put last, `card()` is null at day 60, so the stop branch is skipped. Probe P1 (an `expect(card(), isNotNull)` before the `if`) fails. Also the third lift is asserted with `anyOf('t4:E002','t4:E024')` for every sequence except two shapes, so it holds almost nothing. The engine's stop rule is shared and tested elsewhere (AS3a), so no wrong behaviour is shown; the claim in the test name is unproven.
- **verification:** probe P1 below; read lines 447-511.
- **suggested-fix:** run the stop on a fresh log with both lifts open, outside the loop, with no `if`; assert the third key per sequence.
- **status:** fixed: the stop has its own test with both lifts open; the third lift is asserted exactly for every sequence.

## Finding 3 — P2 — guard_without_its_mirror (second generator reader untested)
- **file:line:** lib/shared/repositories/plan_engine/exercise_selector.dart:759 (the thin-day top-up read of `demotedExercises()`)
- **claim:** plan section "Tests" says "the thin-day top-up reads the set too". The behavioral file has no top-up case (grep `topUp|thin`: 0 hits, only a copy line matches). The one plan built in the test (full_gym, 4 days, beginner) has no thin day. A change that makes line 759 read an empty set would pass the new tests. (I did not run this as a mutant: all ten were spent; it is by inspection and grep.)
- **verification:** `grep -n "topUp\|thin" test/contracts/swap_away_card_behavioral_test.dart`.
- **suggested-fix:** a persona with injuries that makes a day thin (see thin_day_topup_behavioral_test.dart), phase 2, with an accept in force: the lift is not the first top-up pick.
- **status:** closed: `thin_day_topup_behavioral_test.dart` covers that read (it calls the same `demotedExercises()`); an empty set there turns it red (run). The plan names it now.

## Finding 4 — P2 — writer_reader_drift (two fallbacks no test row reaches)
- **file:line:** lib/features/train/services/swapped_away_reader.dart:23 (name lookup when there is no id) and :72 (`istDateForExlogRow`, the created_at day)
- **claim:** every session and log in the tests carries an `exercise_id` and a `date`. Mutant 10 (the `getByExactName` fallback removed from `_libraryRow`) and mutant 3 (`istDateForExlogRow(log)` replaced by `log['date']`) both leave 17/17 green. A plan row without an id, a custom-named alias, or a restored log with only `created_at` would be dropped silently. The plan lists "an alias" and "ids and aliases for logs too" as tested; the alias test goes through an id.
- **verification:** mutants 3 and 10.
- **suggested-fix:** one session entry with `exercise_id: null` and an old name, and one exlog row with no `date` and a `created_at`, each changing the card.
- **status:** fixed: a session without ids under an old name, and a log with only `created_at`, each decide the card. Both mutants redden.

## Finding 5 — P2 — guard_without_its_mirror (the card's refresh trigger)
- **file:line:** lib/features/profile/providers/proposals_provider.dart:101 (`ref.watch(calendarWeekProvider)`)
- **claim:** the comment and the plan say the card follows the calendar week (a workout write, the midnight rollover). Mutant 4 (the line removed) is green: the helper `card()` in the test calls `c.invalidate(swapAwayCandidateProvider)` itself, and the test overrides `calendarWeekProvider` with a fixed empty list. Without that watch the card would not appear after the third swapped workout until some other watched value changed, and the 365-day expiry and the 84-day window would not move at midnight. T1 has the same line (:73) and may have the same gap; not checked.
- **verification:** mutant 4.
- **suggested-fix:** read the provider with `c.listen`, finish a workout, `c.invalidate(calendarWeekProvider)`, and expect the card without invalidating the candidate provider.
- **status:** fixed: the card comes after a workout and goes at midnight without a refresh of its own; the same test for T1. Both mutants redden.

## Finding 6 — P3 — writer_reader_drift (default level)
- **file:line:** lib/features/profile/providers/proposals_provider.dart:113
- **claim:** a missing `fitness_experience` reads as `'beginner'`. The builder of the next phase (lib/shared/services/pro_phase_advance.dart:299) and the previews (preview_plan_provider.dart:71-73, whose comment says "NEVER reset to 'beginner' here") read `'intermediate'`; :941 of the same file reads `'beginner'`. For a profile with no value the card's level is lower than the level the phase is built at, so fewer lifts qualify. The safe direction (fewer cards), and the profile has the key after onboarding.
- **suggested-fix:** use the phase builder's default or say in a comment why not.
- **status:** closed: kept, with the reason in a comment (the easiest level only asks less).

## Finding 7 — P3 — blast_radius_mismatch (level test is wider than the pool)
- **file:line:** lib/features/train/services/swapped_away_reader.dart:56 against lib/shared/repositories/plan_engine/core_list_selector.dart:278
- **claim:** `isCoreAtOrEasier` is true for a lift core only at an EASIER level than the next phase's. The core pool at a level is `levels(r).contains(level)` (exact), widened only when empty or in the emergency pass. So a lift listed only as `beginner`, asked about before phase 3 (level intermediate), gets a card whose accept moves nothing the generator would have picked from a core list. The plan names the opposite case (a harder-only lift) and the family fill, not this one. The words ("comes last for its slot") are then a promise about a lift that is not planned.
- **suggested-fix:** test `levels.contains(level)` as the pool does, or accept it and say so in the plan's limits.
- **status:** fixed: `CoreListSelector.isCoreAt`, the pool's own test, with a test and a mutant.

## Finding 8 — P3 — blast_radius_mismatch (cost, unmeasured)
- **file:line:** lib/features/profile/providers/proposals_provider.dart:99-143, swapped_away_reader.dart:34-90
- **claim:** the provider is computed for a free user (`raisable` drops t4 after the walk), during the 14-day hold-back, and on every rebuild (calendarWeekProvider is invalidated by a workout save, a plan change, each in-workout swap or add at swap_sheets.dart:124/241/283, the rollover). With a lift over 3 swap days it copies every `exlog_` row of the box (two years is about a few thousand maps) and resolves each distinct name with up to two scans of the exercise box (exercise_repository.dart:67-77), on the UI thread inside a provider build. I could not run Dart to time it; I do not claim it is slow, only that nobody measured it. Dark, so no user pays today.
- **suggested-fix:** time it on the 2-year fixture before the flip; skip the walk when `needsWeeklyCheck` is true and the user is free, or when T4 is held back.
- **status:** fixed: nothing is walked for a free user (`_mayAsk`, T1 too); two years of history (2,415 rows) take 6 ms on the server, asserted under 2 s.

## Finding 9 — P3 — words
- **file:line:** lib/core/copy/proposal_copy.dart:96-102
- **claim:** (a) "comes last for its slot": "slot" is the generator's word, not the user's. (b) "From your next phase" and "This plan stays as it is" are true for the built plan; in phase 2 or later a regenerate, a coach rebuild or the previews (phase2_preview_card.dart:94, preview_plan_provider.dart:98 both reach `generateV4`, which reads the set at exercise_selector.dart:124/759) apply the accept at once. The plan's D4 says this; the words do not, and a user who regenerates in phase 3 sees the lift move though the card said "next phase". Not false for phase 1, where nothing reads the set. (c) The reason counts swap days with the done days removed, then says "did it on N days": consistent, and true.
- **suggested-fix:** the founder's call at the flip (the words are theirs); I only record that (b) is the one state where the sentence understates.
- **status:** fixed (a): "is picked last for its place in the workout". (b) stays for the founder with the other words; the plan's D4 says it.

## Finding 10 — P3 — docs
- **file:line:** docs/plans/athlete-state-as5c1-swap-card.md ("Files": "Changed:" list), docs/ship_dark_pending_review.yaml (AS5c-1 sentence)
- **claim:** three false or loose statements. (1) The plan's "Files" lists three changed files; the diff also changes lib/shared/repositories/exercise_repository.dart (`hasLoadedVersion`, +5 lines, which is why seven line_range entries of the SoT registry moved). (2) The same list names "the context budget" as a doc to update; backups/context_artifact_sizes.json is not in the diff (lib/features/train/CLAUDE.md is 55,964 bytes against a recorded 41,400, over before this diff at 55,667; not caused by it). (3) The ship-dark entry says the accept "reaches the generator as a soft avoid name, never an exclusion (design principle 6)": principle 6 is the per-device-flag rule, not the soft-avoid rule, and `putLastById` is gated by exactly such a flag (put_last_exercises.dart:40), which D2 argues away (dev-panel writer only) and which is listed for deletion.
- **suggested-fix:** fix the three sentences.
- **status:** fixed: the three sentences.

## Finding 11 — P3 — latent
- **file:line:** lib/features/train/services/put_last_exercises.dart:43-46
- **claim:** only `accepted` t4 events count; `revert` and `outcome` kinds exist in the table and have no writer (proposal_decision_store.dart:54). If AS4a-style undo is ever written for t4, `putLastById` will ignore it and the lift stays last for the year. Nothing breaks today; a note beside the loop would stop a later author assuming a revert works. A clock set back BEFORE the accept dates it early (`_effectiveDay` takes the earlier of own and server day), so the memory ends early; exotic.
- **status:** fixed: a comment at the loop. The clock case stays as it is: the memory ends early, never late.

## Founder triage notes
Closed by the author, see each status. 9 mutants for the fixes, all red.

## Tuning entry
- **2026-12-23** - blast-radius platform - 11 findings (0 P0, 0 P1, 5 P2, 6 P3); 0 false_alarm; tuning: none; the lens that paid was "guard_without_its_mirror" read as "which line can I delete and stay green" (4 of 10 mutants survived).

## Seat notes
Items, one result line each.
- C1 The rule: clean. Branches walked against the writer (train_provider.dart:1918-1925 planned slot = index after the duplicate-name drop and before the Red drop; :2356 swap keeps the outgoing slot; :2393 add clears it; :2993 final entry; remove leaves no entry, so no slot is reused). Two sessions a day, A to B to C (A>C), A to B to A (none), a removal then an add of the same lift (kept, none), a lift moved in, B swapped for a lift that was swapped out (B>A while A is kept) all come out right. Two planned entries of one lift cannot exist (the duplicate-name drop is first); a superset and a Red-dropped set count change neither slot nor name. No defect.
- C2 The walk: clean. By id, then exact name, then alias (getByExactName, exercise_repository.dart:67-77); a custom has no exerciseBox row and is skipped; a retired row has empty core_levels and is refused; day keys are UTC calendar dates (day_key.dart:12), so no DST shift. Done day = any exlog row of the lift, whatever its set mix; an edited, moved or restored row has its `date` (a row with only created_at reads the IST day of it), a deleted row is gone. Cost: findings 4 and 8. Phase read as `num`, a text experience throws into the card's own try (tested).
- C3 The memory: clean. Order by the log's seq; 364 days counted and 365 not (`>= kPutLastDays`, tested); a day after today counts (clock moved back never ends it early); an unread log, a newer one, a payload that is no list or of unequal lengths give nothing; another owner gives nothing; a restore brings it back; OFF gives today's set. No `revert`/`outcome` reader (finding 11). A stop or a later no never removes an accept: the plan, athlete-state.md and the stopped list's name agree, but the stopped list ("Exercises you keep swapping", TURN ON) sits under "Turned off" (proposal_copy.dart:44), which a user may read as an undo of an accept; it is not.
- C4 The generator side. Callers of `demotedExercises`: exercise_selector.dart:124 (`_pickCoreList`, reached by `pickV4` at :53, called from plan_generator.dart:212 for every generate, and from the pinned repeat path at :462) and :759 (`topUpDays`, from `pickV4` :72 and the pinned path :539). Both guarded `phase >= 2`. Phase 1: unchanged, so "from your next phase" is true there. Phase 2 or later: a regenerate, a hold-week rebuild and the coach's rebuild apply the set at once, and so do the two previews (finding 9). The set cannot empty or shorten a day: the lift sorts last in `rankedPool` and is only avoided in `_preferNovel` (falls to `pool.first`), and `fresh.isNotEmpty ? fresh : cands` at the top-up (:882); an injury-substitute narrowing is bounded the same way. Loaded versions sink with the original, one direction, as for a coach swap. No defect; the one read with no test is finding 3.
- C5 The provider: clean except findings 5, 6, 7, 8. Rebuilds on token, restore tick, decisions, calendar week; a throw gives null and telemetry reason `swap_away_candidate` (tested with a text experience). Level = `effectiveLevel(exp, phase + 1)` (plan_generator.dart:436): beginner at 2, intermediate at 3, advanced at 5; a last or repeated phase only widens or repeats the same level. Free is dropped by `raisable`, PRO lapsing keeps the accept. Both mounts read one `proposalsProvider`; `openProposals` takes one per code and three in all, ordered by code index, so T1 shows before T4 on Home's one place (plan accepts).
- C6 The words: true for the states the rule can raise (swaps >= 3 so always "days"; done 0, 1, n handled; 84 / 7 = 12). Finding 9 only.
- C7 The tests. Mutants (all in a scratch copy, each confirmed applied by grep -c, restored after by rsync from the worktree; baseline: swapped_away_test 10/10, behavioral 17/17, signed_out_provider_rebuild 251/251, all green on 62b5a65e7):
  1. swapped_away.dart `_same`: `a.id != null && a.id == b.id` to `a.id == b.id`: killed (swapped_away_test, 2 red).
  2. training_history_analyzer.dart:421-427: the try/catch around `putLastExercises()` removed: SURVIVED (behavioral 17/17).
  3. swapped_away_reader.dart:72: `istDateForExlogRow(log)` to `log["date"] as String?`: SURVIVED (behavioral 17/17).
  4. proposals_provider.dart:101: `ref.watch(calendarWeekProvider);` removed: SURVIVED (behavioral 17/17).
  5. proposals_provider.dart:114: `phase + 1` to `phase`: killed (behavioral, 1 red).
  6. put_last_exercises.dart: `inDays >= kPutLastDays` to `>`: killed (1 red).
  7. swapped_away_reader.dart `_sameMovement`: the `row.same_movement_as == other.id` direction replaced by `false`: killed (1 red).
  8. put_last_exercises.dart `swapAwayAnswers`: iterate `decisions.reversed` (earliest answer wins): killed (1 red).
  9. swapped_away.dart `nextToAsk`: never-answered key `''` to `'9999'`: killed (swapped_away_test, 1 red).
  10. swapped_away_reader.dart:23: the name fallback `?? repo.getByExactName(lift.name)` removed: SURVIVED (behavioral 17/17).
  Probe P1 (a test edit, not a source mutant, not counted in the 10): `expect(card(), isNotNull)` before `if (card() != null)` at :507 fails, so the stop branch is dead (finding 2).
  No clock-, zone- or order-dependence found: the tests use `setTestClockTo` at noon IST, the pure test uses `DaySwapRules.addDays`, `ProposalDecisionStore.resetForTests()` in setUp, a fresh Hive per test. The pure tests are not vacuous (mutants 1, 9). Green by a fallback: the `if` of finding 2, the `anyOf` of finding 2, and the name/`created_at` fallbacks of finding 4 (the tests never leave the primary path).
- C8 Lists, counts, cites: the only tests that pin the touched files and moved with the diff are session_changes_walks_and_scans_test (reader added), signed_out_provider_rebuild_behavioral_test (a case and seed), and the one-caller pin in the behavioral file (`putLastExercises(` two files, `'t4:'` one). Checked: sot_registry line_range of bodyweightTrendSignal (418-462 to 431-475, +13 lines in the analyzer matches), the exercise_repository ranges (+5), no registry row for the analyzer's other ranges is stale; demotedExercises' other tests (swap_demoted_exercises_writer_to_reader_test, history_analyzer_clock_seam_test, l2_no_custom_autoadd) do not enumerate its sources. Docs of the diff, line by line against code: athlete-state.md T4 paragraph, TRAIN-51, the three CLAUDE.md edits, naming_conventions rows, the OI-365 note and the SoT concept are true. The false or loose ones are in finding 10. plan_engine/CLAUDE.md has "the demoted names are ..." starting a sentence in lower case (style only).

## Not done
- Did not run any Dart or Python: the simulation docs/plans/athlete-state-as5c1-sim.py and its table in the plan (the plan says a second seat re-ran it), the cost of the walk (finding 8), `check_context_artifact_budget.dart` and the SoT/line-range gates were not run by me (CI is green on this commit; I read the registry by hand).
- The thin-day top-up read (exercise_selector.dart:759), T1's own calendar watch, and phase 2+ regenerate / hold week / coach rebuild paths were read, not run, and not mutated.
- Not run: the full suite, the plan-generator sweeps, any file other than swapped_away_test, swap_away_card_behavioral_test (baseline plus 10 mutants plus P1) and signed_out_provider_rebuild_behavioral_test (baseline).
- Not checked: the Edge Functions and the coach one-rule rows (no server file in the diff); whether any real stored session has `exercise_id: null` (the effect of finding 4 depends on it); the device.
- Not verified: the plan's numbers for how soon the card is raised (founder's list at the flip).
