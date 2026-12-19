---
bug_id: b5f610
date: 2026-12-18
batch: coach-one-rule-b5f
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  OI-610 and OI-611 (4f inventory, never seen by a user). The server's plateau scan answered "not compound" for any lift whose name an approved community exercise also carried, because the app's exercise box once held such rows beside the bundled ones and its exact-name lookup could read the community row first. OI-568 removed those rows from the device, so the app now always reads the bundled row, and the server rule had become the server being quieter than the app (no plateau push, no plateau tone in the weekly report) for a lift the app calls compound. No answer was wrong on the day of the change: the cloud holds 0 approved community exercises (read-only SELECT 2026-12-18; 872 active library rows).
concept: CLAUDE.md rule 25, the coach and the app use one rule. Founder choice of 2026-12-17 (built as recommended, changeable): the library exercise wins on the device and the coach follows. The device already did (OI-568); the server's compound test now reads the cloud library alone.
sot_registry_entry: server_plateau_scan
writers:
  - { file: lib/core/services/seed_service.dart, method: "_removePulledCommunityCopies (deletes every account-owned exercise-box row, once per device, from every seedIfNeeded caller)", line: 475 }
  - { file: lib/core/services/sync/sync_community.dart, method: "syncCommunityItems returns at SyncFlags.communityPullRemovedEnabled (the pull that wrote community rows into the box is off by default)", line: 942 }
readers:
  - { file: lib/shared/repositories/exercise_repository.dart, method_or_widget: "getByExactName (the first box row of the name, else of the alias) and isCompoundByExactName", line: 62 }
  - { file: supabase/functions/_shared/plateau_scan.ts, method_or_widget: "isCompoundByExactName: the library row's exercise_types, nothing else", line: 364 }
  - { file: supabase/functions/_shared/plateau_scan.ts, method_or_widget: "loadActiveLibrary: the active exercise_library rows, one read", line: 477 }
  - { file: supabase/functions/plateau-alert/index.ts, method_or_widget: "realDeps.loadLibrary = loadActiveLibrary", line: 389 }
  - { file: supabase/functions/weekly-report/index.ts, method_or_widget: "the plateau tone thunk: loadPlateauScan(..., await loadActiveLibrary(supabase))", line: 410 }
