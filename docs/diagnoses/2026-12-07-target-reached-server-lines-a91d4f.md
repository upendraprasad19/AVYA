---
bug_id: a91d4f
date: 2026-12-07
batch: oi638-server-lines
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  OI-638 unit 2. Two server pushes told a user who HAD reached the target weight that they were close to it: the morning alert's free text
  "..., you're within 2kg of your goal weight! So close." and the streak reminder's "Almost at your goal weight! You're within 2kg of your target."
  Both fired on Math.abs(weight - target) < 2 with no goal, so a Cut 1 kg past its target (and a user exactly on it) got the line, while the app,
  since unit 1 (diagnose 7c2e9b), says "reached" for the same numbers.
concept: >
  A reader with its own copy of a weight / target rule (the family of 7c2e9b, b5d2e8, 8b48f1), on the server side: rule 25 (coach and app use one
  rule) asks for a _shared port pinned to the app's own function by one fixture both sides read.
sot_registry_entry: goal_target_weight_agreement
writers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "the daily snapshot: top-level current_weight_kg / target_weight_kg and profile.primary_goal, one map literal (unchanged)", line: 150 }
  - { file: supabase/functions/_shared/target_reached.ts, method: "targetReached: the server port of the app's rule (inputs unknown, exact goal keys, half away from zero like Dart)", line: 30 }
readers:
  - { file: supabase/functions/morning-alert/message.ts, method_or_widget: "generateFreeAlert: the near-goal branch also requires not targetReached; goal from snap.profile.primary_goal", line: 109 }
  - { file: supabase/functions/streak-guardian/message.ts, method_or_widget: "pickStreakMessage: the near-goal family also requires not targetReached; StreakInput.goal", line: 52 }
  - { file: supabase/functions/streak-guardian/index.ts, method_or_widget: "handler: reads snap.profile.primary_goal of the same snapshot row and passes it to selectStreakMessage", line: 423 }
hive_key_prefix: not_applicable
hive_key_formula: "none: no Hive key is read or written; the server reads user_daily_snapshots.snapshot_json."
sync_methods: []
restore_methods: []
cloud_table: user_daily_snapshots
cloud_columns: "snapshot_json (read only: current_weight_kg, target_weight_kg, profile.primary_goal; nothing added or changed)"
contract_test_path: test/contracts/server_target_reached_parity_test.dart
related_bugs: [7c2e9b, b5d2e8, 8b48f1]
recurrence: >
  Recurrence of the class of 7c2e9b (unit 1 of the same OI), b5d2e8 (OI-191) and 8b48f1 (OI-518): a reader holding its own copy of a goal / target
  rule. Known-good fix applied in its server form (rule 25): a _shared port the function's own code imports, a hand-written fixture, a Deno test of the
  port and a Dart test of the app's own function reading the same file, and pinned rows in docs/architecture/coach-one-rule.md.
ist_handling: not_applicable — no date key is read or written by the change; the morning alert reads yesterday's snapshot row as before.
cross_account_guard: >
  not_applicable: each function reads the snapshot row of the user it is building the text for, as before; the goal comes from the same row as the
  two weights.
provider_invalidations: "none: server only."
telemetry_op_types: "none added: no send, query or write is added; cron_call_log rows are unchanged."
forbidden_patterns_checked: >
  The port does not lowercase or trim the goal (the app matches exact keys; fixture cases Lose_Fat, LOSE_FAT and ' lose_fat' take the no-direction
  arm on both sides). No Math.round on a signed gap (Dart rounds half away from zero; pinned by the gaps list). No new push text (a skipped user falls
  through to the next existing line). No user_profile query added. Shared imports are ../_shared/. The dormant Telegram block of morning-alert is
  untouched.
proposed_fix: >
  supabase/functions/_shared/target_reached.ts (TARGET_REACHED_WINDOW_KG, roundHalfAwayFromZero, weightGapTenths, targetReached). The near-goal branch
  of generateFreeAlert and of pickStreakMessage adds "and not targetReached(goal, weight, targetWeight)"; the goal is the snapshot's
  profile.primary_goal (absent or not text: the no-direction arm, 0.5 kg on either side).
