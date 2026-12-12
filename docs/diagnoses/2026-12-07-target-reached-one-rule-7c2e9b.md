---
bug_id: 7c2e9b
date: 2026-12-07
batch: oi638-target-reached-one-rule
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  OI-638 (founder decision 2026-12-07: "one rule: within 0.5 kg"). The app said "the target weight is reached" in three places with three windows:
  the Home weight chart's footer within 0.2 kg on either side whatever the goal, the Weekly Report callout within 0.5 kg (strict) and only after its
  "adjust" line, and the Home "Target reached" card only at or past the target. A Cut to 78.0 at 78.2 printed the chart line and showed no card; at 77.0
  it showed the card and the chart printed nothing; at 76.0 and rising the Weekly Report said "Adjust your diet". The date line "On track to hit 78kg by
  ..." could show for a target another screen called reached.
concept: >
  Several readers each holding their own copy of one rule (the family of OI-191 and OI-518, which ended the same way: the rule moved into
  target_weight_check.dart and every reader calls it). No stored value changes its meaning.
sot_registry_entry: goal_target_weight_agreement
writers:
  - { file: lib/features/onboarding/target_weight_check.dart, method: "targetReached: the ONE rule (within kTargetReachedWindowKg short of the target or anywhere past it in the goal's direction; no-direction goals either side; integer tenths, inclusive)", line: 109 }
  - { file: lib/core/services/health_write_service.dart, method: "logWeight: writes the weigh-ins the rule is asked about (unchanged)", line: 1 }
readers:
  - { file: lib/shared/widgets/weight_trend_chart.dart, method_or_widget: "_WeightTrendChartState.build: reachedGoal asks targetReached with the widget's goal", line: 342 }
  - { file: lib/features/home/widgets/home_weight_trend_card.dart, method_or_widget: "_HomeWeightTrendCardState.build: watches userProfileProvider primary_goal and hands it to the chart", line: 85 }
  - { file: lib/features/onboarding/target_weight_check.dart, method_or_widget: "projectionCalloutKind: asks targetReached BEFORE the trend (Weekly Report callout)", line: 193 }
  - { file: lib/features/onboarding/target_weight_check.dart, method_or_widget: "canProjectGoalDate: no date when targetReached (Nutrition, Profile MY TARGETS, the pace sheet)", line: 146 }
  - { file: lib/features/profile/services/goal_reached.dart, method_or_widget: "goalReachedFor past(): the Home Target reached card", line: 59 }
hive_key_prefix: not_applicable
hive_key_formula: "none: the rule is computed from the profile's goal and target and the weigh-ins; no key is added, renamed or re-read."
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: "none"
contract_test_path: test/contracts/target_reached_one_rule_test.dart
related_bugs: [b5d2e8, 8b48f1]
recurrence: >
  Recurrence of the class behind b5d2e8 (OI-191: the goal / target agreement rule scattered over four doors) and 8b48f1 (OI-518: the Maintain callout
  judged by its own rule). Known-good fix applied again: one pure function in target_weight_check.dart, every reader calls it, and one test runs the same
  table through every reader. New here: the chart is a shared widget that did not know the goal at all, so the rule could not be direction-aware there
  until the goal was handed in.
ist_handling: not_applicable — the rule compares weights; the card's day window (calendar dates, unchanged) is not touched.
cross_account_guard: >
  not_applicable for the rule (pure). The Home card reads the goal from userProfileProvider, which is {} for the anonymous token and rebuilds on a token
  change, the same source GoalReachedNotifier already reads.
provider_invalidations: >
  None added. HomeWeightTrendCard now watches userProfileProvider.select(primary_goal), so a goal change redraws the footer together with the Home card.
  The target stays a constructor argument read once at home_screen.dart _buildWeightSparkline (stale after a profile edit until Home rebuilds: today's
  behaviour, not changed here).
telemetry_op_types: "none: no write, no network call."
forbidden_patterns_checked: >
  No reader keeps a window of its own (source pins, comments stripped: the chart has no abs() comparison against the target, goal_reached.dart no
  weightGapTenths or gap comparison, projectionCalloutKind exactly one reached return, asked before the rate and before adjust). No setState for shared
  state, no Supabase or Hive call from a widget, no new copy string (the footer's and the callout's words are unchanged). journeyTrajectory is untouched
  (held byte for byte by journey_trajectory_test.dart; it prints an ETA only with more than 0.5 kg remaining, which agrees with the rule).
proposed_fix: >
  targetReached + kTargetReachedWindowKg in target_weight_check.dart. The chart takes a goal (default '': no direction) and asks the rule; the Home card
  hands it the profile's goal reactively. projectionCalloutKind asks the rule first after the history gate and the Maintain branch (its own reached line
  removed; the flat-series guard stays, reachable now only with a target that is not positive or not finite). goalReachedFor's past() is the rule.
  canProjectGoalDate refuses a date when the rule says reached.
