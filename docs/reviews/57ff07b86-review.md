---
reviewed_at: 2026-12-27T04:36:10+05:30
staged_against: 57ff07b869b7e7941a000a15a89dbc2e71b307af
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, kill_switch_completeness, moved_reads, inserted_lines_sot_ranges, mutation_coverage]
findings_count: 9
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all nine findings answered
---

# Code Review — 57ff07b869b7e7941a000a15a89dbc2e71b307af (base b30f3d57c3429ff29ec5ed1639934ce10f303e78), template-rest / OI-771

No P0 or P1 found. One P2, eight P3. No false alarms. Probe tests (written and deleted again) and eight breaks are in the Seat notes.

## Finding 1 — P2 — writer_reader_drift
- **file:line:** lib/core/services/template_service.dart:346 (`plannedDatesOf`), used by `datesForSave` :363 and `cleanSyncTemplateSchedule` :314; builder call lib/features/train/screens/template_builder_screen.dart:450-466
- **claim:** `plannedDatesOf` skips only `completed` and `moved`. The coach's drop writes `status: 'dropped'` onto a COPY of the template row (tool_dispatcher.dart:1153), so it keeps `type: custom_template` and `template_id`. `WorkoutScheduleReadService.isTerminalScheduleRow` (workout_schedule_read_service.dart:1072) calls `dropped` terminal, like `moved`. Before this change a Builder save touched a dropped day only on a picked day of the week. Now `datesForSave` returns every date the template was planned on, so a dropped day on any weekday not taken away is planned again as a live `planned` workout (the coach's drop undone, the double-count the terminal rows exist to prevent). Without a displaced backup, `unscheduleTemplateFromDate` also overwrites the dropped marker with a rest row (the base commit deleted it; both lose the marker).
- **verification:** probe test (deleted again): a `schedule_<today+2>` row with `status: dropped`, `type: custom_template`, `template_id: tmpl_x`; `TemplateService.instance.datesForSave('tmpl_x', daysBefore: {}, days: {})` returned `[that date]`; expected empty. Also read `grep -n "'dropped'" lib`.
- **suggested-fix:** skip every terminal status in `plannedDatesOf` (use `WorkoutScheduleReadService.isTerminalScheduleRow(map['status'])`); add a test with a dropped row next to the moved one in template_builder_single_dates_test.dart.
- **status:** fixed: `plannedDatesOf` leaves out what `isTerminalScheduleRow` names, and a day of the week the template had is not planned again where the coach moved or dropped it (the base did that too). Test with both words.

## Finding 2 — P3 — writer_reader_drift
- **file:line:** lib/core/services/template_service.dart:284-306 (new rest branch of `unscheduleTemplateFromDate`) with :113-121 (`assignTemplateToDate` backup)
- **claim:** In the Builder save, `cleanSyncTemplateSchedule` turns every template date that had no displaced backup into a rest row, and the `assignTemplateToDate` that follows for a target date then sees an existing non-template row and writes `displaced_<date>` holding that rest row. A later "take off" restores a rest day, and `alreadyBackedUp` is now true, so a real original written later is never backed up. The rest row is also thinner than a plan's rest row: no `phase`, `week_character`, `is_hold`/`hold_ordinal`, `arranged_at_ms` (a template day in a hold week or one without a backup loses them; `_restRowFor` in workout_schedule_write_service.dart:357-365 shows the shape the plan writer gives).
- **verification:** probe test (deleted): `assignTemplateToDate` on a date with no row, `cleanSyncTemplateSchedule`, `assignTemplateToDate` again: after clean `rest/rest week=1 phase=null`, `displaced_<date>` exists with `type: rest`.
- **suggested-fix:** in the assign backup, do not back up a row this code wrote as a rest (stamp it, or compare `source`/`type == rest && exercises empty && no phase`); copy `phase`, `week_character` and hold stamps from `current` into the rest row.
- **status:** fixed at the root: a save no longer takes a day off that it plans again, it writes it over in place, so no rest day is made and none is kept as the day's original. A day that is really taken off keeps the phase and the stamps of a held week.

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/sync/sync_workout.dart:2334-2340 calling template_service.dart:314; restore guard :2957-ish (`UnsentPushes.protects`, new `newerHere`)
- **claim:** A restore-driven cleanup of a deleted template now runs `upsertScheduled`, which calls `syncWorkoutData()` -> `_pushLater(UnsentKind.workout)` -> `UnsentPushes.note` (sync_workout.dart:38, sync_service.dart:512). `note` moves `_seq`, so `protects(workout, mark)` is true for the rest of the SAME restore pass: every later day takes the "stays" path with no mark, and `_restoreWorkoutTemplates` (running in parallel on the sign-in paths) skips its remaining templates. A change made on another phone then waits one more start. Self-healing, so P3; before, only the backup-restore path did this, now the no-backup path does too.
- **verification:** read `UnsentPushes.note/protects` (delayed_push.dart:98-195) and the call chain above; not run.
- **suggested-fix:** take the cleanup's writes out of the mark (call `fetchMark` after the cleanup for later rows is wrong too); simplest: collect the template ids to clean during the loop and run the cleanup after the loop.
- **status:** fixed: both restores take deleted templates off after their last row. Beside each other at a sign-in the two can still meet for a moment; the plan says so.

