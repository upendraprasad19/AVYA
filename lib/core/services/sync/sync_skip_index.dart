// lib/core/services/sync/sync_skip_index.dart
//
// One skip mechanism for every history push in the sync layer
// (docs/superpowers/specs/2026-09-26-day-swapper-design.md §5.9, plan D4/D13).
//
// A row is pushed only when its fingerprint differs from the fingerprint of
// the last push that was CONFIRMED. The helper owns the try/catch around the
// push, so a domain loop cannot record a row as sent after a swallowed
// failure — the gap docs/architecture/sync.md documents for the old
// count-based gate. Gate G1 (scripts/check_sync_hash_skip_atomicity.dart)
// requires every history write in the sync layer to sit inside
// pushIfChanged, and requires every `*_payload_hash_index` literal to live
// in THIS file.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:uuid/uuid.dart';

/// Where a domain's index lives: always the user-scoped box that holds the
/// domain's rows (HiveUserSession.userScopedBoxRoots), so the per-user box
/// file is the namespace and sign-out / account swap / DPDP clear it.
enum SyncSkipBox { workout, nutrition, health, custom }

/// Every history domain with a skip index. `sched`, `exlog` and `nlog` keep
/// the index keys and kill-switch names they shipped with (H1b / OI-204), so
/// their stored fingerprints stay valid after the update.
enum SyncSkipDomain {
  sched('sync_sched_payload_hash_index', 'disable_sched_hash_skip',
      'upsert_scheduled_workout', SyncSkipBox.workout),
  exlog('sync_exlog_payload_hash_index', 'disable_exlog_hash_skip',
      'upsert_exercise_log', SyncSkipBox.workout),
  nlog('sync_nlog_payload_hash_index', 'disable_nlog_hash_skip',
      'upsert_nutrition_log', SyncSkipBox.nutrition),
  wlog('sync_wlog_payload_hash_index', 'disable_wlog_hash_skip',
      'upsert_workout_log', SyncSkipBox.workout),
  completion('sync_completion_payload_hash_index',
      'disable_completion_hash_skip', 'upsert_schedule_completion',
      SyncSkipBox.workout),
  template('sync_template_payload_hash_index', 'disable_template_hash_skip',
      'upsert_workout_template', SyncSkipBox.workout),
  streak('sync_streak_payload_hash_index', 'disable_streak_hash_skip',
      'upsert_streak', SyncSkipBox.health),
  water('sync_water_payload_hash_index', 'disable_water_hash_skip',
      'upsert_water_log', SyncSkipBox.health),
  steps('sync_steps_payload_hash_index', 'disable_steps_hash_skip',
      'upsert_daily_steps', SyncSkipBox.health),
  urine('sync_urine_payload_hash_index', 'disable_urine_hash_skip',
      'upsert_urine_color_log', SyncSkipBox.health),
  sleep('sync_sleep_payload_hash_index', 'disable_sleep_hash_skip',
      'upsert_sleep_log', SyncSkipBox.health),
  weight('sync_weight_payload_hash_index', 'disable_weight_hash_skip',
      'upsert_weight_log', SyncSkipBox.health),
  measurement('sync_measurement_payload_hash_index',
      'disable_measurement_hash_skip', 'upsert_body_measurement',
      SyncSkipBox.health),
  readiness('sync_readiness_payload_hash_index', 'disable_readiness_hash_skip',
      'upsert_readiness_daily', SyncSkipBox.health),
  savedMeal('sync_saved_meal_payload_hash_index', 'disable_saved_meal_hash_skip',
      'upsert_saved_meal', SyncSkipBox.nutrition),
  // OI-348 Landing 1a-ii: the new-mode nutrition slot push (one row per slot,
  // `<date> <meal>`). The legacy `nlog` index is never written by it.
  nslot('sync_nslot_payload_hash_index', 'disable_nslot_hash_skip',
      'sync_nslot_put', SyncSkipBox.nutrition),
  customItem('sync_custom_item_payload_hash_index',
      'disable_custom_item_hash_skip', 'sync_custom_items', SyncSkipBox.custom),
  // OI-530 Landing B: one row per IST Mon-Sun week (`user_schedule_weeks`, row
  // key = the week's Monday `YYYY-MM-DD`) and the one plan row + manifest
  // (`user_workout_plan`, row key [SchedWeekRows.planRowKey]). Written by every
  // plan push since Landing C (the switch is gone).
  schedWeek('sync_sched_week_payload_hash_index', 'disable_sched_week_hash_skip',
      'upsert_schedule_week', SyncSkipBox.workout),
  planRow('sync_plan_row_payload_hash_index', 'disable_plan_row_hash_skip',
      'upsert_workout_plan_row', SyncSkipBox.workout),
  // AS1c session changes (OI-718): one row per Active Workout session
  // (`user_session_changes`, row key = the session's id).
  sessionChanges('sync_session_changes_payload_hash_index',
      'disable_session_changes_hash_skip', 'upsert_session_changes',
      SyncSkipBox.workout);

