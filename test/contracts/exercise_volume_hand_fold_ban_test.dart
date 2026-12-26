// OI-538 Landing 4e-ii-a1 (B-pass B-F4): training volume has ONE rule
// (lib/core/utils/exercise_volume.dart). This ban fails when a file under lib/
// folds weight x reps by hand outside it, so a new writer or reader cannot go
// back to a private formula unnoticed. The allowlist holds exact counts; each
// entry says why the product there is not a stored or shown volume.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/exercise_volume_hand_fold_ban_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';

/// weight x reps in either order (`weight * reps`, `w * r`, `set.reps * set.weightKg`).
final _product = RegExp(
    r'(\b(?:weight\w*|w|kg)\s*\*\s*\(?\s*(?:\w+\.)?(?:reps\w*|r)\b)'
    r'|(\b(?:reps\w*|r)\s*\*\s*\(?\s*(?:\w+\.)?(?:weight\w*|w)\b)',
    caseSensitive: false);

const _allowed = <String, int>{
  // A muscle-share heuristic (`_sessionVolume`), never shown as kg.
  'lib/shared/repositories/plan_engine/training_history_analyzer.dart': 1,
  // The edit sheet's per-logging-type `volume_kg` for rows it flattens with no
  // `sets`; editLog recomputes it through volumeOfSetMaps whenever `sets` is in
  // the update, and exlogRowVolume reads a no-set row's stored value.
  'lib/features/train/widgets/edit_workout_log_sheet.dart': 4,
  // The "N KG LIFTED" preview of typed text before LOG (nothing stored).
  'lib/features/train/services/log_exercise_logic.dart': 1,
};

Map<String, int> _scan() {
  final out = <String, int>{};
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    final path = f.path.replaceAll(r'\\', '/');
    if (path == 'lib/core/utils/exercise_volume.dart') continue;
    final n = _product.allMatches(stripDartComments(f.readAsStringSync())).length;
    if (n > 0) out[path] = n;
  }
  return out;
}

void main() {
  test('no hand fold of weight x reps outside exercise_volume.dart (exact allowlist)', () {
    expect(_scan(), _allowed);
  });

  test('the pattern sees both orders and a member access (self-check)', () {
    for (final s in [
      'v += w * r;',
      'sum += weight * reps;',
      'totalVolume += reps * weight;',
      'vol += set.weightKg * set.reps;',
      'x = weightKg * (reps);',
    ]) {
      expect(_product.hasMatch(s), isTrue, reason: s);
    }
    expect(_product.hasMatch('rate = w * h;'), isFalse);
  });
}
