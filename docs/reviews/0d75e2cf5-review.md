---
reviewed_at: 2026-12-26T22:11:15+05:30
staged_against: 0d75e2cf5467d25757b0db3ba2c6980b5a7ae69b
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, moved_prose, test_green_for_wrong_reason, ranking_vs_plan_claim, history_reader]
findings_count: 9
verdict: accepted
verdict_note: accepted by the author under the founder's delegation, after the same seat re-checked the answers on 0af454604 (closed, no P0 to P2)
---

# Code Review — 0d75e2cf5 (coach-injury-tags, BASE 5bba203d4)

## Finding 1 — P2 — ranking_vs_plan_claim
- **file:line:** lib/features/ai_coach/services/injury_swap_planner.dart:329-334 (the `rank` sum), `_kindOf` :262-267
- **claim:** Level (8000) outranks kind (4000), but only 229 of 872 rows carry `core_levels`; every mobility, yoga, prehab and most cardio row has `[]` and so always sits in the 8000 band. A mobility or prehab exercise therefore loses to ANY core strength row of the same category, so the plan's rule "strength for strength, mobility for mobility" does not hold where it matters. Probe (all 872 rows planned alone x 13 parts, full gym, intermediate; 3254 swaps, 0 unplaced): mobility to strength 10 (Surya Namaskar to Band Squat Row for shoulder, wrist, lower back, chest; to Kettlebell Swing for upper back; Hindu Warrior Flow to Band Squat Row), prehab to strength 26 (Band Pull Apart to Shrug for a shoulder; Prone Lat Pull Hold to Deadlift for a shoulder; Standing Towel Pull Apart to Hyperextension), strength to mobility 10 (Wall Push Up to Standing Pelvic Tilt), cardio to mobility 10 (Spot Jogging to Arm Circles for a knee). The shipped-library test only checks hip + Hip Circles/Jumping Jacks.
- **verification:** probe over assets/data/exercise_library.json through `InjurySwapPlanner.plan` (my own test, deleted again); `python3 -c` on core_levels counts: `[]` on 643 of 872 rows.
- **suggested-fix:** apply the level band only to strength-kind rows (a row with empty `core_levels` and kind mobility/prehab/cardio gets 0 for level), or put kind before level; add the Surya Namaskar and Band Pull Apart cases to the test.
- **status:** fixed: the kind stands before the level, and only lifts are asked for the core list. A drill, a yoga flow and a cardio row each have a case in the test. Surya Namaskar still becomes a Band Squat Row: no other mobility row stands in the category full body; no plan holds it.

