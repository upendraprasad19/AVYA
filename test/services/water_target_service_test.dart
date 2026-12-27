// The water target of a rest day, pure (founder, 2026-12-23, plan
// docs/plans/athlete-state-as4b1-water-target.md). The words of daily life are
// the ones the writers store: `BmrCalculator.lifestyleFromActivityLevel`
// (onboarding) and Edit Profile. The rule once read `active` / `very_active`,
// which nobody stores, and this file used those (diagnose c1f7a3).

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/features/nutrition/services/water_day.dart';

int _of(num? kg, Object? gender, [String? job]) =>
    WaterTargetService.computeFromProfile({
      'current_weight_kg': ?kg,
      'gender': ?gender,
      'lifestyle_activity': ?job,
      'days_per_week': 6,
    });

int _day(int rest, bool? training, {int? own, int moreMl = 0}) => waterOn(
    (restMl: rest, ownMl: own, stepsFrom: 10000), training,
    moreMl: moreMl);

void main() {
  test("the founder's table: 75 kg, rest and training day", () {
    int day(String gender, String job, bool training) =>
        _day(_of(75, gender, job), training);
    final table = {
      for (final job in ['desk_job', 'lightly_active', 'very_active_job'])
        job: [
          for (final g in ['male', 'female'])
            for (final training in [false, true]) day(g, job, training),
        ],
    };
    expect(table, {
      'desk_job': [3000, 3500, 2600, 3100],
      'lightly_active': [3300, 3800, 2900, 3400],
      'very_active_job': [3800, 4300, 3400, 3900],
    });
  });

  test('by weight: the minimum, whole hundreds, no more above 90 kg', () {
    List<int> row(num kg) => [_of(kg, 'male'), _of(kg, 'female')];
    expect(row(45), [2500, 2000]);
    expect(row(57), [2500, 2000], reason: '1995 is under the minimum');
    expect(row(60), [2500, 2100]);
    expect(row(62.4), [2500, 2200], reason: '2496 and 2184');
    expect(row(66.3), [2700, 2300], reason: '2652 and 2320.5');
    expect(row(70), [2800, 2500], reason: '2450: half goes up');
    expect(row(89), [3600, 3100], reason: '3560 and 3115');
    expect(row(90), [3600, 3200], reason: '3600 and 3150');
    expect(row(90.4), [3600, 3200]);
    expect(row(130), [3600, 3200]);
    expect(row(0), [2500, 2000]);
    // Never less for a heavier person.
    for (final g in ['male', 'female']) {
      for (var kg = 40.0; kg < 140; kg += 0.1) {
        expect(_of(kg + 0.1, g), greaterThanOrEqualTo(_of(kg, g)));
      }
    }
  });

  test('the job is added after the minimum, by the words the writers store',
      () {
    String stored(String level) =>
        BmrCalculator.lifestyleFromActivityLevel(level);
    expect(_of(50, 'female', stored('sedentary')), 2000);
    expect(_of(50, 'female', stored('light')), 2000);
    expect(_of(50, 'female', stored('moderate')), 2300);
    expect(_of(50, 'female', stored('heavy')), 2800);
    expect(_of(50, 'male', stored('heavy')), 3300);
    for (final word in [null, '', 'active', 'very_active', 'retired']) {
      expect(_of(50, 'male', word), 2500, reason: '$word');
    }
  });

  test('gender as calculateBmr takes it; none is a man', () {
    expect(_of(75, null), 3000);
    expect(_of(75, 'Male'), 3000);
    expect(_of(75, 'other'), 2600);
    expect(_of(75, ''), 2600);
    expect(WaterTargetService.minimumFor(null), 2500);
    expect(WaterTargetService.minimumFor('MALE'), 2500);
    expect(WaterTargetService.minimumFor('female'), 2000);
    expect([_of(null, 'male'), _of(null, 'female')], [2800, 2500],
        reason: '70 kg without a weight');
  });

  test('the rule never goes above the ceiling of 5 L', () {
    final rest = _of(200, 'male', 'very_active_job');
    expect(_day(rest, true), 4900);
    expect(_day(rest, true, moreMl: 300), 5000, reason: 'held at the ceiling');
    expect(_day(rest, false, moreMl: 500), 4900);
  });

  test('every part is whole hundreds: the litres read are the litres needed', () {
    for (var kg = 40; kg <= 120; kg++) {
      for (final job in [null, 'lightly_active', 'very_active_job']) {
        for (final training in [true, false]) {
          for (final more in [0, 300, 500]) {
            final ml = _day(_of(kg, 'male', job), training, moreMl: more);
            expect(double.parse((ml / 1000).toStringAsFixed(1)) * 1000,
                moreOrLessEquals(ml.toDouble(), epsilon: .001),
                reason: '$kg $job $training $more');
          }
        }
      }
    }
  });

  test("the user's own target is the same on every day", () {
    for (final training in [true, false, null]) {
      expect(_day(3000, training, own: 2200, moreMl: 500), 2200);
    }
    expect(_day(3000, null), 3000);
  });

  test('many steps: nothing under the border, 300 at it, 500 from 5,000 above', () {
    for (final (job, from) in const [
      (null, 10000),
      ('desk_job', 10000),
      ('lightly_active', 15000),
      ('very_active_job', 20000),
    ]) {
      expect(WaterTargetService.stepsFromFor(job), from, reason: '$job');
      expect([
        for (final s in [0, from - 1, from, from + 4999, from + 5000, 60000])
          waterStepsMl(s, from),
      ], [0, 0, 300, 300, 500, 500], reason: '$job');
    }
    expect([_day(3000, null, moreMl: 300), _day(3000, true, moreMl: 500)],
        [3300, 4000]);
  });
}
