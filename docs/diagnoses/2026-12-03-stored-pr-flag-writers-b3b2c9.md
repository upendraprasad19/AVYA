---
bug_id: b3b2c9
date: 2026-12-03
batch: coach-parity-l4e-i-b3-ii-b
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538 Landing 4e-i-b3-ii-b, ruling (c): one rule for the coach, the pushes and the app), not
  reported by a user. After b3-ii-a (diagnose b3a2f7) no device code reads an exercise-log row's stored `is_pr`, yet
  three writers still kept it: `logExercise` step 4 (`entry['is_pr'] = _rescanPrFor(...)`, a weight-only strict `>`
  over strictly earlier dates, `workout_write_service.dart:311`), `editLog` and `deleteLog` (`_rescanAllPrsFor`, a
  chronological rewrite of EVERY row of the name, one awaited put per row, `:1562-1589`) and the restore's copy of the
  cloud flag (`sync_workout.dart:1198`). A second derivation of the PR answer, by a different rule (weight only, no
  reps, no undated floor), written on every log and N times per edit, with no reader. The last switch of the series,
  `disable_exlog_canonical_name` (`SyncFlags.exlogCanonicalNameEnabled`, read at `workout_write_service.dart:374`),
  was still live.
concept: >
  A row's PR state has ONE source: the app's PR rule (`prFlagsOf`) over the device's rows. No device code reads OR
  writes a stored `is_pr`; an old row may still carry a stale one, which nothing reads and the push never sends (the
  payload's flag is the rule's).
