---
bug_id: e7c722
date: 2026-12-25
batch: oi722-gradle-cache
tier: m_fix
status: fixed
blast_radius: platform
symptom: >
  `Build Check (APK)`, a job every merge waits for, goes red now and then with "Received status code 429" from Maven Central though nothing in the app changed; a rerun passes. 4 of 66 builds between 2026-12-24 16:02 and 2026-12-25 08:05 UTC, all four on io/ktor/ktor-bom/3.2.2.
concept: The stored Gradle downloads of the CI job build-check (OI-722).
sot_registry_entry: not_applicable (CI configuration)
writers:
  - { file: .github/workflows/test.yml, method: "actions/setup-java with cache 'gradle': saved a copy only when no copy had the hash of the repository's own Gradle files", line: 752 }
readers:
  - { file: .github/workflows/test.yml, method_or_widget: "the same step restored that copy on every run: made 2026-11-21 04:50 UTC, before patrol 4.11.0 reached main at 05:08 UTC", line: 744 }
hive_key_prefix: not_applicable
hive_key_formula: "not_applicable (no app state)"
sync_methods: [none]
restore_methods: [none]
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/ci_gradle_cache_test.dart
related_bugs: []
recurrence: >
  First instance. The class is a stored copy whose key does not see everything the copy depends on, so it is never made again.
ist_handling: not_applicable (no date).
cross_account_guard: not_applicable (no user data).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  A key that starts from nothing was ruled out: setup-java sets no restore keys, so adding pubspec.lock to its key would fetch 3 GB from the server that refuses runs over a handful of files. No secret and no expression in a shell script is added; the job keeps its name, its time limit and has no `needs:`.
proposed_fix: >
  Two steps of actions/cache/restore before the build and two of actions/cache/save after it, in place of setup-java's own cache: the key holds pubspec.lock, a new key starts from the newest copy, main alone saves.
regression_test_planned: >
  test/contracts/ci_gradle_cache_test.dart (the shape), test/contracts/ci_workflow_concurrency_test.dart (the job keeps its downloads), and a trial on GitHub before the merge, run and green (plan docs/plans/oi722-gradle-cache.md).
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "no app code." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no app state." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no table." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no function." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no job." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no bucket." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret is added or read." }
  - { tier: 11, name: external_services, status: fixed_in_this_batch, evidence: "GitHub Actions: 95 stored copies, 9.5 GB when first read, 50 and 5.9 GB later that day; the Gradle one is 3,014 MB, saved 2026-11-21T04:50:15Z, read on every build since. Maven Central: 429 on the same file in all four red builds (job logs 159987860853, 159923355937, 159742563234, 159717747666). Trial on this pull request (run 51757860809): from that copy a build fetches 130 files that are not in it, ktor-bom 3.2.2 among them; from the copy saved with this change it fetches none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "no request of the app." }
impact_analysis: >
  A red build costs about 8 minutes, a rerun and somebody's attention, and holds up a merge. Users see nothing.
---

# The app build fetched one plugin's files on every run

See the front matter; the trial on GitHub stands in the plan.
