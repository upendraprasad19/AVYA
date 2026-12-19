import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/services/error_telemetry.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/services/target_history_service.dart';
import '../../../core/utils/ist_date.dart';
import 'goal_change_stamp.dart';
import 'goal_change_stamp_flag.dart';

/// Single canonical writer for the `userBox['profile']` map.
///
/// Tech-debt audit 2026-05-20 finding A4: prior to this service, the
/// profile map was mutated in 7 sites scattered across auth, home,
/// ai_coach, workout_schedule_service, sync_profile, user_repository
/// and tool_dispatcher. There was no chokepoint to enforce future
/// invariants (BMR recompute on weight change, badge revalidation on
/// goal change, IST stamping of `updated_at`, sync fan-out).
///
/// Same architectural shape as [WorkoutWriteService] /
/// [NutritionWriteService] / [HealthWriteService] per docs/architecture/sync.md
/// "Source of Truth Rules". Profile is a single-keyed Hive entry
/// (`userBox['profile']`), so the mutex is global rather than
/// per-(date, exerciseName).
///
/// Every public method:
///   1. Acquires the singleton mutex so concurrent goal/weight/profile
///      edits merge serially instead of racing on read-modify-write.
///   2. Stamps `updated_at` (the UTC instant, ISO-8601 with Z) on the resulting map.
///   3. Performs the single `userBox.put('profile', ...)`.
///   4. Fires `SyncService.syncProfileNow(userId)` fire-and-forget
///      so the upstream user_profile row stays current (skipped when
///      no authenticated user OR when [skipSync] is true — used by
///      restore-class writes that should NOT push back to cloud).
///   5. On exception: `ErrorTelemetry.recordNonFatal` with reason
///      `profile_write_service_<method>`.
class ProfileWriteService {
  ProfileWriteService._();
  static final ProfileWriteService instance = ProfileWriteService._();

  /// Singleton mutex serialising every profile mutation. The profile
  /// map is single-keyed in Hive (`userBox['profile']`), so concurrent
  /// callers (e.g. AI coach goal change + home weight tile firing
  /// within a few milliseconds) MUST queue rather than racing on the
  /// read-modify-write cycle.
  Completer<void>? _lock;

  // ─────────────────────────────────────────────────────────────
  //  Public API
  // ─────────────────────────────────────────────────────────────

