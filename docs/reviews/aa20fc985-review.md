---
reviewed_at: 2026-12-23T12:36:08+05:30
staged_against: aa20fc985601f2ee44fa3efedb07cbb71a9cd976
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 9
verdict: accepted
---

# Code Review — aa20fc985 (AS5c-2, T3 "one set fewer", base ead9c86ed)

Counts: P0 0, P1 0, P2 1, P3 8. Nothing here blocks the merge by itself; F1 is a pin the plan promised and the tests lack. The founder's own calls (the bar, 84 days, the words, "one set more" dropped) are not findings; F8 only says where a word is literally untrue.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/providers/proposals_provider.dart:163 (`ref.watch(calendarWeekProvider)` of `volumeStepCandidateProvider`)
- **claim:** Nothing pins that the card provider rebuilds after a workout write. Mutant 8 (the line deleted) leaves all 29 tests of `volume_step_card_behavioral_test.dart` + `volume_step_test.dart` green, because every test reads the card through `card()`, which calls `c.invalidate(volumeStepCandidateProvider)` by hand. In the app `proposalsProvider` (:237) watches `calendarWeekProvider` but `proposalCandidatesProvider` and the T3 provider (cached, autoDispose, kept alive by the watch above them) would not recompute: the 4th short workout would raise no card until a decision, token or PRO change. The sibling T4 (:115) and T1 (:87) carry the same line, also unpinned by this batch.
- **verification:** in a copy, delete line 163, run both files: 29 pass (`SURVIVED`). A test that listens to `proposalsProvider`, finishes the 4th workout and invalidates only `calendarWeekProvider` (as the 'declined' test does at day 33/34) would fail it.
- **suggested-fix:** add that test (listen, write the 4th workout, `c.invalidate(calendarWeekProvider)`, expect `t3` open without touching the card provider).
- **status:** closed, fixed. New test 'the card comes by itself': it listens to `proposalsProvider`, finishes the fourth workout and refreshes only `calendarWeekProvider`. The seat's mutant is red now. The same line of the training-days card (T1) and the swap card (T4) was already pinned: deleting either turns one test of `training_days_move_behavioral_test.dart` or `swap_away_card_behavioral_test.dart` red.

## Finding 2 — P3 — writer_reader_drift (plan vs code)
- **file:line:** lib/features/train/services/volume_step_accepts.dart:58
- **claim:** Plan D2 says "a `value` that is no budget group ... is skipped". The code adds every String of `value`. Run in a copy: payload `value: ['Forearms','Nope','Chest'], step: -1.0` gives `resolveDeltas = {Forearms: -1, Nope: -1, Chest: -1}`. `applyToWeeks` finds no candidate for the two junk keys so plans are unchanged, but a junk-only accept makes the map non-empty, so `applyToWeeks` no longer returns the same list reference ("empty deltas -> byte-identical"). Only a hand-edited or newer-build cloud row can produce it. No test covers a non-group name ('the broken payload' loop tries only `[3]`).
- **verification:** `print(deltas())` in the card test after replacing the stored payload; output `CR junk: {Forearms: -1, Nope: -1, Chest: -1}`.
- **suggested-fix:** `out.addAll(value.whereType<String>().where(BudgetMuscleGroups.groups.contains))` and add the payload to the broken-payload loop.
- **status:** closed, fixed. Names that are no budget group are skipped, as the plan says; in the broken-payload loop.

## Finding 3 — P3 — function_exception_swallow
- **file:line:** lib/features/train/services/volume_step_accepts.dart:35-40
- **claim:** `volumeStepAnswers` slices `key.substring(3, key.length - 6)` for any t3 key that starts with `t3:` and ends with `:fewer`. The key `t3:fewer` satisfies both with overlap, so `substring(3, 2)` throws `RangeError` (run: `THROWS RangeError`). The provider's `try` catches it, so the effect is no T3 card for that user and one telemetry event per rebuild. The app never writes such a key (`volumeStepKeyOf` always has a group), so it needs a hand-made row; `proposalEventRefusal` accepts any key up to 200 characters.
- **verification:** `volumeStepAnswers([ProposalDecision(code: t3, key: 't3:fewer', ...)])`.
- **suggested-fix:** `d.key.length > _keyPrefix.length + _fewer.length` in the filter.
- **status:** closed, fixed. The key must be longer than its two ends; in the 'answers' test.