  const SyncSkipDomain(this.indexKey, this.killSwitchKey, this.opType, this.box);

  /// Hive key of the `{rowKey: fingerprint}` map, in [box].
  final String indexKey;

  /// configBox flag; `true` restores the unconditional sweep for this domain.
  final String killSwitchKey;

  /// Telemetry op type for a failed push (the domain's existing primary one).
  final String opType;
  final SyncSkipBox box;
}

/// workoutBox keys of RETIRED skip-index domains: no writer and no reader, but
/// an older build may have stored one. [SyncSkipIndex.clearAll] deletes them
/// (not counted in `cleared`, a throw counts in `failed`), so the next
/// `sync_epoch` bump or sim reset still removes the value.
///
/// `sync_plan_payload_hash_index`: the old plan-bundle fingerprint
/// (`SyncSkipDomain.plan`, row `bundle`), retired at OI-530 Landing D; the
/// bundle itself (`user_progress.plan_json`) has had no writer since Landing C.
const List<String> kRetiredSkipIndexKeys = <String>[
  'sync_plan_payload_hash_index',
];

/// UUID v5 over canonical JSON — the same primitive and namespace as
/// `SyncService._deterministicId`.
class SyncFingerprint {
  SyncFingerprint._();

  static const Uuid _uuid = Uuid();
  static const String _namespace = '6ba7b810-9dad-11d1-80b4-00c04fd430c8';

  static String ofCanonical(String canonical) => _uuid.v5(_namespace, canonical);

  /// Fingerprint of [value] with map keys sorted at every depth. A jsonb
  /// round-trip reorders keys; this makes the fingerprint survive it.
  static String of(Object? value) => ofCanonical(canonicalJson(value));

  static String canonicalJson(Object? value) => jsonEncode(_canon(value));

  static Object? _canon(Object? v) {
    if (v is Map) {
      final entries = v.entries.toList()
        ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
      return <String, Object?>{
        for (final e in entries) e.key.toString(): _canon(e.value),
      };
    }
    if (v is Iterable) return v.map(_canon).toList();
    if (v is DateTime) return v.toUtc().toIso8601String();
    return v;
  }
}

typedef SyncSkipFailureReporter = void Function(
    String opType, Object error, StackTrace stack);

/// sync-storm-first-sweep W2 — how many confirmed pushes a pass accumulates
/// before it writes them to Hive. Before this, confirmations were persisted only
/// by [SyncSkipIndex.commit] at the END of a pass, so a retry, a reload, a killed
/// app or an owner abort redid the whole pass.
const int kSkipIndexFlushEvery = 25;

