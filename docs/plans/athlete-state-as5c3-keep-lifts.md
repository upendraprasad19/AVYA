# AS5c-3: a card that keeps the lifts you progress on (dark)

**STOPPED before any code (2026-12-23 12:26 IST), DROPPED by the founder on 2026-12-23.** Review round 1 (seats A and B: 4 P1, 11 P2) said the numbers below were measured on the wrong lifts. They were. Measured again with the real rule (`athlete-state-as5c3-measure.dart.txt`, a scratch test kept as text): three goals (Build, Maintain, Strength), three levels, home dumbbells and full gym, 2 to 6 days, 60 minutes and for even days also 30 and 45; every planned day done; a true gain of 1% and 1.5% a week; weights follow the reps of the phase; the rule asked on day 21.

- **A lift that reads `up` stays in the next phase without any card: 1,430 of 1,541 (93%).** Build 97% and 98%, Maintain 82% and 88%, Strength 85% and 91%.
- **Only 107 of 850 cards (13%) would name a lift that the next phase drops.**
- Why: `up` needs days in two four-week blocks, so the lift was in two phases already, and what survives one change mostly survives the next. The lifts that variety takes out are in the plan for four weeks only, so the rule cannot see them progress.
- A shorter rule (two weeks against two weeks) would mostly read the plan's own steps (week 1 finds the weight, week 3 adds 2.5 kg), not the user's progress.
- Most lifts that leave come back on their own: in the first simulation 86% of a phase's lifts are in the phase after next.
- The avoid-set change alone, without a new sort key, keeps 96% to 99% of the named lifts, if this is ever built.

Everything below is version 1 as reviewed. Its D3 numbers are for the most frequent lifts, NOT for the lifts the card would name.

Date: 2026-12-23 (v1). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS5c and the T4 row ("favour lifts the user progresses on"), decisions 12 (one tap for every change), 14 (PRO), 22. Behind `enable_favoured_lifts`, which needs `enable_proposals` (both default OFF). Execution mode: inline, one worktree. Two plan reviews, then a B-pass. Tier L (`plan_engine/**`). Built on AS5c-2 (branch `as5c2-volume-step`), which merges first.
No sync write, no migration, no Edge Function.
**`plan_generator.dart` is NOT edited.** Decision 22 allows one edit there; the selector already reads the lifts to plan last by itself (`_pickCoreList`, phase 2 on), and reads the lifts to keep in the same place. So the waiver, the enumerated hunks and the hash pin of the design's AS5c are not needed; the design is amended.

## What exists (read 2026-12-23, `aa20fc985`)
- **The plan changes lifts on purpose.** At a fresh advance `previousPhaseNamesByDay()` hands the picker the last phase's names per day and variant (W3.4, live; `disable_cross_phase_variety`), and `_preferNovel` takes the first row of the ranked pool that is not one of them. A user who is getting stronger on Barbell Row gets another row next phase.
- Measured on the real generator (81 profiles: three goals, three levels, three gym tiers, 3 to 5 days; phase changes 2 to 3 up to 5 to 6; every planned day done): **of a phase's compound lifts with a weight 37% to 49% are not in the next phase**; 82% of the phase changes lose at least one.
- `liftsProgress(box, today)` (AS5a-2) says how each weighted lift moved over 8 weeks: `up` needs 2 or more days in each half and 4% (6% when the halves are uneven); a stalled lift is `steady`; assisted lifts are left out. With every planned day done, 79% of the profiles have a lift of the current plan that reads `up` in phase 2, and all of them from phase 3 on. Nothing reads in phase 1.
- Order inside a slot's pool: `CoreListSelector.rankedPool` keys: put last, variant B's soft avoid, (emergency level gap), the phase 1 implement key, then foundational in phase 1, sub-focus, type, implement fit, priority, foundational, glute.
- A repeated phase pins last phase's names, so it keeps every lift already.

## D1. The rule (`lib/features/train/services/keep_lifts.dart`)
From `liftsProgress`, today: the lifts with movement `up` that
- resolve to a library row (by name or old name, as the swap card does) that is a main lift (`isCompoundByExactName`, the plateau rule's test),
- are in the current phase's plan rows (the rows T3's card reads),
- are on the core list of the level of the next phase (`CoreListSelector.isCoreAt`): else the picker cannot take them,
- are not put last, and not a loaded version of one that is.
Order: most logged days, then the later last day, then the name. **The first three.** None: no card.
Compounds only: a new curl costs the user nothing, a main lift is where progress is followed. Three: the rest of the plan keeps changing, which is why variety exists.
**No card while an accept is in force** (D2), so never more than three lifts are held.