regression_test_planned: >
  test/contracts/target_reached_one_rule_test.dart (new: 52 table rows through the function, the real chart, projectionCalloutKind in both directions of
  travel, goalReachedFor and canProjectGoalDate, plus four source pins); test/home/home_weight_trend_card_test.dart (the card hands the goal on, a goal
  change redraws, a non-text goal); rewritten to the new rule: test/onboarding/target_weight_check_test.dart, test/contracts/goal_reached_rule_test.dart,
  test/contracts/maintain_weight_callout_behavioral_test.dart; test/contracts/projection_gate_single_source_test.dart gains the two call sites.
  MUTATION PROOF (rule 21, self-attested; each mutant applied once by exact-text replacement that asserts one match, the tests run, the file restored):
  15 mutants, all red. Window 0.5 to 0.2: 50 red. Cut arm >= to >: 10. Cut and Build arms swapped: 35. Chart back to its inline abs() <= 0.2: 20.
  Callout's reached check moved back below adjust: 3. Card's past() back to at-or-past: 5. No-direction arm returning false: 29. Home card not passing the
  goal: 3. Home card passing '' always: 2. target <= 0 to target < 0: 10. No-direction <= to <: 29. Cut arm matching goal.contains('lose'): 6. The date
  gate's new line removed: 5. Build arm <= to <: 10. Chart ignoring its goal: 2. None was a compile error (each run reported passing tests beside the red
  ones).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the five readers above; whole-project flutter analyze clean; 15 mutants red." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no key added or changed; goal_reached_seen's marker (goal and target in tenths) is unchanged, so a dismissed card stays dismissed (goal_reached_provider_behavioral_test.dart green, its fixtures traced against the new window)." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table involved." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no stored value changes its meaning." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_deploy, status: not_applicable, evidence: "no Edge Function changed in this unit; the two server push lines that say within 2 kg of the goal weight (morning-alert message.ts, streak-guardian message.ts) are unit 2 of the plan and keep OI-638 open." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the coach snapshot (ai_snapshot_builder.dart) sends the raw target and no reached verdict; no server code mirrors canProjectGoalDate (grep of supabase/functions and docs/architecture/coach-one-rule.md)." }
impact_analysis: >
  Visible changes. Home chart footer: 0.2 kg becomes 0.5 kg; a Cut below its target and a Build above it now print it however far past; a Maintain or
  legacy-goal user prints it within 0.5 kg on either side (a Maintain user can read the footer while the Weekly Report says "Holding the line": both are
  true). Weekly Report callout: past the target is "reached" (it was nothing, or "Adjust your diet" when the weight moved back); exactly 0.5 kg short is
  reached. Home card: the reached day can only move earlier (so its 6-day window can end earlier, never later); a dismissed card stays dismissed; a card
  can stop showing when every weigh-in is inside the window (a Cut to 78 with 78.3 then 77.9 has no approach). Date lines (Nutrition, Profile MY
  TARGETS, the pace sheet's tap): no date within 0.5 kg of the target; the first date is at 0.6 kg. At those three surfaces "current" is the profile's
  current_weight_kg, which a weigh-in updates. Rollback: revert the commit; no data to undo.
---

# One rule for "target weight reached" (OI-638)

## Writer / reader map

One writer of the rule: `targetReached` (`lib/features/onboarding/target_weight_check.dart:109`). Five readers: the chart footer
(`weight_trend_chart.dart:342`), the Home card that feeds it the goal (`home_weight_trend_card.dart:85`), the Weekly Report callout's decision
(`target_weight_check.dart:193`), the date gate (`:146`) and the Home "Target reached" card (`goal_reached.dart:59`).

## The rule

Reached = the latest weigh-in is within 0.5 kg short of the target, or anywhere past it, in the goal's direction (a Cut at or under target + 0.5, a
Build at or over target - 0.5). A goal with no direction (Maintain, the legacy keys, an empty goal) is within 0.5 kg on either side. Inclusive, in
integer tenths. The founder's words were "within 0.5 kg"; counting an overshoot as reached is the reading built here and told to the founder the same
day. The strict reading (0.5 kg either side for every goal) is the last line of the function applied to every goal.

## What the reviews found

Three plan rounds (context-blind). Round 1: the Home screen never read the goal; six existing tests stated the old outcome; the flat-series guard is
unreachable with a real target. Round 2: one more widget test; the chart's goal must be watched or the footer and the card disagree after a goal
change. Round 3: converged.

## Not in this unit

The two server push lines ("you're within 2kg of your goal weight! So close.", "Almost at your goal weight!") fire inside 2 kg and so also for a user
who has reached the target. They are unit 2 of the plan (a `_shared` port of this rule pinned by a shared fixture, rule 25; two deploys on the
founder's go) and keep OI-638 open; their rows in `docs/architecture/coach-one-rule.md` stay on OI-607 until then.