  /// Full-shape replace. Use when the caller already constructed the
  /// canonical profile map (post-sign-in cloud merge, brand-new user
  /// stub creation). [profile] is written verbatim except for the
  /// `updated_at` stamp this service applies and, while
  /// `enable_goal_change_stamp` is on, the goal-change stamp ([_stamped]): a
  /// stored `goal_changed_at` survives this replace, and a changed goal sets it.
  ///
  /// [skipSync] = true is reserved for restore-class callers (cloud
  /// → Hive hydration) that must NOT re-push to cloud — otherwise we
  /// create a sync loop. Default false.
  Future<void> updateProfile(
    Map<String, dynamic> profile, {
    bool skipSync = false,
  }) async {
    await _withLock(() async {
      try {
        final stamped = _stamped(
          Map<String, dynamic>.from(profile),
          () => HiveService.instance.userBox.get('profile'),
        );
        stamped['updated_at'] = nowWall().toUtc().toIso8601String();
        await HiveService.instance.userBox.put('profile', stamped);
        _afterPut();
        if (!skipSync) _fireSync();
      } catch (e, st) {
        debugPrint('[ProfileWriteService.updateProfile] $e\n$st');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'profile_write_service_update_profile'));
        rethrow;
      }
    });
  }

  /// Partial merge over the existing profile map. Keys in [patch]
  /// overwrite existing keys; keys absent from [patch] survive.
  ///
  /// If no existing profile is present, [patch] becomes the new
  /// profile (callers should usually call [updateProfile] for the
  /// brand-new-user case so they own the full shape — but we don't
  /// fight them on it here).
  Future<void> patchProfile(Map<String, dynamic> patch) async {
    await _withLock(() async {
      try {
        final box = HiveService.instance.userBox;
        final existing = box.get('profile');
        final base = existing is Map
            ? Map<String, dynamic>.from(existing)
            : <String, dynamic>{};
        final merged = _stamped(<String, dynamic>{...base, ...patch}, () => existing);
        merged['updated_at'] = nowWall().toUtc().toIso8601String();
        await box.put('profile', merged);
        _afterPut();
        _fireSync();
      } catch (e, st) {
        debugPrint('[ProfileWriteService.patchProfile] $e\n$st');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'profile_write_service_patch_profile'));
        rethrow;
      }
    });
  }

  /// Decide-and-write under the profile lock (Unit 3B, `LegacyGoalHealer`).
  ///
  /// Inside [_withLock]: [stillOwner] runs FIRST (before the box is touched: `HiveService.userBox` throws a
  /// `StateError` on an auth / Hive owner disagreement); false returns false and writes nothing. Then the current
  /// profile is re-read and handed to [build] (synchronous); a null patch returns false and writes nothing; otherwise
  /// the patch is merged exactly as [patchProfile] merges it (`updated_at` stamped) and the normal fire-and-forget
  /// profile push follows, outside the lock. Returns true when it wrote. A caller whose decision depends on the stored
  /// value uses this rather than read-then-[patchProfile], so a write that lands in between cannot be overwritten
  /// with a decision made on the old value.
  Future<bool> patchProfileWith(
    Map<String, dynamic>? Function(Map<String, dynamic> current) build, {
    required bool Function() stillOwner,
  }) async {
    var wrote = false;
    await _withLock(() async {
      try {
        final injected = debugFailNextPatchWith;
        if (injected != null) {
          debugFailNextPatchWith = null;
          throw injected;
        }
        if (!stillOwner()) return;
        final box = HiveService.instance.userBox;
        final existing = box.get('profile');
        final base = existing is Map ? Map<String, dynamic>.from(existing) : <String, dynamic>{};
        final patch = build(Map<String, dynamic>.unmodifiable(base));
        if (patch == null) return;
        final merged = _stamped(<String, dynamic>{...base, ...patch}, () => existing);
        merged['updated_at'] = nowWall().toUtc().toIso8601String();
        await box.put('profile', merged);
        _afterPut();
        wrote = true;
      } catch (e, st) {
        debugPrint('[ProfileWriteService.patchProfileWith] $e\n$st');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'profile_write_service_patch_profile_with'));
        rethrow;
      }
    });
    if (wrote) _fireSync();
    return wrote;
  }

  /// Single-field convenience. Equivalent to
  /// `patchProfile({field: value})` but communicates intent at
  /// call-site for the common case of one goal / one weight change.
  Future<void> updateField(String field, dynamic value) async {
    await patchProfile(<String, dynamic>{field: value});
  }

  // ─────────────────────────────────────────────────────────────
  //  Internals
  // ─────────────────────────────────────────────────────────────

  /// Test seam (Unit 3B B-pass): called once each time a write fires the profile push, before the signed-in check
  /// (tests have no Supabase user, so the push itself is a no-op there).
  @visibleForTesting
  static void Function()? debugOnFireSync;

  /// Test seam (OI-348 B9, e9a6c1): holds the profile write lock until
  /// [release] completes, so a test can observe the UI while a queued write
  /// has NOT landed yet. Production never calls it.
  @visibleForTesting
  Future<void> debugHoldLockUntil(Future<void> release) =>
      _withLock(() => release);

  /// Test seam (OI-348 B-pass B9 F1): the NEXT [patchProfileWith] throws this
  /// inside its own try, so its real report-and-rethrow path runs, then the
  /// seam clears itself. Production never sets it.
  @visibleForTesting
  Object? debugFailNextPatchWith;

  /// Test seam (AS1b2): the NEXT [_stamped] throws this inside its own belt, so
  /// the "a failing stamp rule never fails a profile write" path runs, then the
  /// seam clears itself. Production never sets it.
  @visibleForTesting
  Object? debugFailNextGoalStamp;

  /// The goal-change stamp (AS1b2, OI-306; rule `goal_change_stamp.dart`),
  /// applied to the map about to be written, under the lock.
  ///
  /// OFF (`enable_goal_change_stamp`, the default until the flip): returns
  /// [next] itself and never calls [readStored], so the write is the one this
  /// service made before the stamp existed.
  ///
  /// ON: the stored profile is read OUTSIDE the belt (where that read throws,
  /// the put would throw too, and the caller's own catch reports once and
  /// rethrows, as before); the rule then decides the one key. The rule is
  /// total; the belt only makes sure a failure in it can never fail a profile
  /// write (the caller's map is written as it came, one report).
  Map<String, dynamic> _stamped(
    Map<String, dynamic> next,
    Object? Function() readStored,
  ) {
    if (!GoalChangeStampFlag.enabled) return next;
    final stored = readStored();
    try {
      final injected = debugFailNextGoalStamp;
      if (injected != null) {
        debugFailNextGoalStamp = null;
        throw injected;
      }
      return withGoalChangeStamp(stored is Map ? stored : null, next, nowWall());
    } catch (e, st) {
      debugPrint('[ProfileWriteService._stamped] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'profile_write_service_goal_stamp'));
      return next;
    }
  }

  /// Runs after EVERY profile put (restore-class `skipSync` writes included):
  /// records the nutrition targets now in force in the target history
  /// (`TargetHistoryService`, plan nutrition-history T1). Synchronous and
  /// self-guarded: it never throws, so it can neither fail this write nor
  /// hold the profile lock.
  void _afterPut() => TargetHistoryService.reconcile();

  /// Fire SyncService.syncProfileNow if we have a logged-in user.
  /// Fire-and-forget per docs/architecture/sync.md — Hive write already succeeded
  /// so a cloud push failure must not flip the local mutation's
  /// success bit.
  void _fireSync() {
    debugOnFireSync?.call();
    final userId = SupabaseService.instance.currentUser?.id;
    if (userId == null || userId.isEmpty) return;
    unawaited(SyncService.instance.syncProfileNow(userId));
  }

  Future<void> _withLock(Future<void> Function() op) async {
    while (_lock != null) {
      try {
        await _lock!.future;
      } catch (_) {/* swallowed; holder will release */}
    }
    final c = Completer<void>();
    _lock = c;
    try {
      await op();
    } finally {
      _lock = null;
      if (!c.isCompleted) c.complete();
    }
  }
}
