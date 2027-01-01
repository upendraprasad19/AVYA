---
bug_id: 3a9c1f
date: 2026-12-15
batch: number-field 3c-1 (founder 2026-12-14, one shared number field; plan docs/plans/number-field-3c.md v7)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [f4c8a2, 7b3d9e, 9a4e2b]
recurrence: "Same class as f4c8a2 (2026-09-15): a weight's TEXT form, not its value, was what got saved. f4c8a2 fixed float noise in the Train prefill with formatWeightDisplayValue; here the coach draft's edit sheet prefilled toStringAsFixed(1) and re-saved the text of every box, so an untouched 62.25 became 62.3. The fix is per-field: an untouched box keeps the draft's own value. A grep of docs/diagnoses for draft_weight / DraftSetInputFormatter on 2026-12-15 finds no earlier entry for this sheet."
symptom: |
  AI Coach > a workout draft card > the pencil (Edit) > SAVE CHANGES. The sheet prefilled each weight with `toStringAsFixed(1)` and `_save` parsed EVERY box back and wrote every set (`updateSet` replaces the whole DraftSet). So saving without touching anything turned a drafted 62.25 kg into 62.3, and changing only the reps of a 62.123 kg set rounded its weight too. A box holding an unreadable text (a lone `.`) was saved as no weight, silently. Found by the number-field inventory (2026-12-14), not reported by a user.
concept: coach_workout_card_saved_state
sot_registry_entry: coach_workout_card_saved_state
writers:
  - { file: lib/features/ai_coach/widgets/workout_log_confirm_card.dart, method_or_widget: "_ExerciseEditSheetState._save via draftEditSavePlan (was double.tryParse of every box)", line: 766 }
readers:
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "WorkoutDraftNotifier.updateSet (replaces the whole DraftSet)", line: 2339 }
hive_key_prefix: not_applicable
hive_key_formula: "the draft lives in provider state until CONFIRM; the exlog_ write is unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/ai_coach/workout_log_confirm_card_saved_signal_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: the sheet captures the draft id and notifier at open (b7f3e2)."
forbidden_patterns_checked:
  - { pattern: "toStringAsFixed(1) as a draft edit prefill", absent: true, scope: "lib/features/ai_coach/widgets/workout_log_confirm_card.dart" }
  - { pattern: "DraftSetInputFormatter", absent: true, scope: "lib/" }
proposed_fix: |
  The prefill is `formatWeightDisplayValue` (2 decimals, a clean `.0` dropped). The pure `draftEditSavePlan` decides the save PER FIELD: a box whose text still equals its prefill keeps the draft's own value (62.25 stays 62.25; 62.123 stays 62.123 when only reps change; an untouched seeded negative saves unchanged, as before); a changed box is read with `parseNumberInput` (empty = no value, reps rounded); a changed box that is non-empty and unreadable returns null, and the sheet shows `kNumberUnreadableMessage` ("Check the numbers: one box is not a number.", `lib/core/copy/set_log_copy.dart`) in `AppColors.warn` above SAVE CHANGES, saves nothing and stays open; the next edit clears the line. The boxes are the shared `WardNumberInput` (weight 4.2, reps 3.0; Next along the rows, Done on the last reps). `DraftSetInputFormatter` is deleted; its walk-down of a malformed value moved into the shared `NumberInputFormatter` as a deletion rule (a pure deletion from a malformed old text is accepted when the result is still malformed or passes the normal rule; a text-equal update passes as given). The card's summary text (`_badSet`, `_summary`) stays 1 decimal (display only).
regression_test_planned: |
  test/ai_coach/workout_log_confirm_card_saved_signal_test.dart group 'draft edit save keeps what you did not edit (3a9c1f)': untouched 62.25 stays 62.25 (pure and through the real sheet); 62.123 with only reps changed stays 62.123; retyping the prefill text is no change; a changed box is parsed (a comma is a dot) and empty is no value; '.', '-5.', '-' and '-1005' block; an untouched seeded negative saves unchanged; a lone '.' shows the line, keeps the sheet open and saves nothing, and the next edit clears it. test/core/number_input_test.dart group 'a malformed value can be deleted (3c-1)'.
mutation_proof: |
  Rule 21, git archive copy, replacement counts asserted, 10 mutants, every one red: the weight untouched branch removed (3 failures), the reps untouched branch removed (1), the unreadable block removed (2), the prefill back to toStringAsFixed(1) (1), the error line not set (1), the deletion rule off (3), the deletion rule without its normal-rule check (1), the text-equal pass-through removed (2), the Log workout sheet's last-row Done off (1), its REPS at 4 digits (1).
impact_analysis: |
  Client only. Saving a coach draft edit writes only what the user changed. Not verified here: a long draft on a phone keyboard (founder device check).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "workout_log_confirm_card.dart draftEditSavePlan + _save; number_input.dart deletion rule; tests green; flutter analyze clean." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "The draft is provider state; the exlog_ write path is unchanged." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Pre-launch: every account is a testing account (CLAUDE.md §1)." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Coach draft edit: SAVE CHANGES rounded a weight nobody touched

The edit sheet prefilled 1 decimal and re-saved the text of every box, so an untouched 62.25 kg became 62.3. Each box now keeps the draft's own value unless it was changed, and an unreadable changed box blocks the save with a visible line.
