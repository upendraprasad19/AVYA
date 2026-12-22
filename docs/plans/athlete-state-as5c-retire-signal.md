# T4's retire signal: swaps made inside a workout (draft input for the AS5c plan)

**Not a converged plan, and no code exists.** It was written as AS5b-1 (v2 below). Review round 2 found that it moved a lift without asking, while decision 12 and catalogue row T4 want a card. The rule therefore moves to AS5c, where only an accepted card may change the plan. The AS5c plan starts from the text below with these corrections, and is reviewed twice as its own plan.

| Round 2 finding (seat C: 1 P1, 5 P2, 7 P3) | What the AS5c plan does |
|---|---|
| P1 a silent plan change against decision 12 and T4 | the rule raises a card; D2's union and D4's flag go |
| P2 the simulation table is wrong for a lift with no history | the table in D1 is void. Re-run (3,000 runs a cell, two years; ever over the bar, no history / a year of history): 1 in 10: about 3% / 0%; 1 in 5: about 14% / 0%; 1 in 2: about 97% with no history. Commit the script with its seed before quoting a number |
| P2 a lift planned twice a week can be over the bar with 42 done days against 52 swap days | the card states both counts; decide whether that is right, and pin it |
| P2 "nowhere in the final list": the session's or the day's | the day's: any session of that day that keeps the lift undoes the swap |
| P2 the flag's meaning, P2 principle 6 | moot without the flag |
| P3 the repeat-phase path DOES read the demoted names (`exercise_selector.dart:462`, `:539`), and one build can ask more than twice | correct both sentences |
| P3 a new `['field']` literal in the analyzer reddens Gate 19 | all field reads in the pure file |
| P3 a same-movement swap to other kit also demotes the kept version through `_demotedWithLoadedVersions`; spelling is compared exactly downstream | settle both |
| P3 a build between the session restore and the log restore; a midnight fixture; `athlete_state_registry_test.dart`; a walk guard no mutant can kill | tests and docs lists |

---

