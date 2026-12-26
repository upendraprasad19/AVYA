---
paths:
  - "workout_write_service.dart"
  - "custom_exercise_rules.dart"
  - "pending_custom_exercise_deletes.dart"
  - "sync/sync_community.dart"
  - "sync_domains/community_sync_domain.dart"
  - "sync_service.dart"
  - "sync_flags.dart"
  - "sync_retry_controller.dart"
---

# Custom exercises

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `custom_exercise_delete` (plan `docs/plans/custom-exercise-delete.md`, founder 2026-12-10: no cascade) | `workout_write_service.dart` `deleteCustomExercise(hiveKey)`: under the ONE custom-exercise lock (`_withCustomExerciseLock`, which `upsertCustomExercise` now uses too; it was per key) every `custom_exercise_*` key showing the row's id goes (`custom_exercise_rules.dart` `shownCustomExerciseId`: the stored id, else the WHOLE key), the cloud delete queued FIRST in `pending_custom_exercise_deletes.dart` (only for a stored uuid), a failed removal cancels the entry, an approved row is refused (`exercise_locked`, `customExerciseLocked`). `settleQueuedCustomExerciseDelete` judges a half-done delete by the KEY alone, as the food settle does. `upsertCustomExercise` cancels a queued entry of the id it writes and, with `mustExist` (the sheet's edit), refuses a key with no row. The drain `sync/sync_community.dart` `_drainPendingCustomExerciseDeletes` runs after the food drain: the food drain's steps, plus a third filter on the DELETE that keeps a row the cloud approved (the entry then leaves and the next launch restores the exercise, locked). The pass is single flight and bounded while EITHER custom delete is live (`SyncFlags.customItemsSerialised`). Templates, planned days, a live session and logs that name the exercise are never changed. Switch `disable_custom_exercise_delete` (removal OI-671); `delete_custom_exercise` is in `kNotSweptOpTypes`. A NEW `custom_exercise_*` writer goes through the lock and cancels a queued delete of its id. | `ExerciseRepository.getCustomExercises` (the keys are gone); `_restoreCustomExercises` skips a queued or drained id. Not removed on a second device (stated limit). Tests `test/contracts/custom_exercise_delete_behavioral_test.dart`, `test/sync/custom_exercise_delete_sync_test.dart`, `test/widgets/custom_exercise_delete_sheet_test.dart`, `test/contracts/custom_exercise_switch_reads_test.dart` |
| `custom_exercise_approved_flag` (same plan, diagnose `e3b9d1`) | `approved_for_library` of a custom exercise is SERVER-OWNED. The push `_projectCustomExercise` never sends it (the row's fingerprint keeps the old content, flag included, so shipping re-pushed nothing: the `measurementFingerprintContent` precedent); `upsertCustomExercise` writes the STORED row's flag over the caller's on an existing key (the edit sheet's payload is a snapshot); `workout_write_service.dart` `adoptCloudApprovedExercises(userId, {id: cloud flag})` is the only writer of a held row's flag: under the lock, keys re-read inside it, owner checked inside it, a queued or drained id skipped, both directions, no sync fire. `_restoreCustomExercises` collects the map from every cloud row in hand BEFORE its name loop and calls it under `.timeout(customItemRequestTimeout)`. Switch `disable_custom_exercise_approved_sync` (removal OI-672), read in exactly three places. | the delete's refusal and the sheet's line (`customExerciseLocked`), the chip's APPROVED state (`collapsible_section.dart`). Test `test/sync/custom_exercise_approved_flag_test.dart` |
