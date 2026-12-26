---
bug_id: ea41c7
date: 2026-12-24
batch: oi731-assisted-lifts
status: fixed
blast_radius: platform
symptom: >
  On an assisted machine (Assisted Pull Up, Chin Up, Chest Dip) the app asks for 2.5 kg
  MORE help after a good session, takes help away after a bad one or a break, and calls
  the most help ever a personal record. Found from the code while planning AS5a-2
  (OI-731), not reported by a user.
concept: >
  assisted_lift: the logged kilos are the machine's help, so less is progress.
sot_registry_entry: assisted_lift
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise (exlog rows: exercise_name, logging_type, sets[].weight_kg)", line: 283 }
readers:
  - { file: lib/shared/repositories/plan_engine/next_load.dart, method: "topSetOf / nextLoad (the most kilos; progress adds)", line: 78 }
  - { file: lib/shared/repositories/plan_engine/e1rm_history.dart, method: "buildBestSetByDate (plateau, deload, titration)", line: 24 }
  - { file: lib/features/train/services/exercise_pr_series.dart, method: "exercisePrValueOfRow (list, charts, flags, badges)", line: 57 }
  - { file: lib/features/train/providers/train_provider.dart, method: "_getLastPerformance (TRY = first set + 2.5) and the prefill factor", line: 113 }
  - { file: supabase/functions/_shared/pr_value.ts, method: "prValueOfRow", line: 172 }
  - { file: supabase/functions/_shared/plateau_scan.ts, method: "buildE1rmByDate", line: 313 }
hive_key_prefix: "exlog_ (workoutBox)"
hive_key_formula: "exlog_<date>_<name>; the rule reads exercise_name and logging_type of the row"
sync_methods: none
restore_methods: none
cloud_table: workout_log_exercises
cloud_columns: [exercise_name, logging_type, weight_kg, is_pr]
contract_test_path: test/contracts/assisted_lift_behavioral_test.dart
related_bugs: [4e1a7c, 9c4e7a, e3b05d]
recurrence: >
  None of this defect. It is the class "one rule in many readers": every reader of a
  load had the same wrong direction, so the fix is one named rule they all ask.
ist_handling: >
  Unchanged: a log's day is its own IST date key.
cross_account_guard: >
  Unchanged: the rows are the signed-in user's; the switch is per phone.
provider_invalidations: >
  None new.
telemetry_op_types: >
  None new.
forbidden_patterns_checked: >
  One rule (isAssistedLiftName) with one server twin and one fixture of names read by
  both sides. nextLoad never asks the name again: a plan can name a lift otherwise than
  its log, so it reads the stamp of the logged row.
proposed_fix: >
  A lift is assisted when its logged name has the word "assisted", not after non, un or
  not. Progress takes 2.5 kg of help away, never under 2.5 kg left; two bad days give
  2.5 back; after a break the help stays. No record, no estimated best, no best lift on
  Home, green arrow for less. The coach reads the least help with a note on what it is.
  Kill switch disable_assisted_lift_rule; the Captain's Log leaves these lifts out also when
  it is set, as before (and now keeps "Unassisted" and "Non-assisted" lifts). Server: the same in the PR value, the plateau
  scan and the history tool (live since 2026-12-24, five deploys with the founder's go).
regression_test_planned: >
  assisted_lift_behavioral_test.dart (rows from the real writer: next phase, TRY line,
  prefill, records, flags, badges, strength history, snapshot, best lift, each also with
  the switch off; no lookbehind in any pattern of lib/), assisted_overload_arrow_test.dart, learned_try_line_test.dart,
  assisted_lift_test.ts, getExerciseHistory_test.ts. 48 mutants:
  all but four red at once; those needed a new case (a 0 kg set logged last, twice; the arrow on a
  reduced day; a reps-only assisted lift in the history tool) and are red now.
  After the code review 13 more for the name rule and the history tool, all red.
impact_analysis: >
  Records shown for these three lifts disappear; earned badges stay. The app pushes the
  corrected is_pr once for a user with such rows. A phase already built keeps its numbers.
  A custom lift named "partner assisted" with real kilos is read as help: the name is all
  a row has. Volume (kilos times reps) is unchanged. weekly-recalc and future-prediction
  read the weight too, but nothing runs them. The "weights eased" banner after a break also
  stands on a day with an assisted lift, whose help stays as it was (as on a day of bodyweight lifts).
  The simulated histories of titration_plateau_gate_*_test.dart count 1,603 groups with both a
  plateau and a decline, not 1,613; with the switch set the old counts return, no plan count moved.
touched_layers_checked:
  - { tier: 1, status: fixed_in_this_batch, evidence: "the readers above; whole-project analyze clean" }
  - { tier: 2, status: verified, evidence: "real Hive rows from the log writer in the behaviour test" }
  - { tier: 6, status: fixed_in_this_batch, evidence: "deployed 2026-12-24 from main 3c2f776c6: ai-proxy v153, pr-detection v29, i-see-you-callout v25, weekly-report v63, plateau-alert v27; the live files equal main; each answers its own 401 without a user" }
  - { tier: 7, status: verified, evidence: "cron.job read live 2026-12-24: pr-detection, plateau-alert and i-see-you run; weekly-recalc has no job" }
---

# More help from the machine counted as more strength

The kilos of an assisted pull-up are what the machine lifts for you. The app reads every
logged weight as the load, so it had the direction wrong everywhere at once: the TRY line,
the next phase, the records, the plateau rule and the coach.

One rule now says which lifts these are, by name, and every reader asks it. There is no
personal record for them: reps at different help cannot be compared, and "least help ever"
would need a second, opposite rule in every list, chart, badge and push.
