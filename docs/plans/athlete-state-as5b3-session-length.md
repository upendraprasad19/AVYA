# AS5b-3: T2's card, "plan shorter workouts" (dark)

Date: 2026-12-23 (v4: rounds 1 and 2 and a confirming pass folded in; converged). Tier L: `session_budget.dart` is plan-engine code (platform), and the plan-generator sweeps run in CI. Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS5b and the T2 row ("session length the user completes" sets `session_duration_minutes`), decisions 12, 14, 17. Behind `enable_proposals` (default OFF), no flag of its own, as T1 and T4. Execution mode: inline, one worktree. Two plan reviews, then a B-pass. Built on AS5c-2 (PR 609), which merges first.
No migration, no Edge Function, no sync file, no change to what a session stores. `plan_engine/plan_generator.dart` is not touched: every build already reads the minutes.

## What exists (read 2026-12-23, `2bcd0b817`)
- `userBox['profile']['session_duration_minutes']`: 30, 45 or 60, and 90 for an advanced user (`sessionDurationOptions`, `edit_profile_screen.dart:86`); empty means 60; read through `SessionBudget.minutesForLevel` / `resolveMinutes`. The plan fits each day to about that ("About N min": a day under 60 may run about 5 minutes over). Written by Edit Profile only, which seeds its form from `userProfileProvider` and sends the length with every save. Synced and restored with the profile.
- `last_phase_profile['session_minutes']` (`workout_schedule_read_service.dart:268`, user-scoped, this device only): the minutes the current phase was BUILT at. Every new phase writes it; an Edit Profile rebuild, a coach rebuild and a restore never do.
- `userProfileProvider.notifier.updateProfileIf(build, stillOwner:)`: decides and writes under the profile lock, checks the owner inside it, refreshes the provider, says whether it wrote.
- `session_changes_<day>` (AS1c) holds each Active Workout session: the planned sets of each slot, the readiness level and Red-day drop, and per lift still in the workout at the end its slot (null when added), `sets`, `checked`, `warmups`, `write_failed`, `chat`. A removed lift has no entry. Only the Active Workout writes it; it syncs and restores. **So OI-721 (the two meanings of a workout log's `duration_seconds`) does not block T2**: no duration is read.
- T3 (AS5c-2) is silent when all muscles are short alike and names this card as the answer.
- Nothing in the app adapts the length. The coach can shorten one day.

## D1. The rule (pure, `lib/features/train/services/session_length.dart`)
Over the Active Workout sessions of the current phase (from the plan's start day to today, at most the last 35 IST days; the start is turned into a day key as `TrainingDaysMover.planEnd` does the end).
**Left out:** a day with more than one session (one workout in two halves would read as two short ones); a Red-readiness session (the app itself plans less that day); one in which an added lift has a checked set (warm-ups not counted) AND a planned lift, removed or still there, has nothing done (the user made another workout of it); one with a chat entry, a failed write, or an unreadable count in a planned slot; one with nothing done.
**Per session** that is left:
- planned = the sets of the planned slots;
- done = per slot the checked sets plus the warm-ups that took a planned row, at most planned: the arithmetic inside T3's `liftSetsOf`, moved to one function (`doneOfPlanned` in `session_changes.dart`) that both call; their guards stay their own. A swapped lift counts as done (T3 counts for a muscle, this for the workout). A removed or never opened lift is not done. An added lift counts for nothing;
- **at the end** = the sets not done after the last set done. The planned slots stand in the order of the final list; a removed one stands right after the slot planned before it (the first one stands first). Walking back from the last: everything of each slot with nothing done, then the open sets of the first slot that has some, and stop.
**The offer** is the largest length the app offers below the one the profile resolves to (which the level has capped already); the second such length when half of the sets or more are not done and there is one. At 30: no card. (An odd stored 50 or 75 gets 45 or 60; its bar is borrowed from the measured step to that length.)
**The bar:** 6 or more sessions; more than half of the sets not done are at the end; and the share not done is at least **20% for an offer of 45, 30% for 30, 25% for 60 or 90** (the first step decides). A step costs planned sets: 60 to 45 plans 12% fewer (283 to 248 in a phase), 45 to 30 32% fewer (248 to 169), 90 to 60 18% fewer (361 to 298). So the user whose plan fits is not asked, and one just over the bar loses a few percent of the sets done.

Measured on real plans (`athlete-state-as5b3-measure.dart.txt`, output `.log.txt`): 360 plans (three goals, three levels, the four equipment tiers, 3 to 6 days, phases 1, 2, 3, 5 and 6, every second one of the grid; at 90 minutes the 120 advanced ones), the app's time model with each lift up to 30% faster or slower for this user, a day's time varying by 5 minutes, 3% of the sets skipped at random unless named.

| the user | asked in one phase | sets not done | sets done in the phase | asked again in the next phase |
|---|---|---|---|---|
| set to 60, has 60 | 0% | | | |
| set to 60, has 55 | 4% | 16% to 4% | 241 to 228 | 0% |
| set to 60, has 50 | 42% | 20% to 6% | 231 to 230 | 0% |
| set to 60, has 45 | 88% | 26% to 11% | 213 to 220 | 0% |
| set to 60, has 40 | 96% | 36% to 19% | 182 to 192 | 24% |
| set to 60, has 30 | 100% (94% two steps) | 60% to 18% | 114 to 140 | 6% |
| set to 60, has 40 on two days of three and 75 on the third | 93% | 27% to 16% | 208 to 208 | 3% |
| set to 60, has 60, 1.25 times slower | 66% | 22% to 7% | 223 to 225 | 0% |
| set to 45, has 45 | 0% | | | |
| set to 45, has 35 | 94% | 35% to 7% | 162 to 156 | |
| set to 45, has 30 | 99% | 48% to 17% | 129 to 140 | |
| set to 90, has 60 | 62% | 31% to 5% | 250 to 264 | 0% |
| set to 90, has 90 / 75 | 0% / 6% | | (75) 250 to 224 | |
| has the time, skips 10% to 35% of the sets anywhere | 0% | | | |
| has the time, always leaves out the last lift | 15% at 60, 0% at 45 | 21% to 20% | 206 to 198 | |
| has the time, leaves out each lift 1 time in 5 | 3% | | | |

Who is short of time by a quarter or more does as many sets or more, spread over the whole workout instead of the last lifts missing; who is just over the bar (55 of 60, 35 of 45, 75 of 90) does 4% to 10% fewer. Not measured: a repeated phase, injuries, a finisher. The plan and the simulated user share one time model, apart from the 30%: real users may differ more. The numbers go on the founder's list for the flip.

## D2. When there is a card
Only while **the phase was built at the length the profile has now** (`last_phase_profile['session_minutes']` equals the resolved profile length, and `PlanEngineFlags.adherenceGateEnabled`, the switch of the write, is on). This one test covers the accept itself, a crash between its two writes, a length changed by hand with or without a rebuild, a second phone and a restore. A phone that did not build the phase (a reinstall) has no such value: no card until its next build. It replaces "no card while an accept is newer than the plan's start".
`t2` returns after **28 days** (`returnDaysOf`; decision 17: training volume), one ask a phase, not 14.

## D3. The accept
Key `t2:<from>:<to>`. Payload `{value: <to>, from: <from>, sessions, planned, done}`.
Order: the write, then the record. The write is `updateProfileIf` with `stillOwner`, and inside the lock the stored length must still resolve to `from`; else it writes nothing and nothing is recorded. The card's second place (Home, the Captain's Log) therefore does nothing on a second tap. All that is needed after the wait is taken before it, and a "Don't suggest this" given during it stays the last answer, as `_moveDays` does. The shared part of the two becomes one function.
The current plan stays: a rebuild would throw away the user's swaps. The next phase, a repeat and any rebuild use the new length.
The way back is Edit Profile, where the new value stands. Nothing else reads the accept, so a user who sets 60 again keeps 60.

## D4. The card and T3
`sessionLengthCandidateProvider` in `proposals_provider.dart`, as T1, T3 and T4: `_mayAsk(ref, t2)`, the calendar week, the profile's length and level, a `try` with telemetry. The walk (`phaseSessions` in `session_length_reader.dart`) reads at most 35 day keys, no log, no library.
**One cause, one card.** The last lifts of a day are often one muscle. `openProposals` drops T3, before the cap of three, while T2 is OPEN: a T2 that was declined or stopped does not silence T3.
After a T2 accept T3's 35 days still hold workouts of the longer plan, up to 35 days into the next phase. So T3's provider asks for the day of the latest T2 accept, whatever was answered after it: on or after the current plan's start (the shorter phase is not built yet) it answers null; before it, and less than 63 days ago (28 of a phase and 35), T3 reads only the days from the plan's start on. Older: nothing of the longer plan is left in its window. `muscleDoneShort` gets the first day it may read.

## D5. Words (the founder confirms them before the flip)
Reason: `In 8 workouts of this phase 74 of 200 planned sets were not done, most of them at the end.`
Change: `From your next phase workouts are planned for about 45 minutes instead of 60: fewer sets, so that you reach the last ones. The exercises and the split of your days may change. You can set it back in Edit Profile. Your current plan does not change now.`
Button: `PLAN 45 MINUTES`. While it is written: `SAVING...` (the card shows `MOVING...` today, T1's word; the words come from the wiring). A failed write says `Nothing was changed. Tap again to try again.` Name in the list of stopped suggestions: `Session length` (exists).
No time the user took is shown: FINISH lets them retype it, so the card could contradict the history.

## Files
New: `session_length.dart`, `session_length_reader.dart`. Changed: `session_changes.dart` (`doneOfPlanned`), `volume_step.dart` (calls it), `session_budget.dart` (`sessionLengths`, the one list; the screen's `sessionDurationOptions` takes from it what the level allows), `edit_profile_screen.dart`, `proposal_catalogue.dart` (28 days), `proposal_engine.dart` (T3 beside T2), `proposals_provider.dart`, `proposal_cards.dart`, `proposal_card.dart` (the running word), `proposal_copy.dart`.
Pins: `session_duration_chip_wording_test.dart:41` (the literal list, repointed), `session_minutes_by_level_test.dart`, `proposal_catalogue_test.dart` (t2: 28), `proposal_engine_test.dart`, `session_changes_walks_and_scans_test.dart` (allowed readers), `signed_out_provider_rebuild_behavioral_test.dart`.
Docs: athlete-state.md, sot_registry (`session_changes_store` readers, the length's writers), `naming_conventions.md:455`, `lib/features/profile/CLAUDE.md:61`, train CLAUDE.md, functionality flow (TRAIN-53), the ship-dark entry of `enable_proposals`, the design (the T2 row, the usual-length row, §4's return days, AS5b: OI-721 is no blocker), `docs/plan-reviews/as5b3-session-length.md`, OI-707, OI-721 (still open for a "usual session length" on the log; "who needs it" and "blocked on" corrected), blast radius, the context budget.

## Tests (each mutated once)
Pure: every entry kind and every reason to leave a session out; a lift swapped, moved, removed first, in the middle and at the end, added only; warm-ups in planned and added rows; 5 / 6 sessions; each bar just under and at it; exactly half at the end; the walk back over several lifts; the offer at 30, 45, 60, 90, two steps at half, a stored 50, 75 and 120, an empty one, a level that lost 90. T3's own tests stay as they are (the moved arithmetic).
Real Hive: workouts finished early through the real notifier, then the card and its words, the accept, the stored profile, the refreshed provider, a next phase built by the real service with fewer sets and a new `session_minutes`; the length changed by hand, with and without a rebuild: no card; the value missing, or its switch off: no card; sessions of the phase before do not count; a decline and 27 / 28 days; stop; the length changed between the draw and the tap; a second tap; another owner before and during the write; a throwing write records nothing; PRO lapsed; signed out; not restored; OFF; T3 hidden beside an open T2, back after a decline and after a stop, silent after an accept until the next phase starts, then counting only that phase's workouts, and all 35 days again from day 63; a repeated phase after an accept, with one of the user's own exercises.
The measurement as a test in `test/train/` on a sample: asked at least 80% of the time (45 of 60), never (45 of 45, 60 of 60, 25% anywhere).

## Limits, stated
Someone who dislikes the last lift and always leaves it out is asked in 1 case in 7 at 60 minutes; one tap says no. A user with short and long days gets one length for all of them. A workout never finished leaves no record. Workouts told to the coach or ticked off do not count. Longer workouts are never suggested: finishing everything does not say that the user wants more. A repeated phase keeps its lifts, and one of the user's own exercises there keeps its sets, so its days can stay longer; from 60 to 45 a Build plan of 3 to 5 days changes its split, and then a repeat is built new. A phase that is being built while the user taps is still built at the old length; the one after it changes. A length set to 45 with a rebuild and back to 60 without one reads as a 60-minute phase; so does a phone that built its first plan before the profile was restored: one needless ask at worst. A warm-up ticked on a planned row counts as a set done, as in T3. With `disable_adherence_gate` set there is no card. A lighter next phase shows the change one phase later. For a user with the Strength focus a swap in the current plan is given 30 seconds less rest after the accept. T3 accepted earlier stays in force beside a shorter plan. The coach is not told (AS6a).

## Round 1 (two seats, on v1): needs-changes. A: 2 P1, 11 P2, 7 P3. B: 3 P1, 9 P2, 7 P3
Both found that a length changed outside the card, or a crash inside the accept, would bring the card back at once on old sessions (D2). B: the accept wrote through a door without an owner check that left Edit Profile's form stale (D3), and T3 could be silenced for ever (D4). A: a removed lift had no place in "at the end" (D1). Folded too: Red days, two sessions a day, remove and add, one function for the count, two steps, 28 days, no time shown, the words, the pins, a wider measurement; it showed that 45 to 30 at the 20% bar would ask 12% of the users whose plan fits, hence a bar per step. Not taken: weighing sets by their time (the bars are measured in sets, the effect too); T2 waiting for a T3 accept (one set less a week does not explain a fifth of the plan).

## Round 2 (a fresh seat, on v2): needs-changes, 0 P0, 1 P1, 5 P2, 11 P3
P1: "remove and add" had two readings; such a workout is left out now. P2: T3 came back once the shorter phase was built (v3 held it 35 days after the accept, the wrong clock; see the confirming pass); the built length depends on a switch (named) and can agree wrongly (Limits); the three percentages were not in the log and the claim was too strong (printed, reworded); the measurement lacked user types (added); odd stored lengths (defined by the offer). P3s folded, but for: T2 cut by the cap of three (T3 stands after it and is cut too); Edit Profile opened during the milliseconds of the write.

## Confirming pass (the same seat, on v3): 0 P0, 0 P1, 1 P2, 7 P3
P2: the 35 days must count from the end of the old phase, not from the accept (D4 now reads the plan's start). P3s folded: the latest accept counts whatever came after; skipping a lift and doing an added one is another workout too; the borrowed bars; the tier; "does not change now". Not taken: other words for "instead of 60" when the length was never set (the plan in use is planned for 60). With them in there is no open finding.
