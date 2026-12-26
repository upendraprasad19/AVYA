// lib/core/services/sync/sched_week_rows.dart
//
// OI-530 Landing B: schedule sync by week row (docs/plans/oi530-per-day-schedule-sync.md sections 5.1-5.5).
//
// Pure helpers shared by the push (`_syncWorkoutPlan`) and the restore / launch pull (`_restoreScheduleWeeks`); since
// Landing C (docs/plans/oi530-landing-c-flip.md) the only schedule sync path, with no switch. The unit of transfer is one
// IST Mon-Sun week: `user_schedule_weeks.days` holds that week's local `schedule_<date>` rows exactly as the retired
// `user_progress.plan_json.schedules` bundle carried them, and
// `user_workout_plan.weeks` (the manifest) lists the weeks the pushing device holds. A swap never crosses a week
// (DaySwapRules.pairRefusal), so a week row moves a swap atomically and the shared merge keeps seeing whole weeks.
library;

import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';

class SchedWeekRows {
  SchedWeekRows._();

  /// `workoutBox` key: `{weekStart: [schedule_<date> keys]}`, each confirmed week's keys AS THEY EXIST LOCALLY after
  /// that confirm (the keys sent, or the keys a restore merged). Drives the launch self-heal (a listed key absent
  /// locally refetches its week) and the manifest catch-up (a manifest week with no entry is fetched).
  static const String keysIndexKey = 'sched_week_keys_index';

  /// `workoutBox` key: the manifest this device last confirmed (sent in a confirmed plan-row push) or received (a
  /// plan-row pull). Sorted `YYYY-MM-DD` week starts.
  static const String manifestKey = 'sched_week_manifest';

  /// The one row key of [SyncSkipDomain.planRow].
  static const String planRowKey = 'row';

  /// `workoutBox` keys: the launch-pull watermarks, the raw `updated_at` string of the newest row merged by a
  /// complete pull (plan 5.5). Written only after every page merged and the owner is unchanged.
  static const String weeksWatermarkKey = 'sched_week_pull_wm';
  static const String planWatermarkKey = 'plan_row_pull_wm';

  /// Every `workoutBox` key of the week path besides the two skip indexes. Cleared with them by
  /// [SyncSkipIndex.clearAll] (the `sync_epoch` lever and the simulation reset), so a reset re-pulls in full.
  static const List<String> resetKeys = [keysIndexKey, manifestKey, weeksWatermarkKey, planWatermarkKey];

  /// The overlap the launch pull re-reads below a stored watermark (plan 5.5): a row committed after a reader stored
  /// its watermark can carry an earlier `updated_at` (statement start), bounded by the 8 s statement timeout.
  static const Duration watermarkOverlap = Duration(minutes: 2);

  /// The lower bound sent for a stored watermark: watermark minus [watermarkOverlap], as a UTC `...Z` string (a
  /// `+05:30` offset would reach PostgREST unencoded). Null when [raw] does not parse.
  static String? lowerBound(String? raw) {
    if (raw == null) return null;
    final t = DateTime.tryParse(raw);
    if (t == null) return null;
    return t.toUtc().subtract(watermarkOverlap).toIso8601String();
  }

  /// The later of two raw timestamps by instant (`DateTime.parse(raw).toUtc()`); an unparsable value loses.
  static String? laterRaw(String? a, String? b) {
    final ta = a == null ? null : DateTime.tryParse(a);
    final tb = b == null ? null : DateTime.tryParse(b);
    if (ta == null) return tb == null ? null : b;
    if (tb == null) return a;
    return tb.toUtc().isAfter(ta.toUtc()) ? b : a;
  }

  /// A manifest received from the cloud: only `YYYY-MM-DD` strings that round-trip, sorted, distinct. Null when
  /// [raw] is not a list.
  static List<String>? parseManifest(Object? raw) {
    if (raw is! List) return null;
    final out = <String>{};
    for (final v in raw) {
      if (v is String && dateOfKey('$_prefix$v') == v) out.add(v);
    }
    return out.toList()..sort();
  }

  static final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static const String _prefix = 'schedule_';

  /// The IST date of a `schedule_<YYYY-MM-DD>` key, or null when the key is not one or its date does not round-trip
  /// exactly (`schedule_2026-02-30` parses to 2 March; such a key is skipped and counted, never grouped).
  static String? dateOfKey(Object? key) {
    if (key is! String || !key.startsWith(_prefix)) return null;
    final date = key.substring(_prefix.length);
    if (!_datePattern.hasMatch(date)) return null;
    try {
      return DaySwapRules.format(DaySwapRules.utcDate(date)) == date ? date : null;
    } catch (_) {
      return null;
    }
  }