## Finding 4 — P3 — blast_radius_mismatch
- **file:line:** scripts/check_hive_map_field_drift.dart:324-326
- **claim:** `template_mark` was put into `_alwaysOk`, which silences it for every prefix (exlog_, wlog_, ...) and carries a false comment: "written and read by the restore of a `schedule_` row only". `TemplateService.assignTemplateToDate` writes it (template_service.dart:156) and the week rows carry it. The gate's own pattern for a real `schedule_` field (is_hold, arranged_at_ms, moved_to) is the `'schedule'` emit set at :104-140 of that file.
- **verification:** `sed -n 104,140p scripts/check_hive_map_field_drift.dart`; `grep -n template_mark lib`.
- **suggested-fix:** add `'template_mark'` to the `'schedule'` emit set with a comment naming both writers; take it out of `_alwaysOk`; run the gate.
- **status:** no change needed in the list: in the `schedule` set alone the gate fails, because it scans whole files and `sync_workout.dart` reads the other prefixes too (tried). The comment was false and names both writers now.

## Finding 5 — P3 — function_exception_swallow
- **file:line:** docs/diagnoses/2026-12-26-template-forgets-its-rest-at-a-start-6d2f94.md (front matter `cross_account_guard`); lib/core/services/sync/sync_workout.dart:2181-2326 and :2685-3077
- **claim:** The diagnosis says "both restores write only while the account is the one that asked". Neither restore function contains an `ownerChangedSince` check (the only ones in 2181-3077 are in the push at :2374 and :2648; none in the restore loops, base or head). Writes go to `_hive.workoutBox` after the fetch awaits and after `await deletedTemplateIds()` / `_cleanScheduleReferencesToTemplate`. The new `ExerciseLookup` also reads `customBox`/`exerciseBox` across the loop. The gap is old, but the statement is wrong and the new lookup widens what is read from another account's boxes after a switch.
- **verification:** `awk 'NR>=2181 && NR<=3075 && /wner/' lib/core/services/sync/sync_workout.dart` prints only :2374 and :2648.
- **suggested-fix:** correct the sentence (or add `if (ownerChangedSince(userId)) return;` before each `put` of both loops).
- **status:** fixed: the sentence says where the account is looked at.

## Finding 6 — P3 — moved_reads
- **file:line:** docs/architecture/sync.md:90; lib/core/services/sync/sync_workout.dart:2283-2290
- **claim:** "`assigned_days`, `source`, `updated_at` and `exercise_count` are Hive-local too (the restore keeps them since OI-771)". The restore writes `'source': 'cloud_restore'` over a kept `source` and recomputes `exercise_count`; only `assigned_days` and `updated_at` are kept (anything else the row held also stays through the spread).
- **verification:** read the `restored` map.
- **suggested-fix:** name only `assigned_days` and `updated_at`.
- **status:** fixed.

