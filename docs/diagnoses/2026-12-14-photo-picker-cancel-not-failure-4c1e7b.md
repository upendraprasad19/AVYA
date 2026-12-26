---
bug_id: 4c1e7b
date: 2026-12-14
batch: photo-crop 2b (founder 2026-12-14, "go with your recommendations"; found by plan review round 4 of docs/plans/photo-crop.md)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: []
recurrence: "Not a recurrence. A grep for 'Upload failed' / 'onPickCancelled' / 'cancel' over docs/diagnoses and the memory index (2026-12-14) finds the check-in flow, which already maps a cancelled pick to its own outcome (photo_check_in_flow.dart, slice 1). The Photos screen was never given the callback."
symptom: |
  Profile > Photos > Progress > Add photo > Gallery or Camera, then backing out of the picker: the screen showed "Upload failed — try again", although nothing was tried. `ProgressPhotoRepository.capture` returns null for a cancelled pick and for a failure alike, and the screen showed the failure snackbar for ANY null id. The 3:4 crop step (this batch) adds a second way to back out, and it would have shown the same message. Found by the plan review (verified at progress_photos_screen.dart:207-211 on main), not reported by a user.
concept: user_owned_storage_buckets
sot_registry_entry: user_owned_storage_buckets
writers:
  - { file: lib/features/profile/repositories/progress_photo_repository.dart, method_or_widget: "capture: a cancelled pick calls onPickCancelled and returns null (unchanged); the new test seam debugCaptureCancelled does the same", line: 365 }
readers:
  - { file: lib/features/profile/screens/progress_photos_screen.dart, method_or_widget: "_capture: passes onPickCancelled and returns before the failure snackbar when it fired", line: 216 }
hive_key_prefix: not_applicable
hive_key_formula: "not_applicable"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/progress_photos_cancel_no_failure_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged."
forbidden_patterns_checked:
  - { pattern: "a failure snackbar shown for a null id without first asking whether the pick was cancelled", absent: true, scope: "lib/features/profile/screens/progress_photos_screen.dart" }
proposed_fix: |
  `_capture` passes `onPickCancelled: () => cancelled = true` to `capture` and returns with no snackbar when the id is null and the pick was cancelled; a null id without a cancel is still "Upload failed — try again". `_uploading` is released by the existing `finally`. A test seam `ProgressPhotoRepository.debugCaptureCancelled` (false in production) makes `capture` call `onPickCancelled` and return null, because the existing `debugCaptureOverride` never sees the callback.
regression_test_planned: |
  test/contracts/progress_photos_lapsed_flow_test.dart (BEHAVIOURAL, the real screen through its Add door): "backing out of the picker is not a failure" (no snackbar, Add opens the source sheet again) and its control "a null id WITHOUT a cancelled pick is still Upload failed". Presence pin test/contracts/progress_photos_cancel_no_failure_test.dart (the callback is passed and the cancel check sits before the failure snackbar).
mutation_proof: |
  Rule 21: the `if (id == null && cancelled) return;` line removed (applied, grep count 0): 2 tests red (the behaviour test and the presence pin); restored.
impact_analysis: |
  Client only, one screen. A cancelled pick is silent instead of a failure message. Not verified here: a real picker on a phone (founder device check, with the crop).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "progress_photos_screen.dart, progress_photo_repository.dart (seam); 30 tests green in the two test files." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "A cancelled pick writes nothing." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Nothing is inserted on a cancel." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "A cancel uploads nothing; the free slot stays open." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Photos screen: backing out of the picker showed "Upload failed"

`capture` returns null for a cancelled pick as well as a failure, and the
screen treated every null as a failure. It now passes `onPickCancelled` and
stays silent on a cancel.
