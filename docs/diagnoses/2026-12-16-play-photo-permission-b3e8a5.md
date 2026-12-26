---
bug_id: b3e8a5
date: 2026-12-16
batch: media-permission (Play pre-review check on 1.0.0+52; plan docs/plans/media-permission.md)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: []
recurrence: "Not a recurrence: a grep of docs/diagnoses for AndroidManifest / READ_MEDIA on 2026-12-16 finds no earlier permission-policy entry."
symptom: |
  Play Console refused to pre-clear release 1.0.0+52: "Use alternative system pickers for photos / videos" (READ_MEDIA_IMAGES / READ_MEDIA_VIDEO). Also, cancelling the avatar or banner picker showed "No image selected. Check gallery permissions in Settings."
concept: android_media_permission
sot_registry_entry: not_applicable
writers:
  - { file: android/app/src/main/AndroidManifest.xml, method_or_widget: "uses-permission READ_MEDIA_IMAGES (added bae46c2c2)", line: 5 }
  - { file: lib/features/profile/providers/profile_provider.dart, method_or_widget: "uploadAvatar / uploadBanner cancelled outcome", line: 292 }
readers:
  - { file: lib/features/profile/providers/profile_provider.dart, method_or_widget: "picker.pickImage(source: gallery): needs no media permission", line: 287 }
  - { file: lib/features/profile/screens/profile/profile_content.dart, method_or_widget: "snackbar for a non-empty errorMessage", line: 120 }
hive_key_prefix: not_applicable
hive_key_formula: not_applicable
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/android_media_permission_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged."
forbidden_patterns_checked:
  - { pattern: "Check gallery permissions", absent: true, scope: "lib/" }
proposed_fix: |
  The manifest drops the declaration and instead strips READ_MEDIA_IMAGES, READ_MEDIA_VIDEO and READ_MEDIA_VISUAL_USER_SELECTED with tools:node="remove", so a library cannot add one. READ_EXTERNAL_STORAGE (maxSdk 32) stays: outside the policy check. The two picker-cancel outcomes carry no message. The in-app privacy dialog no longer lists a storage permission.
regression_test_planned: |
  test/contracts/android_media_permission_test.dart: every src/*/AndroidManifest.xml asks for no media permission; main carries the three removals and keeps CAMERA; both cancel branches return no message. Source-level (presence) only.
mutation_proof: |
  7 mutants, each applied (asserted) and red: marker dropped from IMAGES (2 failures); VIDEO removal deleted (1); permission added to the debug manifest (1); cancel message restored (1); CAMERA stripped (1); single-quoted VIDEO in debug (1); good return commented out above a messaged one (1).
impact_analysis: |
  Android manifest and two strings. Photo picking uses the system chooser and CAMERA, both unchanged. Not verified here: a phone run; the merged release manifest is checked after the +53 build.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "AndroidManifest.xml, profile_provider.dart, privacy_dialog.dart; new contract test 4/4 green." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No key touched." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No data touched." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: verified, evidence: "Play Console pre-review message supplied by the founder (screenshot, 2026-12-16); re-check comes with the +53 upload." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Android: an unneeded photo permission blocked the Play review

The permission was added for gallery access that the system chooser already gives.