regression_test_planned: >
  supabase/functions/_shared/target_reached_test.ts and test/contracts/server_target_reached_parity_test.dart on
  supabase/functions/_shared/testdata/target_reached_fixture.json (64 cases, 10 gaps, hand-written); morning-alert/index_test.ts (Cut, Build, no goal /
  Maintain / legacy / non-text goal, the goal read from profile and not from the top level, the fall-through greeting), morning-alert/handler_test.ts
  (generate mode through the handler), streak-guardian/index_test.ts (the same families, the partial-day wrapper, and the goal through the handler from
  a seeded snapshot row). MUTATION PROOF (rule 21, self-attested; each mutant applied by exact-text replacement asserting one match, the Deno tests run
  with --no-check, the file restored): 16 mutants, 15 red. Window 0.5 to 0.2: 28 red. roundHalfAwayFromZero replaced by Math.round: 3. Cut and Build
  arms swapped: 21. target <= 0 to target < 0: 3. The port lowercasing and trimming the goal: 4. The morning alert's check removed: 6; the streak
  reminder's: 5. A hard-coded goal at the morning alert: 4; at the streak reminder: 4. The morning alert reading the goal from the top level: 5. The
  streak handler not passing the goal: 1; reading it from the top level: 1. The arguments swapped at the morning alert: 5; at the streak reminder: 4.
  The no-direction arm <= to <: 19. SURVIVOR, equivalent: the typeof-number guard of the port removed (0 red): Number.isFinite already returns false
  for every non-number, so the guard only narrows the type for the compiler; its behaviour is pinned by the "inputs JSON cannot hold" test either way.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code changed; the app's targetReached and weightGapTenths pass the shared fixture (test/contracts/server_target_reached_parity_test.dart)." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "none." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changed." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live read 2026-12-07 (read-only SELECT): 68 user_daily_snapshots rows in 14 days; the 29 with a target above 0 all carry a text profile.primary_goal (build_muscle, general_fitness, lose_fat, strength); 6 rows are within 2 kg of their target." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_deploy, status: deferred, evidence: "blocked_on_user: morning-alert and streak-guardian each need the founder's own go to deploy (the live-apply rule); until then the live functions send the old line. Recorded on the closed OI-638 entry and the weight photo board." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "no cron job changed; morning_alert_generate (5) and streak-guardian-daily (20) call the same functions with the same bodies (docs/operations/CRON_REGISTRY.md rows 015 and 061 updated)." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret read or added; no kill switch (5.1 of the plan)." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "OneSignal sends are unchanged in number and type; only one template branch is skipped for some users." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "trace: app snapshot builder writes current_weight_kg, target_weight_kg and profile.primary_goal in one map -> daily-snapshot merges {...existing, ...incoming} (no allowlist) -> each function reads the three fields of one row -> the port -> the text; handler-level tests seed exactly that row shape." }
impact_analysis: >
  After the two deploys: a user whose target counts as reached (within 0.5 kg short of it or anywhere past it in the goal's direction; no-direction
  goals within 0.5 kg on either side) no longer gets the near-goal line; the morning alert falls through to the on-target line or the default greeting,
  the streak reminder to the standard "Don't break your streak!" family. A user 0.6 to 1.99 kg short still gets "within 2kg", which is true and is not
  a "reached" claim (the 2 kg number is an invented milestone tracked by OI-607). Input difference, accepted: the server asks the rule about the
  snapshot's profile weight (as the 2 kg line always did), the app about the latest weigh-in; an in-app weigh-in writes both. The morning alert reads
  yesterday's row, so a goal changed today is seen tomorrow. Rounding: Dart and JS differ on a negative half; the port rounds like Dart and the gaps
  list pins it; a search of every two-decimal target from 30 to 200 kg found no weight pair whose gap lands exactly on 5.5 tenths, so the difference
  could never have changed a "reached" answer for such weights. Rollback: redeploy the previous live build of each function (its payload is rebuilt
  and saved before each deploy).
---

# The server's two near-goal pushes ask the app's "target reached" rule (OI-638 unit 2)

## Writer / reader map

Writer of the inputs: the app's daily snapshot (`ai_snapshot_builder.dart:150, 213-214`). The rule: `_shared/target_reached.ts:30`, a port of
`lib/features/onboarding/target_weight_check.dart` `targetReached`. Readers: `morning-alert/message.ts:109`, `streak-guardian/message.ts:52`, with
the goal handed over by `streak-guardian/index.ts:423`.

## Why a port and a fixture

Rule 25: a server text that depends on a rule the app shows reuses the app's rule through a `_shared` port its own code imports, held to the app by a
fixture both a Deno test and a Dart test read. Rows in `docs/architecture/coach-one-rule.md` are `pinned` for both functions.

## What the reviews found

Two plan rounds, both converged. Round 1: the tier and the missing flag had to be stated; no fixture case can tell the two roundings apart, so the
gaps list is the protection; both functions have handler-level harnesses, so no source pin. Round 2: the server's input is the profile weight, not
the latest weigh-in; the morning alert's deploy proof must use generate mode; goal keys are matched exactly on both sides.

## Deploys

Both deploys wait for the founder's go. Proof planned: morning-alert `{"mode":"generate","dry_run":true}` (the mode that builds the text; a dry run
stores nothing); streak-guardian one dry run (it builds the message before it skips the send).
