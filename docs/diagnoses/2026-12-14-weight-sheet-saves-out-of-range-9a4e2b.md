---
bug_id: 9a4e2b
date: 2026-12-14
batch: number-field 3a-1 (founder 2026-12-14, research on every number field; this bug was found in the field inventory)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [3f8d1c]
recurrence: "Not a recurrence of a weight-sheet bug. A grep for 'weight_log_sheet' / 'logWeight' / 'out of range' over docs/diagnoses and the memory index (2026-12-14) finds w7r4c3 (the invalidation order after the put) and the measurements-link and photo check-in work, but nothing on the save range. It is the same family as 3f8d1c (a number field whose typed text and saved value disagree): 3f8d1c rewrote the text, this one saved a value the field's own guard was meant to refuse."
symptom: |
  Home > Weight sheet: typing "7" and tapping SAVE logged a weigh-in of 7.0 kg. The sheet's guard looked like it refused values outside 20..300 kg, but it only refused to overwrite a stored copy (`_weight`), and `onChanged` had already copied ANY parse into that copy. WeightLogNotifier.logWeight has no range check of its own, so 7.0 kg reached Hive, the cloud health log, Home's weight graph and the coach. Found by reading the code during the number-field inventory (founder report 2026-12-14), not reported by a user.
concept: weight_logs
sot_registry_entry: weight_logs
writers:
  - { file: lib/features/home/widgets/weight_log_sheet.dart, method_or_widget: "onChanged on the weight TextField (before, on main at line 254: copied any double.tryParse into _weight; now WardNumberInput onChanged only rebuilds)", line: 273 }
  - { file: lib/features/home/widgets/weight_log_sheet.dart, method_or_widget: "_save (before: the range check only guarded the overwrite of _weight, then logged _weight)", line: 144 }
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "WeightLogNotifier.logWeight (unchanged; no range check)", line: 903 }
readers:
  - { file: lib/core/utils/weight_entries.dart, method_or_widget: "weightEntriesOf: Home chart, the sheet's LAST line, latestWeightKg, the coach's latest_weight", line: 21 }
hive_key_prefix: weight_log
hive_key_formula: "healthBox weigh-in rows written by HealthWriteService (unchanged)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/weight_sheet_save_range_test.dart
ist_handling: []
provider_invalidations: [weightHistoryProvider, todayWeightLoggedProvider, userProfileProvider]
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: the write goes through the existing notifier and HealthWriteService."
forbidden_patterns_checked:
  - { pattern: "a stored double copy of the field (_weight) read by _save or the steppers", absent: true, scope: "lib/features/home/widgets/weight_log_sheet.dart" }
proposed_fix: |
  The sheet has no stored copy of the weight any more: `_typed()` reads the field's TEXT every time (parseNumberInput). SAVE is enabled only for 20..300 kg (`_canSave`), with the disabled style (line2 background, muted label), and `_save` re-checks the same range before calling logWeight. The KG label turns the warn colour while the field holds a number outside the range (nothing else moves). The steppers start from the typed value, else the last weight, else 70.0, clamped to 20..300. The field is the shared WardNumberInput (3 whole digits, 1 decimal, Done) and starts at the last weight, selected on open, so one keystroke replaces it (founder decision 2026-12-14). With no weight history the field starts EMPTY (it used to show a 70.0 placeholder that SAVE would log). The 20 kg floor is unchanged on purpose: onboarding Stats now checks 30..300 kg at CONTINUE, which follows Edit Profile's own range; the sheet keeps its own floor.
regression_test_planned: |
  test/contracts/weight_sheet_save_range_test.dart, BEHAVIOURAL through the sheet with a recording notifier: "7" disables SAVE and warns the KG label, and a tap logs nothing; 19.9 and 300.5 are refused while 20 and 300 are accepted; an empty field disables SAVE without a warning; "7" then "72.5" logs exactly 72.5; a direct call of `_save` (test entry `saveForTest`) with "7" logs nothing. test/home/weight_sheet_select_all_test.dart: the last weight is selected on open; an empty field plus + gives 70.1; the steppers start from the field's text.
mutation_proof: |
  Rule 21, every mutant applied by an exact-match replace asserted to hit once, then run against the two new test files; none counted on a compile error. SAVE always enabled (`onPressed: _save`): 3 red. `_save`'s range check cut to a null check: 0 red on the first run (the disabled button hid it), so a case calling `_save` directly through the test entry `saveForTest` was added: then 1 red. The steppers' base back to the last weight, ignoring the typed text: 1 red.
impact_analysis: |
  Client only. The stored weigh-in rows and the notifier are unchanged. What changes is which values the sheet lets through, and its first text. A user can no longer log a weigh-in below 20 kg or above 300 kg, and a user with no history no longer sees a 70.0 that SAVE would log. Not verified here: the keypad on a real phone and on iPhone Safari (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "weight_log_sheet.dart; the weight-sheet test files (photo check-in, measurements link, target snackbar, save range, select-all) and weight_last_readers all green." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The row shape is unchanged (HealthWriteService through logWeight); weight_last_readers_test reads it back through weightEntriesOf." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1). No out-of-range row is cleaned." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Weight sheet: SAVE logged a weight outside 20–300 kg

The sheet kept a stored copy of the weight that `onChanged` overwrote with any
parse. `_save` only refused to overwrite that copy, so "7" + SAVE logged
7.0 kg. The sheet now reads the field's text each time, SAVE is disabled
outside 20–300 kg, `_save` re-checks the range, and the KG label warns.
