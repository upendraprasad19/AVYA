---
bug_id: 7c2e91
date: 2026-11-30
batch: coach-parity-l2a
status: fixed
blast_radius: account
symptom: >
  Found by audit (OI-536 probe 2026-11-29, OI-538) and by the Landing 2a plan
  reviews, not by a user report. A coach action that applies a list of
  changes reported a day as done when its write had failed. Two paths lost
  data: in a week reshuffle, when the write to the new day failed the old day
  was still stamped `moved`, so the workout was on neither day; when a
  template was removed from a day and putting the displaced workout back
  failed, its backup was deleted anyway. Train SCHEDULE announced a deleted
  template as scheduled; Template Builder blamed the phase end for every zero
  result and said nothing about a partial one. A result that changed rows and
  then reported a failure skipped the Train refresh, the sync and the
  dispatched stamp.
concept: >
  A write's result is ignored and the screen says done. `upsertScheduled`
  returns a WriteResult (fail = a thrown Hive error caught inside the
  service, for these callers); eleven call sites dropped it, or read it and
  then counted the change anyway. `assignTemplateToDate` returned a sealed
  result with a reason and two of its three callers ignored the reason.
sot_registry_entry: >
  coach_tool_outcome (new in this batch; writer: the dispatcher's `not_applied`
  result key; readers: `tool_outcome.dart` and its call sites). Line ranges
  of the touched registered files recomputed in the same commit.
writers:
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_putCoachRow — the one schedule write hotel / regenerate / switch goal share; each counts a day only on success (the three dropped writes were at :1094, :1230, :1479 at acb0a297)", line: 2047 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_executeRescheduleWeek — destination write (:981; was :924 at acb0a297), moved stamp (:1014), dropped stamp (:1085)", line: 981 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_executeScheduleTemplate — the AssignTemplateResult (was :1688 at acb0a297)", line: 1800 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_settle — the one place a list-applying handler decides success / failure", line: 2092 }
  - { file: lib/core/services/template_service.dart, method: "assignTemplateToDate (schedule write :220; was :211 at acb0a297) and unscheduleTemplateFromDate (restore write :270; was :246)", line: 220 }
  - { file: lib/core/services/swap_service.dart, method: "swapExerciseInDay (write :807; was :795 at acb0a297) and shortenDay (write :941; was :913)", line: 807 }
readers:
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "execute — returns before invalidation, sync and stamp on a failure result", line: 227 }
  - { file: lib/features/train/screens/train/schedule_template.dart, method: "_scheduleTemplate — hands each day's own answer to TemplateAssignCopy.scheduleMessages (handled alreadyCompleted only at acb0a297)", line: 179 }
  - { file: lib/features/train/screens/template_builder_screen.dart, method: "save — tallies each rejection and shows TemplateAssignCopy.builderLine (counted AssignTemplateOk only at acb0a297)", line: 470 }
  - { file: lib/features/ai_coach/services/tool_outcome.dart, method: "toolOutcomeOf — the one reader of not_applied (new)", line: 106 }
hive_key_prefix: schedule_
hive_key_formula: "schedule_<YYYY-MM-DD IST> and displaced_<YYYY-MM-DD IST> in the workout box; tmpl_<uuid> for a template's last_used_at."
sync_methods: none changed. upsertScheduled still fires syncWorkoutData and pushSnapshot itself after a successful put.
restore_methods: none changed.
cloud_table: none changed (scheduled_workouts / user_schedule_weeks are written by the unchanged sync fan-out).
cloud_columns: none changed.
contract_test_path: test/contracts/coach_apply_write_result_behavioral_test.dart
related_bugs: [5aa251, 8f3d22, d6b9c7, e8f4a3]
recurrence: >
  Yes. Class "a write's result is ignored and the screen says done": 5aa251
  (the chat workout card ignored WriteResult), 8f3d22 (assignTemplateToDate
  returned void on a completed day; that fix added the sealed result and wired
  ONE reason into ONE caller, which is what W7, W10, R5 and R6 of the plan
  are). e8f4a3 added the result check on the reschedule `moved` stamp and
  stopped at recording the error; it also fixed the local-midnight date on the
  reschedule path only. Known-good fix reused: a result with a reason, and
  every caller branches on it. New here: a forcing function, the source sweep
  test/contracts/upsert_scheduled_result_not_dropped_test.dart, which fails
  on any upsertScheduled call in the three fixed files whose result is not
  bound to a name. The app-side sites of the same class that this batch did
  not touch are on the board as OI-543.