sot_registry_entry: exercise_personal_records
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise (step 4 and _rescanPrFor removed)", line: 308 }
  - { file: lib/core/services/workout_write_service.dart, method: "editLog (the _rescanAllPrsFor call removed; one put per edit)", line: 1501 }
  - { file: lib/core/services/workout_write_service.dart, method: "deleteLog (the _rescanAllPrsFor call removed)", line: 1529 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreExerciseLogs (the logMap is_pr copy removed)", line: 1197 }
readers:
  - { file: lib/features/train/services/exercise_pr_flags.dart, method: "prFlagsOf / prFlagDetailsOf (the one rule; unchanged)", line: 294 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreExerciseLogs fingerprint (the CLOUD row's flag, since b3-ii-a)", line: 1325 }
  - { file: lib/core/services/workout_write_service.dart, method: "storedExerciseNameFor (no switch read)", line: 371 }
hive_key_prefix: exlog_
hive_key_formula: >
  Unchanged: exlogKey(date, name) = exlog_<istDateStr(date)>_<first 8 hex of UUID-v5(name.toLowerCase().trim())>.
sync_methods: [_syncExerciseLogs (unchanged; the payload's is_pr is the rule)]
restore_methods: [_restoreExerciseLogs (no is_pr on the Hive row; the fingerprint reads the cloud row)]
cloud_table: workout_log_exercises
cloud_columns: [is_pr]
contract_test_path: test/contracts/exlog_is_pr_read_ban_test.dart
related_bugs: [b3a2f7, b2b6c1, 4e1b1a]
recurrence: >
  The writer half of b3a2f7 (same family: two derivations of one value, the initiative's ruling (c)). b3a2f7 removed
  the readers and stated "b3-ii-b stops writing it"; b2b6c1 added the canonical-name switch and stated its removal
  joins b3; 4e1b1a put the rule on the push. Not a recurrence of a fixed bug.
ist_handling: >
  No date logic changed. The rule's own day parse is unchanged.
cross_account_guard: >
  Unchanged. The deleted rescans had no owner checks of their own (they ran inside the write's lock); nothing new
  awaits.
provider_invalidations: >
  None changed. The rescans fired no invalidation or sync of their own; every writer still invalidates the PR list
  the rule reads (allExercisePRsProvider, devicePrFlagsProvider).
telemetry_op_types: >
  None changed.
forbidden_patterns_checked: >
  The literal is_pr in lib/ (comments stripped) only on the four permanent allowlisted lines of
  exlog_is_pr_read_ban_test.dart (the push payload key, the restore fingerprint's cloud-row read, two snapshot output
  keys); the three "b3-ii-b deletes" lines left the allowlist (its "every allowed line still exists" check forced it).
  The literal disable_exlog_canonical_name only in tests and docs. No user id or score in the repo (public).
proposed_fix: >
  A: logExercise step 4 and _rescanPrFor deleted. B: editLog's and deleteLog's _rescanAllPrsFor calls and the method
  deleted (editLog keeps its one put; its `updated` copy keeps an old row's stale is_pr, stated, no cleanup write).
  C: the restore's `'is_pr': map['is_pr'] ?? false` removed from logMap. D: SyncFlags.exlogCanonicalNameEnabled
  deleted; storedExerciseNameFor always resolves the canonical spelling (a stored disable_exlog_canonical_name is
  ignored). E: the ban covers writes. F: the R7/R11 pins repointed to the rule.
regression_test_planned: >
  test/workout_write_service/edit_log_pr_rescan_test.dart (rewritten: the rule after an edit, no is_pr key on any row);
  test/contracts/workout_write_to_read_contract_test.dart, exercise_personal_records_writer_to_reader_test.dart,
  exlog_canonical_name_behavioral_test.dart, test/sync/exlog_restore_fingerprint_l1a3_behavioral_test.dart (new
  restore case), exlog_is_pr_read_ban_test.dart (write half).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "flutter analyze --no-fatal-infos on the whole project: 0 warnings/errors; the 237 test files naming a changed symbol or key run (see Tests); mutants below." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "logExercise, editLog, deleteLog and the restore write no is_pr (behavioural: edit_log_pr_rescan_test, workout_write_to_read_contract_test, the L1a3 restore case). Old rows keep a stale is_pr: no reader (ban), not pushed." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change; workout_log_exercises.is_pr stays (the rule's value, pushed since b1)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "The pushed is_pr is unchanged (the payload takes the rule's flag as an argument, since b1); the restore fingerprint reads the cloud row, so a restored row is not pushed back (L1a3 case, exlogUpserts == 0)." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function change." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The push payload, its fingerprint and the restore fingerprint never read the Hive row's is_pr (b3-ii-a); restoredBundleEqualsCloud, the local-wins check and ExlogKeyMigrator's byte-equal skip never read it (plan round 1). No re-push storm after the upgrade." }
impact_analysis: >
  Platform tier (sync_workout.dart, sync_flags.dart). No user-visible change: every reader already used the rule
  (b3-ii-a). An edit now does one Hive put instead of one per row of the exercise; a log does no rescan walk. A dev
  panel's stored disable_exlog_canonical_name stops working (pre-launch, test accounts only). No kill switch is left in
  the b1-b3 series; rollback = revert the merge.
---

# The stored PR flag stops being written (OI-538 Landing 4e-i-b3-ii-b)

## What was wrong
See the symptom. Plan: "4e-i-b3-ii-b normative spec, v1" to v1.2 in `docs/plans/2026-12-01-coach-parity-l4.md`
(two review rounds, converged; seats 27, 28, 29).

## The fix
A to F as in `proposed_fix`. `workout_write_service.dart` loses `_rescanPrFor`, `_rescanAllPrsFor`, the step-4 call,
the two rescan calls and the now unused `sync_flags.dart` import. `sync_flags.dart` loses its last getter of the
series. The edit sheet's comments no longer name the deleted helpers.

## Stated
- An old row keeps its stale `is_pr` (editLog copies the row): no reader (ban), never pushed (the payload's flag is
  the rule's). No cleanup write: it would rewrite every row and move `updated_at_ms`.
- A stored `disable_exlog_canonical_name` is ignored.
- Removing that kill switch is a 4.12.4 event: the two plan rounds of this spec are its review; it was never in
  `docs/ship_dark_pending_review.yaml` (checked).
- Gate 19 (`check_hive_map_field_drift.dart`): `is_pr` left the exlog and nlog emit sets (no nutrition writer emits
  it); the restore fingerprint's `map['is_pr']` reads the CLOUD row, so it is grandfathered as one baseline line, as
  the same file's other cloud-map reads are.

## Tests changed (each file)
- `edit_log_pr_rescan_test.dart`: rewritten; after lowering an old PR the rule moves it (apr1 true, apr8 false,
  apr15 true) and no row holds an `is_pr` key.
- `workout_write_to_read_contract_test.dart`: the PR case asserts the rule over the box plus no `is_pr` key; the
  projection case asserts the key is absent.
- `exercise_personal_records_writer_to_reader_test.dart`: the writer pins become "no writer stores is_pr" (no
  `_rescanPrFor` / `_rescanAllPrsFor` / `is_pr` literal in the write service, no `_recomputePrFlagsForExercise` in the
  edit sheet); two behavioural strict-`>` cases on `prFlagsOf` (a later day repeating the best is not a PR; two
  same-day rows at the best flag only the first); the forbidden-`>=` source check and its extractor deleted (vacuous
  once `_rescanPrFor` is gone, 27-F1).
- `exlog_canonical_name_behavioral_test.dart`: the switch group becomes "a stale stored value is ignored" and "a
  closed configBox does not change the name"; the closed exerciseBox case stays.
- `exlog_restore_fingerprint_l1a3_behavioral_test.dart`: new case, the restored row has no `is_pr` and the next push
  sends nothing.
- `exlog_is_pr_read_ban_test.dart`: the three write lines leave the allowlist; the header covers writes.
- `server_pr_value_parity_test.dart`: its B-pass A3 meta check compared the restored Hive row's `is_pr` with the
  shared fixture's (the CLOUD row's flag). Found by the 237-file run (11 red, every fixture case). Now it compares
  `created_at` / `set_number` and asserts the Hive row has NO `is_pr` key; the fixture keeps `is_pr` and the Deno
  test `_shared/pr_value_test.ts` still checks the server side of it. A second restore case besides L1a3.
- `workout_write_durable_index_test.dart`: the rescan durability pin deleted with the rescan; the index half kept.
- `hive_field_name_exlog_writer_to_reader_test.dart`, `restore_round_trip_field_coverage_test.dart`: `is_pr` out of
  the writer and must-round-trip lists.
- `exercise_pr_flags_earlier_best_test.dart`: the P3 tie case (the "was" is the first tied day).
- Comments only: `coach_derived_pr_and_completion_test.dart`, `derive_only_tool_surface_test.dart`,
  `edit_log_id_injection_test.dart`.
- Audited unchanged (seed a stored `is_pr` as setup, 29-F4): every other file the grep lists; they all run green.

## Mutation proof (rule 21)
9 mutants in 11 runs (P1 and P2 each ran once against the new strict-`>` cases and once against the rule's
own tests) (`b3iib_mutate.py`, the b3a2f7 runner: each applied once after a count check, run against the files that
cover it, restored from a copy and checked by sha256; a file that does not compile is never counted red). Each writer
mutant restores a write the way a regression re-enters (a stored flag on the row).

| Mutant | Result |
|---|---|
| A `logExercise` stores `is_pr` again (behavioural files) | red (3) |
| A-src the same, source pins (ban + exercise_personal_records) | red (2) |
| B `editLog`'s put stores `is_pr` again | red (1) |
| C the restore copies the cloud flag again (L1a3 + server_pr_value_parity) | red (12) |
| S `storedExerciseNameFor` reads `disable_exlog_canonical_name` again | red (2) |
| E the ban's allowlist re-admits the restore's deleted write | red (1) |
| P1 `exercise_pr_flags.dart:294` `best.value >= earlierBest` (the new strict-> case) | red (1); with the rule's own tests red (3) |
| P2 `:280` `v.value >= cur.value` (the new same-day case) | red (1); with the rule's own tests red (2) |
| P3 `:305` the running-best update `>=` | survived at first: the tie test checked only the value. A new case in `exercise_pr_flags_earlier_best_test.dart` (a tie of equal values, different logging types; the "was" text is the FIRST day's) makes it red (1) |

9 of 9 red (P3 after its new case). Run: the 237 test files naming a changed symbol or key (3,214 tests, plus the P3 case added after), green after the parity repoint.

### B-pass fold (seats 30-32, no P0/P1)
The B-pass (`docs/reviews/l4e1b3ii-stored-flag-readers-bpass.md`) found two latent holes in the bans (31-F1: a `/*`
inside a `//` comment, e.g. `lib/features/*/`, blinded the line scanner for the rest of the file, in about ten
`lib/` files and in `exlog_type_field_read_ban_test.dart` too; 31-F2: an allowed line was matched by text, not
count). Both bans now use the shared string-aware `stripDartComments` (`test/helpers/dart_source_scan.dart`, which
now keeps a multi-line comment's newlines) and the `is_pr` allowlist carries an exact count. Six mutants
(`bpass_mutate.py`), all red:

| Mutant | Result |
|---|---|
| G1 a `{'is_pr': true}` map below `sync_flags.dart`'s `lib/core/services/sync_domains/*.dart` comment (a file the old scanner skipped) | red (1) |
| G2 the same with `'exercise_log'` for the type ban | red (1) |
| G3 a second `'is_pr': isPr,` line (a Hive write spelled like the payload key) | red (1) |
| G4 the allowlist count raised to 2 | red (1) |
| G5 `deleteLog` stamping `is_pr` on the remaining rows through `String.fromCharCodes` (invisible to the literal ban) | red (1, the new deleteLog case) |
| G6 the coach's `personal_records` reader unwired (31-F3: the old pin was an OR of three substrings) | red (1) |

