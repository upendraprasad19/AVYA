// AS2d4: usual sleep and usual steps, the pure rule. Plan
// docs/plans/athlete-state-as2d4-bonus-entries.md, D2.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/steps_reread.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/profile/services/health_habits.dart';

const _today = '2026-12-21';

/// The day [ago] days before [_today].
String _d(int ago) =>
    dayKeyOf(parseDayKey(_today)!.subtract(Duration(days: ago)));

/// [value] on each of the days [from] to [to] ago.
Map<String, double> _run(int from, int to, [double value = 7]) =>
    {for (var n = from; n <= to; n++) _d(n): value};

void main() {
  UsualFact? sleep(Map<String, double> nights) => usualSleep(nights, _today);
  UsualFact? steps(Map<String, double> days, Object? marker) =>
      usualSteps(days, _today, checkedOn: marker);
  FactConfidence? of(UsualFact? f) => f?.confidence;

  test('sleep: the bars, on both sides', () {
    expect(sleep({}), isNull);
    expect(of(sleep(_run(0, 0))), FactConfidence.notEnoughData);
    expect(of(sleep(_run(0, 12))), FactConfidence.notEnoughData); // 13
    expect(of(sleep(_run(0, 13))), FactConfidence.medium); // 14
    expect(of(sleep(_run(0, 19))), FactConfidence.medium); // 20
    expect(of(sleep(_run(0, 20))), FactConfidence.high); // 21
  });

  test('sleep: 28 nights, last night included; no future, no broken day', () {
    expect(sleep(_run(0, 40))!.count, 28);
    expect(sleep({_d(27): 5})!.count, 1);
    expect(sleep({_d(28): 5}), isNull);
    expect(sleep({_d(-1): 5, 'x': 5, '2026-12-99': 5}), isNull);
    expect(sleep({_d(-1): 9, 'x': 9, ..._run(0, 13)})!.count, 14);
  });

  test('the newest night: 7 days ago counts, 8 does not', () {
    expect(of(sleep(_run(7, 27))), FactConfidence.high);
    expect(of(sleep(_run(8, 27))), FactConfidence.notEnoughData);
  });

  test('the middle of odd and even counts, whatever the order', () {
    expect(sleep({_d(1): 9, _d(2): 4, _d(3): 6})!.middle, 6);
    expect(sleep({_d(1): 9, _d(2): 4, _d(3): 6, _d(4): 7})!.middle, 6.5);
  });

  test('steps: the 14 days a pass on the marker day has checked', () {
    expect(StepsReread.kDays, kUsualStepsDays);
    final all = _run(0, 40, 5000);
    final f = steps(all, _today)!;
    expect(f.count, 14);
    expect(f.confidence, FactConfidence.high);
    // Not the marker day itself, not the day after it.
    expect(steps({_d(0): 9000}, _today), isNull);
    expect(steps({_d(1): 9000}, _d(1)), isNull);
    expect(steps({_d(2): 9000}, _d(1))!.count, 1);
    expect(steps({_d(14): 1}, _today)!.count, 1);
    expect(steps({_d(15): 1}, _today), isNull);
  });

  test('steps: the bars, on both sides', () {
    expect(of(steps(_run(1, 9), _today)), FactConfidence.notEnoughData);
    expect(of(steps(_run(1, 10), _today)), FactConfidence.medium);
    expect(of(steps(_run(1, 11), _today)), FactConfidence.medium);
    expect(of(steps(_run(1, 12), _today)), FactConfidence.high);
  });

  test('steps: an old marker is too old, then forgotten', () {
    final all = _run(0, 60, 5000);
    expect(of(steps(all, _d(6))), FactConfidence.high); // newest 7 days ago
    expect(of(steps(all, _d(7))), FactConfidence.notEnoughData);
    expect(of(steps(all, _d(27))), FactConfidence.notEnoughData); // newest 28
    expect(steps(all, _d(28)), isNull); // newest 29
  });

  test('steps without a usable marker are never a middle', () {
    final all = _run(0, 40, 5000);
    for (final marker in [null, 7, '', '2026-13-45', _d(-1)]) {
      expect(of(steps(all, marker)), FactConfidence.notEnoughData,
          reason: '$marker');
      expect(steps({_d(0): 5000}, marker), isNull, reason: '$marker');
      expect(steps({_d(1): 5000}, marker)!.count, 1, reason: '$marker');
    }
  });

  test('a broken today is an error, not an empty log', () {
    expect(() => usualSleep(_run(0, 3), 'x'), throwsStateError);
  });
}