ist_handling: >
  Fixed for the five writers that hold an IST date string and do no week
  arithmetic (hotel, regenerate, switch goal through _putCoachRow;
  swapExerciseInDay; shortenDay): they now pass utcDateOfIstDateStr
  (lib/core/utils/ist_date.dart), never DateTime.parse / tryParse, which is
  device-local midnight and the previous IST day on a device east of IST.
  assignTemplateToDate is NOT changed: it derives a week number from the same
  instant against a local-midnight plan start, so the date and that arithmetic
  must move together for all three of its routes (OI-544).
cross_account_guard: >
  Unchanged. Every write still goes through WorkoutWriteService (user-scoped
  box). switch goal's owner check (patchProfileWith stillOwner) is untouched
  and still precedes the schedule loop.
provider_invalidations: >
  No list changed. What changed is WHEN execute()'s existing tail runs: a
  result that changed rows is now always a success, so
  _invalidateWorkoutProviders, syncWorkoutData, pushSnapshot and the
  dispatched stamp run for it (regenerate after a sweep with no day written;
  switch goal with the goal written and no day written; a reschedule that
  copied a day and could not clear the old one).
telemetry_op_types: >
  New events: tool_dispatch_<type>_partial (one per success with gaps),
  template_assign_write_failed, template_unschedule_restore_failed. The six
  existing tool_dispatch_<type>_failed events are unchanged in name and are
  now logged by _settle whenever nothing in the list was done.
forbidden_patterns_checked: >
  No raw Hive write added (the only box writes outside WorkoutWriteService are
  the existing displaced_ backup put / delete in template_service.dart). No
  kill switch: not on the section 4.6 list, and the old behaviour is a false
  report or a lost row. No setState for shared state. The test seam
  WorkoutWriteService.debugUpsertScheduledResultForTests is
  @visibleForTesting and null in production.
proposed_fix: >
  (1) _putCoachRow: one helper that writes a coach schedule row with an
  IST-safe instant and answers with the write's own result. (2) _gap: every
  offered change not made is recorded twice, developer text in partial_errors
  and a reason code in not_applied. (3) Reschedule: a failed destination
  write ends that move; a failed old-day stamp is listed as source_not_cleared
  with both days, the logs and the prompt stay with the old day and the move
  is not counted; a failed or rowless drop is not counted. (4) _settle:
  failure means nothing changed; anything that changed rows is a success
  carrying not_applied. (5) assignTemplateToDate returns
  AssignTemplateRejected(writeFailed), removes only the backup it wrote and
  does not stamp last_used_at; unscheduleTemplateFromDate keeps the backup
  and returns false when the restore fails. (6) swapExerciseInDay / shortenDay
  throw write_failed, and workout_moved for a moved / dropped row. (7) Both
  Train routes collect every rejection and word it through TemplateAssignCopy.