hive_key_prefix: none
hive_key_formula: "exerciseBox[<bundled id>] (bundled library rows only; a pulled community copy was keyed by its cloud UUID)"
sync_methods: []
restore_methods: [restoreExerciseLogsForSyncDomain, restoreReadinessForSyncDomain]
cloud_table: exercise_library
cloud_columns: [id, name, name_aliases, exercise_types, is_active]
contract_test_path: test/contracts/server_plateau_scan_parity_test.dart
related_bugs: [7b3e9d, ac8d4a, 4d3a1f, 4e3f1c]
recurrence: >
  Not a recurrence of a fixed defect. docs/diagnoses/ searched 2026-12-18 for community, getByExactName, isCompoundByExactName and plateau_scan. 7b3e9d introduced the community-name rule on purpose (B-pass seat A F2: the server cannot see a device's box order, so it stayed equal to the app or quieter); ac8d4a (OI-568) later removed the device state the rule mirrored and did not revisit the rule. The class is "a server rule written to match a device state that a later change removed": when a change removes a device state, grep the server for rules whose comment names that state.
ist_handling: not_applicable (no date logic changed).
cross_account_guard: unchanged. The removed read was a shared-table read (approved community exercises of any user), not a per-user one.
provider_invalidations: none.
telemetry_op_types: none. The read label plateau_scan:community no longer exists; plateau_scan:library is unchanged.
forbidden_patterns_checked: >
  No app code changed (exercise_repository.dart is read by the plan engine and cited by seven SoT ranges; a comment there was considered and dropped in plan review). No second copy of the compound rule: the server function is libraryRowByExactName plus the exercise_types test, the port of the app's two functions. The source strings exercise_library_types_backfill_guard_test.dart greps (the select list and fieldContains(row.exercise_types, "compound")) are unchanged. The fixture's new expectations were derived by hand from the rules (span descending, then code-unit name order; the notice rounds the best e1RM to 0.5) and reproduced by both sides; neither side generated the other's expectation.
proposed_fix: >
  _shared/plateau_scan.ts: loadActiveLibrary reads the active exercise_library rows only (the user_custom_exercises read is gone: one request less per run); isCompoundByExactName is the library row's types; LibraryRow.community is removed; loadPlateauScan's empty-library guard is library.length === 0. Fixture plateau_scan_fixture.json: the community list is removed and case F's Shadow Press Z (library row Z908, compound) is compound, first in flat, with its notice. The Dart parity test no longer seeds community rows. Registry coach-one-rule.md: the three rows citing OI-610 / OI-611 are removed and both entries are closed. The registry test's two mutation anchors that used those rows move to a synthetic open OI held in memory.
regression_test_planned: >
  supabase/functions/_shared/plateau_scan_test.ts (the library row decides even beside a community-shaped entry of the same name cast into the list; loadActiveLibrary asks for exercise_library only, and a failing community table changes nothing; an empty library is unavailable; fixture case F), test/contracts/server_plateau_scan_parity_test.dart (the app's own restore, scan and insight give case F's new flat list, notice and insight id plateau_shadow press z), test/contracts/community_pulled_copies_removal_behavioral_test.dart (a pulled community row of a bundled compound name whose key sorts first is read first before the delete, not compound; after the delete the bundled row is read and the lift is compound), test/contracts/coach_one_rule_registry_test.dart (re-anchored on a synthetic open OI).
mutation_proof: >
  Run 2026-12-18 in the worktree, each mutant applied (asserted unique), run, restored. M1 the community clause restored in isCompoundByExactName: the cast-row test red (1 of 30 in plateau_scan_test.ts; case F stays green, as planned, because the fixture holds no community row). M2 loadActiveLibrary reading user_custom_exercises again: the one-read test red. M3 the fixture's compound for Shadow Press Z set back to false: case F red on the Deno side and on the Dart side. M4 the seed's exercise-box delete inverted: the new removal test red (with the file's older delete tests). M5 the new test's community key changed to sort after the bundled id: its before-the-delete assertion red (the fixture really puts the community row first). M6 the registry validator's T7 inner check neutered: "fake rows and deleted rows" red, alone. M7 the symbol-on-a-code-line rule is enforced twice in the validator (parseDoc's ref() and t4Oi): t4Oi's copy neutered alone stays green (32 of 32; the redundancy predates this change and is left), both copies neutered: "OI row: symbol only in a comment ..." red (and "a ref whose symbol is not in its own file", the other reader of the first copy).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code changed. Every writer of exerciseBox was enumerated in plan review round 1: the seed (seed_service.dart:394) and the community pull (sync_community.dart:1020), the pull off by default (sync_flags.dart:149), and seedIfNeeded runs the removal on every call (seed_service.dart:294). flutter analyze of the whole project clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "community_pulled_copies_removal_behavioral_test.dart: before the delete getByExactName returns the pulled row (key 0a1b... sorts before Z908) and isCompoundByExactName is false; after it the bundled row and true." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no schema change; exercise_library.exercise_types is text[] since migration 198." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only SELECT 2026-12-18: 0 rows of user_custom_exercises with approved_for_library, 872 active exercise_library rows; no name is shared, so no verdict changes on the day." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "plateau-alert and weekly-report (behaviour) and ai-proxy (bundle text only: plateau_scan.ts through the progress tools, and the getFormCues.ts comment) were deployed 2026-12-18 12:50 IST from the merge commit edd940226 (a throwaway clone): plateau-alert v26 (16 live files read back equal to edd940226), weekly-report v62 (37 equal), ai-proxy v151 (equal); each answered an anon-bearer POST with its own 401, so each booted. Before the deploy plateau-alert v25 differed from the pre-merge main only in set_rows.ts, weekly-report v61 in gemini.ts, captain_manual.ts and diet_strategies.ts (main changes stated earlier as inert for those bundles until their next deploy; this deploy carried them), and ai-proxy v150 equalled it. Rollback: the archives backups/edge_function_payloads/plateau-alert/v4_e2028db.json (the previous live code, commit e2028dbc1; the file name carries an old version label), weekly-report/v61_384a06a.json and ai-proxy/v150_efd1cf1.json. pr-detection and i-see-you-callout hold plateau_scan.ts only through pr_value.ts and call neither changed function: their live text differs from main by this file until their next deploy, with no behaviour difference." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "plateau-alert is cron-dispatched; its handler suite (plateau-alert/index_test.ts over the real client and fake_postgrest.ts) passes unchanged with the new loader." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access is added; one service-role read is removed." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret or switch." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the fixture plateau_scan_fixture.json is read by the Deno port test and by the Dart parity test, which runs the app's own restore, PlateauScan and insight: both give case F's flat list [Shadow Press Z, Zercher Squat Z, chin Row Z] and the same notice text." }
impact_analysis: >
  PLATEAU PUSH and WEEKLY REPORT TONE: a compound library lift whose name an approved community exercise also carries is compound on the server, as on the device. Today no such name exists, so no push or tone changes. One read less per plateau-alert run and per weekly-report plateau scan. APP: nothing changes. COACH TOOLS: getFormCues unchanged (a corrected comment). STATED LIMITS: a debug build with disable_community_pull_removal, or a browser tab still running a build from before OI-568, can put a community row back into the box on that device only; there the app may read it first and call the lift not compound while the server says compound (states OI-568 owns; with 0 approved community exercises there is no row to pull). A source 'community' row with no user_id (a possible future shared feed; none exists) is not deleted by the seed: if such a feed is built, its rows must not carry a library name, or the lookup must prefer the bundled row.
---

# The server's compound test reads the library alone

See the front matter. Plan: `docs/plans/coach-one-rule-batch5.md` (PR 4, plan v4; review rounds 1 to 3 not converged, the round 3 seat confirmed v4 converged).
