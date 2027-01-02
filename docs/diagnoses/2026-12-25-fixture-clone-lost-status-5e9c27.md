---
bug_id: 5e9c27
date: 2026-12-25
batch: fixture-rebuild (test fixtures that clone while they are built)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: [f2a8d6, b7e2d9]
recurrence: "Yes: f2a8d6 (OI-528), the same lost exit status in a fixture build. Its cure, rebuildOnLostStatus, was given to SyncCli.create alone; six more fixtures run a git clone while they are built."
symptom: |
  (Second sighting, on this change's own pull request 658, shard 1 of 4: `git remote add` in LandFixture's build ended with 16, a status git does not have, without a word on either stream. The helper took 16 for git's answer, because it is not above 255.) First sighting: pull request 654, GitHub run 51673768916, shard 4 of 4: mint_migration_e2e_test failed in the setup of a fixture. `git clone` of the seed ended with the impossible exit status 354201064 (its output was normal); the spawn helper ran it again, and the second one stopped with "fatal: destination path '.' already exists and is not an empty directory" (128). Nothing in the pull request touches that test.
concept: test_spawn_helper_retries
sot_registry_entry: not_applicable
writers:
  - { file: test/helpers/spawn.dart, method_or_widget: "retryingSpawn: a lost status runs the child again without knowing whether the first attempt took effect", line: 353 }
readers:
  - { file: test/scripts/mint_migration_e2e_test.dart, method_or_widget: "_Fixture.create, and the builds of mint_oi_e2e, oi_numbering_gate_e2e, check_migration_number_reserved_e2e, safe_push and safe_merge: a git clone each, required to exit 0", line: 70 }
hive_key_prefix: not_applicable
hive_key_formula: "not applicable: test infrastructure"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/spawn_retry_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: no account data."
forbidden_patterns_checked:
  - { pattern: "a claim about WHY the exit status is lost (OI-468: not established)", absent: true, scope: "this diagnosis" }
proposed_fix: |
  The six builds go through rebuildOnLostStatus, as SyncCli.create does: when a status was lost during the build, the whole build is repeated once in a fresh folder, and that second outcome counts. safe_push's build gets its folder from the caller, so it empties the two folders it makes before it starts. And the helper knows one more lost status: a `git` that ends with 3 to 255 without a word on either stream (isSilentGitStatus); git gives a reason with every such status and is silent only with 0, 1 and 2.
regression_test_planned: |
  test/contracts/spawn_retry_test.dart holds the silent git status (both streams, the program, both ends of the range, the budget), the rebuild itself (OI-528) and now the wiring of the six fixtures by their call (presence only: the behaviour needs a lost status, which no command can produce on demand).
mutation_proof: |
  Run on 2026-12-25 with the spawn helper changed on purpose so that the first `git clone` of each test file really runs and then reports status 354201064. Old fixtures: 6 of 6 files fail in their setup, with the message of the CI run. New fixtures: 116 tests green, one [fixture-rebuild] line per file. The helper was put back afterwards. The silent git status: seven breaks in a copy (the program, the lower end twice, each stream, and what each of the two loops hands over), all seven red in spawn_retry_test.dart.
impact_analysis: |
  Tests only. A clone that a test runs after its fixture is built (a second pusher) is not covered; there a lost status still fails that one test.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "Six test fixtures; no file under lib/ or scripts/." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Not involved." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# A test's own setup failed on GitHub because a `git clone` ran twice

Now and then the test runner gets an impossible exit status from a child that ended well. The helper then runs the child once more. A `git clone` that already filled its folder cannot run again, so the test failed in its setup, on a pull request that had nothing to do with it. The build of such a fixture is now repeated as a whole, in an empty folder.

## 2027-01-02: two more fixtures

`SyncScenario.build` and `ScopeRepo.create` (`test/helpers/merge_scope_repo.dart`) had been left out: on pull request 783 (run 53290013641, shard 2 of 4) `git checkout -b feature` ran, its status was lost, and the second try stopped with "a branch named 'feature' already exists". Both builds now go through `rebuildOnLostStatus` too, pinned in `spawn_retry_test.dart`.

Proof, with the spawn helper changed on purpose so that the first `git checkout -b` of each file runs and then reports status 354201064: the old fixtures fail in 2 tests with that message, the new ones give 52 green and one `[fixture-rebuild]` line per file. The helper was put back afterwards.