regression_test_planned: >
  test/contracts/coach_apply_write_result_behavioral_test.dart (new, real
  ToolDispatcher.execute, real planners, real Hive; hotel, reschedule,
  schedule template, regenerate, switch goal),
  test/contracts/swap_shorten_write_result_test.dart (new),
  test/contracts/template_assign_write_result_test.dart (new),
  test/contracts/upsert_scheduled_result_not_dropped_test.dart (new, source
  sweep with fixture controls). Five existing tests were repointed to the
  decided behaviour, none loosened: reschedule_week_terminal_row_test.dart
  (two failure texts), oi166_unit2_regen_content_cycling_behavioral_test.dart
  (every day completed since the preview is now a failure that says so),
  goal_target_weight_two_doors_behavioral_test.dart (goal written, plan not
  rebuilt is now a success with gaps), tool_dispatcher_telemetry_gaps_test.dart
  test 5 (the event is logged by _settle). MUTATIONS: see the body.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "tool_dispatcher.dart, template_service.dart, swap_service.dart, workout_write_service.dart (seam), ist_date.dart, two Train screens; flutter analyze --no-fatal-infos on the whole project: 0 errors, 0 warnings." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "Each behavioral test reads schedule_<date>, displaced_<date>, exlog_ rows and completion_prompt_<date> back from the real boxes after the forced failure." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No server write changed; live scheduled_workouts holds only completed / planned / rest (Landing 1 ground truth, 2026-11-30)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function file changed; no deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None touched." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None touched." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The tool result is not sent to the server (grep of partial_errors / not_applied over supabase/functions: no reader). The coach is told nothing new; that is Landing 3." }
impact_analysis: >
  Account tier (measured by scripts/blast_radius_from_diff.dart over the 42
  changed paths). Behaviour changes a user can
  meet: (a) a coach action whose every offered day was completed between
  preview and APPLY is now a failure that says so (was a silent success with
  an empty list); (b) switch goal with the goal written and no day written is
  now a success reading "Goal switched, plan not rebuilt" (was a failure with
  the goal already changed); (c) shorten on a moved day is refused. A full
  success is unchanged: same result keys, same text, same telemetry.
  Not changed, by the recorded decision in d6b9c7: a rebuild, hotel workout
  or template still replaces a moved / dropped row.
---

# A coach action reported days as done whose write had failed

Plan and both review rounds: `docs/plans/2026-11-30-coach-parity-l2a-truthful-results.md` (section 1 has every writer
and reader by file:line at `acb0a297`; sections 10 and 11 the review findings). Companion doc for what the user is
shown: `2026-11-30-coach-partial-shown-as-success-b3d5f8.md`.

## The two paths that lost data

1. **Reschedule week, move.** `_executeRescheduleWeek` awaited `upsertScheduled` for the destination and dropped the
   result, then stamped the source row `moved`, moved the day's exercise logs and resolved its completion prompt.
   With a failed destination write the workout was on neither day, and its logs were re-keyed to a day with no row.
2. **Removing a template from a day.** `unscheduleTemplateFromDate` wrote the `displaced_<date>` workout back and
   deleted the backup on the next line, whatever the write returned.

Both need a thrown Hive error inside `upsertScheduled` (none of these callers passes `planGenerator` or
`ifUnchangedFrom`, the other two ways it fails). That is rare, and it is the case where a false "done" costs the most.

## Why "failure means nothing changed"

`ToolDispatcher.execute` returns on `!result.success` before its refresh, sync and dispatched-stamp tail. Three
handlers could change rows and then report a failure (regenerate after its sweep, switch goal after the profile write,
and, once the reschedule fix existed, a move that copied a day and could not clear the old one). Making `_settle` the
one place that decides, with the rule that any changed state is a success carrying what was left out, fixes that
without touching `execute`, and makes the retry button safe: a failed intent has changed nothing.

The one exception is the existing injury case (every swap failed, the injury itself saved): it stays a failure with
`profile_injury_added`, founder wording of 2026-11-28, and `execute` already refreshes for it.

## Mutations (rule 21)

Run once after the last code edit (2026-11-30), one mutant at a time, each confirmed applied by a marker count of 1,
none a compile error, the file restored to identical bytes after each. 50 mutants in all across the two diagnose docs;
every one reddened at least one test. The ones for this doc (test file in brackets; `apply` =
`coach_apply_write_result_behavioral_test.dart`):