## Finding 2 — P2 — ranking_vs_plan_claim (harm a: silly or heavier substitute, safe only by the library tags)
- **file:line:** injury_swap_planner.dart:329-340 (no term for the exercise's type or its muscles; ties go to the first row of the box)
- **claim:** Below "same movement" nothing relates the substitute to what leaves, so the winner is the first core row of the box. Probe results a coach would object to: Deadlift becomes Face Pull (knee, hip, hamstring); a pulling row (Lat Pulldown, Barbell Row, Dumbbell Row) becomes Deadlift for a SHOULDER (67 of 3254 swaps are Deadlift for shoulder; the bar is gripped and loaded through the shoulder girdle and the library does not tag Deadlift shoulder); Shrug for a shoulder (34); Machine Seated Leg Curl becomes Barbell Back Squat for an ankle or calf (60), and Back Squat is also given for wrist (6), upper back (4), neck, elbow; Kettlebell Swing for wrist (19), neck (18), upper back (28), elbow (12); Farmers Carry for knee and hip. With bodyweight only and beginner, Deadlift becomes Doorframe Curl for knee, hip, hamstring, neck, quad, lower back, upper back (9 pairs); Barbell Bench Press becomes Wall Triceps Press (timed). One substitute, Tricep Pushdown (Cable), is 424 of 3254 swaps (13 %). All of these pass because the library tags are the only safety: the muscle test only looks at the PART's muscle names, never at what a compound lift loads besides.
- **verification:** the same probe, `grep` of its output by planned name and part.
- **suggested-fix:** add a step between movement and curated list: same `exercise_type` (compound for compound) and an overlap of `primary_muscles` with the leaving row; never offer a row whose `difficulty_level`/core level is above the leaving row's own when an easier one exists. At minimum add the Deadlift/Back Squat/Kettlebell Swing cases to the library probe test.
- **status:** fixed: after the movement comes a muscle the leaving exercise trains first, then no heavy lift (`cns_demand` 4 or 5) for a lighter one. Measured again over the whole library: Deadlift is given 0 times (67 before), Barbell Back Squat for an ankle 0 times, a heavy lift for a lighter one once in 1,605 swaps of core rows. The numbers are in the plan, section 3.

## Finding 3 — P2 — history_reader (harm a: a tagged exercise stays in silence)
- **file:line:** injury_swap_planner.dart:244-255 (`_libraryRowNamed`), called at :123
- **claim:** The look-up by name compares `name` only. The repo's own reader, `ExerciseRepository.getByExactName` (exercise_repository.dart:68-83), falls back to `name_aliases` because "a plan or log written before the merge can still hold" the retired name. A schedule row with a retired id and the retired name is judged by the schedule row (no tags, no muscles) and stays: `swaps [] unplaced []`, nothing named on the card. Probe: library with Chest Dip (tags elbow, shoulder, alias `Dip (Parallel Bars)`), planned row `E_OLD_DIP / Dip (Parallel Bars) / push`, part shoulder gives no swap and no unplaced entry. All 13 aliased library rows carry tags. The plan (section 2) says a row whose id the library no longer has is judged by the library row of its name.
- **verification:** probe `alias retired name: swaps [] unplaced []`; `grep -n "_hasAlias\|name_aliases" lib/shared/repositories/exercise_repository.dart`.
- **suggested-fix:** use the alias fallback (exact name first, then alias, library rows only) in `_libraryRowNamed`, and add the alias case to the test "a planned exercise whose id the library no longer has".
- **status:** fixed: the look-up goes through `ExerciseRepository.hasExactNameWhere`, which knows the former names; a test with an alias and one with other letters.

## Finding 4 — P3 — test_green_for_wrong_reason
- **file:line:** test/contracts/coach_injury_swap_tags_behavioral_test.dart (whole file)
- **claim:** Six of eight breaks not named in the diagnosis leave the file (10 tests) green: (1) `CoreListSelector.isCoreAtOrEasier(row, level)` to `isCoreAt(row, level)`; (2) the curated order `(curatedAt < 0 ? 999 : curatedAt) * 2` to `(curatedAt < 0 ? 999 : 0) * 2` (a curated list read as a set); (3) the default level `?.toString() ?? 'beginner';` to `?? 'advanced';` (no profile); (5) `'mobility' || 'yoga' => 'mobility',` to `'mobility' => 'mobility',`; (6) `_ => row['category'] == 'cardio' ? 'cardio' : 'strength',` to `_ => 'strength',`; (8) the name key in `_libraryRowNamed`, `exerciseNameKey((row['name'] ?? '').toString()) == wanted` to `(row['name'] ?? '').toString() == name` (case and spacing). Red: (4) category from the schedule row only (`category: ex['category']?.toString(),` replacing `(ex['category'] ?? libEntry?['category'])?.toString()`: 1 test) and (7) removing `takenNames.add(exerciseNameKey(sub.name));` (green in this file, 4 red in exercise_name_unique_in_day_behavioral_test.dart).
- **verification:** each break applied alone to a copy-of-record in my own tree, `flutter test` of the file, put back (git status clean).
- **suggested-fix:** one test per break: an advanced user with a beginner-only row against a row with no `core_levels`; two curated names in order; a yoga row and a cardio-category row as the leaving exercise; a no-profile user with an intermediate-only row; a name differing in case.
- **status:** fixed: a test per step, and 18 breaks, all red (the diagnosis).

## Finding 5 — P3 — writer_reader_drift
- **file:line:** injury_swap_planner.dart:91 (`level`)
- **claim:** The level is the RAW profile key. The plan the user is on is built with `PlanGenerator.effectiveLevel(experience, phase)` (plan_generator.dart:436: a beginner is intermediate from phase 3, advanced from phase 5). A beginner in phase 3+ gets beginner-only substitutes (rank 0 only for `core_levels` containing beginner) although their plan holds intermediate rows. An unknown or differently written value ('Advanced', 'expert', '') ranks as beginner without a sign (probe: all four gave the same swap). The plan states the raw key on purpose, so this is a design question, not a slip.
- **verification:** `sed -n 430,445p lib/shared/repositories/plan_engine/plan_generator.dart`; probe `level "Advanced"`.
- **suggested-fix:** take the phase from the schedule row (`raw['phase']`) and call `effectiveLevel`; or record the choice in the plan.
- **status:** fixed: `PlanGenerator.effectiveLevel` with the phase of the day, with a test. An unknown value counts as beginner, as in the plan.

## Finding 6 — P3 — blast_radius_mismatch (K3)
- **file:line:** injury_swap_planner.dart (reads `raw['exercises']` only, :105-114); tool_dispatcher.dart:870
- **claim:** (a) Rows in `warmup`, `cooldown` and `finisher` of the same day are never read: Jumping Jacks (tagged ankle, hip, knee), Jump Rope, Burpee stay in a knee user's day and the card names nothing. A substitute is only checked against names in `exercises`, so it can repeat a warm-up or finisher name. Before this change the same, but the plan now says tagged exercises "leave the plan". (b) The swap write keeps the slot's sets and reps while `sameMeasure` says the unit is the same: Deadlift 3 x 5 becomes Doorframe Curl 3 x 5; Barbell Back Squat 4 x 8 becomes Bodyweight Standing Calf Raise 4 x 8 (probe through `SwapService.swapExerciseInDay`). Not new code, but reachable more often now. The card does not show sets and reps.
- **verification:** probe `knee swaps: [Deadlift->Doorframe Curl, ...]` with the rows printed after the write; `grep -n "'warmup'" lib/core/services/workout_schedule_read_service.dart`.
- **suggested-fix:** say in the plan "Not changed" that warm-up, cool-down and finisher lists are not scanned; decide on a finisher/warm-up scan as a separate OI (or file one).
- **status:** answered: (a) said in the plan and filed as OI-770; (b) the slot's sets and reps stay, as in a swap by hand, said in the plan.

## Finding 7 — P3 — documents (K8, false statements only)
- **file:line:** docs/diagnoses/2026-12-26-coach-injury-swap-ignores-tags-b83d17.md:17 (`_findSubstitute`, line 298)
- **claim:** line 298 of injury_swap_planner.dart is `final kind = _kindOf(like);`; the tag check of the substitute is at :311 and the method starts at :285. The cite for plan reader is :126 (the gate condition continues from :125). Also `docs/plans/coach-injury-tags.md` section 3 says "No part and category is left with none" and in the next sentence six pairs have none for bodyweight: true only for rows, not stated as such. The coach-one-rule row 1 (`an injury rules out what it rules out in a plan`) names no reader or fixture, the only claim is app-side; fine under rule 25 only because the coach text states no number, but the row text is empty of content.
- **verification:** `sed -n 298p`, `sed -n 311p` of the file.
- **suggested-fix:** re-cite :311 and :285; reword the plan sentence; give the first coach-one-rule row a real description ("a planned exercise tagged for the part's token leaves the day").
- **status:** fixed: both cites, the sentence of the plan, the row of coach-one-rule.md.

## Finding 8 — P3 — two breaks of the new lines stay green (re-check on 0af454604)
- **file:line:** lib/features/ai_coach/services/injury_swap_planner.dart
- **claim:** the default demand of a row without `cns_demand`, and the lower case in `_wordsOf`, can be taken back unseen.
- **status:** answered: every library row has a `cns_demand` and its words in small letters, so both matter only for a planned row the library does not know. Kept as they are.

## Finding 9 — P3 — substitutes a coach could still question (re-check on 0af454604)
- **file:line:** lib/features/ai_coach/services/injury_swap_planner.dart
- **claim:** over all 872 rows: Shrug for a shoulder (42), Kettlebell Swing for a wrist or neck (35), Wall Triceps Press for chest or upper back with bodyweight only (382), Decline Barbell Bench Press for a wrist (4).
- **status:** answered: the library's tags call them safe for that part, and the same tags decide in the plan generator. The card names every swap before the user agrees.

## Triage

Accepted by the author under the founder's delegation (2026-12-16): seven findings answered, the ranking rebuilt and measured again over the whole library, the answers re-checked by the same seat, all checks green on 0af454604.

## Seat notes

K1 Lines of lib/ walked: an own exercise is judged by its muscles only and gets a library-only substitute of any category when it has none (probe: own `My Press` without category gives Tricep Pushdown, fine); a restored library row without tags counts as safe (none in the shipped file: 0 of 872 lack a list, 57 have an empty one); an unknown part returns before the token (unchanged); no profile gives injuries empty and level beginner (works); a level the app does not know ranks as beginner (finding 5); a tag list that is a text is untagged (`contra is! List`, test says so); `{?token}` of a part without a token is an empty set; the refactor of `queryV4` and `_isContraindicated` answers the same as the two old copies (empty-list, case, early exits) apart from one `Set` built per tagged row per call (cost, no finding). A planned exercise present twice in a day gets two different substitutes. Alias miss: finding 3.
K2 The sum cannot be outweighed: level 8000 > kind 4000 + movement 2000 + curated at most 1998 + unit 1 = 7999 and each step the same way, so a lower step never beats a higher one. But the order itself and its inputs are wrong for mobility, prehab and cardio rows (finding 1) and nothing relates a substitute to what leaves below the movement (finding 2). Probe over 25 commonly planned exercises x 13 parts x full gym/bodyweight x 3 levels (1796 lines in my scratch), and all 872 rows x 13 parts. Zero unplaced with a gym (as the plan says); bodyweight 6 pairs unplaced per exercise set.
K3 Names twice: the substitute and the day's own names are one set, per date; two equal planned rows get two substitutes. Sets and rep text: the write keeps numbers when the unit is the same (finding 6b). Warm-up, cool-down, finisher: not read (6a). A day whose every exercise is tagged: all four of four swapped, none unplaced (full gym). Day completed or moved: skipped by the planner; a day begun (active session) is not looked at, unchanged.
K4 The preview names every swap and every unplaced row; the tap writes the cached swaps one by one (swapExerciseInDay by id), so what is written is what was shown, apart from a failure per row which `_settle` reports. A second tap finds no cache ("Open the diff preview first"). An account switched between preview and tap: the cached swaps (planned with the first account's profile and level) would be written by id to the second account's day; the profile write refuses by owner, the swaps do not. Unchanged shape; not a finding of this change.
K5 Sentence true? "swaps exercises that load the affected body part, and those marked unsafe for that injury, for safe substitutes": true for chest and upper back only through the parenthesis that follows (saved as shoulder), and not for a row with a retired name (finding 3). OFF: description with the new fragment replaced by the old equals the base file byte for byte (python check); the Deno file passes (25 tests), including the OFF-equals-pre-3d-iii golden and the new test; the ON golden JSON carries the id.
K6 R1: P1-1 community copy: in the code (`isLibraryRow(raw)` at :304), no hole found; P2-2 ranking: in the code, opened finding 1/2; P2-3 chest/upper back: said in the plan; P2-4 sentence: in; P3-5 look-up by name: in, opened finding 3 (alias); P3-6 cites: mostly fixed, finding 7; P3-7 breaks: finding 4. R2: P2-1 level key: in (`fitness_experience`), finding 5 is the follow-up; P2-2 drills and jogging: in; P2-3 kind before movement: in, opened finding 1; P3-4 tests: partly (finding 4); P3-5/6: in.
K7 Eight breaks run, table in finding 4: 6 green, 2 red. Unbroken file 10 green. coach_injury_severity_one_rule_test (2) and coach_one_rule_registry_test (32) green.
K8 sot_registry line ranges checked against the tree: 1027-1032 (selector), 500-504 (queryV4), 19-28, 546-567, 569-589, 67-141, 54-82 (exercise_repository), 1-214 (injury_vocab): all right; the closed OI-403 text and the open_issues removal are consistent; false statements: finding 7.

Not done: the full suite; test/contracts/injury_safety_tags_v13_behavioral_test and injury_recheck_v14_contract_test (not on my list; the refactor of the two copies is argued by reading only); `deno check` of the whole tree; no device run; the account-switch case of K4 was read, not run; aliases in the SUBSTITUTE direction are not relevant; no Supabase, no network, no commit.

## Tuning entry
- **2026-12-26** - blast-radius platform - 7 findings; 0 false_alarm; tuning: add to the ranking lens "a sum of bands: check which rows can ever sit in each band (rows with empty core_levels are always in the low band), and probe the planned-kind x substitute-kind crosstab over the whole library".