class SyncSkipIndex {
  SyncSkipIndex({
    required Box<dynamic> box,
    required this.domain,
    required this.disabled,
    required bool Function() ownerChangedNow,
    required SyncSkipFailureReporter reportFailure,
    this.forcePushKeys = const <String>{},
    int flushEvery = kSkipIndexFlushEvery,
  })  : _box = box,
        _ownerChangedNow = ownerChangedNow,
        _reportFailure = reportFailure,
        _flushEvery = flushEvery,
        _flushOn = flushEnabledResolver() && !disabled,
        _stored = readIndex(box, domain.indexKey);

  /// Kill-switch seam for the incremental flush (`disable_skip_index_incremental_
  /// flush`, [SyncFlags.skipIndexIncrementalFlushEnabled]). Hive-free unit tests
  /// fall back to enabled; a test may assign a closure and must restore this
  /// default afterwards.
  @visibleForTesting
  static bool Function() flushEnabledResolver = _flushEnabledDefault;
  static bool _flushEnabledDefault() =>
      SyncFlags.skipIndexIncrementalFlushEnabled;

  final SyncSkipDomain domain;

  /// The kill switch (or a domain-specific extra condition) is on.
  final bool disabled;

  /// Rows pushed even when their fingerprint matches the stored one, and
  /// recorded normally afterwards. For a self-heal that knows the cloud
  /// copy of THESE rows is gone although this phone confirmed it once (the
  /// scheduled_workouts FK recovery re-pushing one template). Deliberately
  /// NOT [disabled]: a disabled index deletes itself at [commit], which would
  /// re-push every row of the domain on the next pass. B-pass R1-F1.
  final Set<String> forcePushKeys;

  final Box<dynamic> _box;
  final bool Function() _ownerChangedNow;
  final SyncSkipFailureReporter _reportFailure;
  final Map<String, String> _stored;
  final int _flushEvery;

  /// Decided once at construction: switch not engaged AND the index is not
  /// [disabled]. When false nothing below is ever recorded as pending and the
  /// pass is byte-identical to the pre-W2 one.
  final bool _flushOn;

  /// W2 — confirmations / removals not yet written to the box. Kept in step with
  /// [_confirmed] / [_forgotten] (a key is in at most one of the two).
  final Map<String, String> _pendingConfirm = <String, String>{};
  final Set<String> _pendingForget = <String>{};
  int _sinceFlush = 0;
  bool _flushErrorReported = false;

  /// L1a-3 (D5a): THIS pass's own deltas against the stored index. [commit]
  /// applies only these to a fresh re-read of the box, so two overlapping
  /// passes never overwrite each other's confirmations with a stale snapshot.
  /// A key is in at most one of the two. Skipped keys are in neither.
  final Map<String, String> _confirmed = <String, String>{};
  final Set<String> _forgotten = <String>{};
  bool _aborted = false;

  /// D13 no-flood: the fingerprint catch runs per ROW, so only the FIRST
  /// fingerprint failure of this instance's pass is reported to
  /// ErrorTelemetry.
  int _fingerprintFailures = 0;

  int pushed = 0;
  int skipped = 0;
  int failed = 0;
  int unconfirmed = 0;

  /// Distinct opTypes already reported to [_reportFailure] THIS pass (mirror
  /// gap fix, F1 round 2). `failed == 1` alone is wrong for a shared index
  /// like `customItem`, which passes a different [opType] override per call:
  /// an exercise-upsert failure followed by a food-upsert failure in the
  /// SAME pass are two DISTINCT opTypes, and both must be reported once
  /// each -- but a domain with only one opType (the common case) must keep
  /// reporting exactly once per pass, exactly as before. Reset happens
  /// naturally: this field lives on the instance, and a new SyncSkipIndex is
  /// constructed per pass (same lifetime as [failed] itself).
  final Set<String> _reportedOpTypes = <String>{};

  /// True once the live account differs from the pass's owner. The domain
  /// loop should stop; nothing more is pushed or recorded.
  bool get aborted => _aborted;

