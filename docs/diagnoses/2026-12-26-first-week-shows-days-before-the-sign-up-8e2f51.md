---
bug_id: 8e2f51
date: 2026-12-26
batch: first-week
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  A new account made on a Saturday shows three missed workouts in red for the days before it existed, Home says "Rest day! You have earned it!", and the first session is in the second week of the plan (OI-769).
concept: A new user's plan begins with the first training day they are here for.
sot_registry_entry: scheduled_workouts_mutations
writers:
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "OnboardingNotifier.resolveStartDate", line: 275 }
  - { file: lib/core/services/workout_schedule_read_service.dart, method: "generateAndSchedule", line: 179 }
  - { file: lib/core/services/workout_schedule_read_service.dart, method: "firstPlanStart", line: 2505 }
  - { file: lib/core/services/plan_integrity_reconciler.dart, method: "mergeScheduleEntry (a second phone)", line: 104 }
readers:
  - { file: lib/core/utils/calendar_day_status.dart, method_or_widget: "calendarDayStatusOf (the week strip)", line: 43 }
  - { file: lib/core/utils/schedule_day_eligibility.dart, method_or_widget: "classifyScheduleDay (completion rate, streak, coach)", line: 41 }
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "nextSessionProvider, AiInsightNotifier", line: 689 }
hive_key_prefix: "workoutBox schedule_, userBox plan_start_date"
hive_key_formula: "schedule_${formatDateKey(date)}"
sync_methods: [syncWorkoutData]
restore_methods: [_restoreScheduleWeeks]
cloud_table: user_schedule_weeks
cloud_columns: [week_start, days]
contract_test_path: test/contracts/first_week_of_a_new_user_behavioral_test.dart
related_bugs: []
recurrence: >
  Yes, by commit and not by a diagnosis: 890ad22d4 and 1a01332b3 (2026-05-01, APK Test 6, observation 7) repaired the same for somebody who joined on a Wednesday, in generateAndScheduleFromDate. Onboarding calls the other writer, generateAndSchedule, so a new user never got it. The rule now stands in the writer onboarding uses, and one function builds the row for both.
ist_handling: "The joining day is istMidnight(nowWall()), the day the week strip calls today."
cross_account_guard: "unchanged: the rows go into the open user's box."
provider_invalidations: "nextSessionProvider watches todayWorkoutProvider, which every writer of the schedule refreshes and which tells its followers each time."
telemetry_op_types: none
forbidden_patterns_checked: >
  The generator writes no row before plan_start_date; rows a user puts there are no past phase (pastPhaseBlocks). No second list of training days: _dayPatternOf serves both. No copy of the "Joined later" row.
proposed_fix: >
  The plan starts next Monday when no training day is left in the week; the days before the sign-up are "Joined later"; Home names the next session.
regression_test_planned: >
  test/contracts/first_week_of_a_new_user_behavioral_test.dart, test/contracts/ai_insight_follows_today_row_test.dart, test/widgets/today_workout_card_next_session_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "workout_schedule_read_service.dart, workout_schedule_service.dart, onboarding_provider.dart, home_provider.dart, home_screen.dart, today_workout_card.dart, rest_day_line.dart, train_provider.dart, screens/train." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test writes a plan from the real library into real boxes and reads the strip, the week, the lapse facts and the past phases." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no column; type rest / status rest rows go up as any rest day." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "accounts that exist keep their rows; all are test accounts." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the row's shape is the one generateAndScheduleFromDate has written since 2026-05-01." }
impact_analysis: >
  Nobody begins with missed workouts or in the plan's second week. The phase of a weekend joiner ends a week later than it did. Later phases are written as before. For every account: the count of past phases in rows without a phase begins on a Monday that has one, so a workout on the weekend before it no longer makes one phase two.
---

# The first week of a new user

See the front matter and `docs/plans/first-week.md`.

## Breaks

Fifteen breaks on a copy; without a break the three test files are green (20 tests).

| Broken | Tests red |
|---|---|
| always this Monday | 2 |
| today does not count | 1 |
| no joined-later rows | 1 |
| the joining day too | 1 |
| the first session moves to the joining day | 1 |
| the facade drops it | 1 |
| no reason on the row | 1 |
| week 3 does not stand in | 1 |
| today is the next session | 1 |
| any day is the next session | 1 |
| resolver ignores the days a week | 1 |
| praise before the first workout | 5 |
| insight never counts workouts | 1 |
| the line on a training day too | 1 |
| the line not drawn | 1 |

After the first plan review, thirteen more (25 green tests without a break):

| Broken | Tests red |
|---|---|
| a weekend before the plan is a phase | 1 |
| two weeks before the plan are no phase | 1 |
| six days only | 1 |
| null to null is no refresh | 1 |
| the followed row is read once | 1 |
| Monday is today on Train | 1 |
| the plan always starts later | 1 |
| every gap is a rest day | 1 |
| repeat asks week 1 only | 1 |
| the sign-up names no joining day | 1 |
| Home does not get the next session | 1 |
| Train does not say when it starts | 1 |
| Train hides a session put on the day | 1 |

Fourteen more after the second plan review (three test files, 27 tests; all green without a break). Two stayed green at first. For the Monday without a row there is a test now. The other has no effect: the writer itself never writes over a completed day.

| Broken | Tests red |
|---|---|
| one row of the weekend makes every earlier day none | 1 |
| six days before the plan, not seven | 2 |
| the count begins at the weekend | 1 |
| the weekend is dropped from the first window | 1 |
| a Monday nobody has a row on | 1 |
| week 3 stands in for a moved session too | 1 |
| week 3 never stands in | 1 |
| the first try stays | 1 |
| the first try goes also where it was trained | 0 |
| a day before the sign-up is planned | 1 |
| Train says REST DAY before the plan | 1 |
| the rest sheet opens before the plan | 1 |
| the rest sheet never opens | 1 |
| the next session at most two days ahead | 1 |

Ten after the code review (one test file, 21 tests; all green without a break). The one that stayed green was a condition the writer already keeps; it is gone.

| Broken | Tests red |
|---|---|
| the second phone keeps its own session | 1 |
| a completed or template day given up | 1 |
| a swapped day given up | 1 |
| the cleanup reaches seven days | 1 |
| the cleanup names trained days itself | 0 |
| the cleanup takes a day of a template | 1 |
| "Joined later" days count as a phase | 1 |
| the next session one week ahead only | 1 |
| an empty week starts later | 1 |
| next Monday, asked on a Monday, is today | 1 |
