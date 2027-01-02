import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/utils/exercise_log_detail.dart';
import 'package:icanbefitter/features/train/utils/set_count_label.dart';

const _n = kNbsp;
const _s = kDetailSeparator;

Map<String, dynamic> _row(List<(int, double)> sets,
        {String type = 'weight_reps', int? count}) =>
    {
      'logging_type': type,
      'set_number': count ?? sets.length,
      'weight_kg': sets.fold<double>(0, (a, s) => s.$2 > a ? s.$2 : a),
      'reps_completed': sets.fold<int>(0, (a, s) => a + s.$1),
      'sets': [
        for (final s in sets) {'reps': s.$1, 'weight_kg': s.$2},
      ],
    };

void main() {
  test('sets that differ are each shown, never highest reps by highest weight',
      () {
    expect(
      exerciseLogDetail(_row([(5, 15), (5, 15), (7, 12.5)])),
      '3${_n}sets\n5$_n×${_n}15${_n}kg${_s}5$_n×${_n}15${_n}kg'
      '${_s}7$_n×${_n}12.5${_n}kg',
    );
  });

  test('bodyweight sets that differ are each shown', () {
    expect(
      exerciseLogDetail(
          _row([(10, 0), (6, 0), (6, 0)], type: 'bodyweight_reps')),
      '3${_n}sets\n10${_n}reps${_s}6${_n}reps${_s}6${_n}reps',
    );
  });

  test('equal sets keep the one short line', () {
    expect(exerciseLogDetail(_row([(5, 15), (5, 15)])),
        '2${_n}sets${_s}5${_n}reps${_s}15.0${_n}kg');
  });

  test('a row that does not hold all its sets keeps the short line', () {
    expect(exerciseLogDetail(_row([(5, 15), (7, 12.5)], count: 3)),
        '3${_n}sets${_s}7${_n}reps${_s}15.0${_n}kg');
  });
}
