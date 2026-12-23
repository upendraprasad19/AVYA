---
bug_id: 7ad31c
date: 2026-12-24
batch: oi734-hold-moved-session
status: fixed
blast_radius: account
symptom: >
  A hold week whose source week had a session the coach moved to another day holds that
  session twice: on the day it left and on the day it went to. Found by a code review
  (OI-734), not reported by a user. The user's chosen training days are then ignored for
  that hold, because the week has one session too many.
concept: >
  hold week copy: a schedule row with status moved is a day its session has left.
sot_registry_entry: hold_display_read_path
writers:
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_rescheduleWeek (movedOut: status moved, type and exercises kept)", line: 1077 }
  - { file: lib/core/services/workout_schedule_write_service.dart, method: "_holdWeekLocked (the copy)", line: 256 }
readers:
  - { file: lib/core/services/workout_schedule_write_service.dart, method: "_holdWeekLocked (read the type alone before the fix)", line: 252 }
  - { file: lib/core/services/workout_schedule_write_service.dart, method: "_layoutOnChosenDays", line: 377 }
hive_key_prefix: "schedule_"
hive_key_formula: "schedule_<yyyy-MM-dd>"
sync_methods: _syncScheduledWorkouts (unchanged; it sends the rows it finds)
restore_methods: none
cloud_table: scheduled_workouts
cloud_columns: "status, workout_type (unchanged)"
contract_test_path: test/contracts/hold_week_mechanic_behavioral_test.dart
related_bugs: [e8f4a3, d3b7e5, b9d4c2]
recurrence: >
  Same family as e8f4a3 (readers that did not know the coach's terminal rows moved and
  dropped); the hold copy was not among the readers fixed there. Not a repeat of it.
ist_handling: >
  None: the copy works on whole days of the plan, as before.
cross_account_guard: >
  Unchanged: every row is read and written in the signed-in user's box.
provider_invalidations: >
  None new: the hold's own refresh follows as before.
telemetry_op_types: >
  None new (hold_week_started unchanged).
forbidden_patterns_checked: >
  Every other reader that copies or counts whole rows of a past week was checked: the
  repeat pins and the previous phase's names use the display path, where a moved row is
  absent; the server reads only the week number.
proposed_fix: >
  In the copy a moved row gives a rest day in the plan writer's own shape; the count for
  the chosen days treats it as rest. moved_to is not read, because a later move or a day
  swap can have taken the session further. A copied row no longer keeps the coach's
  seven reschedule stamps, which nothing reads on a hold.
regression_test_planned: >
  hold_week_mechanic_behavioral_test.dart, group "a source week the coach changed":
  seven tests, the moves made by the real ToolDispatcher reschedule, then the real
  holdWeek. chosen_training_days_behavioral_test.dart: the chosen days are used with a
  moved session in the source week. Ten mutants, all red; with the status check off (the
  old behaviour) seven tests fail.
impact_analysis: >
  Only holds taken from now on. A hold already in place keeps its extra session until the
  user moves or drops it. A coach move onto a day that has its own session writes over
  that session, so such a week, and its hold, has one fewer: the user's choice, as today.
  A dropped day comes back in the hold, as before.
touched_layers_checked:
  - { tier: 1, status: fixed_in_this_batch, evidence: "workout_schedule_write_service.dart; the two test files above" }
  - { tier: 2, status: verified, evidence: "real Hive rows, written by the real reschedule and read back after the real hold" }
  - { tier: 12, status: verified, evidence: "the rest row has the keys of the plan writer's rest day, compared field by field in the test, so the push builds the same row as for any rest day" }
---

# A hold week repeats a session the coach had moved

The coach's reschedule keeps the old day's `type` and exercises and marks it `moved`. The
hold week copied each source day and set its status from the `type` alone, so the old day
came back as a planned session next to the day the session had moved to.

A moved day is now a rest day in the copy, wherever the session went afterwards.