## D2. The accept and its reader
Code **`t5`**, a new one: T4 is "plan it last", and "Don't suggest this" stops a code as a whole; one must not switch off the other. The table's code check accepts it (a pattern, no list), 14 days after a "not now". Key `t5:<ids joined by +>`. Payload `{value: [<names>], ids: [<library ids>]}`.
`keptLifts()` (`lib/features/train/services/kept_lifts.dart`), with both flags on: the names, as the library spells them today, of the `t5` accepts under **84 days** old: two or three phases. After it the log decides again. The parsing it shares with `putLastById` moves to one helper used by both.
`TrainingHistoryAnalyzer.keptLifts()` wraps it in a `try` with telemetry; `_pickCoreList` is its one caller, from phase 2.

## D3. What the picker does with them (`exercise_selector.dart`, `core_list_selector.dart`)
1. A kept lift is taken out of the PREVIOUS PHASE's names it avoids. Only those: a stalled lift (`plateauAvoidNames`), variant B against A, an upper day against the push and pull days, and an earlier day of the same plan still avoid it.
2. In `rankedPool` a new key right after sub-focus and type: a kept lift before the others. So it wins among rows that match the slot equally, never over a better match, and put last still beats it.
Nothing kept: the key is not in the list and the avoid sets are what they were, so the pick is the same.
Injury, equipment and level filters come before the ranking and are untouched. The curated substitutes of an injured user keep their own order.

**Measured with a prototype of exactly this** (the profiles above, three lifts kept): kept lifts found in the next phase 958 of 965 (99%, against 42% without); in the one after 94%; 98% of the accepts change at least one of the next two phases (76% the very next). Cost: the plan's sets over four weeks change by -6% to +6%, in 42% of cases not at all; the number of exercises is the same in 74%, lower in 18%, higher in 8% (a compound takes more of the session's minutes than the row it replaces); the shortest day loses one exercise in 9 of 324. Muscles that fall under their weekly minimum: 84 cases, muscles that reach it: 74, mostly Glutes against Hamstrings (a hinge for a hinge).

## D4. The card
`keepLiftsCandidateProvider` in `proposals_provider.dart`, like T3's and T4's: `_mayAsk(ref, t5)`, the calendar week, the decisions, a `try` with telemetry that answers null. Catalogue order: after T4. An ask, no Gentle; the accept writes the log only.

## D5. Words (the founder confirms them before the flip)
Reason: `Going up over the last 8 weeks: Bench Press, Barbell Row and Back Squat.`
Change: `For the next 12 weeks, each new phase keeps these lifts where they fit, instead of changing them for similar ones. Other exercises may change to make room. This plan stays as it is.`
Button: `KEEP THESE LIFTS` (one lift: `KEEP THIS LIFT`, `keeps this lift where it fits, instead of changing it for a similar one`).
Name in the list of stopped suggestions: `Lifts to keep`.

## Files
New: `keep_lifts.dart`, `kept_lifts.dart`. Changed: `core_list_selector.dart`, `exercise_selector.dart`, `training_history_analyzer.dart`, `plan_engine_flags.dart`, `proposal_catalogue.dart`, `proposals_provider.dart`, `stopped_proposals.dart`, `proposal_copy.dart`, `put_last_exercises.dart` (the shared helper), `swapped_away_reader.dart` (its library lookup shared), the dev panel.
Pins and docs: `proposal_catalogue_test.dart`, `signed_out_provider_rebuild_behavioral_test.dart`, the readers' pins, `exercise_seam_lib.dart` if `getAll()` is called, athlete-state.md, sot_registry (`kept_lifts`), blast radius, naming, functionality flow, ship-dark entry, the CLAUDE.md files, the design (T5 row, AS5c), the context budget.

## Tests (each mutated once)
Pure and real Hive: every clause of D1 and the order; a lift logged under an old name; workouts logged through the real write service, then the card, the accept, `keptLifts()`; day 83 / 84; accept then stop; each flag OFF; unread and newer log; bad payloads; another owner; PRO lapsed; a throw costs only the card or only the names.
Picker: a kept lift of the previous phase is picked again; not when stalled, put last, contraindicated, without the kit or off the level's list; never over a better sub-focus match; A and B do not both hold it because of the accept; a loaded version and its original never share a day; phase 1 ignores it; an upper day.
A share test over a sample of profiles in `test/train/`: at least 95% of the kept lifts are in the next phase, no day is empty, none loses more than one exercise.
The generator golden hashes do not move (nothing kept). The put-last and T3 tests stay as they are.

## Limits, stated
A rebuild inside a phase (Edit Profile, the coach) reads the accept too: it then keeps the lifts sooner, never later. A repeated phase ignores it. A lift that changes its level list is dropped by the picker while the accept runs. A phone that builds a phase before its log was read plans as today. The thin-day top-up does not read it. `up` is by chance for 2% to 11% of flat lifts (AS5a-2's table): the card then keeps a lift that would have changed, one tap, no harm. The coach is not told (AS6a).