| # | Mutation | Red |
|---|---|---|
| m01 | `_putCoachRow` returns "written" for a failed write | 7 (apply) |
| m02 | `_putCoachRow` parses with `DateTime.tryParse` (local midnight) | 1 (apply: UTC-midnight instant) |
| m03 / m04 / m05 | hotel / regenerate / switch goal: no `continue` after a failed write | 2 / 3 / 2 (apply) |
| m06 / m07 / m14 | hotel / regenerate / template: a day completed since the preview skipped in silence | 2 (apply) / 1 (`oi166_unit2_regen_content_cycling`) / 1 (apply) |
| m08 | reschedule: a failed destination write does not end the move | 2 (apply) |
| m09 | reschedule: a failed old-day stamp still moves the logs and counts | 1 (apply) |
| m10 | reschedule: the copied day is not reported as a change | 1 (apply) |
| m11 / m12 | reschedule: a failed drop stamp / a drop of a missing row is counted | 1 / 1 (apply) |
| m13 | template: a rejected day counted as scheduled | 2 (apply) |
| m15 | `_settle`: a changed state reported as a failure | 3 (apply) |
| m16 | `_settle`: never a failure | 7 (apply) |
| m17 | injury: every exception code read as `swap_failed` | 1 (`swap_shorten_write_result`) |
| m18 / m19 | the shorten / swap message map loses a new code | 1 / 1 (`swap_shorten_write_result`) |
| m20 / m22 | swap / shorten: a failed write returned as a result | 3 / 2 (`swap_shorten_write_result`) |
| m21 / m23 | swap / shorten: a moved row edited | 2 / 2 (`swap_shorten_write_result`) |
| m24 | swap: `DateTime.parse` back | 1 (`swap_shorten_write_result`) |
| m25 | assign: `AssignTemplateOk` on a failed write | 3 (`template_assign_write_result` + apply) |
| m26 | assign: the backup removed even when it predates the call | 1 (`template_assign_write_result`) |
| m27 | assign: its own backup left behind | 2 (`template_assign_write_result` + apply) |
| m28 | unschedule: the backup deleted after a failed restore | 1 (`template_assign_write_result`) |
| m48 | `TemplateAssignCopy`: a deleted template not explained | 2 (`template_assign_write_result`) |
| m49 | `utcDateOfIstDateStr` returns local midnight | 2 (apply + `swap_shorten_write_result`) |
| m50 | a bare `await ...upsertScheduled(` back in `swap_service.dart` | 1 (`upsert_scheduled_result_not_dropped`) |

Mirror-side mutants, not only deletions: m16 (the guard widened the other way), m26 against m27 (the backup rule broken
in both directions), m15 against m16. What the tests can see was checked for the two that could pass for the wrong
reason: m02's red test asserts the instant handed to the write service through the seam (`isUtc`, hour 0), which a
process running in IST cannot see through the stored key alone; m10's red test is the one that requires a SUCCESS and
the dispatched stamp after a copied-not-cleared move.

Not covered by a behavioral test, stated plainly: the two Train screens' own code (the loop that collects rejections
and shows the lines) is pinned by presence only, in `template_assign_write_result_test.dart`; the wording function
they call is behaviorally tested. A widget test of those two screens needs the whole Train screen tree.

## B-pass fold (2026-11-30, review `docs/reviews/coach-parity-l2a-bpass.md`)

One finding was a defect in this fix, the rest were tests that could not catch a named regression.

- **A throw after a reschedule's rows were written.** `moveExerciseLogs` and `CompletionPromptStore.resolve` ran
  inside the handler's outer `try`, after both rows of a move (or the `dropped` stamp of a drop) had been
  written. A throw there was recorded as an `error` gap and the move was not counted; when every move in the
  list hit it, `_settle` returned a failure for workouts that had moved, and `execute()` skipped its refresh,
  sync and stamp. Fixed: those steps run in their own `try`; the move or drop is counted and the error goes to
  `ErrorTelemetry.recordNonFatal` (`reschedule_week_after_move` / `reschedule_week_after_drop`); the flag
  handed to `_settle` is `wroteRows`, set as soon as the destination row is written.
- **`utcDateOfIstDateStr`** returns null for a day that does not exist (`DateTime.utc` rolled `2026-13-45` over
  to another day, which a write would then have been keyed on). `dayLabel` reads through it.
- **Train SCHEDULE and Template Builder** hand each day's own answer to `TemplateAssignCopy.scheduleMessages` /
  `builderLine` and keep no tally or text of their own. Before the fold their decisions were pinned only by
  strings in the source: deleting the screen's list of refused days announced them as scheduled with every
  test green.
