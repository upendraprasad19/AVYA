---
bug_id: 7c5e19
date: 2026-12-26
batch: small-visible-faults
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Five small faults a new user sees: "1 sets" and "NEXT IN 1 DAYS" (OI-381), "0kg" on a planned lift with the one-LOG card off (OI-352), a Clean Eater badge nobody can earn (OI-427), Google signs in with the last account without asking (OI-421), and a Hindi name refused with "Letters only" (OI-758).
concept: Texts and small rules the user reads on the main screens.
sot_registry_entry: meals_by_day
writers:
  - { file: lib/core/utils/count_label.dart, method: "countLabel", line: 3 }
  - { file: supabase/functions/_shared/pr_value.ts, method: "formatPrValue", line: 244 }
  - { file: supabase/functions/_shared/ceremony_text.ts, method: "formatPromotionCeremony", line: 45 }
  - { file: lib/core/services/badge_service.dart, method: "BadgeService.checkAll", line: 133 }
  - { file: lib/core/utils/name_format.dart, method: "signUpNameProblem", line: 39 }
  - { file: lib/features/auth/providers/auth_provider.dart, method: "launchGoogleOAuth", line: 597 }
readers:
  - { file: lib/features/train/screens/active_workout/exercise_card.dart, method_or_widget: "_metaText", line: 1002 }
  - { file: lib/shared/models/achievement_badge.dart, method_or_widget: "AchievementBadge.all (the tile)", line: 45 }
  - { file: lib/features/onboarding/screens/identity_screen.dart, method_or_widget: "_onContinue", line: 431 }
hive_key_prefix: "configBox unlockedBadges, nutritionBox nlog_ (read)"
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/contracts/count_label_one_or_many_behavioral_test.dart
related_bugs: [d3a7c9, 5ad756]
recurrence: >
  The name: the class of 5ad756 (a Hindi text judged by a Latin rule); its known-good fix is used, the length as a person counts it (`characters`). The Google launch: next to d3a7c9, whose completion watch is untouched. The others: none in the index.
ist_handling: "the badge reads the meal calendar's day set (IST day keys); seven keys in a row are stepped as UTC dates."
cross_account_guard: "unchanged: the open boxes."
provider_invalidations: "unchanged."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No regex lookbehind in lib/. No new count helper: the two Train helpers with a hard space stay for the logged rows, and the small ones that already said "1 day" and "1 week" right stay where they are.
proposed_fix: >
  One count function and a scan; no weight on the meta line; a rule for the badge over the days that have a dot in the meal calendar; prompt=select_account; letters of every script at the sign-up.
regression_test_planned: >
  test/contracts/count_label_one_or_many_behavioral_test.dart, test/contracts/badge_every_tile_can_be_earned_behavioral_test.dart, test/core/sign_up_name_rule_test.dart, test/contracts/google_oauth_redirect_flow_test.dart, test/features/train/log_exercise/log_exercise_card_test.dart, test/contracts/hold_week_labels_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "39 Dart files of lib/, most of them one label." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the badge is earned over real nutrition rows in a real box, and once only." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "users.full_name is text; the push passes pgSafeRow as before." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "texts of _shared (pr_value.ts, ceremony_text.ts, five tools, count_label.ts); live only after a deploy of ai-proxy, pr-detection, i-see-you-callout and evaluate-rank-promotions, on the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "Google's prompt parameter, passed through by the sign-in library as a query parameter; the chooser itself is looked at on the web app after the merge." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "no new field; a record's text is the same on both sides, by the shared fixture." }
impact_analysis: >
  Labels read right for one of something. Somebody who logged food on seven days in a row, now or earlier, gets the Clean Eater badge at the next check. Google always shows its account list. Names in Indian scripts are taken.
---

# Five small faults a new user sees

See the front matter and `docs/plans/small-visible-faults.md`.

## Breaks

Run on a copy of this tree; the unbroken copy has 100 green tests.

| Broken | Tests red |
|---|---|
| "one" is written like many | 2 |
| a stored text "1" is not one | 1 |
| a label typed by hand on the day card | 1 |
| six days are enough for the badge | 2 |
| a gap in the week is allowed | 3 |
| the badge has no rule | 2 |
| Latin letters only | 2 |
| signs without a letter pass | 1 |
| the length in code units | 1 |
| Google is not asked to show its accounts | 1 |
| the weight is back on the line | 2 |
| week 4 counts down to 0 | 2 |

After the first plan review, eight more breaks against the four changed test files (23 green tests without a break):

| Broken | Tests red |
|---|---|
| the rank chip counts by hand | 1 |
| Coach's Pet for any chat row | 1 |
| the badge check may throw | 1 |
| a joiner in a name is refused | 1 |
| a sign may come before the first letter | 1 |
| a typographic apostrophe is kept | 2 |
| direction marks are kept | 1 |
| the Google account prompt is commented out | 1 |

After the second plan review, nineteen more breaks against four test files of the app (54 green tests without a break) and two of the server (16):

| Broken | Tests red |
|---|---|
| a scan and an app event count as chat | 1 |
| 8 weeks at 9 | 1 |
| 4 weeks at 3 | 1 |
| only the last seven days | 1 |
| the minimum in code units | 1 |
| some direction marks stay | 1 |
| signs without end | 1 |
| no dot inside a name | 1 |
| the typed confirmation is not made plain | 1 |
| the stored name is not made plain | 1 |
| delete in any case | 3 |
| the screen has a Latin rule of its own | 1 |
| server: many for one | 4 |
| server: the Lt promotion by hand | 1 |
| server: a log card by hand | 1 |
| server: the injury card by hand | 1 |
| server: the plan card by hand | 1 |
| server: the goal card by hand | 1 |
| server: the split card by hand | 1 |
