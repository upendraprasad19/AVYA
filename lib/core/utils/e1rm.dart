// Batch 9 (W2.7) — shared estimated-1RM helper.
//
// Extracted VERBATIM from `DeloadE1rmScan._sessionMaxE1rm` (+ its `_toDouble` /
// `_toInt` coercers) so the deload trigger (W2.4) and volume titration (W2.7)
// share ONE Epley loop instead of two hand-rolled copies (the #1 writer/reader-
// drift bug class). Behaviour is byte-identical — `DeloadE1rmScan` now calls this
// and its `deload_eval_behavioral_test` pins the equivalence.
//
// NOTE: a THIRD Epley in `nextLoad` (`plan_engine/next_load.dart`) takes
// a `LoggedTopSet` (not a `Map log`) — a different call shape — so it is
// intentionally NOT unified here.

/// The set behind a session's best estimated 1RM (AS5a-2).
///
/// [heaviest] is the session's heaviest weight, which can belong to another set.
/// [fromSets] is false for the older top-level pair: its reps are a SUM there.
typedef BestSet = ({
  double weight,
  int reps,
  double e1rm,
  double heaviest,
  bool fromSets,
});

/// A logged session's set with the max estimated 1RM: MAX over the session's
/// sets of Epley `w*(1+reps/30)`. NOT the heaviest-weight set (a high-rep set can
/// out-e1RM the heaviest → heaviest-by-weight would mask a decline → an unsafe
/// read). An equal estimate keeps the heavier set, then the first. Falls back to
/// the top-level `weight_kg`/`reps_completed` for older rows without a loaded set
/// in `sets`. Returns null when there is no positive load (bodyweight / timed →
/// not a load lift).
BestSet? sessionBestSet(Map log) {
  double best = 0;
  double bestWeight = 0;
  int bestReps = 0;
  double heaviest = 0;
  final setsRaw = log['sets'];
  if (setsRaw is List) {
    for (final s in setsRaw) {
      if (s is! Map) continue;
      final w = _toDouble(s['weight_kg']);
      if (w == null || w <= 0) continue;
      final reps = _toInt(s['reps_completed'] ?? s['reps']) ?? 0;
      final e = reps > 0 ? w * (1 + reps / 30.0) : w;
      if (w > heaviest) heaviest = w;
      if (e > best || (e == best && w > bestWeight)) {
        best = e;
        bestWeight = w;
        bestReps = reps;
      }
    }
  }
  final fromSets = best > 0;
  if (!fromSets) {
    final w = _toDouble(log['weight_kg']);
    if (w == null || w <= 0) return null;
    bestReps = _toInt(log['reps_completed']) ?? 0;
    best = bestReps > 0 ? w * (1 + bestReps / 30.0) : w;
    bestWeight = w;
    heaviest = w;
  }
  if (!(best > 0)) return null;
  return (
    weight: bestWeight,
    reps: bestReps,
    e1rm: best,
    heaviest: heaviest,
    fromSets: fromSets,
  );
}

/// The estimate of [sessionBestSet] alone: what the deload, titration and
/// plateau scans read.
double? sessionMaxE1rm(Map log) => sessionBestSet(log)?.e1rm;

double? _toDouble(Object? v) {
  if (v is double) return v;
  if (v is int) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

int? _toInt(Object? v) {
  if (v is int) return v;
  if (v is double) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}
