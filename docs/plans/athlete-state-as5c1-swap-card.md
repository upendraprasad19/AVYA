# AS5c-1: T4's card, "stop planning a lift you keep swapping away" (dark)

Date: 2026-12-23 (v3, after rounds 1 and 2). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS5c and the T4 row. Starts from `docs/plans/athlete-state-as5c-retire-signal.md` (its table of corrections). Behind `enable_proposals` (default OFF). Execution mode: inline, one worktree. Two plan reviews, then a B-pass.
**AS5c is three landings:** 5c-1 this card; 5c-2 T3 (one set more or fewer for a muscle); 5c-3 the favour signal (the only one that touches `plan_generator.dart`). They share no code.
**Requires AS5b-2 landing B merged** (PR 606): `Proposal.askLabel` and `payload`, the ask without "Full:", and the payload passed to `decide` come from it.
No sync file, no migration, no Edge Function. `plan_generator.dart` and `exercise_selector.dart` are not touched.

## What exists (read 2026-12-23, `9d175fd2d`)
- `TrainingHistoryAnalyzer.demotedExercises()` (`training_history_analyzer.dart:372`): names in `swapped_from` of `schedule_*` rows of the last 84 days; one coach swap is enough. Two callers, both in `exercise_selector.dart` (`_pickCoreList` :124, reached through `pickV4`; the thin-day top-up :759), phase 2 and later. A demoted name and its loaded versions (`_demotedWithLoadedVersions`) sort LAST in a slot's pool: never excluded, never an empty slot. Names are compared exactly on the core path, lowercase in the top-up.
- A swap inside a workout writes no `swapped_from`. It is in the day's `session_changes_<day>` value (`readSessions`, `lib/features/train/services/session_changes.dart`): `planned` and `final` entries with a `slot` that is kept through a swap and null for an added exercise. A planned entry has the `name` as the plan had it and the `exercise_id`. A swap back leaves the original in its slot, two swaps leave the last name, a removal leaves no entry. Nothing says where the day came from (plan, template, hotel, coach). Stored from 2026-12-21 on, synced; on a reinstalled phone restored at the NEXT launch.
- Exercise logs (`WorkoutReadService.exlogRows`, day by `istDateForExlogRow`) are kept for ever. `exerciseNameKey` is the app's one "same exercise" rule.
- The decision log keeps every accept with its payload; `chosenTrainingDays` is the pattern for reading a choice from it.

## D1. The rule (pure, `lib/features/train/services/swapped_away.dart`)
`sessionSwaps(sessions of one day)` gives the lifts swapped away that day; `keptSwappingAway(...)` takes the swap days and done days per lift and today, and returns the lifts over the bar, with both counts, in D3's order. The file imports `session_changes.dart` (its field reads stay out of any file with an `exlog_` or `schedule_` literal, Gate 19).
- **Swap day of X:** a day with a session that has X in a planned slot and another exercise in that slot at the end; no session of that day ends with X anywhere; and X has no exercise log that day.
- **Done day of X:** a day with an exercise log of X, planned or not.
- **Over the bar:** in the last 84 IST days (today included), **3 or more swap days and more than twice as many swap days as done days**.
  84 days is the window the app already uses for coach swaps. Simulated (`docs/plans/athlete-state-as5c1-sim.py`, fixed seed, two years, one planned day a week; ever asked, median week of the first card):

| the user swaps X out | new lift | after a year of doing it |
|---|---|---|
| 1 time in 10 | 0.4% | 0% |
| 1 in 5 | 3% | 0.2% |
| 1 in 3 | 23% | 12% |
| 1 in 2 | 87%, week 17 | 84%, week 36 |
| 4 in 5 | 100%, week 2 | 100%, week 10 |

  Over 365 days the last cell takes 44 weeks; with "more than done" instead of twice, 1 in 5 is asked 18% of the time. The numbers go on the founder's list with the flip.
- **Not a swap away:** the replacement is a same-movement partner of X (`SameMovement.partnersOf`, both directions): the user wants this movement. A removal, cut sets, a move, an added exercise.
- **Which lifts:** a planned or a logged entry is resolved to its library row by `exercise_id`, then by `exerciseNameKey` of the name, then of a `name_aliases` entry. Left out: no such row, a custom exercise, a row that `CoreListSelector.isCoreAt` refuses for the level of the next phase, exactly as the core pool does (code review: at first an easier level counted too, for a lift the next phase would not plan) (such a row is planned only by a family fill or a thin-day top-up, where an accept changes little), a lift already put last (D2) and the loaded versions that sink with it. A template day with a core lift does count: the user swapped it out all the same.

