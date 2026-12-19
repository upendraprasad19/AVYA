---
bug_id: c1e598
date: 2026-12-16
batch: coach-one-rule-b1
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The 8 pm streak-guardian push warned users with 2 or more finished streak WEEKS while the app's "streak at risk" coach card
  needed 3 or more, so a user at exactly 2 weeks got a push the app did not back. Both rules also left out every user before
  2-3 finished weeks (a 7-day streak usually has 0 or 1), when the habit is most fragile.
concept: >
  Rule 25 (coach and app use one rule), OI-598. Founder decision 2026-12-16 (chat): the rule changes on BOTH sides to a live
  streak of 7+ days, because a nudge from day 7 is accountability.
sot_registry_entry: streak_risk_rule
writers:
  - { file: supabase/functions/streak-guardian/index.ts, method: "streak-users read gates on current_streak_days >= STREAK_RISK_MIN_DAYS and filters by streakRiskEligible (was weeks >= 2 and days >= 1)", line: 182 }
  - { file: supabase/functions/_shared/streak_risk.ts, method: "STREAK_RISK_MIN_DAYS / streakRiskEligible, the port", line: 8 }
  - { file: supabase/functions/streak-guardian/message.ts, method: "standardVariants prints the days number (two lines printed weeks, which can be 0 for a 7-day streak)", line: 18 }
readers:
  - { file: lib/features/ai_coach/services/streak_risk_rule.dart, method_or_widget: "kStreakRiskMinDays / streakRiskEligible, the app's one rule", line: 13 }
  - { file: lib/features/ai_coach/services/pattern_detector.dart, method_or_widget: "_streakRisk -> streakRiskInsightFor: cheap gates first, then the live walk WorkoutRepository.currentStreak(); text names days", line: 125 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "currentStreak(), the read-only walk Home shows", line: 309 }
hive_key_prefix: schedule_
hive_key_formula: "'schedule_' + istDateStr(date), read by the existing streak walk; nothing new is written."
sync_methods: [none]
restore_methods: [none]
cloud_table: user_progress
cloud_columns: [current_streak_days, last_workout_date]
contract_test_path: test/contracts/streak_risk_parity_test.dart
related_bugs: [e3b9d7, 85e99f, c1e597]
recurrence: >
  Rule-25 class (OI-538 4f inventory), and the e3b9d7 line on this same push (one row gates the send AND supplies the copy);
  that guarantee is kept: the days number that gates is the number quoted.
ist_handling: >
  Unchanged: the push's freshness guard (_shared/streak_fresh.ts streakIsCurrent) and today's IST date; the card's 19:00 gate is
  the device clock, as before.
cross_account_guard: not_applicable (the card reads the signed-in user's boxes through the existing repository; the cron is per row).
provider_invalidations: none (the detector is evaluated on demand; no provider added).
telemetry_op_types: "unchanged; the empty-run response says 'No users with a 7+ day streak'."
forbidden_patterns_checked: >
  No current_streak_weeks read in streak-guardian/index.ts (pinned) or in the card (pinned); the removed weeks gate test was
  replaced, never loosened; the Deno fake's gte/lte compare numbers as numbers (as text "12" >= "7" is false and silently
  dropped candidates once the gate became 7).
proposed_fix: >
  One rule, a live streak of 7+ days: app lib/features/ai_coach/services/streak_risk_rule.dart, port
  _shared/streak_risk.ts, fixture streak_risk_fixture.json. Server selects current_streak_days >= 7 and drops the weeks gate and
  column; the card reads currentStreak() after its cheap gates and says "Your N-day streak is at risk!". The two reminder lines
  that printed weeks print days. Freeze wording and the 7/14/30/50/100 milestone texts stay for OI-607 (founder 2026-12-16).
  The pattern_detector's own gates (19:00, planned unfinished workout day) and the server's (strip-planned today, freshness) are
  unchanged and differ in form only.
regression_test_planned: >
  test/contracts/streak_risk_parity_test.dart (fixture, the card: 7 days with 0 weeks warned, 6 not, walk not read before the
  gates, source pin), supabase/functions/_shared/streak_risk_test.ts, streak-guardian/index_test.ts new case (7 days 0 weeks
  sent, 6 days 5 weeks not), test/contracts/streak_guardian_eligibility_test.dart repointed (select list, the days gate on the
  constant, the weeks gate gone). Pins hit by the grep and repointed: streak_guardian_eligibility_test.dart select regex and
  ".gte(current_streak_weeks, 2)"; the ~25 streakWeeks fixture fields in streak-guardian/index_test.ts. MUTATION PROOF
  (self-attested, applied once, match count 1, restored): STREAK_RISK_MIN_DAYS 7 -> 6: 3 Deno tests red (including the
  handler case that would send the 6-day user); Dart >= -> >: 2 Dart tests red.
  B-pass (2026-12-16): the server's two guards (the .gte read and the streakRiskEligible filter after it) each hid the
  other's mutant; a new handler case whose fake ignores the .gte proves the filter alone. Mutant: the filter removed (match
  count 0 after): that case red (1 of 77), restored.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the card's rule and text; pure streakRiskInsightFor tested; flutter analyze clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the card reads the existing read-only walk currentStreak() (no consume, no write), as Home does." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "streak-guardian v42 deployed 2026-12-16 on the founder's go from main 63fc8a2c; decoded live files equal 8d01ce445 (21/21); unauthenticated POST answers the module's own 401; rollback source = v41 = fa430aa4e (20/20)." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the OneSignal call is unchanged; only its text or audience is decided here." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "the 8 pm job is unchanged; more users pass the read (every 7+ day streak), paged by fetchAllPages; testing accounts only before the store launch." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture drives the app's rule and the port; the handler test sends to a 7-day, 0-week user and not to a 6-day one." }
impact_analysis: >
  New users get the reminder from the evening of day 8 (a 7-day streak); a day-7 streak at 8 pm reads the existing
  "1 week strong!" text. Users at 2 finished weeks with under 7 live days stop getting it. The card appears for the same users.
---

# One streak-warning rule: a 7-day streak, push and card

See the front matter.
