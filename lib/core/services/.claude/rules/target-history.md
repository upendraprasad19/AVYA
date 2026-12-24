---
paths:
  - "target_history_service.dart"
  - "body_fat_default_healer.dart"
  - "phase_progress_reconciler.dart"
  - "legacy_goal_healer.dart"
  - "sync/sync_profile.dart"
  - "sync_domains/profile_sync_domain.dart"
  - "sync_service.dart"
  - "sync_flags.dart"
  - "day_rollover_service.dart"
---

# History of the nutrition targets

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `nutrition_target_history` (2026-11-25, `docs/plans/nutrition-history.md`) | `target_history_service.dart` `TargetHistoryService.reconcile`, the writer that RECORDS into `userBox['target_history']` (list, oldest first, of `{from, calories, protein, carbs, fat, strategy, at_ms}`: the EFFECTIVE targets from `resolveNutritionTargets`, `lib/core/utils/nutrition_targets_resolver.dart`; water is not recorded). Synchronous on purpose (read, compute, `put` with no `await` between), never throws, writes nothing with no open user session, under the kill switch `configBox['disable_target_history']`, or for a profile that only resolves to the hard-coded fallback. A same-day entry is replaced, also when it equals the entry before it (the cloud merge cannot delete); capped at 400. Triggers: `ProfileWriteService._afterPut` after EACH profile put (restore-class `skipSync` writes included), `DayRolloverObserver._doRolloverWithRef` after the date is stored, `reckonAndNotifyAfterRestore` before the tick bump, and the History screen on open (`NutritionRepository.reconcileTargetHistory`). A NEW writer of `userBox['profile']` that changes a target must go through `ProfileWriteService` or call `reconcile` itself. **Cloud backup (`docs/plans/target-history-cloud.md`):** `SyncService.pushTargetHistory` (last step of `_syncUserProfile` after a SUCCESSFUL upsert, and the sign-out teardown) sends the list through the `merge_target_history` function (migration 190: union by `from`, the greatest (`at_ms`, calories, protein, carbs, fat, strategy) wins, newest 400; never a column upsert, class `e4a1b7`); memory `userBox['target_history_pushed']` = `'<fingerprint>|<IST day>'`, written only when the function returned `true`; failure op type `upsert_target_history`. `_restoreUserProfile` takes `target_history` OUT of the cloud row always and calls the second writer `TargetHistoryService.adoptFromCloud` (same rule, `mergedHistories`) BEFORE the profile write. The list is never a field of `userBox['profile']`: every cloud-to-profile merge calls `TargetHistoryService.stripFromProfile` (`_restoreUserProfile`, `mergeCloudProfileWithTargets`). Kill switch `configBox['disable_target_history_cloud']`. | `TargetHistoryService.read` / `targetFor` (a day before the first entry reads it as `assumed`) -> `nutritionHistoryProvider`. Tests `test/contracts/nutrition_target_history_writer_to_reader_test.dart`, `test/sync/target_history_cloud_sync_test.dart`, `test/sql/target_history_merge_local.sh`; T2 in `day_rollover_provider_invalidation_behavioral_test.dart`. |