## D2. The accept and its reader
Payload `{value: ['<library name>'], ids: ['<library id>'], swaps: n, done: n}`. `putLastExercises()` (`lib/features/train/services/put_last_exercises.dart`): with `ProposalsFlag.enabled`, for every `t4` accept of the last 365 IST days (today less the decision's `day` is under 365 calendar days, both day keys), the library's current name for the id, else the stored name; entries that are no String are skipped. Else empty. "Retired" is not used: it names a removed library row (`naming_conventions.md`).
A year, because a lift that sorts last is rarely planned and nothing else could bring it back. The rule looks back 84 days, so when the year ends old swaps ask nothing again.
`demotedExercises()` returns its set plus `putLastExercises()`, added after its own walk in a `try` of its own: a failure costs only the new names. OFF, or without an accept: the same set as today. This is the only change to the plan engine; its loaded versions sink with it, as for a coach swap.
On a phone whose log has not been read yet (a new phone's first minutes) or was written by a newer app, the set is empty and a plan built then plans the lift as before; the next build reads it. Tested, not prevented.
Principle 6 (a per-device flag must not gate a value that syncs): the only writer of `enable_proposals` is the debug dev panel, and the flip deletes it. Written in the ledger entry.

## D3. The card
`swapAwayCandidateProvider` in `proposals_provider.dart`, added to `proposalCandidatesProvider`: the guards of T1's provider (token, owner), a `try` with telemetry that answers null, follows `calendarWeekProvider`, `restoreCompletedTickProvider` and `proposalDecisionsProvider` (the order below reads the answers), and raises nothing before `SyncService.restoreSettledForCurrentUser`: with half the logs restored "you did it on 0 days" would be false. A restore that never settles (an offline start) means no card in that run of the app. The gate does not cover the sessions, which a reinstalled phone restores later: until then swap days are too few, so the card comes later, never wrongly. Today is `istTodayStr()`, read inside.
Cost: the sessions of the last 84 days are read first by their day keys (84 lookups); the exercise logs are walked only when a lift has 3 swap days, and nothing for a free user. Two years of history (2,415 rows): 6 ms on the server.
One lift a card. **The order:** by the day of the latest decision with that lift's key, of any kind: never answered first, then the oldest day; then most swap days, then the name. So a "Not now" brings the NEXT lift after the 14 days, and the same one only when no other is over the bar (decision 17: a declined proposal comes back after two weeks). The answers are found by the key `t4:<library id>`. "Don't suggest this" stops T4 as a whole, as for every code.
An ask: `askLabel`, no Gentle. The accept writes the log only, so it takes the synchronous path.
T4 is late in the catalogue: with three earlier cards open it waits. Accepted.

## D4. Words (the founder confirms them before the flip)
Reason: `In the last 12 weeks you swapped out Leg Press on 4 days and did it on 1 day.` (`and did not do it.` when 0)
Change: `From your next phase Leg Press is picked last for its place in the workout, for a year. It is still used when nothing else fits, and when you repeat a phase. This plan stays as it is.` With a loaded version that sinks too: `Leg Press and its loaded versions are picked last for their place in the workout`. (True in phase 1, where a rebuild does not read the set; a coach rebuild in phase 2 or later applies it sooner.)
Button: `PLAN IT LAST`
Name in the list of stopped suggestions: as it is ("Exercises you keep swapping").

## Files
New: `swapped_away.dart`, `put_last_exercises.dart`. Changed: `training_history_analyzer.dart` (the union), `proposals_provider.dart`, `proposal_copy.dart`, `exercise_repository.dart` (`hasLoadedVersion`), `core_list_selector.dart` (`isCoreAt`).
Pins that change with it: `session_changes_walks_and_scans_test.dart` (allowed readers), `signed_out_provider_rebuild_behavioral_test.dart` (token sites and a case with a seed), `scripts/exercise_seam_lib.dart` when a new file calls `getAll()`, `athlete_state_registry_test.dart`, the sweep closure (grows; the sweeps run).
Docs: athlete-state.md (rule row; the session-changes row says "none until AS5"), sot_registry (`session_changes_store` reader; concept `put_last_exercises`), blast radius, naming, functionality flow, ship-dark entry, train and plan-engine CLAUDE.md, OI-365 item 2, the review record.

## Tests (each mutated once)
Pure: 2, 3, 4 swap days against 0, 1, 2 done days; day 83 / 84, tomorrow; an alias; two sessions of a day, X put back in the second; A to C then B to A; removed, added, moved, a null, unknown or broken slot; a partner both ways; another spelling; an id whose name changed; a custom, an unknown, a coreless row and one above the user's level; a loaded version of a put-last lift; the order: never asked, declined, tie.
Real Hive: workouts with a swap finished through the real notifier and store, then the card; an accept, then `demotedExercises()`; an accept 364, 365 and 366 days old; an unread log, a newer log version, a value that is no list; a sign-out and the log restored; another owner; before the restore has settled; a throw hides only this card; OFF: the same set, nothing walked. Every sequence of three answers over two lifts through the real log and engine; the log unread, then read; an accept, then PRO lapsed (the lift stays last). A phase-2 plan built after an accept no longer has the lift first in its slot, and no day is shorter; the thin-day top-up reads the set too (proven by `thin_day_topup_behavioral_test.dart` through the same function). Pins: `putLastExercises(` has one caller in `lib/`, `'t4:'` is spelled once.
The generator golden hashes do not move.

## Limits, stated
Sessions before 2026-12-21 hold nothing. A machine that is always taken looks like a dislike; the card asks. The slot may get a row that fits its sub-focus less, or the same lift when nothing else fits. "Repeat this phase" keeps its pinned lifts, a put-last one too. A lift a coach swap already sinks may still be asked about: that sinking ends after 84 days. No screen takes a lift out of the year; the user can still add it to any workout or template. A lift that only a family fill plans is never asked about.
**Not in this landing:** T3, the favour signal, a screen that lists the put-last lifts, the coach explaining a missing lift (AS6).

## Round 1 (two seats, on v1): needs-changes. A: 5 P2, 5 P3. B: 2 P1, 8 P2, 5 P3
Folded: the dependency on AS5b-2 B and the pins (B P1s); the bar (twice, and 84 days instead of 365, which also ends the return right after the year); lifts the generator never plans; ids; the order that lets the next lift be asked; the restore gate; the walk's order; the try; the words; the name "retired". No change: a t4 card behind three earlier ones.

## Round 2 (a fresh seat, on v2): needs-changes, 0 P0, 0 P1, 1 P2, 9 P3
All folded: the words in phase 1 and for a repeated phase, the order over every kind of answer, the decisions watched, what the restore gate covers, the level test instead of "has core levels", loaded versions, ids and aliases for logs too, the day boundary, more tests and two pins. The simulation was run again by the seat with the same output; it assumes a lift that is planned every week, so real evidence is thinner. The seat called the plan converged with these in.
