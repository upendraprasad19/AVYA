---
bug_id: 5d1e7c
date: 2026-12-25
batch: nutrition-day-clock
status: fixed
blast_radius: feature
symptom: >
  CI on PR 648 (run 51644828464, 2026-12-24 18:39 UTC = 2026-12-25 00:09 IST) went red in Unit Tests shard 1/4 on
  test/features/nutrition/meals_by_day_on_screen_test.dart ("Found 0 widgets with text Poha today"), a file the PR does
  not touch. The same test had passed on main at 23:52 IST. Reproduced on origin/main b66fe9c55 at 00:19 IST: it fails
  on every run from 2026-12-25 on, on every branch.
concept: >
  "Today" on the Nutrition tab was read through two clocks. The days before today ask the app's clock seam
  (istTodayStr); the ring, the week chart, the water and the urine status asked DateTime.now(). A test that pins the
  seam to the day it is written cannot see the difference until the next IST midnight.
sot_registry_entry: none (no writer/reader contract changed; the clock seam is lib/core/utils/ist_date.dart nowWall).
writers:
  - { file: test/features/nutrition/meals_by_day_on_screen_test.dart, method: "setTestClockTo(2026-12-24 06:00 UTC), the day the test was written; its two meals are dated 2026-12-24 and 2026-12-23 (line 41 before the fix; the clock and the dates are 2031 now)", line: 41 }
readers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "SelectedDateNotifier.build returned DateTime.now(); dailyNutritionProvider filters the meals by that day", line: 228 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "the same real-clock day in nextDay, the water and urine reads and writes, hydration save, the week chart, and the two meal logs of this file", line: 236 }
  - { file: lib/features/nutrition/widgets/log_food_modes/search_mode_body.dart, method: "the four meal writers of the tab's sheets dated the meal by the device clock: a recent item logged again (here), widgets/barcode_scan_sheet.dart, widgets/scan_meal_section.dart, widgets/saved_meals_section.dart", line: 415 }
  - { file: lib/features/nutrition/providers/meals_by_day_provider.dart, method: "mealDaysProvider / pastDayProvider read istTodayStr() (the seam)", line: 29 }
hive_key_prefix: "nlog_, water_ml_, urine_color_ (read side and date argument only)."
hive_key_formula: unchanged.
sync_methods: none.
restore_methods: none.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/contracts/nutrition_tab_one_clock_test.dart
related_bugs: [d4c7a1, b7c2d9, b76754, e84d1a]
recurrence: >
  Yes, the clock-dependence class (memory feedback-clock-dependent-tests-class). d4c7a1 is the same failure in
  NutritionRepository (five windows on the real clock under a pinned test clock, red at an IST midnight). Known-good
  fix, applied here too: the reader reads the seam (nowWall), identical in a release build. New in this instance: the
  screen test's clock now stands years ahead (2031), so the next real-clock reader on this screen reddens it on the day
  it is written and not on the day after.
ist_handling: >
  nowWall() is DateTime.now() in a release build (the override can never be set), so every day key is the same as
  before. The tests' clock is 2031-03-05 20:00 UTC = 2031-03-06 01:30 IST, where the UTC day and the IST day differ.
cross_account_guard: n/a (no new read or write; the day argument of existing calls only).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  Fifteen DateTime.now() stay in nine files of the tab on purpose and are pinned by file and count: none names a day a
  reader looks up (a meal slot by the hour, how long ago a call failed, an age, the seed and the file name of a diet
  plan). No assertion of the screen test was loosened: only its clock and the dates of its two meals moved.
proposed_fix: >
  Eleven day-deciding DateTime.now() in nutrition_provider.dart become nowWall() (lines 228, 236, 417, 429, 442, 490,
  507, 533, 1043, 1343, 1794); the file already did this at two other places. The four meal writers in the tab's sheets
  the 14-day limit of the Recent list and the date line of the header follow (review 1, F1 and F2: with only the provider changed, a meal logged by search,
  barcode, photo or Saved Meals under a moved clock went to a day the ring did not show). The screen test's clock moves
  to 2031. The line numbers here are those after the fix.
regression_test_planned: >
  test/contracts/nutrition_tab_one_clock_test.dart: under the 2031 clock the shown day, the ring, the week chart, water
  and urine all answer for 2031-03-06, and a source pin lists every device-clock read that stays in the tab's folder,
  by file and count (review 2, F1 and F2: a pin on the spelling `date: DateTime.now(` missed the header's date line and
  any other spelling).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "eleven reads on nowWall; the four sheets, the Recent list and the header too; two local runs pass: 99 test files around the provider (1,329 tests) and, after review 1, 37 around the sheets (310 tests); whole-project analyze shows no warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the new test writes water and urine through the providers into the real health box and reads both back under the same day key." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no server code." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "no request shape changed." }
impact_analysis: >
  Users see no change: a release build reads the same clock. Without the fix every pull request and every push to main
  is red from 2026-12-25 00:00 IST.
---

# The Nutrition tab read "today" through two clocks

## What was wrong
The screen test pins the app's clock to 2026-12-24 and stores a meal on that day. `selectedDateProvider` did not ask
the app's clock, it asked the device, so the ring and TODAY'S MEALS looked for meals of the REAL day. On 24 December
both were the same day. From 25 December the meal of the 24th is no longer "today".

## The fix
- `nutrition_provider.dart`: every read that decides a day goes through `nowWall()`.
- The tab's four sheets that log a meal, and the date in its header, ask `nowWall()` too.
- `meals_by_day_on_screen_test.dart`: the clock stands in 2031, at 01:30 IST. All its assertions are unchanged.

## Proof that the tests notice
- The reported test failed on the old provider on 2026-12-25 (CI and locally) and passes on the new one.
- Seventeen breaks, one per changed line, each put back to `DateTime.now()` alone in a copy: all red. Seven are caught
  by the behavioural tests (the shown day twice, the ring and the week chart, water and urine), ten by the source pin
  only (water decrement, hydration save, the two meal logs of the provider file, the four sheets, the Recent list, the
  header).

## What stays on the device clock
The meal slot (breakfast, lunch, ...) is picked by the real hour in both places that pick it. The header shows the
phone's own date, the ring the day in India; they are the same day for a phone in India. The writers of weight,
sleep and body measurements (Home, Profile, the coach) also date by the device clock, as before this change; the
Nutrition tab shows none of them by day. In a user's build there is only one clock.