  /// Pushes [rowKey] unless its fingerprint equals the last confirmed one.
  /// Returns true when the row is confirmed in the cloud after this call.
  ///
  /// [opType] overrides [SyncSkipDomain.opType] for THIS call's failure
  /// report only (Task 17 fix round 1, F1) -- a domain that shares one
  /// index across several underlying tables (e.g. `customItem` for both
  /// `user_custom_exercises` and `user_custom_foods`) would otherwise report
  /// every push failure under the same generic string, indistinguishable
  /// from each other AND from the domain's own whole-function catch-all.
  /// Every other domain omits it and keeps reporting under `domain.opType`
  /// exactly as before.
  Future<bool> pushIfChanged(
    String rowKey,
    String Function() fingerprint,
    Future<bool> Function() push, {
    String? opType,
  }) async {
    if (_aborted) return false;
    if (_ownerChangedNow()) {
      _aborted = true;
      return false;
    }
    String? fp;
    if (!disabled) {
      try {
        fp = fingerprint();
      } catch (e, st) {
        fp = null; // fail open: push, never record
        debugPrint('[SyncSkipIndex] ${domain.name} fingerprint $rowKey: $e');
        _fingerprintFailures++;
        if (_fingerprintFailures == 1) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'sync_skip_fingerprint_${domain.name}'));
        }
      }
      if (fp != null &&
          !forcePushKeys.contains(rowKey) &&
          _stored[rowKey] == fp) {
        skipped++;
        return true;
      }
    }
    final bool confirmed;
    try {
      confirmed = await push();
    } catch (e, st) {
      failed++;
      final dropped = _forget(rowKey);
      // Report once per DISTINCT opType per pass, not just the first
      // failure overall (mirror gap fix, F1 round 2) -- a shared index
      // (customItem) can see two different opType overrides fail in one
      // pass, and both must surface; a single-opType domain still reports
      // exactly once, since `add` returns false on the second occurrence.
      final op = opType ?? domain.opType;
      if (_reportedOpTypes.add(op)) _reportFailure(op, e, st);
      if (dropped && _flushOn) await _countFlushEvent();
      return false;
    }
    if (_ownerChangedNow()) {
      _aborted = true;
      return false;
    }
    if (!confirmed) {
      unconfirmed++;
      if (_forget(rowKey) && _flushOn) await _countFlushEvent();
      return false;
    }
    pushed++;
    if (fp != null) {
      _stored[rowKey] = fp;
      _confirmed[rowKey] = fp;
      _forgotten.remove(rowKey);
      if (_flushOn) {
        _pendingConfirm[rowKey] = fp;
        _pendingForget.remove(rowKey);
        await _countFlushEvent();
      }
    }
    return true;
  }

  /// Drops [rowKey]'s stored fingerprint. Returns true when one WAS stored, i.e.
  /// when the drop changes what a later pass would skip (only then does it count
  /// toward the incremental flush: a failed push of a never-stored row changes
  /// nothing durable).
  bool _forget(String rowKey) {
    final hadStored = _stored.remove(rowKey) != null;
    _confirmed.remove(rowKey);
    _forgotten.add(rowKey);
    if (_flushOn) {
      _pendingConfirm.remove(rowKey);
      _pendingForget.add(rowKey);
    }
    return hadStored;
  }

  /// W2 — one durable state change (a confirmed push, or the drop of a stored
  /// fingerprint). Every [_flushEvery] of them writes the pending sets, so a
  /// killed pass keeps both what it confirmed AND what it found stale (a
  /// dropped fingerprint matters when the row's content later reverts).
  Future<void> _countFlushEvent() async {
    if (++_sinceFlush < _flushEvery) return;
    _sinceFlush = 0;
    await _flush();
  }

  /// W2 — writes the confirmations and removals accumulated since the last
  /// flush into a fresh re-read of the box, never the construction-time
  /// snapshot: an overlapping pass may have confirmed other rows since. Same
  /// rule as [commit]: no await between the read and the put. It never prunes
  /// (that stays in [commit], which knows the live keys). A failed put keeps the
  /// pending sets (the next flush or [commit] carries them), costs one extra
  /// push at worst — never a false skip — and is reported once per instance.
  Future<void> _flush() async {
    if (_ownerChangedNow()) return;
    if (_pendingConfirm.isEmpty && _pendingForget.isEmpty) return;
    try {
      final read = readIndex(_box, domain.indexKey);
      final next = Map<String, String>.from(read)
        ..removeWhere((k, _) => _pendingForget.contains(k))
        ..addAll(_pendingConfirm);
      final unchanged = next.length == read.length &&
          next.entries.every((e) => read[e.key] == e.value);
      if (!unchanged) await _box.put(domain.indexKey, next);
      _pendingConfirm.clear();
      _pendingForget.clear();
    } catch (e, st) {
      debugPrint('[SyncSkipIndex] ${domain.name} flush: $e');
      if (!_flushErrorReported) {
        _flushErrorReported = true;
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_skip_flush_${domain.name}'));
      }
    }
  }

  /// Persists the index once per pass: prunes rows not in [liveKeys] and
  /// writes Hive only when something changed. Writes nothing after an
  /// ownership change. A disabled index is deleted.
  Future<void> commit({required Set<String> liveKeys}) async {
    if (_aborted || _ownerChangedNow()) return;
    try {
      if (disabled) {
        if (_box.containsKey(domain.indexKey)) await _box.delete(domain.indexKey);
        return;
      }
      // Merge this pass's deltas into the CURRENT stored map (re-read, with
      // no await between the read and the put), never the construction-time
      // snapshot: an overlapping pass may have confirmed other rows since.
      final fresh = readIndex(_box, domain.indexKey);
      final merged = Map<String, String>.from(fresh)
        ..addAll(_confirmed)
        ..removeWhere((k, _) => _forgotten.contains(k) || !liveKeys.contains(k));
      if (merged.length == fresh.length &&
          merged.entries.every((e) => fresh[e.key] == e.value)) {
        return;
      }
      await _box.put(domain.indexKey, merged);
    } catch (e, st) {
      // Losing the index costs one extra push next pass — never a false skip.
      debugPrint('[SyncSkipIndex] ${domain.name} commit: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_skip_commit_${domain.name}'));
    } finally {
      if (kDebugMode) {
        debugPrint('[sync-skip] ${domain.name}: pushed $pushed, skipped '
            '$skipped, failed $failed, unconfirmed $unconfirmed');
      }
    }
  }

  /// The stored `{rowKey: fingerprint}` map; empty on any unexpected shape.
  static Map<String, String> readIndex(Box<dynamic> box, String indexKey) {
    try {
      final raw = box.get(indexKey);
      if (raw is Map) {
        return <String, String>{
          for (final e in raw.entries)
            if (e.key is String && e.value is String)
              e.key as String: e.value as String,
        };
      }
    } catch (e, st) {
      debugPrint('[SyncSkipIndex] readIndex $indexKey: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_skip_read_index', extra: {'index_key': indexKey}));
    }
    return <String, String>{};
  }

  /// Records [fingerprint] for [rowKey] when the device learned the cloud's
  /// content by DOWNLOADING it (the plan merge, spec §5.7 L2).
  static Future<void> recordConfirmed(Box<dynamic> box, SyncSkipDomain domain,
      String rowKey, String fingerprint) async {
    final m = readIndex(box, domain.indexKey);
    if (m[rowKey] == fingerprint) return;
    m[rowKey] = fingerprint;
    await box.put(domain.indexKey, m);
  }

  /// Records several download-confirmed fingerprints in ONE read-merge-put
  /// (L1a-3 / M2: the exercise-log restore, so a log it just wrote is not
  /// pushed straight back). Nothing is written once the owner changed, and
  /// nothing when every entry is already recorded.
  static Future<void> recordConfirmedAll(
    Box<dynamic> box,
    SyncSkipDomain domain,
    Map<String, String> fingerprints, {
    required bool Function() ownerChangedNow,
  }) async {
    if (fingerprints.isEmpty || ownerChangedNow()) return;
    final m = readIndex(box, domain.indexKey);
    var changed = false;
    fingerprints.forEach((k, v) {
      if (m[k] != v) {
        m[k] = v;
        changed = true;
      }
    });
    if (!changed) return;
    await box.put(domain.indexKey, m);
  }

  /// Test-only seam: when non-null, forces the named domain's clear to throw
  /// during [clearAll] without needing a real Hive box failure. Mirrors the
  /// established `debugCurrentUidResolverForTests` seam (hive_user_session.dart).
  /// Production leaves this null; reset it in tearDown.
  @visibleForTesting
  static bool Function(SyncSkipDomain)? debugForceClearFailureForTests;

  /// Same seam for the retired-keys block of [clearAll] (OI-530 Landing D):
  /// `true` makes that block throw. Production leaves it false.
  @visibleForTesting
  static bool debugForceRetiredClearFailureForTests = false;

  /// Deletes every domain's index (the `sync_epoch` repair lever, spec
  /// §5.10 rule 3). A per-domain failure is caught here and reported (never
  /// rethrown, so one bad domain cannot abort the rest of the sweep) but is
  /// still counted in [ClearAllResult.failed] so a caller — the sync_epoch
  /// lever, specifically — can tell "every domain cleared" apart from
  /// "something was left dirty" and avoid marking the repair as done when it
  /// was not (diagnose a9d3f6).
  static Future<ClearAllResult> clearAll(
      Box<dynamic> Function(SyncSkipBox) boxFor) async {
    var cleared = 0;
    var failed = 0;
    for (final d in SyncSkipDomain.values) {
      try {
        if (debugForceClearFailureForTests?.call(d) ?? false) {
          throw StateError('debugForceClearFailureForTests: ${d.name}');
        }
        final b = boxFor(d.box);
        if (b.containsKey(d.indexKey)) {
          await b.delete(d.indexKey);
          cleared++;
        }
      } catch (e, st) {
        failed++;
        debugPrint('[SyncSkipIndex] clearAll ${d.name}: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_skip_clear_all', extra: {'domain': d.name}));
      }
    }
    // OI-530 Landing B: the week path's companion keys (keys index, manifest, launch-pull watermarks) go with
    // the indexes, so a reset re-pulls every week in full (plan 5.5).
    try {
      final wb = boxFor(SyncSkipBox.workout);
      for (final k in SchedWeekRows.resetKeys) {
        if (wb.containsKey(k)) await wb.delete(k);
      }
    } catch (e, st) {
      failed++;
      debugPrint('[SyncSkipIndex] clearAll sched_week keys: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_skip_clear_all', extra: {'domain': 'sched_week_keys'}));
    }
    // OI-530 Landing D: indexes of retired domains (kRetiredSkipIndexKeys), same
    // counting as the block above.
    try {
      if (debugForceRetiredClearFailureForTests) {
        throw StateError('debugForceRetiredClearFailureForTests: retired keys');
      }
      final wb = boxFor(SyncSkipBox.workout);
      for (final k in kRetiredSkipIndexKeys) {
        if (wb.containsKey(k)) await wb.delete(k);
      }
    } catch (e, st) {
      failed++;
      debugPrint('[SyncSkipIndex] clearAll retired keys: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_skip_clear_all', extra: {'domain': 'retired_keys'}));
    }
    return ClearAllResult(cleared: cleared, failed: failed);
  }
}

/// Outcome of [SyncSkipIndex.clearAll]: how many domain indexes were
/// actually deleted, and how many domains threw while being cleared. A
/// caller that needs a strict "did the whole sweep succeed" answer reads
/// [failed] — [cleared] alone cannot distinguish "nothing to clear" from
/// "clearing failed", since both leave a domain uncounted in [cleared].
class ClearAllResult {
  const ClearAllResult({required this.cleared, required this.failed});

  final int cleared;
  final int failed;

  bool get allSucceeded => failed == 0;
}
