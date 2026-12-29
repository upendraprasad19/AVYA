// lib/core/services/sync_flags.dart
//
// Per-domain feature flag for the SyncDomain interface migration
// (tech-debt audit 2026-05-20 / finding A6 — part-file → wrapper
// migration, B5 D7-D8 batch).
//
// Background
// ----------
// Each of the 8 part-files under `lib/core/services/sync/` historically
// hosts its own pair of `_syncX(userId)` + `_restoreX(userId)` private
// helpers. The A6 migration introduces per-domain wrapper classes
// implementing [SyncDomain] (`lib/core/services/sync_domains/*.dart`)
// that delegate to the existing helpers via public forwarders.
//
// CLAUDE.md §4.11 (gates-before-refactor) demands that any refactor
// touching a known bug class ships behind a feature flag so the legacy
// path stays reachable until the wrapper is independently smoke-tested.
// The recurring restore↔sync drift class (Test #12.8, 16/16 wrong-key
// restores) qualifies — A6 is explicitly the structural fix for it.
//
// Contract
// --------
// [SyncFlags.useDomainFor] reads a per-domain boolean from `configBox`
// at key `sync_domain_<name>` (defaulting FALSE — legacy path runs).
// Each follow-up batch can flip ONE domain on, smoke for 24h, and
// proceed to the next, never modifying the wrapper or the legacy
// helper in the same commit as the flip.
//
// Behaviour
// ---------
// All flags default FALSE on the B5 D7-D8 wrapper-landing batch. The
// wrappers and their public forwarders ship dual-path-ready; the
// SyncService fan-out continues to call the private `_syncX` /
// `_restoreX` helpers directly until a follow-up batch flips a flag.
//
// Flag flip plan (FUTURE BATCH — not this one)
// --------------------------------------------
// 1. Land all 8 wrappers (this batch — B5 D7-D8 A6 migration).
// 2. 24h smoke: build + ship; verify legacy path still runs; no new
//    telemetry events under `sync_domain_*` op_types.
// 3. Flip `streaks` first (smallest, already proven by the scaffold
//    behavioural test). Smoke 24h.
// 4. Flip remaining 7 domains in dependency order (workout_plan +
//    templates last per APK Test #14 / Bug B.1 ordering quirk).
// 5. Once all 8 flags are TRUE for 7+ days with no regressions, delete
//    the legacy `_syncX` / `_restoreX` private helpers in one batch.
//
// See diagnose-doc:
//   docs/diagnoses/2026-05-21-a6-sync-domain-full-migration-<hash>.md

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:icanbefitter/core/services/hive_service.dart';

/// Per-domain feature flag for the [SyncDomain] migration. Reads from
/// `configBox` under key `sync_domain_<name>`. All flags default FALSE
/// so the legacy fan-out path (direct `_syncX` / `_restoreX` calls on
/// the SyncService singleton) runs unchanged on every device that has
/// not had its `configBox` row flipped.
class SyncFlags {
  SyncFlags._();

  /// Canonical configBox key prefix. Concatenated with the domain
  /// [name] (matches `SyncDomain.name`) to produce the final key.
  static const String _keyPrefix = 'sync_domain_';

  /// Returns `true` if the SyncService fan-out should dispatch through
  /// the [SyncDomain] wrapper for [name], or `false` if the legacy
  /// `_syncX` / `_restoreX` private helpers should run directly.
  ///
  /// Defaults to `false` on read-miss so cold-start devices continue
  /// to exercise the legacy path until a future batch explicitly
  /// flips the flag.
  ///
  /// Safe to call before Hive has been initialised — falls back to
  /// `false` if `configBox` is not open yet (e.g. very early boot,
  /// pure unit tests without a Hive temp dir).
  static bool useDomainFor(String name) {
    try {
      final box = HiveService.instance.configBox;
      final raw = box.get('$_keyPrefix$name');
      if (raw is bool) return raw;
      return false;
    } catch (_) {
      // configBox not opened yet — legacy path is safe default.
      return false;
    }
  }