  /// The schedule the plan push sends (OI-530 Landing C, extracted verbatim from `_syncWorkoutPlan`'s loop so the
  /// backfill parity test runs the same rule): every String key starting with `schedule_` whose value is not null; a
  /// Map value is copied shallowly into a `Map<String, dynamic>`, any other value is kept as is. [entryOf] reads one
  /// key's value (`workoutBox.get`).
  static Map<String, dynamic> collectSchedules(Iterable<dynamic> keys, Object? Function(dynamic key) entryOf) {
    final schedules = <String, dynamic>{};
    for (final key in keys) {
      if (key is String && key.startsWith(_prefix)) {
        final val = entryOf(key);
        if (val != null) {
          schedules[key] = val is Map ? Map<String, dynamic>.from(val) : val;
        }
      }
    }
    return schedules;
  }

  /// Groups `schedule_*` rows by IST Monday. Keys whose date does not round-trip are left out and counted in
  /// `invalid`. Both maps are fresh copies; the inner maps keep the caller's values.
  static ({Map<String, Map<String, dynamic>> byWeek, int invalid}) groupByWeek(Map<String, dynamic> schedules) {
    final byWeek = <String, Map<String, dynamic>>{};
    var invalid = 0;
    for (final e in schedules.entries) {
      final date = dateOfKey(e.key);
      if (date == null) {
        invalid++;
        continue;
      }
      byWeek.putIfAbsent(DaySwapRules.mondayOf(date), () => <String, dynamic>{})[e.key] = e.value;
    }
    return (byWeek: byWeek, invalid: invalid);
  }

  /// The fingerprint of the LOCAL rows of the IST week starting [weekStart], or null when the device holds no row of
  /// that week (OI-674). The ONE rule both the week push (`_pushScheduleWeeks`) and the streak settle's "is my copy
  /// of this week confirmed by the cloud" question use, so the two can never fingerprint different row sets.
  static String? weekFingerprint(Box<dynamic> box, String weekStart) {
    final days = groupByWeek(collectSchedules(box.keys, box.get)).byWeek[weekStart];
    return days == null ? null : fingerprintOfWeek(days);
  }

  /// The fingerprint of one week's rows as the push sends them.
  static String fingerprintOfWeek(Map<String, dynamic> days) => SyncFingerprint.of(days);

  /// The manifest for a set of week starts: sorted, distinct.
  static List<String> manifestOf(Iterable<String> weekStarts) => (weekStarts.toSet().toList()..sort());

  /// The stored manifest, or null when none is stored (or the stored value has an unexpected shape).
  static List<String>? readManifest(Box<dynamic> box) {
    final raw = box.get(manifestKey);
    if (raw is! List) return null;
    final out = <String>[];
    for (final v in raw) {
      if (v is! String || !_datePattern.hasMatch(v)) return null;
      out.add(v);
    }
    return out;
  }

  static Future<void> writeManifest(Box<dynamic> box, List<String> manifest) async {
    final current = readManifest(box);
    if (current != null && _sameList(current, manifest)) return;
    await box.put(manifestKey, List<String>.from(manifest));
  }

  /// The stored keys index; entries with an unexpected shape are dropped.
  static Map<String, List<String>> readKeysIndex(Box<dynamic> box) {
    final raw = box.get(keysIndexKey);
    final out = <String, List<String>>{};
    if (raw is! Map) return out;
    for (final e in raw.entries) {
      final k = e.key;
      final v = e.value;
      if (k is! String || v is! List) continue;
      out[k] = [for (final x in v) if (x is String) x];
    }
    return out;
  }

  /// Merges [entries] into the stored keys index and prunes it against [manifest] (an entry for a week the manifest
  /// no longer lists is dropped). The index is NEVER pruned against local live keys (plan 5.5, round 8 #1): an empty
  /// entry (a listed week the cloud has no row for, or a week of ghost days) must survive a push pass. A null
  /// [manifest] (none stored yet) prunes nothing. Writes only when the result differs.
  static Future<void> updateKeysIndex(
    Box<dynamic> box,
    Map<String, List<String>> entries, {
    required List<String>? manifest,
  }) async {
    final current = readKeysIndex(box);
    final next = Map<String, List<String>>.from(current);
    entries.forEach((week, keys) => next[week] = (List<String>.from(keys)..sort()));
    if (manifest != null) {
      final listed = manifest.toSet();
      next.removeWhere((week, _) => !listed.contains(week));
    }
    final unchanged = next.length == current.length &&
        next.entries.every((e) => current.containsKey(e.key) && _sameList(current[e.key]!, e.value));
    if (unchanged) return;
    await box.put(keysIndexKey, next);
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
