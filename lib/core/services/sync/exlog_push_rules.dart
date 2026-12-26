// lib/core/services/sync/exlog_push_rules.dart
//
// Pure rules for PUSHING an exercise log (plan
// docs/plans/coach-history-correctness-client.md, unit U3; diagnose
// related_bugs e6a2d4, APK Test #12.7). No Hive, no network.

import 'package:icanbefitter/core/utils/ist_date.dart';

/// The `completed_at` an exercise-log push sends: the LATEST local write.
///
/// The shared resolver (`SyncService._resolveCompletedAtOrNull`) returns
/// `created_at` before `updated_at_ms`, and restore stamps `created_at` with
/// the cloud's old `completed_at`, so an edit or move made AFTER a
/// cross-device delete would push a time from before that delete and the
/// delete-time-filtered drain (U4) would tombstone the newer version. So when
/// the row carries `updated_at_ms`, send `max(resolved, updated_at_ms)`.
/// The resolver itself is unchanged (it also feeds `workout_logs`).
///
/// Readers take the DAY from `workout_log_id`, never from this value.
String latestWriteIso(String resolvedIso, Object? updatedAtMs) {
  final ms = updatedAtMs is num ? updatedAtMs.toInt() : 0;
  if (ms <= 0) return resolvedIso;
  final resolved = DateTime.tryParse(resolvedIso);
  final updated = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  if (resolved == null || updated.isAfter(resolved)) {
    return updated.toIso8601String();
  }
  return resolvedIso;
}

/// Per-set numbering made unique. If two entries carry the same explicit
/// `set_number` (a collision merge appends one day's sets after another's),
/// the upsert key `(user, workout_log_id, exercise_id, set_number)` would
/// collapse them into one row, so renumber the WHOLE list 1..N in list order.
/// No duplicates (including gapped legacy {1,2,4}) means the numbers are kept
/// as they are.
List<Map<String, dynamic>> uniquePerSetNumbers(
    List<Map<String, dynamic>> sets) {
  final seen = <int>{};
  var duplicated = false;
  for (final s in sets) {
    final n = (s['set_number'] as num?)?.toInt();
    if (n == null) continue;
    if (!seen.add(n)) duplicated = true;
  }
  if (!duplicated) return sets;
  return [
    for (var i = 0; i < sets.length; i++)
      {...sets[i], 'set_number': i + 1},
  ];
}

/// The workout day an exercise-log PUSH files [row] under (the day of its
/// cloud `workout_log_id`): `date`, else the day in the Hive [key]
/// (`exlog_<yyyy-MM-dd>_...`), else the IST day of `created_at`; null when
/// none resolves. The same order as `SyncService._buildExlogPushBundle`, but
/// TOTAL: a value of the wrong type resolves to nothing instead of throwing.
String? exlogPushDayOf(String key, Map<String, dynamic> row) {
  final date = row['date'];
  if (date is String && date.isNotEmpty) return date;
  final firstUnderscore = key.indexOf('_');
  if (firstUnderscore >= 0 && firstUnderscore + 11 <= key.length) {
    final c = key.substring(firstUnderscore + 1, firstUnderscore + 11);
    if (c[4] == '-' && c[7] == '-') return c;
  }
  final createdAt = row['created_at'];
  if (createdAt is String) {
    final parsed = DateTime.tryParse(createdAt);
    if (parsed != null) return istDateStr(parsed);
  }
  return null;
}

/// OI-538 Landing 4e-i-b1 (rounds 8-9): the PR flags an exercise-log push
/// SENDS, given the per-row rule [flags] (`prFlagsOf`).
///
/// Two local rows of one pushed day and one pushed `exercise_id` (a "twin": a
/// legacy-keyed row beside a canonical one, or a `date` that differs from its
/// key's day) can both reach the cloud, and the server's READER keeps one live
/// summary per `(workout_log_id, lower(exercise_id))` (untrimmed;
/// `_shared/live_exercise_rows.ts`): the highest `set_number`, then the
/// highest id. On WRITE, migration 155's trigger is exact-case and same-count
/// twins share one natural key (last write wins). The per-row rule flags at
/// most one twin, so the row the reader picks could carry `false` on the PR
/// day. Every member of a reader group therefore gets the OR of the group's
/// flags: whichever twin the reader picks carries the day's flag. The group
/// key is the reader's: the pushed day and the LOWER-cased pushed
/// `exercise_id` (the raw `exercise_name`, else the Hive key), NOT trimmed, so
/// "Bench Press " and "bench press" stay two groups as they are two rows to
/// the reader. A row whose day does not resolve keeps its own flag. Push path
/// only; `prFlagsOf` stays per row.
Map<String, bool> exlogTwinPrFlags(
  Iterable<MapEntry<String, Map<String, dynamic>>> entries,
  Map<String, bool> flags,
) {
  final out = Map<String, bool>.of(flags);
  final groups = <String, List<String>>{};
  for (final e in entries) {
    final day = exlogPushDayOf(e.key, e.value);
    if (day == null) continue;
    final name = e.value['exercise_name'];
    final exerciseId = name is String ? name : (name == null ? e.key : null);
    // An empty id is never pushed (the bundle's null-key guard).
    if (exerciseId == null || exerciseId.trim().isEmpty) continue;
    (groups['$day|${exerciseId.toLowerCase()}'] ??= []).add(e.key);
  }
  for (final keys in groups.values) {
    if (keys.length < 2) continue;
    if (keys.any((k) => out[k] == true)) {
      for (final k in keys) {
        out[k] = true;
      }
    }
  }
  return out;
}