# Version 2, as reviewed

Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` AS5b ("the analyzer windows read full history and session changes"; flag `enable_full_history_preferences`), G11. Built on `986721c9d`. Execution mode: inline, worktree and branch `as5b1-swap-preferences`. Tier L (`plan_engine/**`, platform). Dark. No migration, no deploy, nothing new stored or sent.

**The founder has not decided** whether a swap inside a workout should teach the plan (OI-365, audit item 4; the design's decision 29 only lists "preferences from full history"). It is built dark; the question goes to the founder with the flip.

**AS5b is split.** 5b-1 (this). 5b-2: T1, the training-days card. 5b-3: T2, session length, blocked on OI-721. Three rules with three inputs and no shared code.

## What is there today (verified at `986721c9d`)

- `TrainingHistoryAnalyzer.demotedExercises({recentDays = 84})` returns the names in `swapped_from` of `schedule_*` rows of the last 84 days; ONE is enough. Two readers, both in `exercise_selector.dart` (`_pickCoreList`, `topUpDays`), from phase 2 only. A demoted row, and its loaded versions, sort LAST in a slot's pool: never an exclusion, never an empty slot.
- Only `SwapService.swapExerciseInDay` writes `swapped_from`: a swap the coach makes. It also runs once per planned day for an injury, and a reschedule copies the row, so its rows do not count acts. A swap inside a workout changes the session only.
- Every saved Active Workout stores its planned and final lists (`session_changes_<day>`; `slot` is kept through a swap, null for an added exercise), synced and restored, from 2026-12-21 on. Only `swapExercise` puts another name in a planned slot. A swap clears the slot's checked sets, so X gets no log from that session unless the coach had logged it.
- Exercise logs are kept for ever.

## D1. The rule

The answer is today's set, untouched, **plus** the lifts the user keeps swapping away inside workouts:

A **swap day** of X is a day whose stored session has X in a planned slot, another exercise in that slot at the end, X nowhere in the final list, and no exercise log of X that day.
A **done day** of X is a day with an exercise log of X.

X is added when, over the last 365 IST days, it has **2 or more swap days and more swap days than done days**.

- **A year, on both counts.** A demoted lift sorts last, so it is rarely planned and its counts stand still: without a window it could never come back. A year also lets forty old sessions stop hiding a lift that is now swapped every time.
- **More, not "as many".** Simulated over two years, one planned day a week (4,000 runs a cell; a demoted lift still planned 5% of the time):

| the user swaps X out | ever demoted, this rule | ever demoted, "as many" | demoted at the end, this rule |
|---|---|---|---|
| 1 time in 10 | 0.7% | 6% | 0% |
| 1 in 5 | 3% | 19% | 0.1% |
| 1 in 2 | 92% | 98% | 62% |
| 4 in 5 | 100% | 100% | 97% |

- **Coach swaps stay on today's rule**: 84 days, one is enough, and they do not add to the count. So an injury swap over a week and a rescheduled swap mean what they mean today.
- **Not counted:** a removed exercise, cut sets, an added one, a move, a swap undone before the end, an X that another swap put back.

Names compare by `exerciseNameKey`. The day of a session is its store key's; the day of a log is `WorkoutReadService.istDateForExlogRow`. The name added is the newest planned spelling, and is not added again when today's set holds it in any spelling. Numbers are proposals, on the founder's list for the flip.

## D2. Where it lives

- New pure file `lib/shared/repositories/plan_engine/swap_preferences.dart`: `sessionSwaps(sessions)` (the names of one day's sessions swapped away, with their spelling) and `keptSwappingAway({swapDays, doneDays, today})`. No clock, no Hive.
- `demotedExercises()` keeps its signature and stays the one reader. Its body is unchanged and OFF ends there; ON it adds the result of one more walk (`session_changes_*`; the logs only when some lift has 2 swap days), in its own try, so a failure costs only the new names.
- `session_changes.dart` stays where it is (`lib/features/train/services/`) and is read through `readSessions`. The plan engine then imports one pure file from a feature, as `lib/core/services` already does; moving it would touch five pins for no behaviour. `plan_generator.dart` and the selector are not touched.

## D3. `weakMuscles` stays at 84 days

The design's scope line says "the analyzer windows". A weak point is about now: over a full history a muscle trained hard long ago would hide that it is neglected today. The design row is amended.

## D4. The switch

`PlanEngineFlags.fullHistoryPreferencesEnabled` (key `enable_full_history_preferences`, the design's; `== true`, OFF on a read error), one debug-only writer beside `learnedNextLoad`'s, a dev-panel row, `docs/ship_dark_pending_review.yaml`. It takes effect at the next plan build. **Design principle 6** says a per-device flag must not gate a value that syncs, and a built plan syncs: the only writer is the debug dev panel, no user can turn it on, and the flip deletes the flag, so two devices of one account never differ outside a tester's phone. Written in the ledger entry.

## Limits, stated

A machine that is taken on two days before the lift was ever done demotes the lift; it sorts last until the year is over or it is done more often. The slot may then get a row that fits its sub-focus less (the demoted key ranks first): measured in the tests. A swap says "not this", also when the user only prefers another. A swap in a template or an extra workout counts too. A lift known by two accepted spellings is two lifts. No screen shows or resets the list; T4's card (AS5c) must read this rule and not count again. The repeat-phase path ignores demoted names, as today. Sessions before 2026-12-21 hold nothing.

## Tests (each red before the code)

- `test/plan_engine_v4/swap_preferences_test.dart` (pure): 1, 2, 3 swap days against 0 to 3 done days (2 against 2 is free); day 364 / 365 for both counts, tomorrow; two sessions of one day; X put back; A to C then B to A; removed, added, moved, a null and an unknown slot, a slot with a broken entry; a new spelling of the same name; the newest spelling returned.
- `test/contracts/swap_preferences_behavioral_test.dart`: two workouts with a swap, finished through the real notifier and store (the harness of `session_changes_store_behavioral_test.dart`), then `demotedExercises()`; a done day more frees it; a chat-logged lift swapped away is a done day; a coach swap still answers alone at once and does not add to the count; a restored value; an account switch; an unreadable value costs only itself; a built phase-2 plan no longer has the lift first in its slot, and with each slot's first pick demoted no day is empty or shorter (the number of slots whose sub-focus fits worse is printed and recorded in this plan).
- OFF: with swaps stored, `demotedExercises()` is what it was; the generator's golden hashes do not move.
- Edited pins: `session_changes_walks_and_scans_test.dart` (the allowed readers gain one), `docs/sot_registry.yaml` `session_changes_store` (a reader; its "no screen" sentence still holds). New pins: one caller of the rule, the key spelled once.
- Mutants: every clause of D1.

## Docs

`docs/architecture/athlete-state.md` (rule row; the session-changes row says "none until AS5"), the design's AS5b lines, `docs/sot_registry.yaml` (the swap concept too), `docs/naming_conventions.md`, `plan_engine/CLAUDE.md`, `lib/features/train/CLAUDE.md`, OI-365 item 4, the ship-dark entry, functionality-flow, the context budget, `docs/plan-reviews/as5b1-swap-preferences.md`.

## Not in this landing

T4's card and the favour signal (AS5c). OI-365's other findings.

## Review log

Round 1 (v1, seats A and B, both `needs-changes`: A 2 P1, 5 P2, 6 P3; B 2 P1, 6 P2, 5 P3):

| Finding | Answer |
|---|---|
| A P1 one coach swap and a reschedule are two swap days; A, B P1 an injury swap stamps every day | D1: coach swaps keep today's rule and are not counted |
| B P1, A P2 no way back, old done days hide a new dislike | D1: a year, on both counts |
| B P2 the tie | D1: more, not as many |
| A P2 X put back, X logged in chat | D1's swap day |
| A P2 day identity | D1 |
| A P2 two tests and the blast-radius line; B P2 the move is not needed | D2: no move |
| B P2 principle 6 | D4 |
| B P2 T4 and a hidden preference | Limits |
| B P2 OI-365 item 4 is the founder's | the top of this plan; the flip |
| B P2 slot quality unmeasured | Tests |
| P3 spelling, template days, two calls a build, tests | D1, Limits, D2 (the second call only for a thin day), Tests |