## Finding 7 — P3 — blast_radius_mismatch
- **file:line:** test/contracts/blast_radius_sync_engine_platform_test.dart:321-325 (`template_service.dart` decline text)
- **claim:** The decline says the engine "delegates ONE cleanup ... and decides what to clean and when itself". After this change what a cleaned day BECOMES (a rest row, a push trigger, `note` on the unsent mark, Finding 3) is decided in template_service.dart and runs inside the restore. The new `template_service.dart` -> `sync/template_exercise_rows.dart` import is also an account file reaching a platform file. The decline may still be right, but its reason no longer matches the code, and the new decline texts (`auto_appended_custom`, `exercise_name_identity`, `exercise_repository`) were checked and are true.
- **verification:** read the three new entries against `template_exercise_rows.dart` imports (each is used only for a lookup or a pure key).
- **suggested-fix:** reword the template_service decline to say the cleanup now writes rest rows, or promote the file.
- **status:** fixed: the reason says what the cleanup writes.

## Finding 8 — P3 — mutation_coverage
- **file:line:** lib/core/services/sync/template_exercise_rows.dart:55-56, :113-121, :100-104; lib/core/services/sync/sync_workout.dart:2881-2882
- **claim:** Four breaks stay green over 23 tests of template_day_survives_a_restart_test.dart: (1) `templateMarkOf` without `logging_type` (a type change made on another phone never reaches a day), (2) `held` without the raw-cloud-id alternative (`existingMap['template_id'] == rawCloudTemplateId`), (3) `templateMarkOf` with the raw name instead of `exerciseNameKey`, (4) `withExerciseDefaults` `every` -> `any` (a row holding one of the four fields never gets the rest; days planned by `_normalizeExercises` always hold `rest_seconds`, so this is the common day). A fifth, the push preferring `name` over `exercise_name`, is also green (rows with both names differing are not tested).
- **verification:** see Seat notes F8, exact texts and results.
- **suggested-fix:** one test per break: a type change alone moves a day; a day whose `template_id` is the raw cloud id; a name differing in case between phone and cloud keeps the day; a row with only `rest_seconds` gets `category` and `equipment_needed`.
- **status:** fixed: a test for each of the five; all five breaks are red.

## Finding 9 — P3 — kill_switch_completeness
- **file:line:** lib/core/services/sync_flags.dart:481-494; template_service.dart:156, :284-306; template_builder_screen.dart:424, :450
- **claim:** With `disable_template_keeps_held` set both restores are the base commit's (checked line by line: the old mapping branches are verbatim; `unsent`/`lookup` are computed but unused; `mark:` is accepted and ignored). Four changed places are not behind it: the `template_mark` written by assign, the rest row on unschedule, `assigned_days: []` on save, and the single-date plan on save. The plan says so, but harm (d) asks that the switch bring the old behaviour back, and a user who flips it for a restore problem still gets Finding 1/2 behaviour from the Builder. Not a code defect; record it in the rule row as "restores only" (it is) and decide on a second switch for the unschedule rest day.
- **verification:** compared the diff hunks of sync_workout.dart 2242-2300 and 2877-2920 with the base.
- **suggested-fix:** none required; optionally gate the rest row behind the same flag.
- **status:** no change needed: the plan and the rule row say "for the two restores". The Builder's fault was a loss of planned days; a switch back to it would help nobody.

## Triage

Seven are answered in code, tests or words, two need no change. Finding 1 was worth the round: a day the coach had dropped would have come back with the next save.

