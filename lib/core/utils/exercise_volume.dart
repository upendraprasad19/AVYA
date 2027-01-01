// OI-538 Landing 4e-ii-a1 (plan docs/plans/2026-12-01-coach-parity-l4.md,
// "4e-ii-a1" v2 to v2.2): the ONE training-volume rule of an exercise log.
//
// Volume = the sum over the log's sets of `weight_kg x reps`. Every writer
// that stores `volume_kg` (logExercise, editLog, the day-move merge, the
// restore, the key migrator) folds through [volumeOfSetMaps]; the lifetime
// readers value a row through [exlogRowVolume]. The server port is
// `supabase/functions/_shared/set_rows.ts` (`volumeOfSets`, `volumeOfLog`),
// held to the same answers by `_shared/testdata/volume_fixture.json`.

/// Sum of `weight_kg x reps` over [sets]. A non-Map entry is skipped; a
/// missing or non-number weight counts as 0; reps are truncated to an int
/// (`(reps as num?)?.toInt() ?? 0`, the restore's cast).
double volumeOfSetMaps(Iterable<Object?> sets) {
  var v = 0.0;
  for (final s in sets) {
    if (s is! Map) continue;
    final w = s['weight_kg'];
    final r = s['reps'];
    v += (w is num ? w.toDouble() : 0.0) * (r is num ? r.toInt() : 0);
  }
  return v;
}

/// One `exlog_*` row's volume: the per-set sum when the row has per-set
/// entries (the longer of `sets` / `sets_detail`, as
/// `WorkoutReadService.perSetList` resolves them); else its stored `volume_kg`
/// when that is a number > 0; else `weight_kg x reps_completed` when both are
/// > 0 (a restored row with no set rows stores no `volume_kg`); else 0.
double exlogRowVolume(Map row) {
  final sets = _perSetEntries(row);
  if (sets.isNotEmpty) return volumeOfSetMaps(sets);
  final stored = row['volume_kg'];
  if (stored is num && stored > 0) return stored.toDouble();
  final w = row['weight_kg'];
  final r = row['reps_completed'];
  if (w is num && r is num && w > 0 && r > 0) {
    return w.toDouble() * r.toDouble();
  }
  return 0.0;
}

/// `WorkoutReadService.perSetList` (kept here so this file imports nothing):
/// the Map entries of `sets`, else of `sets_detail`, whichever is longer.
List<Map> _perSetEntries(Map row) {
  final canonical = row['sets'];
  final legacy = row['sets_detail'];
  final a = canonical is List ? canonical.whereType<Map>().toList() : const <Map>[];
  final b = legacy is List ? legacy.whereType<Map>().toList() : const <Map>[];
  return a.length >= b.length ? a : b;
}
