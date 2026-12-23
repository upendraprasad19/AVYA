# AS5c-2: T3's card, "one set fewer for a muscle" (dark)

Date: 2026-12-23 (v3 with the confirming pass folded in). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS5c and the T3 row. Behind `enable_learned_volume_step`, which needs `enable_proposals` (both default OFF). Execution mode: inline, one worktree. Then a B-pass. Built on AS5c-1 (PR 607), which merges first.
**"One set more" is dropped** (founder, 2026-12-23, after round 2, C6): the app already adds a set for a recovered user whose lifts hold and for a stalled lift, and as drafted the card would ask nearly every steady user who does not use the check-ins, without knowing whether they recover.
No sync write, no migration, no Edge Function. `plan_generator.dart` is not touched: it already calls `VolumeTitration.resolveDeltas(phase:)`.

## What exists (read 2026-12-23, `62b5a65e7`)
- **The app already changes sets by itself.** At a fresh advance (`applyVolumeTitration: pins == null`: `pro_phase_advance.dart:989`, `workout_schedule_read_service.dart:732`) `VolumeTitration.resolveDeltas` gives each major group -1, 0 or +1: -1 when a lift's latest estimated max is under the one before; +1 when none is and the readiness check-ins say recovered; else nothing. `PlateauScan.mergePlateauSetDeltas` then adds +1 to a stalled group that has NO entry yet.
- `applyToWeeks` turns a -1 into one set off one lift a week, in the weeks before the deload week (there only the stash changes). It never goes under 2 sets or under the group's weekly minimum (`SessionBudget.weeklyBand(...).bottom`). Of 3,519 declines in the step-4 plan's simulation about 2,236 (its estimate) were refused for that. In a lighter phase (4, 8, 12: `archetypeForPhase`) every weekly top is the minimum: nothing moves.
- So someone who leaves out sets of one muscle workout after workout keeps getting them planned as long as the lift holds. Only the user can say that this is what they want.
- `session_changes_<day>` holds per session the planned sets of each slot before the Red-day drop, the drop, and per final entry `sets` (raised by an added set), `checked`, `warmups`, `write_failed`, `chat`.
- Edit Profile, a coach rebuild and a repeated phase never call `resolveDeltas`: they plan the base, without titration, today too.