## Seat notes
F1 template_exercise_rows.dart: read line by line; the held row is the base, order is the cloud's, two cloud rows of one name both take the FIRST held row (pinned by a test), a renamed exercise has no held match (new defaults), an emptied cloud list keeps what is held, `_setsOf` handles num/String/other, odd `held` types are skipped. No defect beyond the mark/name-key coverage gap (Finding 8). One note: `here` is keyed by `exerciseNameKey` and the lookup by `exerciseDuplicateKey`, two keys on purpose (curly apostrophes differ), harmless.
F2 sync_workout.dart: no read or write sits across an await that matters in the changed code (existing/existingMap are read and used with no await between them and the put). No owner check in either restore (Finding 5). A half-failed read writes nothing (the writes follow the whole fetch; an empty embed keeps the held list and gives no mark). Fingerprints: the template restore is idempotent (second run skipped); the template push fingerprint changes once after a filled field; the scheduled push fingerprint does not read exercises or the mark. Second phone: marks travel with the week rows and stay paired with their exercises through `mergeScheduleEntry` (local with exercises wins; a forced snapshot takes both). Finding 3 for the unsent mark.
F3 template_service.dart: today is included, a completed or moved day is skipped, a dropped one is not (Finding 1); a rest row without hold stamps (Finding 2); week rows of a hold week keep their backup path. `unscheduleTemplateFromDate` is reached only through `cleanSyncTemplateSchedule` (grep), never from a UI on a non-template day.
F4 template_builder_screen.dart: `_openedDays` is set only when the template had `assigned_days`; with none (a phone that restored before this fix) every planned date is kept, which is right. The line under the save: `scheduledOnPicked ?? scheduled`, the refusal summary first. A double tap is blocked by `canSave`; `_saveTemplate` has no `_isSaving` guard itself (old). `datesForSave` is read before the clean and the assign loop uses its answer; the Set<DateTime> relies on local-midnight arithmetic being equal from both sources (true in IST, not across a DST zone).
F5 kill switch: Finding 9; restores identical to base.
F6 gates: Finding 4 (drift gate) and Finding 7 (platform list). The three new decline texts are true; `template_exercise_rows.dart` is under sync/** (platform) by glob.
F7 plan-review answers: round 1: 1 yes (one lookup per restore), 2 yes (assign stamps the mark), 3 yes, 4 yes (empty cloud list keeps held, no mark), 5 yes (plan section 3), 6 yes, 7 yes in code but it opens Findings 1-3, 8 yes, 9 yes. Round 2: 1 yes, 2 yes (day_of_week test), 3 yes (moved day), 4 yes, 5 yes (own, library, community; no name finds nothing), 6 one statement still false (cross_account_guard, Finding 5; sync.md, Finding 6), 7 yes (plan section 3).
F8 breaks (own tree, each put back, `git status` clean after): B1 mark without logging_type: GREEN (23/23). B2 held without raw-cloud-id alternative: GREEN. B3 mark with raw name: GREEN. B4 `every` -> `any` in withExerciseDefaults: GREEN. B5 schedule branch `if (true)` ignoring the switch: RED (1, "switched off"). B6 datesForSave `||` -> `&&`: RED (4 of the builder file). B7 rest row type 'workout': RED (1). B8 push prefers `name`: GREEN. Four stay green plus the push one (five of eight). Runs used: 11 of 20 (baseline restart test; 8 breaks; 2 probe runs, the first a compile miss).
F9 documents: ten ranges re-opened in sot_registry.yaml (sync_workout 2658-3077 and 2149-2324 and 1856-2065 and 2145-2146 and 3373-3432 and line 2461; sync_service 1719, 3431-3468; template_service 60-453 and builder 429-442): all hold. False statements: `cross_account_guard` in the diagnosis (Finding 5), sync.md line 90 (Finding 6), the drift-gate comment (Finding 4). The diagnosis break tables count 20 + 12 + 7 and match the rows; the "16 tests" and "30 green tests" figures could not all be reproduced (23 in the restart file ran; the builder file has 7 `testWidgets`). closed_issues.md OI-771 entry and naming_conventions row read true against the code.

Not done: the five other named test files (dead_columns_dropped, template_scheduling_behavioral, oi252_deleted_template_restore, blast_radius platform test) were not run; no break was run against them. No test on a real device or web build. The week-row push/restore of `template_mark` (user_schedule_weeks) was read, not run. The B-pass lens "secrets_in_tree" was not applied beyond a read of the diff (no credential-shaped literal seen).

## Tuning entry
- **2026-12-27** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none (a plan-listed answer to a review can itself open the next hole: when a round's answer changes what a shared helper writes, re-read every caller of that helper, here plannedDatesOf and unscheduleTemplateFromDate).
