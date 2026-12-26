---
bug_id: c1e597
date: 2026-12-16
batch: coach-one-rule-b1
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The expiry-reminder push counted the days left on PRO by rounding UP while the app's Home banner rounds DOWN: with 2.5 days
  left the push said "expires in 3 days" and the banner "PRO expires in 2 days"; under one day the push's own words
  ("today", "tomorrow") made calendar claims its number could not support.
concept: >
  Rule 25 (coach and app use one rule), OI-597 from the OI-538 4f inventory: a server function stated a number the app shows,
  through its own second copy of the rule.
sot_registry_entry: days_until_expiry_rule
writers:
  - { file: supabase/functions/expiry-reminder/index.ts, method: "daysLeft via the port daysUntilExpiryAt (was Math.ceil) and the body slot via expiryDaysText (was today/tomorrow/in N days)", line: 128 }
  - { file: supabase/functions/_shared/days_until_expiry.ts, method: "daysUntilExpiryAt / expiryDaysText, the port", line: 10 }
readers:
  - { file: lib/core/utils/days_until_expiry.dart, method_or_widget: "daysUntilExpiryAt / expiryDaysText, the app's one rule", line: 9 }
  - { file: lib/core/services/subscription_service.dart, method_or_widget: "daysUntilExpiry() delegates to daysUntilExpiryAt", line: 1180 }
  - { file: lib/shared/widgets/subscription_expiry_banner.dart, method_or_widget: "the banner title through expiryDaysText (byte-identical)", line: 35 }
hive_key_prefix: none
hive_key_formula: "none (no Hive key is read or written)"
sync_methods: [none]
restore_methods: [none]
cloud_table: subscriptions
cloud_columns: [end_date]
contract_test_path: test/contracts/days_until_expiry_parity_test.dart
related_bugs: [c1e598, c1e594, c1e616]
recurrence: >
  Recurrence of the rule-25 class (a server-side second copy of an app rule, OI-538 4f inventory; prior fixes in that line:
  target_reached a91d4f, weight change, adherence 4e2b7d). Known-good fix applied: a _shared/ port pinned by one fixture both
  sides' tests read.
ist_handling: >
  Not date-key based: the count is a whole-day difference of two instants, identical in every zone. The fixture holds a pair
  across IST midnight and UTC-zoned strings.
cross_account_guard: not_applicable (a cron over subscription rows; no per-device owner).
provider_invalidations: none (pure function; the banner's provider is unchanged).
telemetry_op_types: "unchanged (cron_call_log rows of expiry-reminder)."
forbidden_patterns_checked: >
  No Math.ceil left in expiry-reminder/index.ts and no "today" / "tomorrow" literal (pinned by the Dart test); the port uses
  Math.max(0, Math.trunc(...)) so a sub-day past end is +0, never -0 (the Deno test checks Object.is).
proposed_fix: >
  One rule: whole days truncated, never negative (Dart Duration.inDays), and the banner's words. App: pure
  daysUntilExpiryAt / expiryDaysText in lib/core/utils/days_until_expiry.dart; server port _shared/days_until_expiry.ts;
  the push replaces only the ${daysText} slot of "Your PRO plan expires ${daysText}. Renew to keep your data and features."
  Founder 2026-12-16 chose the banner's words.
regression_test_planned: >
  test/contracts/days_until_expiry_parity_test.dart (13 fixture cases + the push source pin),
  supabase/functions/_shared/days_until_expiry_test.ts (fixture, -0 check). MUTATION PROOF (self-attested, applied once,
  match count 1, restored from a saved copy): port Math.trunc -> Math.ceil: the Deno file red; Dart helper rounded up
  (inMicroseconds / microsecondsPerDay).ceil(): 7 of 16 Dart tests red.
  B-pass (2026-12-16): the push source pin now strips comments and anchors the two declarations and the message slot.
  Mutants: the port call kept only in a comment with a hand floor below it, and daysText built by hand with the call in a
  trailing comment: each red on 'daysLeft comes from the port' (1 of 18), restored.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "pure helper extracted, banner byte-identical (subscription_expiry_banner_behavioral_test.dart and subscription_service_test.dart green)." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no Hive read or write." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "expiry-reminder v35 deployed 2026-12-16 on the founder's go from main 63fc8a2c; decoded live files equal 8d01ce445 (11/11); unauthenticated POST answers the module's own 401; rollback source = v34 = 759c4d6ff (10/10)." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the OneSignal call is unchanged; only its text or audience is decided here." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "the job and its 3-day window are unchanged; only daysLeft and its words change." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture drives both the app's rule and the port; the push source is pinned to import both port symbols." }
impact_analysis: >
  Inside the 3-day window the push now says "in 0 days", "in 1 day" or "in 2 days" (a plan ending in 2.5 days read "in 3 days"
  before), exactly the banner's number. No other text changes.
---

# The expiry push counts days like the app

See the front matter. The banner and the push now share one rule and one set of words; the fixture is `supabase/functions/_shared/testdata/days_until_expiry_fixture.json`.