- `prune()` keeps a partly applied intent; a `dropped` day is answered "That workout is no longer on that day.";
  the unreachable guard in `_executeScheduleTemplate` is gone.

A fifth seat then read these folds (the delta seat) and found a consequence of the date-helper change:

- **An impossible date fell back to "now".** Four dispatcher callers of the helper kept a fallback
  (`?? DateTime.now()` in log set, in the reschedule destination and in the drop stamp; `?? destDate` in the
  moved stamp). With the helper returning null for `2026-02-30` (the server's pattern admits it), a reshuffle
  onto that date would have written the moved workout under TODAY's key, over today's row; before the fold the
  same input rolled over to 2 March. Fixed: reschedule resolves both days before any write and lists the move
  or drop as `invalid_date`; log set refuses the date. `SwapService`'s two `?? DateTime.parse(date)` stay: each
  runs only after the row was read from `schedule_<that string>`, and every schedule key is written through
  `istDateStr`.
- `prune()` is bounded: a noted intent stays until `kToolIntentTtl + kPartialPillVisibleFor` after it was
  created, the last moment the screen's filter can still show its pill.
- The swap mapper's `workout_moved` case is reached only when the row changes between the handler's own
  terminal-row guard and the service's read; the sentence is one constant for both mappers, the mapper is
  pinned directly, and two tests pin what the guard answers on a moved and a dropped day.

Fold mutants (each applied once, marker count 1, none a compile error, the file restored after each):

| # | Mutated | Tests red |
|---|---|---|
| n01 | the catch after a move's rows rethrows | 1 |
| n02 | the catch after a drop's stamp rethrows | 1 |
| n03 | `wroteRows` not set after the destination write | 1 |
| n04 | regenerate keyed on `swept.workouts` | 1 |
| n05 | `cleared` from `swept.removed` | 1 |
| n06 to n11 | a thrown error listed as `write_failed`, one per handler (injury, reschedule, template, hotel, regenerate, switch goal) | 1 each |
| n12 | `_settle`'s failed event only on a failure result | 2 |
| n13 | `_settle`'s partial event removed | 5 |
| n14 | the failed event without its detail | 2 |
| n15 | swap: only `moved` is terminal | 1 |
| n16 | shorten: `DateTime.parse(date)` | 1 |
| n17 | the moved wording for a dropped day (the one constant) | 3 |
| n18 | the date helper accepts more than three parts | 1 |
| n19 | the date helper's rollover check removed | 2 |
| n20 | the rollover check without its day clause | 1 |
| n31 | the rollover check without its month clause | 1 |
| n21 | Train SCHEDULE: a refused day counted as written | 2 |
| n22 | Train SCHEDULE: refusals not tallied | 2 |
| n23 | Builder: the phase-end line wins over a refusal | 1 |
| n24 | Builder: the phase-end line without a picked day | 1 |
| n25 | the Train screen hands every day over as Ok | 1 (a presence pin on the call site) |
| n26 | unschedule: a completed day reports false | 1 |
| n27 | the pill filter keyed on the label | 1 |
| n28 | the template preview badges a terminal row as skipped | 1 |
| n29 | `prune` sweeps a partly applied intent | 1 |
| n30 | the developer text of a terminal destination changed | 1 |
| n32 | reschedule: an impossible destination falls back to now | 1 |
| n33 | reschedule: an impossible source day falls back to now | 1 |
| n34 | reschedule: an impossible dropped day falls back to now | 1 |
| n35 | log set: an impossible date falls back to now | 1 |
| n36 | `prune` keeps a noted intent for ever | 1 |
| n37 | the `prune` bound without the pill's lifetime | 1 |
| n38 | the swap mapper's `workout_moved` case returns the developer text | 1 |
| n39 | the swap handler's terminal-row guard removed | 2 |

The first fold run had n20 as a year / month / day check whose day clause could be dropped with nothing red:
a redundant clause. The check is now month and day, and each has a mutant.
