---
bug_id: 5e8c31
date: 2026-12-27
batch: warmup-after-injury
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  After an injury is reported to the coach the days already planned still open with warm-up moves that load it, such as Jumping Jacks for a knee (OI-770).
concept: warmup_shown_after_injury
sot_registry_entry: warmup_shown_after_injury
writers:
  - { file: lib/core/services/workout_schedule_read_service.dart, method: "generateAndSchedule (warmup, cooldown of the row)", line: 311 }
  - { file: lib/features/ai_coach/services/hotel_workout_planner.dart, method: "the travel days (warmup, cooldown)", line: 215 }
  - { file: lib/features/ai_coach/services/regenerate_plan_planner.dart, method: "the regenerated days (warmup, cooldown)", line: 391 }
  - { file: lib/core/services/template_service.dart, method: "assignTemplateToDate (warmup, cooldown)", line: 207 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_saveCoachInjuryToProfile", line: 825 }
readers:
  - { file: lib/shared/repositories/plan_engine/warmup_cooldown.dart, method_or_widget: "WarmupCooldownSelector.shownDay", line: 324 }
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "workoutDayForDate, workoutDayDataFromScheduleRow", line: 977 }
  - { file: lib/features/home/screens/home_screen.dart, method_or_widget: "the today card's minutes", line: 942 }
  - { file: lib/core/services/swap_service.dart, method_or_widget: "shortenDay", line: 1026 }
hive_key_prefix: "workoutBox schedule_, userBox profile"
hive_key_formula: "schedule_${formatDateKey(date)}"
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/contracts/warmup_shown_after_injury_behavioral_test.dart
related_bugs: [f3c9a6, b83d17]
recurrence: >
  The same cause as the finisher before f3c9a6: a rule applied when the plan is made, and a stored day that is older than the fact it depends on. The finisher got a rule for the reader; the warm-up and cool-down did not.
ist_handling: "none: no day is computed."
cross_account_guard: "unchanged: the profile and the row come from the open user's boxes."
provider_invalidations: "unchanged: the coach refreshes Train after it wrote the profile (invalidateWorkoutSurfaces); Edit Profile refreshes it on every save, also after Keep Current Plan."
telemetry_op_types: none
forbidden_patterns_checked: >
  No second map of moves: the reader asks the one attach uses. No reader of a stored warmup or cooldown is left that skips the rule (grep over lib and supabase/functions).
proposed_fix: >
  Leave the moves out where the day is read, by the rule a new plan has; write nothing.
regression_test_planned: >
  test/contracts/warmup_shown_after_injury_behavioral_test.dart, test/contracts/session_estimate_display_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "warmup_cooldown.dart, finisher_safety.dart, finisher_show_context.dart, train_provider.dart, home_screen.dart, swap_service.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test stores a day in a real box, reads it with and without an injury, and finds the stored row unchanged." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server function reads the two keys (grep)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "none." }
impact_analysis: >
  Only a user whose profile names an injury sees a change, and only in days planned before it.
---

# The warm-up of a planned day does not follow a new injury

See the front matter and `docs/plans/warmup-after-injury.md`.

## Breaks

On a copy, over three test files (`warmup_shown_after_injury_behavioral_test`, `finisher_display_behavioral_test`, `session_estimate_display_test`; 56 tests today, all green without a break).

| Broken | Tests red |
|---|---|
| the off switch is not read | 1 |
| the cool-down is not looked at | 5 |
| the lead-in just goes | 5 |
| the walk takes a minute whatever the lead-in took | 2 |
| every move that goes becomes a walk | 5 |
| nothing stands where nothing is left | 2 |
| Deep Breathing always | 6 |
| Train, today: the stored warm-up | 3 |
| Train, the list: the stored warm-up | 1 |
| Train, today: the minutes of the stored day | 3 |
| Home: the minutes of the stored day | 1 |
| the coach counts the stored day | 1 |
| no profile counts as no injury | 2 |
| the words of the profile as they stand | 5 |

Seven after the first plan review (the first of the three files, 11 tests). The one on what `shortenDay` drops stayed green at first: the row had three exercises, and two are always kept. It has four now.

| Broken | Tests red |
|---|---|
| a profile that cannot be read is one injury | 1 |
| what is dropped counts the stored day | 1 |
| the kept day counts the stored one | 1 |
| one key of a move's name only | 1 |
| blanks of a name kept | 1 |
| Deep Breathing always a warm-up | 1 |
| five minutes are five seconds | 1 |

Three after the second plan review (12 tests in the first file): the older moves are not asked for, Side Bend Stretch is not in their list, Wrist Rotations loads something else. Each turns one test red.

Five after the code review (the first of the three files, 14 tests).

| Broken | Tests red |
|---|---|
| Deep Breathing takes half a minute | 1 |
| the walk always takes five minutes | 1 |
| the walk is a cool-down move | 1 |
| a new file reads the stored warm-up | 1 |
| a new file prices a day | 1 |