## Finding 4 — P3 — blast_radius_mismatch (cost promise)
- **file:line:** lib/features/train/services/volume_step_reader.dart:96-101
- **claim:** Plan D3 says the logs, plan rows and `resolveDeltas` are read only for a group over the bar. True, but once one is over the bar all three are read on every rebuild, and `groupsWithRoom` and `resolveDeltas` run even when the exlog walk has already excluded every short group. A user who is permanently over the bar and gets no card (3-day user with no room, or a day with a log and no session) pays: a full `exlog_*` pass (copy of each row), `groupsWithRoom` (42 box reads), and `resolveDeltas` (a second full exlog pass in `buildE1rmByDate`, the readiness scan, and, with an accept, a third in `PlateauScan`), on the UI thread, per `calendarWeekProvider` change. Eager too, even for the quiet user: `acceptedVolumeSteps()` (decision log decode and sort), `volumeStepAnswers`, `weeklyBand` are evaluated in the argument list before any group is known to be short.
- **verification:** read lines 96-101 and provider lines 168-182. Not measured on a device (see Not done).
- **suggested-fix:** compute `roomFor` and `deltas` lazily inside the loop on first use, skip `resolveDeltas` when every short group is excluded already; pass `inForce`/`answeredOn` as thunks.
- **status:** closed, fixed for the expensive part. The plan rows and `resolveDeltas` are read on first use, so not at all when no group is left (test 'no plan is read when no muscle is left to ask about'). The decision list is already decoded for `proposalDecisionsProvider`; `weeklyBand` is a map lookup. Both stay as they are.

## Finding 5 — P3 — tests (mutants of my own, all survived)
- **file:line:** test/contracts/volume_step_card_behavioral_test.dart, test/train/volume_step_test.dart
- **claim:** 9 mutants of mine, none in the coordinator's `mut.py`, each applied once (`grep -c` = 1) and run on the two files (29 tests, 3 to 5 s): all 9 SURVIVED. See the table in Seat notes. The ones that are real behaviour: M0 (the room rule reads the FIRST non-deload week instead of the last), M1 (a lift renamed in the library is not matched by id when the session stored another name), M3/M4 (the weekly minimum read for another goal / for the current phase's level: every card test uses `build_muscle`, `beginner`, phase 1, so both are pinned by nothing), M6 (a repeat-pin custom row counts toward room), M7 (an exlog row's id is not used to find its muscle for the "day with a log and no session" rule), M2 (the plan's "a throw costs only the accept" has no test: `_withAcceptedSteps` can `rethrow` and every card test stays green; the outer `catch` would then return `{}` and drop titration too).
- **verification:** `cr_mut.log` rows 0-8 in the scratchpad; mutation list below.
- **suggested-fix:** one test per row: a plan with two non-deload weeks of different totals; a session that stored an old name with the id; `lose_fat` and an `advanced` user across a level boundary; a custom row; an exlog row with an id and another name; a throwing `acceptedVolumeSteps` (a corrupt decision box) with titration still answering.
- **status:** closed, fixed. A test for each: the latest week (M0), a lift renamed inside a session (M1), a throw in the accept (M2, through a test seam, because nothing the app stores makes it throw), the goal (M3), the next phase's level (M4), a user-added row (M6), a log known by its id (M7), the calendar week (M8). M5 changes nothing: `openProposals` sorts by the catalogue. All eight are red now.

## Finding 6 — P3 — writer_reader_drift (what "done" means)
- **file:line:** lib/features/train/services/volume_step.dart:60-70
- **claim:** Three behaviours of the count that a reader of "sets not done" would not guess, each run on the real stored shape: (a) three planned rows all marked warm-up and ticked (`checked 0, warmups 3`) count `3/3` done, though no working set was done; (b) `checked` is used, not `sent`: a row ticked without captured values is done here but never saved to `exlog_*` (the writer stores both, `train_provider.dart:2991-3003`); (c) a lift of which nothing was done is in neither number (`done <= 0` skip), so a user who always skips the last lift entirely is invisible and the one who does one of three is counted. (a) and (c) follow the plan's text; the founder may not have meant (a).
- **verification:** `_sets` helper run: `S3 three warm-ups only: A 3/3`; `S4 added working set, skipped planned: A 2/3`; `S5 4 rows, 1 working, 2 warm-ups: A 2/3`; `S1 removed one, did the rest: A 3/4`; `S2 Red drop, set added back, 2 working + 1 warm-up: A 2/2`.
- **suggested-fix:** none needed for (c); for (a) put it on the flip list for the founder (or count a warm-up on a planned row as done only when `checked > 0`).
- **status:** closed, no change. (a) to (c) are the plan's rule. (a) and (c) are added to the list the founder confirms before the flip (`docs/ship_dark_pending_review.yaml`).

