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

void main() {
  test("the founder's table: 75 kg, rest and training day", () {
    int day(String gender, String job, bool training) =>
        waterOn((restMl: _of(75, gender, job), ownMl: null), training);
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

  test('the highest number of the rule is under the ceiling of 5 L', () {
    final most = waterOn(
        (restMl: _of(200, 'male', 'very_active_job'), ownMl: null), true);
    expect(most, 4900);
    expect(most, lessThan(WaterTargetService.ceilingMl));
  });

  test("the user's own target is the same on every day", () {
    for (final training in [true, false, null]) {
      expect(waterOn((restMl: 3000, ownMl: 2200), training), 2200);
    }
    expect(waterOn((restMl: 3000, ownMl: null), null), 3000);
  });
}
