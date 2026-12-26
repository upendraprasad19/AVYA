// OI-538 Landing 4e-i-b3-i: `finishPrLines`, the FINISH banner's lines from
// the one PR rule read before and after the session (plan "4e-i-b3-i" v1,
// v1.1, v1.2, v1.3). Pure: hand-built flag maps.
//
// Run: flutter test test/train/finish_pr_lines_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_series.dart'
    show ExercisePrRowValue;
import 'package:icanbefitter/features/train/services/finish_pr_lines.dart';

ExercisePrRowValue v(double value, {String type = 'weight_reps'}) => (
      value: value,
      loggingType: type,
      unit: type == 'bodyweight_reps' ? 'reps' : 'kg',
      statedUnit: null,
    );

PrFlag flag(
  double value, {
  bool isPr = true,
  String name = 'bench',
  String? day = '2026-03-05',
  ExercisePrRowValue? earlier,
  String type = 'weight_reps',
}) =>
    PrFlag(
      isPr: isPr,
      value: v(value, type: type),
      nameKey: name,
      day: day,
      earlierBest: earlier,
    );

void main() {
  const saved = [(key: 'K', name: 'Bench Press')];

  test('a raised record prints one line', () {
    expect(
        finishPrLines(
          before: const {},
          after: {'K': flag(110, earlier: v(100))},
          saved: saved,
        ),
        ['Bench Press: 110 kg (was 100 kg)']);
  });

  test('a first-ever log (not beaten) prints nothing', () {
    expect(
        finishPrLines(
            before: const {}, after: {'K': flag(110)}, saved: saved),
        isEmpty);
  });

  test('one exercise saved twice, in kilos and in reps: each its own line, '
      'and each day record is known by its unit', () {
    const two = [(key: 'K', name: 'Dips'), (key: 'R', name: 'Dips')];
    final kilos = flag(12.5, earlier: v(10));
    final reps = flag(14,
        type: 'bodyweight_reps', earlier: v(12, type: 'bodyweight_reps'));
    expect(
        finishPrLines(
            before: const {}, after: {'K': kilos, 'R': reps}, saved: two),
        ['Dips: 12.5 kg (was 10 kg)', 'Dips: 14 reps (was 12 reps)']);
    expect(
        finishPrLines(
            before: {'R': flag(20, type: 'bodyweight_reps')},
            after: {'K': kilos}, saved: two),
        ['Dips: 12.5 kg (was 10 kg)'],
        reason: '20 reps earlier that day are no 20 kg');
  });

  group('P4', () {
    test('the day was already the record at the same value: nothing', () {
      expect(
          finishPrLines(
            before: {'K': flag(110, earlier: v(100))},
            after: {'K': flag(110, earlier: v(100))},
            saved: saved,
          ),
          isEmpty);
    });

    test('raised over the day\'s earlier record: a line', () {
      expect(
          finishPrLines(
            before: {'K': flag(110, earlier: v(100))},
            after: {'K': flag(115, earlier: v(100))},
            saved: saved,
          ),
          ['Bench Press: 115 kg (was 100 kg)']);
    });

    test('the day had a row that was not a record: a line', () {
      expect(
          finishPrLines(
            before: {'K': flag(95, isPr: false)},
            after: {'K': flag(105, earlier: v(100))},
            saved: saved,
          ),
          ['Bench Press: 105 kg (was 100 kg)']);
    });

    test('by (name, day), not by key: a legacy twin L was the day\'s record '
        'before and the saved row K only ties it: nothing', () {
      // K walked first wins the tie after the session, so K is flagged and
      // L is not; by key, K had no record before and would print.
      expect(
          finishPrLines(
            before: {'L': flag(110, earlier: v(100))},
            after: {
              'K': flag(110, earlier: v(100)),
              'L': flag(110, isPr: false),
            },
            saved: saved,
          ),
          isEmpty);
    });

    test('a larger twin keeps the record: nothing', () {
      expect(
          finishPrLines(
            before: {'L': flag(120, earlier: v(100))},
            after: {
              'K': flag(110, isPr: false),
              'L': flag(120, earlier: v(100)),
            },
            saved: saved,
          ),
          isEmpty);
    });

    test('the same row in kilos before and in reps after: the kilos are not '
        'the day\'s earlier record', () {
      expect(
          finishPrLines(
            before: {'K': flag(130, earlier: v(100))},
            after: {
              'K': flag(120,
                  type: 'bodyweight_reps',
                  earlier: v(110, type: 'bodyweight_reps')),
            },
            saved: saved,
          ),
          ['Bench Press: 120 reps (was 110 reps)']);
    });
  });

  test('a non-finite value prints no line; a non-finite "was" is omitted', () {
    expect(
        finishPrLines(
          before: const {},
          after: {'K': flag(double.infinity, earlier: v(100))},
          saved: saved,
        ),
        isEmpty);
    expect(
        finishPrLines(
          before: const {},
          after: {'K': flag(110, earlier: v(double.infinity))},
          saved: saved,
        ),
        isEmpty,
        reason: '110 > Infinity is false: not beaten');
  });

  test('two saved pairs of one (name, day) print once; order is the session\'s',
      () {
    expect(
        finishPrLines(
          before: const {},
          after: {
            'K': flag(110, earlier: v(100)),
            'S': flag(150, name: 'squat', earlier: v(140)),
          },
          saved: const [
            (key: 'S', name: 'Squat'),
            (key: 'K', name: 'Bench Press'),
            (key: 'K', name: 'bench press'),
          ],
        ),
        ['Squat: 150 kg (was 140 kg)', 'Bench Press: 110 kg (was 100 kg)']);
  });

  test('a saved key with no flag, no name key or no day is skipped', () {
    expect(
        finishPrLines(
          before: const {},
          after: {
            'U': flag(110, day: null, earlier: v(100)),
            'N': PrFlag.none,
          },
          saved: const [
            (key: 'missing', name: 'X'),
            (key: 'U', name: 'Bench Press'),
            (key: 'N', name: 'Y'),
          ],
        ),
        isEmpty);
  });

  test('B-pass F2: one name flagged on two days; the saved row is on the '
      'earlier day: that day\'s line, not the later day\'s', () {
    expect(
        finishPrLines(
          before: const {},
          after: {
            'K': flag(110, day: '2026-03-05', earlier: v(100)),
            'L': flag(130, day: '2026-03-09', earlier: v(110)),
          },
          saved: saved,
        ),
        ['Bench Press: 110 kg (was 100 kg)']);
  });

  test('the name is trimmed', () {
    expect(
        finishPrLines(
          before: const {},
          after: {'K': flag(110, earlier: v(100))},
          saved: const [(key: 'K', name: '  Bench Press ')],
        ),
        ['Bench Press: 110 kg (was 100 kg)']);
  });
}