## Finding 7 — P3 — docs that are false
- **file:line:** docs/plans/athlete-state-as5c2-volume-step.md (D1 "Acceptance", D2); scripts/regression_catalog_lib.dart:121; docs/architecture/plan-engine-detail.md:103-112
- **claim:** (a) The plan says the share sample runs "as its own file under `test/plan_generator/`"; it is `test/train/volume_step_share_test.dart` (2 min 46 s on this VPS, `@Timeout` 20 min; it is therefore in the ordinary unit run, not in the scoped sweeps). The athlete-state and TRAIN-52 docs cite the right path. (b) D2's "a value that is no budget group ... is skipped" is false (F2). (c) `RECORD_VOLUME_STEP_SHARE` was put on the same line as, and under the comment of, `RECORD_TARGET_INPUTS_FIXTURE` ("OI-702: the target-derivation characterisation fixture's recorder"): the comment now misdescribes the first name. (d) The plan's file list names `plan-engine-detail.md`; it is not in the diff and still says "DEFAULT OFF -> resolveDeltas {}" for a switch that has been `disable_volume_titration` (default ON) since step 4 (old drift, not new).
- **verification:** `git diff ead9c86ed aa20fc985 --stat`; `sed -n 116,124p scripts/regression_catalog_lib.dart`.
- **suggested-fix:** correct the plan sentence and D2; split the catalog line with its own comment.
- **status:** closed, fixed: the plan's path, the catalogue line under its own comment, D2 (true since finding 2), a line in `plan-engine-detail.md`. The share test alone takes 17 seconds; the seat's 2 min 46 s ran beside other jobs. The old text in `plan-engine-detail.md` is marked there as history.

## Finding 8 — P3 — words (the founder's list for the flip)
- **file:line:** lib/core/copy/proposal_copy.dart:104-114
- **claim:** Two places where a word is literally untrue for a state the rule can raise or reach. (a) `t3Change`: "plans one set a week less ... than it normally would": when titration already says -1 (a decline that arrives after the accept) the accept adds nothing ("never two", by design) and the sentence is false for that phase; when the normal answer is +1 the result is "no set added", not a set less than this plan, which the sentence also covers but a user may read as fewer than now. (b) `t3Reason`: "you did 31 of 45 planned chest sets": the 45 counts only lifts of which at least one set was done, on a day with a stored session; fully skipped lifts, swapped-out lifts and a warm-up marked on a planned row are inside or outside the numbers as in F6, and a lift crediting two groups (bench: Chest and Triceps) counts in the Triceps card as "triceps sets". Everything else checked true: "5 weeks" = 35 days, "12 weeks" = 84 days, the deload week's visible sets and a repeated phase stay (the real-generator test asserts both), "if the week can spare it" covers the band floor, the 3-set minimum and a lead row refusing.
- **verification:** `applyToWeeks` rows 300-345 of `volume_titration.dart`; `volume_step_card_behavioral_test.dart` 'the next plan'.
- **suggested-fix:** none for the code; put (a) and (b) on the flip list for the words.
- **status:** closed, on the founder's list for the words (`docs/ship_dark_pending_review.yaml`).

## Finding 9 — P3 — writer_reader_drift (inputs not watched)
- **file:line:** lib/features/profile/providers/proposals_provider.dart:167-181
- **claim:** The provider reads `current_phase`, `primary_goal` and `fitness_experience` straight from `UserRepository` without watching them (T1 watches `days_per_week`). After a profile edit or a phase advance the room estimate and the "next phase is lighter" answer are stale until the next `calendarWeekProvider` or decision change. A phase advance rewrites the plan (so the calendar list changes); a goal/experience edit with no plan change does not. The error is an estimate in a dark card, so P3.
- **verification:** read the provider; no `userProfileProvider` watch in `volumeStepCandidateProvider`.
- **suggested-fix:** `ref.watch(userProfileProvider.select((p) => (p['primary_goal'], p['fitness_experience'])))`.
- **status:** closed, fixed. The provider watches the goal and the level; in the test of finding 1, both mutants red. A phase change rewrites the plan and so the calendar week.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16): every finding is closed and CI was green on the reviewed commit; CI runs again on the fix commit before the merge. 15 mutants of the fixes, the seat's eight real ones included, are red.

