// AS4a-1: who the app shows what they burn. Plan
// docs/plans/athlete-state-as4a1-daily-burn.md, D3.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/calorie_safety.dart';

final _now = DateTime(2026, 12, 23, 12);

/// 30 years old, 170 cm, 70 kg, cutting; [change] on top, null removes a key.
bool _shown([Map<String, Object?> change = const {}]) {
  final profile = <String, Object?>{
    'date_of_birth': '1996-05-01',
    'height_cm': 170,
    'current_weight_kg': 70.0,
    'primary_goal': 'lose_fat',
    ...change,
  }..removeWhere((_, v) => v == null);
  return mayShowBurn(profile, _now);
}

void main() {
  test('an adult with a height and a weight', () {
    expect(_shown(), isTrue);
    expect(mayShowBurn(const {}, _now), isFalse);
  });

  test('from the 18th birthday on', () {
    expect(_shown({'date_of_birth': '2008-12-23'}), isTrue);
    expect(_shown({'date_of_birth': '2008-12-24'}), isFalse);
    expect(_shown({'date_of_birth': '2010-01-01'}), isFalse);
  });

  test('no date of birth, or none that can be read: not shown', () {
    for (final dob in [null, '', 'May 1996', '1996-13-01', 19960501, true]) {
      expect(_shown({'date_of_birth': dob}), isFalse, reason: '$dob');
    }
  });

  test('no height or weight, or none that is one: not shown', () {
    for (final key in ['height_cm', 'current_weight_kg']) {
      for (final v in <Object?>[null, 0, -70, double.nan, double.infinity, '70']) {
        expect(_shown({key: v}), isFalse, reason: '$key $v');
      }
    }
  });

  test('from a body mass index of 18.5 on', () {
    // 200 cm: 74 kg is exactly 18.5.
    expect(_shown({'height_cm': 200, 'current_weight_kg': 74}), isTrue);
    expect(_shown({'height_cm': 200, 'current_weight_kg': 73.9}), isFalse);
  });

  test('under it only with a goal to gain', () {
    bool thin(Object? goal) => _shown(
        {'height_cm': 200, 'current_weight_kg': 60, 'primary_goal': goal});
    expect(thin('build_muscle'), isTrue);
    expect(thin('strength'), isTrue, reason: 'reads as Build');
    for (final goal in [
      'lose_fat',
      'recompose',
      'general_fitness',
      'gain_size', // no goal the app knows
      '',
      null,
      3,
    ]) {
      expect(thin(goal), isFalse, reason: '$goal');
    }
  });

  test('a goal to gain does not lift the age', () {
    expect(
        _shown({'date_of_birth': '2010-01-01', 'primary_goal': 'build_muscle'}),
        isFalse);
  });
}
