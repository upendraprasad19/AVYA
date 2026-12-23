---
bug_id: e3b05d
date: 2026-12-24
batch: oi730-prescribed-reps
status: fixed
blast_radius: platform
symptom: >
  Someone who does exactly the reps the plan asks for never starts the next phase with
  more weight, in any phase, except a beginner in the first 120 days. A lift that is
  only in weeks 1 and 3 even starts 7.5% lighter after normal training. Found from the
  code while planning AS5a-1 (OI-730), not reported by a user.
concept: >
  graded_progression: success is judged against the reps the plan asked for that day.
sot_registry_entry: graded_progression
writers:
  - { file: lib/shared/repositories/plan_engine/periodization_engine.dart, method: "_waveReps (the asked reps: middle or bottom of the range, less in week 3, times 0.8 in week 4)", line: 346 }
  - { file: lib/core/services/workout_schedule_read_service.dart, method: "generateAndSchedule (schedule_<date> rows, exercises[].reps)", line: 300 }
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise (exlog rows, sets[])", line: 283 }
readers:
  - { file: lib/shared/repositories/plan_engine/next_load.dart, method: "nextLoad / _gradedSuggestion (compared with the top of the library range only)", line: 235 }
  - { file: lib/shared/repositories/plan_engine/progression_resolver.dart, method: "resolve (the gap cut by the lift's own date only)", line: 146 }
  - { file: lib/features/train/providers/train_provider.dart, method: "_learnedTry (the same rule, behind enable_learned_next_load)", line: 193 }
hive_key_prefix: "schedule_ and exlog_ (workoutBox)"
hive_key_formula: "schedule_<date of the log>, exercises[] by exercise_name or exercise_id"
sync_methods: none
restore_methods: none
cloud_table: none
cloud_columns: none
contract_test_path: test/contracts/prescribed_reps_behavioral_test.dart
related_bugs: [7c3e91, 9c4e7a]
recurrence: >
  None of this defect. The gap cut has been wrong for a lift of one variant since the
  weeks alternate; its earlier bugs were about time zones, not about whose gap it is.
ist_handling: >
  The day of a log is its own IST date key; the gap is a difference of whole days, as
  before (detrainingFactorSince).
cross_account_guard: >
  Unchanged: both row kinds are read from the signed-in user's box.
provider_invalidations: >
  None new.
telemetry_op_types: >
  None new; a failed read of the plan row answers null and the rule is as before.
forbidden_patterns_checked: >
  No second copy of the rule: both callers pass the asked reps to nextLoad. The key in
  the stored row is exercise_name (a plan version said name, which would never have
  matched without an id; a test logs without an id).
proposed_fix: >
  Founder, 2026-12-23: doing the reps the plan asked for counts as success, the next
  phase starts one small step heavier. Every set at the heaviest weight has to reach the
  asked reps, held inside the range; the step is 10% up to half a kilo, never more than
  today's. A lift 8 to 17 days old is not cut when loaded lifts were logged on 2 days of
  the last 7. Kill switch disable_prescribed_reps_progress.
regression_test_planned: >
  prescribed_reps_behavioral_test.dart: plans of 3, 4 and 5 days from the real generator,
  logged as asked for four weeks with the real writer, then the next phase from the real
  generator (every kept lift heavier; with the switch off held or cut). Also the gap, the
  reader's cases, the rule's cases (next_load_rule_test.dart) and the TRY line against the
  plan's number (learned_try_behavioral_test.dart). 29 mutants: 26 red at once; one needed
  a new case and is red now; one condition did nothing and is gone; one is equivalent (two
  matches make List.single throw, which is caught as not known).
impact_analysis: >
  Starting weights rise a small step per phase for people who follow the plan; nobody
  gets less than before (compared on every lift of plans for 3 to 6 days). Building the
  plan again in the middle of a phase starts from the last logged session, as before, and
  now gives the small step for it too: one per logged session, in the plan preview and the
  coach's log sheet only (the workout screen prefills the last logged weight). The
  frozen comparison with the old resolver runs with the switch off and is unchanged.
known_limit: >
  A stored row without reps is restored as '10' (sync_workout.dart, template_service.dart), so
  it reads as asked 10; held inside the range, the worst case is one small step too early.
touched_layers_checked:
  - { tier: 1, status: fixed_in_this_batch, evidence: "next_load.dart, asked_reps_reader.dart, progression_resolver.dart, train_provider.dart; the tests above" }
  - { tier: 2, status: verified, evidence: "real Hive rows from the plan writer and the log writer" }
  - { tier: 6, status: verified, evidence: "grep suggested_weight and next load over supabase/functions: no server copy of the load rule" }
---

# Doing what the plan asks never made the next phase heavier

The rule added weight only when the last session reached the TOP of the library's rep range.
The plan asks for the middle or the bottom of it, and less in weeks 3 and 4, which are the
sessions the rule reads. So a user who follows the plan held the same weight for ever.

The weeks of a plan with up to five days alternate between two variants. A lift of the first
one is 9 to 14 days old when the next phase is built, and the cut for a training break took
7.5% off, although the user had trained all along.