## Tuning entry
- **2026-12-23** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none (a pin the batch promised and lacks, F1, is the class "a rebuild trigger pinned only by a manual invalidate"; add to the code-review red flags if it recurs).

## Seat notes

### Result lines (items C1 to C8)
- **C1 the rule:** every branch read against `session_changes.dart` (`plannedEntry`, `finalEntry`, `rowCountsOf`, `readinessDropEntry`) and the save in `train_provider.dart:1926-1944, 2913-2931, 2990-3010`: names, types and the slot (`plannedSlot`) agree; `slot` null for an added exercise, kept through swap and move; the Red drop is recorded for the FIRST isolation lift with sets over 1 and `_applyReadinessSetDrop` drops exactly that one. Boundaries OK: 30% (`short*100 < 30*p`), twice-the-others cross-multiplied with both zero cases, 4 days, two sessions of a day = one key, a lift of two groups counts for both and is not "other" for either. Three hand-built sessions, results: (1) planned 4, user removed a set (`sets 3, checked 3`): `3/4`; (2) planned 3, Red drop 3 to 2, set added back (`sets 3`), 2 working + 1 warm-up: `2/2` (the warm-up is on the added row); (3) planned 3, three rows ticked as warm-up, none working: `3/3` (see F6a). Also: 4 rows, 1 working + 2 warm-ups: `2/3`; added working set with 2 planned skipped: `2/3`. No defect in the counting itself; F6 is a meaning question.
- **C2 the walk:** incomplete day, room, lighter phase, switch and "titration already lowers" are all as the plan says; the window is 35 UTC date keys of the IST today (no DST drift: `parseDayKey` is UTC). Library lookups fall back id to exact name, and a custom or unknown lift gives no group (never a card). Room is an estimate and uses `quadPrimaryCreditsGlutes: false` where the generator uses `SplitResolver.quadPrimaryCreditsGlutes(...)`: only conservative for Glutes. Cost and rebuilds: F4. A quiet user: 35 `workoutBox.get` and `readSessions` per rebuild plus the eager log decode; with the flag OFF the provider returns before any watch.
- **C3 the memory:** mirrors `putLastById` line for line (same owner guard through `ordered()`, same `>= days` expiry, accepts only). Order: union of accepts, each with its own age. `d.day` is `_effectiveDay` (the earlier of the own day and the server's), so a clock set ahead cannot lengthen a confirmed accept; an unconfirmed one made on a clock set far ahead holds until that day + 84 (offline only). Run: clock moved back to day 2 keeps the accept in force; day 6+384: empty. Each flag OFF gives `const {}` before the log is touched. Unread or newer log: `ordered()` returns `[]` for both (`v` 99 test). Another owner and sign-out: `[]`. Bad payloads: F2, F3.
- **C4 the engine side:** callers of `resolveDeltas` in lib: `plan_generator.dart:374` (fresh advance only: `pro_phase_advance.dart:989`, `workout_schedule_read_service.dart:732`, both pass `applyVolumeTitration` and `applyPlateauEscalation` together, so the stalled-group branch is never taken without the plateau merge) and `volume_step_reader.dart:101` (the card, which also sees accepts of OTHER groups in the map; only the candidate's key is read, and in-force groups are excluded). Accept vs answer: +1 gives 0 (kept in the map, so `mergePlateauSetDeltas`' `putIfAbsent` adds nothing), nothing gives -1, -1 stays -1, a stalled group with no entry gives 0; checked in `volume_step_card_behavioral_test.dart` and by me against the code. OFF path: `acceptedVolumeSteps()` returns `const {}` after one config read and `_withAcceptedSteps` returns the same map reference. Phase 1: `resolveDeltas` returns before the accept. A lighter phase: the accept lowers the entry, `applyToWeeks` finds every group at the band bottom and moves nothing. Rebuild and repeat: neither passes `applyVolumeTitration` (`pins == null` is false for a repeat). A failure inside `_withAcceptedSteps` is caught in its own `try` (but see F5, M2: untested).
- **C5 the provider:** rebuild triggers: calendar week, decisions, token, restore tick, PRO; none for profile or phase (F9) and the pin for the first is missing (F1). A throw (odd `fitness_experience`, unknown goal asserting in debug) gives no card and one event. Missing phase gives no card (never phase 1). Missing goal gives `general_fitness`, missing level `beginner` (the generator's own defaults at `pro_phase_advance.dart:937-941`; the plan-time default at :299 is `intermediate`, which only makes the estimate looser). Free: `_mayAsk` returns before any walk. Cap: `openProposals` takes 3; T1, T3, T4 plus the debug fixture is four candidates in a debug build, the fixture last (order untested, M5).
- **C6 the words:** F8.
- **C7 the tests:** read all of `volume_step_card_behavioral_test.dart`, `volume_step_test.dart`, `volume_step_share_test.dart` and the T3 case of `signed_out_provider_rebuild_behavioral_test.dart`. Not vacuous: the real notifier writes the sessions, the plan test generates with `generateV4` and compares names and sets week by week, the OFF test flips each switch, the signed-out case seeds a card and checks it empties. Clock: a fixed test clock at 12:00 IST; `TZ=Asia/Kolkata` matters only for far zones (06:30Z in UTC-12 is the day before). Order: `resetForTests` in `setUp`. The share test runs 2 min 46 s here and is in the ordinary run (not a sweep). Green by a fallback: none found; the bad-payload loop would pass for a wrong reason on `{'value': 'Chest', 'step': -1}` only if the type check were removed, which the coordinator's mutants cover.

  My mutants (9, none from `mut.py`; each applied once; run on the card and pure files, 29 tests):

  | # | file | edit | result |
  |---|---|---|---|
  | M0 | volume_step_reader.dart | last week `a > b ? a : b` to `a < b ? a : b` | SURVIVED |
  | M1 | volume_step_reader.dart | `same:` drops `|| a.id != null && a.id == b.id` | SURVIVED |
  | M2 | volume_titration.dart | the `catch` telemetry call replaced by `rethrow;` | SURVIVED |
  | M3 | proposals_provider.dart | the goal for `weeklyBand` mapped to `build_muscle` for every token | SURVIVED |
  | M4 | proposals_provider.dart | `effectiveLevel(..., phase + 1)` to `phase` | SURVIVED |
  | M5 | proposals_provider.dart | T3 watched after T4 in `proposalCandidatesProvider` | SURVIVED |
  | M6 | volume_step_reader.dart | the `custom_origin` skip removed | SURVIVED |
  | M7 | volume_step_reader.dart | exlog row's id dropped when finding its muscle | SURVIVED |
  | M8 | proposals_provider.dart | `ref.watch(calendarWeekProvider)` removed from the T3 provider | SURVIVED |

  Seat copy restored after each run (`diff -r lib` against the worktree: empty).
- **C8 the lists, counts and cites:** structured `line_range` cites of every touched file mapped through the hunks (my own script, `cites.py`): the only one is `sot_registry.yaml` for `plan_engine_flags.dart` `isRestDayConsideringLogged`, moved 534-539 to 552-557 (the function is at :552 now, correct). Prose cites `file.dart:N` of the touched files exist only in old plans, reviews, closed issues and `ship_dark_pending_review.yaml:468` (`volume_titration.dart:116-136`, already stale before this diff). The scans that name the files: `session_changes_walks_and_scans_test.dart` (reader added), `spawn_env_manifest_test.dart` and `regression_catalog_lib.dart` (both got `RECORD_VOLUME_STEP_SHARE`; F7c), the SoT registry (`session_changes_store` reader, `volume_step_accepts` concept). The sibling flag `enable_learned_next_load` has a one-spelling source pin in `athlete_state_registry_test.dart:1936-1944`; `enable_learned_volume_step` has none (the batch pins `'t3:'` and `acceptedVolumeSteps()` callers only). Docs line by line, false statements only: F7 (a, b, c, d). The rest checked and true: `pro_phase_advance.dart:989` and `workout_schedule_read_service.dart:732`, 28-day return for t3, 84 days = 12 weeks, 91% and 59% (3 days) in the ship-dark note, PRO needs `needsWeeklyCheck(t3)`, every named symbol in `naming_conventions.md` exists.

### Not done
- No device run, no timing of the walk on a large box (F4 is read, not measured).
- The share test, the signed-out test and the full suite were not run; only the two T3 files (29 tests) and my scratch tests, in the seat copy.
- Mutants limited to the two T3 test files: none was run against the signed-out case, the OFF identity tests or the titration tests.
- No Edge Function, no Supabase read (the plan has none); the cloud copy of the session store and the decision log were read in code only, not against a live row.
- I did not re-derive the 91% / 59% figures or the simulation table (`athlete-state-as5c2-sim.py`).
- "Three odd real sessions" were built by hand in the stored shape and run through `liftSetsOf`; I did not drive the real notifier for them (the coordinator's card tests do, for ordinary ones).