  /// Kill-switch for the OI-170 `day_of_week` derivation on RESTORE.
  ///
  /// **Opt-OUT polarity — the fix is LIVE by default.** Set
  /// `configBox['disable_day_of_week_derive'] = true` to fall back to the
  /// legacy behaviour of trusting the value the cloud transmitted.
  ///
  /// WHY OPT-OUT RATHER THAN SHIP-DARK, since §4.6 step 1 reads as
  /// "default the NEW path behind a gate". Default-OFF here would preserve a
  /// path that is KNOWN BROKEN: the push wrote Dart's 1..7 while every reader
  /// expects 0..6, so a dark default keeps every restored row's `D<n>` badge
  /// one too high — Monday of week 1 rendering `D2`, Sunday `D8`. A flag whose
  /// safe-looking default is the bug is not a safety mechanism. §4.6's actual
  /// requirement — *"old path preserved verbatim, reachable when the gate is
  /// closed"* — is satisfied exactly as written, and the repo already uses this
  /// `disable_*` polarity for `disable_triggered_deload` and its siblings.
  ///
  /// FAIL DIRECTION IS TOWARD THE FIX, deliberately. On any read failure
  /// (`configBox` not open — very early boot, or a pure unit test with no Hive
  /// temp dir) this returns TRUE and derives. Deriving is a pure function of the
  /// row's own `scheduled_date` and cannot be wrong in a way trusting the wire
  /// is not; the sibling [useDomainFor] fails toward its legacy path because
  /// there the legacy path is the proven one, which is the opposite situation.
  ///
  /// Scope, so the asymmetry is not read as an oversight: the PUSH side is
  /// deliberately NOT gated. Reverting the push would re-introduce writing 1..7
  /// to the cloud, which is the defect itself, and with the restore deriving,
  /// the transmitted value is never read — so a push kill-switch would protect
  /// nothing while doubling the branch count on a sync path.
  static bool get deriveDayOfWeekOnRestore {
    try {
      return HiveService.instance.configBox.get('disable_day_of_week_derive') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for OI-559 (re-sent error reports). Opt-OUT: the fix is live
  /// by default; `configBox['disable_telemetry_resend_fix'] = true` runs the
  /// old enqueue and drain bodies. An unreadable box means ON. It can only be
  /// set from a debug build (OI-95), so a field rollback is a revert of the
  /// merge.
  static bool get telemetryResendFixEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_telemetry_resend_fix') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the honest reload result (plan `restore-honest-result`).
  /// Opt-OUT: `configBox['disable_restore_honest_result'] = true` reports a
  /// reload with failed critical steps as a success again, with no banner and no
  /// retry. An unreadable box means ON.
  static bool get restoreHonestResultEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_restore_honest_result') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Turns off ONLY the automatic retry of a failed reload:
  /// `configBox['disable_restore_auto_retry'] = true`.
  static bool get restoreAutoRetryEnabled {
    try {
      return HiveService.instance.configBox.get('disable_restore_auto_retry') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// `configBox['disable_gentle_function_retry'] = true`: every Edge Function
  /// call is sent again after 2, 6 and 12 s, as before scale phase 2a.
  static bool get gentleFunctionRetryEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_gentle_function_retry') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// `configBox['disable_restore_no_fanout'] = true`: a slow or failing server
  /// gets the ~30 single reads of the legacy restore on top again.
  static bool get restoreNoFanoutEnabled {
    try {
      return HiveService.instance.configBox.get('disable_restore_no_fanout') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// `configBox['disable_sync_push_delay'] = true`: every write starts its push at
  /// once again, and unsent rows are not protected (scale phase 2b).
  static bool get syncPushDelayEnabled {
    try {
      return HiveService.instance.configBox.get('disable_sync_push_delay') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for batched telemetry (plan `scale1-telemetry-batching`).
  /// Opt-OUT: `configBox['disable_telemetry_batching'] = true` sends one
  /// `log-client-error` call per event again. An unreadable box means ON. It
  /// can only be set from a debug build (OI-95), so a field rollback is a
  /// revert of the merge.
  static bool get telemetryBatchingEnabled {
    try {
      return HiveService.instance.configBox.get('disable_telemetry_batching') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for OI-568 (the community pull is removed, diagnose ac8d4a).
  /// Opt-OUT polarity: the removal is live by default, so
  /// `SyncService.syncCommunityItems` returns before any request or write;
  /// `configBox['disable_community_pull_removal'] = true` runs the old pull
  /// (both legs) verbatim, which re-opens the exercise leak (the food leg stays
  /// hidden by `FoodRepository`'s read filter). An unreadable box means ON. It
  /// can only be set from a debug build (OI-95), so a field rollback is a revert
  /// of the merge. The old body is removed by its own OI.
  static bool get communityPullRemovedEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_community_pull_removal') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for programme step 4a (custom food view and edit, plan
  /// `docs/plans/custom-food-manage.md`), covering ONLY its two sync-side
  /// changes. Opt-OUT polarity: live by default. `configBox
  /// ['disable_custom_food_edit_sync'] = true` makes the push projection and the
  /// restore behave exactly as before: `_projectCustomFood` sends `approved` as
  /// stored (including `false`), `_restoreCustomFoods` dedupes by name only and
  /// stamps no `type`. The writer, the edit sheet, the duplicate-name refusal,
  /// the id rules and the coach-snapshot reader skip are local and not behind it.
  /// An unreadable box means ON. It can only be set from a debug build (OI-95),
  /// so a field rollback is a revert of the merge.
  static bool get customFoodEditSyncEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_custom_food_edit_sync') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Programme step 6a (plan `docs/plans/custom-food-values.md`, removal
  /// OI-586): a blank custom-food value is UNKNOWN (null). Opt-OUT polarity:
  /// live by default. `configBox['disable_custom_food_unknown_values'] = true`
  /// restores the old stored shape in exactly TWO places: the writer
  /// (`upsertCustomFood` coerces an unknown macro to 0 before the serving
  /// values and the share check, and `customFoodContentChanged` reads null as 0)
  /// and the push projection (`_projectCustomFood` omits a null key again). The
  /// sheet's per-serving layout and the readers are not behind it. An unreadable
  /// box means ON. It can only be set from a debug build (OI-95), so a field
  /// rollback is a revert of the merge.
  static bool get customFoodUnknownValuesEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_custom_food_unknown_values') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Programme step 6b (plan `docs/plans/custom-food-unit.md`): a custom food
  /// measured in ml. Opt-OUT polarity: live by default.
  /// `configBox['disable_custom_food_unit'] = true` restores the old stored
  /// shape in exactly TWO places: the writer (no `weight_unit` key is written,
  /// an existing stored key is left exactly as stored) and the push projection
  /// (the key is omitted, so the cloud is not cleared while engaged). The
  /// sheet's toggle and the readers are not behind it. An unreadable box means
  /// ON. Debug-set only (OI-95): a field rollback is a revert of the merge.
  static bool get customFoodUnitEnabled {
    try {
      return HiveService.instance.configBox.get('disable_custom_food_unit') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Programme step 6d-i (OI-587, plan `docs/plans/custom-food-logged-unknown.md`):
  /// a logged entry remembers which values were unknown. Opt-OUT polarity: live
  /// by default. `configBox['disable_logged_unknown_marker'] = true` stops
  /// `logMeal` from WRITING the marker (no `unknown_fields` on the entry, the
  /// item's `unknown` stripped), so an own-food log is byte-identical to the old
  /// row. It gates CREATION only: a marker already stored still displays and is
  /// kept by every copier that rebuilds a row in place (move, split, undo, edit,
  /// append). A copier that creates a NEW entry through `logMeal` (a saved-meal or
  /// recent relog) goes through the engaged branch too and loses a stored marker
  /// (pinned by a test). Read in exactly ONE place (`logMeal`). An unreadable box
  /// means ON. Debug-set only
  /// (OI-95): a field rollback is a revert of the merge. Removal: its own OI.
  static bool get loggedUnknownMarkerEnabled {
    try {
      return HiveService.instance.configBox.get('disable_logged_unknown_marker') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Programme step 4b (OI-577, plan `docs/plans/custom-food-delete.md`):
  /// deleting a custom food. Opt-OUT polarity: live by default.
  /// `configBox['disable_custom_food_delete'] = true` removes the whole
  /// feature: no "Delete food" action, `deleteCustomFood` returns a failure,
  /// no drain, no single-flight slot (the old unserialised `_syncCustomItems`
  /// body runs), no queued-id restore skip and no cancel in create / edit. An
  /// unreadable box means ON. It can only be set from a debug build (OI-95), so
  /// a field rollback is a revert of the merge. Removal: OI-583.
  static bool get customFoodDeleteEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_custom_food_delete') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Deleting a custom exercise (plan `docs/plans/custom-exercise-delete.md`).
  /// Opt-OUT polarity: live by default.
  /// `configBox['disable_custom_exercise_delete'] = true` removes the feature:
  /// no DELETE EXERCISE button, `deleteCustomExercise` returns a failure, no
  /// drain, no queued-id restore skip and no cancel in the upsert. The writer's
  /// one lock and `mustExist` are NOT behind it. An unreadable box means ON.
  /// Debug-set only (OI-95): a field rollback is a revert of the merge.
  /// Removal: its own OI.
  static bool get customExerciseDeleteEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_custom_exercise_delete') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// `approved_for_library` of a custom exercise is server-owned (plan
  /// `docs/plans/custom-exercise-delete.md`). Opt-OUT polarity: live by
  /// default. `configBox['disable_custom_exercise_approved_sync'] = true`
  /// restores the old behaviour in exactly THREE places: the push sends the
  /// flag as stored, `adoptCloudApprovedExercises` returns at once, and
  /// `upsertCustomExercise` writes the caller's flag over the stored one. An
  /// unreadable box means ON. Debug-set only (OI-95). Removal: its own OI.
  static bool get customExerciseApprovedSyncEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_custom_exercise_approved_sync') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// The custom-items pass runs one at a time, with every request bounded,
  /// while EITHER custom delete is live (the food drain and the exercise drain
  /// both need it). Both switches engaged: the old unserialised body.
  static bool get customItemsSerialised =>
      customFoodDeleteEnabled || customExerciseDeleteEnabled;

  /// Programme step 4c (OI-588, plan `docs/plans/custom-food-lock.md`): a
  /// community-approved custom food is locked. Opt-OUT polarity: live by
  /// default. `configBox['disable_custom_food_lock'] = true` restores the old
  /// behaviour in exactly FIVE places (a test pins the count): the writer's
  /// edit and the writer's delete (no refusal), `CustomFoodNotifier
  /// .isCustomFoodLocked` (the sheet opens editable), `adoptCloudApprovedFoods`
  /// (returns at once) and `_projectCustomFood` (4a's body: `approved` goes
  /// only when true). The migration is not behind it. An unreadable box means
  /// ON. Debug-set only (OI-95): a field rollback is a revert of the merge.
  /// Removal: its own OI.
  static bool get customFoodLockEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_custom_food_lock') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// OI-579 (plan `docs/plans/custom-food-adopt-cloud-edit.md`, removal OI-640):
  /// a device that HOLDS a custom food adopts the content of another device's
  /// edit when the restore reads it (never over an edit this device has not
  /// pushed), and a row the restore writes for the first time is recorded as
  /// confirmed so the device can adopt later. Opt-OUT polarity: live by default.
  /// `configBox['disable_custom_food_adopt_edit'] = true` is today's restore: a
  /// held id is skipped for content, nothing is recorded. Read in exactly TWO
  /// places (pinned by `custom_food_adopt_edit_switch_reads_test.dart`). An
  /// unreadable box means ON. Debug-set only (OI-95): a field rollback is a
  /// revert of the merge.
  static bool get customFoodAdoptEditEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_custom_food_adopt_edit') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill-switch for spec sec 5.7 L1 (day-swapper-sync-load): "never refill a
  /// rest row with workout content" in `PlanIntegrityReconciler
  /// .mergeScheduleEntry`. Opt-OUT polarity, same reasoning as
  /// [deriveDayOfWeekOnRestore] — the fix is LIVE by default; setting
  /// `configBox['disable_rest_row_refill_guard'] = true` skips the L1 guard,
  /// so a rest row CAN be refilled with stale workout content again (an
  /// escape hatch, not a safety net). It is NOT a verbatim revert: the
  /// merge-output normalizer is unswitched (spec sec 11), so a refill that
  /// brings NO exercises still comes out `type: 'rest'`. Only a refill whose
  /// snapshot row carries exercises reproduces the old workout-on-rest shape.
  static bool get restRowRefillGuardEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_rest_row_refill_guard') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill-switch for spec sec 5.7 L3: "the newer arrangement wins, per
  /// Mon-Sun week". Opt-OUT polarity. Setting
  /// `configBox['disable_swap_arrangement_merge'] = true` makes every
  /// restore/reconcile merge go through the per-entry rules only (L1 +
  /// existing) — a genuinely newer arrangement from another device will NOT
  /// override the local one until the switch is cleared.
  static bool get swapArrangementMergeEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_swap_arrangement_merge') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for spec sec 5.7 L2 (day-swapper-sync-load): "merge only
  /// what is new". Opt-OUT polarity, same shape as [restRowRefillGuardEnabled]
  /// / [swapArrangementMergeEnabled]. `true` disables BOTH L2 optimizations
  /// TOGETHER (one flag): the unchanged-week skip in `_restoreScheduleWeeks`
  /// (the whole-bundle skip before OI-530 Landing C), and the per-row write-only-if-differs
  /// check inside `PlanIntegrityReconciler.mergeScheduleBundleIntoHive`.
  /// Reverts both to Task 21's own verbatim behaviour: the merge always
  /// runs, and every processed row is unconditionally put.
  static bool get planMergeSkipWhenKnownEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_plan_merge_skip_when_known') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the per-launch restore write skip (Hermes h7F1/h7F2,
  /// diagnose f1c6b4). `_restoreWorkoutTemplates`, `_restoreUserProgress` and
  /// `_restoreUserProfile` run on EVERY launch; each now writes Hive only when
  /// the restored value differs from what is stored (compared with
  /// `SyncFingerprint.canonicalJson`, so a jsonb key reorder is not a
  /// change). `configBox['disable_restore_write_if_changed'] = true` reverts
  /// all three to an unconditional write every pass. Opt-OUT polarity, same
  /// shape as [planMergeSkipWhenKnownEnabled].
  static bool get restoreWriteIfChangedEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_restore_write_if_changed') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for OI-771 (diagnose 6d2f94): the restore of a template and of
  /// a day planned with it keeps what the cloud does not hold (rest times, a
  /// swap, a superset, the days of the week). Opt-OUT polarity, same shape as
  /// [restoreWriteIfChangedEnabled]:
  /// `configBox['disable_template_keeps_held'] = true` overwrites both with the
  /// cloud's four fields at every start, as before.
  static bool get templateKeepsHeldEnabled {
    try {
      return HiveService.instance.configBox.get('disable_template_keeps_held') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the OI-284 completed-row title heal
  /// (`CompletedTitleHealer`, run after a SUCCEEDED full restore). Opt-OUT
  /// polarity, same shape as [restoreWriteIfChangedEnabled]:
  /// `configBox['disable_completed_title_heal'] = true` makes the heal a
  /// no-op, which is byte-identical to the pre-fix restore. Plan
  /// docs/plans/swap-title-and-launch-refresh.md section 5.
  static bool get completedTitleHealEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_completed_title_heal') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the L2 custom-exercise strip (d4b8e1 Batch 0b): the
  /// one-time `L2CustomAppendRepairMigrator`, the repeat-pin strip in
  /// `WorkoutScheduleReadService._buildRepeatPins`, and the `custom_origin`
  /// stamp `ExerciseSelector._buildCustomExercise` puts on a pinned custom.
  /// Opt-OUT polarity: `configBox['disable_l2_custom_strip'] = true` skips all
  /// three, which is byte-identical to the build before the repair. With the
  /// box not open the strip stays ON.
  static bool get l2CustomStripEnabled {
    try {
      return HiveService.instance.configBox.get('disable_l2_custom_strip') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the per-account streak-decay gate (diagnose b4e7a1).
  /// Opt-OUT polarity: `configBox['disable_streak_reckon_user_gate'] = true`
  /// makes `WorkoutRepository.reckonStreakDecayAndPersist` use the pre-fix
  /// `restoreCompletedTick > 0` gate verbatim, and
  /// `DayRolloverObserver.reckonAndNotifyAfterRestore` only bump the tick.
  /// With the box not open the fix stays ON.
  static bool get streakReckonUserGateEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_streak_reckon_user_gate') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the bounded freeze-push retry (diagnose freeze-refill-sync).
  /// Opt-OUT polarity: `configBox['disable_freeze_push_attempts'] = true` makes
  /// `_retrySyncFreezesOnceAfterConflict` run its pre-fix ONE re-fetch + ONE
  /// retry. Default: up to [freezePushRetryAttempts] attempts, each re-fetching
  /// the cloud row and re-reading Hive. With the box not open the fix stays ON.
  static bool get freezePushAttemptsEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_freeze_push_attempts') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for settle-then-credit (diagnose freeze-order-d1). Opt-OUT
  /// polarity: `configBox['disable_settle_before_refill'] = true` removes the
  /// walk's cutoff and horizon rules and `refillIfNewWeek`'s deferral and
  /// settle passes, restoring the pre-batch credit-first behavior. With the box
  /// not open the rules stay ON.
  static bool get settleBeforeRefillEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_settle_before_refill') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Tests that pin the OLD on-device freeze bodies select them here (the
  /// same getter the device switch feeds) without needing the box open at
  /// setUp time. Null = read the switch.
  @visibleForTesting
  static bool? serverFreezeSettleOverrideForTests;

  /// Device switch for the server-decided streak freeze (OI-674, plan
  /// `docs/plans/streak-freeze-spend-integrity.md` 2.6). Opt-OUT polarity:
  /// `configBox['disable_server_freeze_settle'] = true` makes this device run
  /// the old local bodies (spend, credit, grant, clamp, gap reset, merge). With
  /// the box not open, or the key absent, the NEW mode is on. Read through
  /// `StreakSettle.serverMode`, which also folds in the simulation pause and a
  /// `disabled` answer from the server.
  static bool get serverFreezeSettleEnabled {
    final forced = serverFreezeSettleOverrideForTests;
    if (forced != null) return forced;
    try {
      return HiveService.instance.configBox
              .get('disable_server_freeze_settle') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Retries after the first version mismatch of a freeze push. Three is a
  /// bounded improvement over one, NOT proven sufficient: `syncFreezes` is not
  /// coalesced, so N racing pushes can each lose to N-1 winners; the next write
  /// or restore self-heals exactly as before.
  static const int freezePushRetryAttempts = 3;

  /// Kill switch for the PRO post-restore phase ensure (plan
  /// `docs/plans/2026-10-16-pro-phase-advance-ensure-current.md`, Piece A).
  /// Opt-OUT polarity: `configBox['disable_pro_phase_ensure'] = true` makes
  /// `ensureProPhaseAfterRestore` return at once, drops its events and the
  /// post-generation reckon, and removes the plan-push `.timeout`; the splash
  /// call keeps today's behavior. With the box not open the fix stays ON.
  static bool get proPhaseEnsureEnabled {
    try {
      return HiveService.instance.configBox.get('disable_pro_phase_ensure') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the phase-gated plan-window re-anchor rule (same plan,
  /// A1.8b). Opt-OUT polarity: `configBox['disable_plan_window_newer_local_guard']
  /// = true` restores `PlanWindowReanchor.resolve`'s pre-fix rule (cloud
  /// verbatim whenever the start dates differ). Its own switch, because a
  /// restore-side rule must not vanish because the ensure was turned off after a
  /// splash/card advance already happened. With the box not open the fix stays ON.
  static bool get planWindowNewerLocalGuardEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_plan_window_newer_local_guard') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the legacy restore's paging + tie-order fix (diagnose
  /// c7e2a9 / addendum A Slice B2). PostgREST clamps every response to 1000
  /// rows with HTTP 200, so the bare `workout_schedule_completions`,
  /// `user_custom_exercises` and `user_custom_foods` reads silently dropped
  /// rows past 1000, and `_fetchAllRows` ordered by ONE column, so rows tying on
  /// it could be skipped or duplicated across a page seam. With the fix on
  /// those three reads page through `_fetchAllRows` and every paged read adds
  /// its unique tie-break column; the community-catalogue pull
  /// (`syncCommunityItems`, the same offset-paging defect, not a restore; it is
  /// itself OFF by default since OI-568) takes the same `id` term. Opt-OUT polarity:
  /// `configBox['disable_restore_paging_fix'] = true` reverts every read to its
  /// pre-fix chain VERBATIM. With the box not open the fix stays ON.
  static bool get restorePagingFixEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_restore_paging_fix') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the exercise-log restore rules (plan
  /// coach-history-correctness-client U2 (a)-(d)): one live summary per
  /// (workout_log_id, exercise_id) chosen by highest set count, a rank-cut
  /// per-set join, the day taken from `workout_log_id`, and entries queued in
  /// `PendingExlogDeletes` skipped. An on-by-default emergency switch kept
  /// permanently (the oi83 precedent), not a ship-dark flag:
  /// `configBox['disable_exlog_restore_dedupe'] = true` restores the old
  /// behaviour VERBATIM (the newest-written summary wins, every per-set row, day from
  /// `completed_at`). With the box not open the rules stay ON.
  static bool get exlogRestoreDedupeEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_exlog_restore_dedupe') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the merge-safe body_measurements push (plan
  /// coach-measurement-entry-l2a U1, OI-297). On (default): the upsert body
  /// carries only the sites the device holds. `configBox[
  /// 'disable_measurement_merge_safe_push'] = true` sends the legacy body
  /// (every site and `notes`, nulls included) verbatim. The skip fingerprint is
  /// the same either way. A local configBox value, not remote config. With the
  /// box not open the merge-safe shape stays ON.
  static bool get measurementMergeSafePushEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_measurement_merge_safe_push') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the exercise-log delete drain (plan
  /// coach-history-correctness-client U4). On: one filtered UPDATE per queued
  /// delete -- every set count, only versions with `completed_at <=` the
  /// delete time ("the newest action wins"). `configBox['disable_exlog_allcount_drain']
  /// = true` falls back to the old same-count tombstone upsert VERBATIM.
  /// Dev-panel only (no RemoteConfig, OI-95), the oi83 precedent. With the box
  /// not open the new drain stays ON.
  static bool get exlogAllCountDrainEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_exlog_allcount_drain') !=
          true;
    } catch (_) {
      return true;
    }
  }


  /// Kill switch for the exercise-log migrator's skip of an UNCHANGED canonical
  /// row (plan sync-storm-first-sweep W1, diagnose restored-device-resends-
  /// history). On: a single canonical row whose recomputed aggregates equal the
  /// stored row is left alone, so the fingerprint the restore recorded survives.
  /// `configBox['disable_exlog_migrator_skip_unchanged'] = true` rewrites every
  /// group with `updated_at_ms = now`, verbatim. With the box not open the skip
  /// stays ON. Only matters before a device's first migrator run: the migrator
  /// is one-shot (`exlog_key_migration_v8`), so afterwards reverting means
  /// clearing that flag.
  static bool get exlogMigratorSkipUnchangedEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_exlog_migrator_skip_unchanged') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for reading the cloud before the first push of a log this
  /// device made (OI-393, plan docs/plans/second-device.md).
  /// `configBox['disable_exlog_add_to_cloud'] = true` pushes it as it is, as
  /// before. With the box not open the rule stays ON.
  static bool get exlogAddToCloudEnabled {
    try {
      return HiveService.instance.configBox.get('disable_exlog_add_to_cloud') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for restoring a workout only with all its sets (OI-782, plan
  /// docs/plans/lost-sets.md). `configBox['disable_exlog_keep_sets'] = true`
  /// stores the totals of a log whose sets did not come, as before. With the box
  /// not open the rule stays ON.
  static bool get exlogKeepSetsEnabled {
    try {
      return HiveService.instance.configBox.get('disable_exlog_keep_sets') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// OI-532 kill switch (plan docs/plans/oi532-sched-restore-unpushed-swap.md
  /// 5.6). On: `_restoreScheduledWorkouts` leaves a date with an unpushed local
  /// day swap alone, and the schedule push keeps such a date unconfirmed while
  /// it omits its template link. `configBox['disable_sched_unpushed_swap_guard']
  /// = true` restores both paths verbatim. With the box not open the guard
  /// stays ON.
  static bool get schedUnpushedSwapGuardEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_sched_unpushed_swap_guard') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// OI-287 kill switch (plan docs/plan-reviews/oi287-swap-allowance-read.md
  /// C4). On: `DaySwapAllowance.refreshFromServer` reads the account's swap
  /// counts on launch restore, sign-in restore and app resume.
  /// `configBox['disable_day_swap_allowance_read'] = true` makes every such
  /// read a no-op (the phone copy is then corrected only by its own swaps'
  /// replies, as before). With the box not open the read stays ON.
  static bool get daySwapAllowanceReadEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_day_swap_allowance_read') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the incremental `SyncSkipIndex` flush (plan
  /// sync-storm-first-sweep W2). On: every `kSkipIndexFlushEvery` confirmed
  /// rows are persisted while the pass runs. `configBox[
  /// 'disable_skip_index_incremental_flush'] = true` persists only at `commit`,
  /// verbatim. With the box not open the flush stays ON.
  static bool get skipIndexIncrementalFlushEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_skip_index_incremental_flush') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for postponing the first full sweep on a device that was empty
  /// at its first launch (plan sync-storm-first-sweep W3). On: the durable
  /// `fresh_device_<userId>` marker is written and honoured. `configBox[
  /// 'disable_first_sweep_postpone'] = true` writes no marker and runs the
  /// sweep exactly as before. With the box not open the postponement stays ON.
  static bool get firstSweepPostponeEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_first_sweep_postpone') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for sending a new account's plan when onboarding ends and, at
  /// launch, when the cloud holds no plan row (diagnose 9b4e27). `configBox[
  /// 'disable_new_plan_push'] = true` leaves the plan to the daily sweep, as
  /// before. With the box not open the send stays ON.
  static bool get newPlanPushEnabled {
    try {
      return HiveService.instance.configBox.get('disable_new_plan_push') != true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the record of the days AVYA was opened (diagnose 7d1a04).
  /// `configBox['disable_open_day_record'] = true` records and sends nothing.
  /// With the box not open the record stays ON.
  static bool get openDayRecordEnabled {
    try {
      return HiveService.instance.configBox.get('disable_open_day_record') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for what Home shows for the coming days, sent to the server
  /// (first month 2a-1). `configBox['disable_day_cards'] = true` sends nothing.
  static bool get dayCardsEnabled {
    try {
      return HiveService.instance.configBox.get('disable_day_cards') != true;
    } catch (_) {
      return true;
    }
  }

  /// Kill switch for the cloud copy of the session changes store (OI-718).
  /// `configBox['disable_session_changes_sync'] = true` stops its push and its
  /// restore; the store on the device is unaffected, and the restore stays owed
  /// until it is switched back. With the box not open the copy stays ON.
  static bool get sessionChangesSyncEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_session_changes_sync') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// `configBox['disable_single_launch_restore'] = true`: an app start reads the
  /// same tables twice again (`checkAndSync` beside `/restoring`), and a second
  /// full reload runs beside a first one.
  static bool get singleLaunchRestoreEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_single_launch_restore') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// `configBox['disable_launch_restore_tells_screens'] = true`: a launch
  /// restore that runs without the full reload ends in silence again (OI-728).
  static bool get launchRestoreTellsScreensEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_launch_restore_tells_screens') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// `configBox['disable_ask_once'] = true`: the rank check and the end of a
  /// restore (subscription) ask the server again at every trigger of an app
  /// start (scale phase 4b).
  static bool get askOnceEnabled {
    try {
      return HiveService.instance.configBox.get('disable_ask_once') != true;
    } catch (_) {
      return true;
    }
  }

  /// `configBox['disable_own_logs_back_marks'] = true`: whether a user's own
  /// logs are on the phone is the streak's question again, a restore writes no
  /// marks and asks for no boxes of its own, and a sign-in shares a restore that
  /// began before a sign-out (OI-744).
  static bool get ownLogsBackMarksEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_own_logs_back_marks') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Test-only setter. Production callers MUST NOT toggle flags in
  /// code — they flip via `configBox.put` from a one-shot migration
  /// or remote-config write only.
  static Future<void> debugSetForTests(String name, bool value) async {
    final box = HiveService.instance.configBox;
    await box.put('$_keyPrefix$name', value);
  }

  /// Test-only — clears every per-domain flag to the legacy default.
  static Future<void> debugResetAllForTests() async {
    final box = HiveService.instance.configBox;
    final keys = box.keys
        .whereType<String>()
        .where((k) => k.startsWith(_keyPrefix))
        .toList();
    for (final k in keys) {
      await box.delete(k);
    }
  }
}
