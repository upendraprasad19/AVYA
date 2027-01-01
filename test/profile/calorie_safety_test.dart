// AS4a-1: who the app shows what they burn. Plan
// docs/plans/athlete-state-as4a1-daily-burn.md, D3.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/calorie_safety.dart';

final _now = DateTime(2026, 12, 23, 12);

/// 30 years old, 200 cm, cutting; [change] on top, null removes a key.
double? _from([Map<String, Object?> change = const {}]) {
  final profile = <String, Object?>{
    'date_of_birth': '1996-05-01',
    'height_cm': 200,
    'primary_goal': 'lose_fat',
    ...change,
  }..removeWhere((_, v) => v == null);
  return burnShownFromKg(profile, _now);
}

void main() {
  test('nobody is asked for less on the way to a target that is underweight', () {
    double? less(double target) => lessCaloriesFromKg({
          'date_of_birth': '1996-05-01',
          'height_cm': 175.0,
          'primary_goal': 'lose_fat',
          'target_weight_kg': target,
        }, _now);
    // 18.5 * 1.75 * 1.75; the target at the very bound is not under it.
    const thin = 18.5 * 1.75 * 1.75;
    expect(less(thin), moreOrLessEquals(thin, epsilon: 1e-9));
    expect(less(thin - 0.01), isNull);
  });

  test('an adult with a height: from a body mass index of 18.5 on', () {
    expect(_from(), moreOrLessEquals(74, epsilon: 1e-9));
    expect(_from({'height_cm': 160.0}), moreOrLessEquals(47.36, epsilon: 1e-9));
    expect(burnShownFromKg(const {}, _now), isNull);
  });

  test('from the 18th birthday on', () {
    expect(_from({'date_of_birth': '2008-12-23'}), isNotNull);
    expect(_from({'date_of_birth': '2008-12-24'}), isNull);
    expect(_from({'date_of_birth': '2010-01-01'}), isNull);
  });

  test('no date of birth, or none that can be read: at no weight', () {
    for (final dob in [null, '', 'May 1996', '1996-13-01', 19960501, true]) {
      expect(_from({'date_of_birth': dob}), isNull, reason: '$dob');
    }
  });

  test('no height, or none in centimetres: at no weight', () {
    for (final cm in <Object?>[
      null,
      0,
      -170,
      double.nan,
      double.infinity,
      '170',
      1.75, // metres
      17.5,
      67, // inches
      99.9,
      250.1,
    ]) {
      expect(_from({'height_cm': cm}), isNull, reason: '$cm');
      expect(_from({'height_cm': cm, 'primary_goal': 'build_muscle'}), isNull,
          reason: '$cm, gaining');
    }
    expect(_from({'height_cm': 100}), isNotNull);
    expect(_from({'height_cm': 250}), isNotNull);
  });

  test('with a goal to gain from any weight, with another from 18.5', () {
    expect(_from({'primary_goal': 'build_muscle'}), 0);
    expect(_from({'primary_goal': 'strength'}), 0, reason: 'reads as Build');
    for (final goal in [
      'lose_fat',
      'recompose',
      'general_fitness',
      'gain_size', // no goal the app knows
      '',
      null,
      3,
    ]) {
      expect(_from({'primary_goal': goal}), greaterThan(73), reason: '$goal');
    }
  });

  test('a goal to gain does not lift the age', () {
    expect(
        _from({'date_of_birth': '2010-01-01', 'primary_goal': 'build_muscle'}),
        isNull);
  });
}
