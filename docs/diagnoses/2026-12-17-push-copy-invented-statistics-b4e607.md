---
bug_id: b4e607
date: 2026-12-17
batch: coach-one-rule-b4
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Four push texts stated statistics about other people that nothing measures: the streak reminder said 'Most people quit by now' on day 14 and 'You're in the top 5% of users' on day 30; the morning brief said 'You're in the top 5% of AVYA users' on day 30 and 'You've done what 99% of people only dream about' on day 100.
concept: Rule 25 (coach and app use one rule), OI-607. What a push may state: the user's own stored fact.
sot_registry_entry: server_push_day_rules
writers:
  - { file: supabase/functions/streak-guardian/message.ts, method: "pickStreakMessage: day 14 and day 30 state the streak only", line: 36 }
  - { file: supabase/functions/morning-alert/message.ts, method: "generateFreeAlert: day 30 and day 100 state the streak only", line: 83 }
readers:
  - { file: supabase/functions/streak-guardian/index.ts, method_or_widget: "the 8 pm push body (selectStreakMessage)", line: 434 }
  - { file: supabase/functions/morning-alert/index.ts, method_or_widget: "the stored morning alert (generateFreeAlert)", line: 257 }
hive_key_prefix: none
hive_key_formula: "not applicable"
sync_methods: [none]
restore_methods: [none]
cloud_table: user_progress
cloud_columns: [current_streak_days, total_workouts_done]
contract_test_path: supabase/functions/_shared/push_copy_claims_test.ts
related_bugs: [c1e598, a91d4f]
recurrence: >
  Rule-25 class (the OI-538 4f inventory; memory feedback_coach_and_app_must_use_one_rule): a server text or number that differs from what the app shows. docs/diagnoses/INDEX.md searched 2026-12-17 for the symptom and the files. Known-good fix: one port or one stated fact, held to the app by a fixture or a test both sides read. Founder choice asked in chat 2026-12-17 and built as recommended (changeable): the invented statistics go, the milestone moments and the 2 kg nudge stay.
ist_handling: not_applicable (no date logic changes; the moments read the stored streak days).
cross_account_guard: not_applicable (pure rule or prompt text; every read stays filtered by the caller's user id).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The seven patterns were run over every literal of both files before the change: the only hits were the four sentences (review round 3). 'That's elite.', 'You're built different.' and 'Half a century' are praise with no number and no named group: not matched, kept. The literal regex does not see text nested inside a template's ${...}; the output sweep covers it (a mutant placed there went red through the sweep alone). The resulting strings were read in both branches of each ternary. Server text only: old app builds are unaffected. The milestone numbers and the 2 kg threshold are numbers only the server states: own: rows in the one-rule registry; the 2 kg line is still skipped for a reached target (targetReached, pinned).
proposed_fix: >
  The four sentences are removed; nothing replaces them. A test keeps any claim about other people out of the two message files (literals) and out of every message the four exported functions produce.
regression_test_planned: >
  supabase/functions/_shared/push_copy_claims_test.ts (the patterns catch the four removed sentences; no literal of the two files matches; the streak push over streak 1..120 with weights and goals; the morning push over snapshots, today kinds, on-target and streak 0..120, and every goal branch of the PRO-light alert; the four moments' new texts asserted) and the rewritten pin in supabase/functions/streak-guardian/index_test.ts. MUTATION PROOF (self-attested, each applied once, match count 1, restored; mut_b4.py): each of the four sentences restored in turn: 2 tests red each (the literal scan and the sweep); a claim built inside a nested template part the literal scan cannot see: red (the sweep). B-PASS FOLD (docs/reviews/280af781a-review.md finding 3): seven reworded claims passed the pattern list, which cannot be complete, so every line of text of the two files is now pinned by a golden (supabase/functions/_shared/testdata/push_copy_literals.json, test (c); re-recorded only by capture_push_copy_literals.ts after reading the change). Mutants: a reworded claim no pattern knows: red; the same nested in a template part: red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code change." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no Hive read or write changes." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "streak-guardian, morning-alert: deployed 2026-12-17 21:40 IST from merge 62af7ebc1 as streak-guardian v43 and morning-alert v52; live bytes read back equal to that commit (21 of 21, 22 of 22), anon-bearer POST answered each module's own 401. Rollback source: the bytes of main at 525632b33 (live before; archives v42_63fc8a2.json and v45_aa962ac.json)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "streak-guardian-daily (20:00 IST) and morning-alert keep their handlers; only message text changed; both suites green (148 tests with the new file); the next runs are read after the deploy." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the push text states only values the snapshot or user_progress carries; the registry rows say which numbers are the server's own." }
impact_analysis: >
  Users no longer read a made-up ranking against other users. The four moments still fire, shorter.
---

# Push copy: only what is true of the user

See the front matter.