## D1. The rule (pure, `lib/features/train/services/volume_step.dart`)
Over the last 35 IST days, today included, per budget group (`BudgetMuscleGroups.creditedOf` over the library row's `primary_muscles`: the mapping `applyToWeeks` places a set by). A lift that credits two groups counts for both.
**Per SET.** Per session and planned lift that ends in its own slot: planned = its planned sets less the Red-day drop on that slot; done = `checked` plus the warm-ups that took a PLANNED row (`warmups - added`, never under 0, where `added` = final `sets` less `planned`, never under 0: the Red drop has already lowered the final sets), at most planned. The lift counts only when something was done. Not counted: a swapped, removed or added lift; `write_failed`; a chat entry other than none; a set text that is no number; a lift the library does not have; one logged timed, cardio or distance. Two sessions of a day are two entries of one training day.
**The bar.** Trained on 4 or more days; 30% or more of the planned sets left out; and that share at least twice the share of all other groups together (no planned sets, or none left out, elsewhere: the clause holds). The last clause keeps out the user who runs out of time or was ill: they leave out sets everywhere, and a card per muscle is the wrong answer to that (session length, T2).
Simulated (`docs/plans/athlete-state-as5c2-sim.py`, fixed seed, one year, the other muscles at 5%; ever asked, median week):

| sets of the muscle left out | trained once a week | twice |
|---|---|---|
| 1 in 10 | 0.7% | 0.6% |
| 15% | 17% | 13% |
| 1 in 5 | 69%, week 22 | 64%, week 18 |
| 30% | 100%, week 7 | 100%, week 4 |

  When EVERY muscle is short by the same 30%: 17% and 9%.
**Complete days.** A day of the window with an exercise log of the group and no stored session (another phone that has not synced here, a workout told to the coach, a day before the app stored sessions) makes the counts wrong: no card for that group. This replaces the restore marker (it proves the first restore only).
**No card** when the next phase is a lighter one; while an accept for the group is in force (D2); when `resolveDeltas(phase: next)` already takes a set of the group away; with `disable_volume_titration` set (an accept would do nothing).
**Only with room.** In the current plan's latest whole week that is no deload week, credited as the budget credits, the group has more than the weekly minimum (`weeklyBand` for `FitnessGoals.of(profile goal).planGoal` and `effectiveLevel(experience, phase + 1)`; squats and lunges not credited to Glutes, the quieter of the two credits) and a lift of 3 sets or more. In a lighter phase the rows stand at the minimum, so no card then. This is an estimate, the next phase is built afresh.
**Acceptance: at least 85% of the accepts the room rule lets through change a week of the next plan.** Measured by a test helper: for each profile of the step-4 gate and the advances 1 to 2, 2 to 3, 4 to 5, 5 to 6, and each group the room rule passes on the plan of phase n, `generateV4` of phase n + 1 with and without the accept, no training history (so a stalled or a focus group is not in this number; the merge tests cover them). A sample of the profiles (every goal, level, tier and day count, 60 minutes) runs in CI, as its own file `test/train/volume_step_share_test.dart` (17 seconds; `test/plan_generator/` is for the scoped sweeps). **Measured 2026-12-23 over all 144 profiles and four advances: 1,287 of 1,420 accepts (91%) change the next plan.** By days a week: 3 days 59%, 4 days 89%, 5 days 96%, 6 days 92%; by goal 86% to 96%; lowest by muscle Chest 81%. So a 3-day user's accept does nothing in 4 of 10 cases, which the words cover ("if the week can spare it"); on the founder's list for the flip. No accept took two sets in a week or changed an exercise. Under it the room rule is tightened, not the number.
**One card, one group:** never answered first, then the oldest answer (key), then the largest share, then the name.

## D2. The accept and its reader
Key `t3:<group>:fewer`. Payload `{value: [<group>], step: -1, planned: n, done: n}`.
**An accept holds for 84 days**: the two or three fresh phases built in them. It is relative to what the app would plan, not to the last plan, so it never adds up. After it the evidence decides anew. `acceptedVolumeSteps()` (`lib/features/train/services/volume_step_accepts.dart`): with the flag on, the groups of the `t3` accepts under 84 days old; a `value` that is no budget group or a `step` that is not the int -1 is skipped.
At the end of `resolveDeltas(phase:)`, in a `try` of its own, an accepted group gets titration's answer less one, never under -1: +1 becomes 0, nothing or -1 becomes -1. A group without an entry that the plateau rule would give a set (`PlateauScan.plateauedGroups`, merged AFTER this by `putIfAbsent`) becomes 0 too: its normal answer is +1. A 0 stays in the map, so nothing is added on top, and `applyToWeeks` skips it.
OFF, without an accept, with `disable_volume_titration` set, or under phase 2: today's map, byte for byte, on the same code path.
The flag is the one the design names; the card and the reader both ask it. Principle 6 as for T4: the only writer is the debug dev panel, and the flip deletes it.

## D3. The card
`volumeStepCandidateProvider` in `proposals_provider.dart`, as `swapAwayCandidateProvider`: `_ownLogsAreBack`, the calendar week, the decisions, a `try` with telemetry. An unreadable progress map gives no card, never phase 1.
Cost for a user without such a muscle: 35 day-key lookups and library lookups. The logs, the plan rows and `resolveDeltas` are read only for a group over the bar.

## D4. Words (the founder confirms them before the flip)
Reason: `In the last 5 weeks you did 31 of 45 planned chest sets.`
Change: `For the next 12 weeks, each new phase plans one set a week less for chest than it normally would, if the week can spare it. This plan, the easy weeks and a repeated phase stay as they are.`
Button: `ONE SET FEWER`. No "left out": it reads as blame.

## Files
New: `volume_step.dart` (pure; does not name the store), `volume_step_reader.dart`, `volume_step_accepts.dart`. Changed: `volume_titration.dart` (the merge, its header), `plan_engine_flags.dart`, `proposals_provider.dart`, `proposal_copy.dart`, the dev panel (one toggle).
Pins and docs: `session_changes_walks_and_scans_test.dart`, `signed_out_provider_rebuild_behavioral_test.dart`, `proposals_flag_off_identity_test.dart`, the titration tests, the sweep closure, Gate 19, Gate 42, `naming_conventions.md:333, :394`, `plan-engine-detail.md`, athlete-state.md, sot_registry (`volume_titration`, `session_changes_store`, new `volume_step_accepts`), blast radius, functionality flow, ship-dark entries, the CLAUDE.md files, the context budget. Every test that scans `lib/` runs before the push.

## Tests (each mutated once)
Pure: every entry kind that does not count; Red drop; an added set, a warm-up in a planned row and in an added one; two sessions of a day; 3 / 4 days, just under and at 30%, the twice clause and its zero cases; day 34 / 35; the order.
Real Hive: workouts finished through the real notifier with sets left out, then the card, the accept, then `resolveDeltas` against each titration answer (+1, none, -1) and a plateau; 83 / 84 days; a second advance inside them; a day with a log and no session; no room; a lighter next phase; a decline; a plan from `generateV4(applyVolumeTitration: true)` with the accept has one set a week less for the group, the same exercises, the deload week's visible sets the same; without the opt-in unchanged; each flag OFF; unread and newer log; bad payloads; another owner; accept then stop; PRO lapsed; a throw costs only the accept; one caller, one spelling of `'t3:'`.
Measured: the 85% share.

## Not done, on purpose
Edit Profile, a coach rebuild and a repeated phase do not apply the step; the next fresh phase does. A phone that builds a phase before its log was read plans without it. The coach is not told (AS6a). A workout logged on another phone on a day that also has one here is not noticed. Nothing tells a template, hotel or coach day apart. On a weak or focus group the step can cancel the set that rule added: the user asked for fewer. Someone who always runs out of time in the LAST lift, always of one muscle, is asked about that muscle.
