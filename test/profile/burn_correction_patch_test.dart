// AS4a-3: what storing a burn correction writes, and what the formula makes of
// it. Plan docs/plans/athlete-state-as4a3-burn-correction-input.md, D2, D3. The
// numbers are worked out by hand, unrounded until the end.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';
import 'package:icanbefitter/core/utils/target_inputs.dart';
import 'package:icanbefitter/features/profile/services/burn_correction.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

final _now = DateTime(2026, 12, 23);

/// A man of 26, 70 kg, 175 cm: BMR 10*70 + 6.25*175 - 5*26 + 5 - 50 = 1618.75,
/// rounded 1619. Desk job, 3 days: 1619 * 1.375 - 100 = 2126.125. Maintenance.
Map<String, dynamic> _man([Map<String, dynamic> more = const {}]) {
  final p = <String, dynamic>{
    'current_weight_kg': 70.0,
    'height_cm': 175.0,
    'date_of_birth': '2000-01-01',
    'gender': 'male',
    'primary_goal': 'general_fitness',
    'lifestyle_activity': 'desk_job',
    'days_per_week': 3,
    'pace_preference': 'balanced',
    ...more,
  };
  return {...p, ...?recomputeDerivedTargets(p, now: _now)};
}

BurnCorrectionChange? _set(Map<String, dynamic> p, int pct,
        {String? basis, bool noBodyFat = false}) =>
    burnCorrectionPatch(p, pct,
        basis: basis, now: _now, bodyFatCalcDisabled: noBodyFat);

/// [p] with [pct] accepted, as the app stores it.
Map<String, dynamic> _with(Map<String, dynamic> p, int pct, {String? basis}) =>
    {...p, ..._set(p, pct, basis: basis)!.patch};

/// The targets [p] gives after a profile write of [more].
Map<String, dynamic> _after(Map<String, dynamic> p, Map<String, dynamic> more,
        {bool noBodyFat = false}) =>
    recomputeDerivedTargets({...p, ...more},
        now: _now, bodyFatCalcDisabled: noBodyFat)!;

const _numbers = [
  'tdee',
  'daily_calories',
  'protein_grams',
  'carb_grams',
  'carbs_grams',
  'fat_grams',
];
List<Object?> _pack(Map<String, dynamic> p) => [for (final k in _numbers) p[k]];

void main() {
  test('8, -8, 20 and -20 percent: the burn, the calories, carbs and fat', () {
    final man = _man();
    expect(_pack(man), [2126, 2126, 112, 287, 287, 59]);
    for (final (pct, kcal, carbs, fat) in [
      (8, 2296, 318, 64),
      (-8, 1956, 256, 54),
      (20, 2551, 366, 71),
      (-20, 1701, 207, 47),
    ]) {
      final change = _set(man, pct)!;
      expect(change.caloriesBefore, 2126);
      expect(change.caloriesAfter, kcal);
      expect(change.was, isNull);
      expect(change.floorHeld, isFalse);
      expect(change.patch, {
        'burn_correction_pct': pct,
        'burn_correction_basis': 'desk_job|light|mifflin',
        'tdee': kcal,
        'daily_calories': kcal,
        'protein_grams': 112,
        'carb_grams': carbs,
        'carbs_grams': carbs,
        'fat_grams': fat,
      });
    }
  });

  test('the pace is not scaled, and the BMR stays the formula\'s', () {
    // A Cut asks for 70 * 0.005 * 7700 / 7 = 385 less, with and without.
    final cut = _man({'primary_goal': 'lose_fat', 'days_per_week': 4});
    expect((cut['tdee'], cut['daily_calories']), (2409, 2024));
    final on = _with(cut, 10); // 2409.45 * 1.1 = 2650.395
    expect((on['tdee'], on['daily_calories']), (2650, 2265));
    expect(on['bmr'], cut['bmr']);
  });

  test('at the floor the burn moves and the target does not; it is stored', () {
    // 2126.125 * 0.88 = 1870.99; less 385 is under the 1,500 of a man.
    final cut = _man({'primary_goal': 'lose_fat'});
    expect(cut['daily_calories'], 1741);
    final change = _set(cut, -12)!;
    expect(change.floorHeld, isTrue);
    expect(change.caloriesAfter, 1500);
    expect(change.patch['tdee'], 1871);
    final held = {...cut, ...change.patch};
    final more = _set(held, -20)!;
    expect((more.caloriesBefore, more.caloriesAfter), (1500, 1500));
    expect(more.was!.pct, -12);
    expect(more.patch['burn_correction_pct'], -20);
    expect(more.patch['tdee'], 1701);
    // The way back works from there too.
    final back = _set({...held, ...more.patch}, 0)!;
    expect((back.caloriesAfter, back.floorHeld), (1741, false));
  });

  test('protein moves only where 40% of the calories caps it, and 5,000 is the '
      'most', () {
    final heavy = _man({
      'current_weight_kg': 160.0,
      'height_cm': 200.0,
      'lifestyle_activity': 'very_active_job',
      'primary_goal': 'build_muscle',
      'pace_preference': 'aggressive',
    });
    expect(heavy['daily_calories'], 5000);
    final up = _set(heavy, 20)!;
    expect((up.caloriesAfter, up.floorHeld), (5000, false));
    expect(up.patch['protein_grams'], heavy['protein_grams']);
    expect(up.patch['tdee'], greaterThan(heavy['tdee'] as int));
    final small = _man({
      'current_weight_kg': 90.0,
      'height_cm': 150.0,
      'primary_goal': 'lose_fat',
      'pace_preference': 'aggressive',
    });
    final less = _set(small, -20)!;
    expect(less.caloriesAfter, 1500);
    expect(less.patch['protein_grams'], 150, reason: '1500 * 0.4 / 4');
  });

  group('the answers change after it was learned', () {
    // The formula at 3, 4 and 6 days: 2126.125, 2409.45, 2692.775.
    const formula = {3: 2126.125, 4: 2409.45, 6: 2692.775};

    test('training days: the burn stays, held within 20% of today\'s formula, '
        'and a new one can always be accepted', () {
      for (final (pct, days, tdee) in [
        (-1, 3, 2105), (-1, 4, 2105), (-1, 6, 2154), //
        (-10, 3, 1914), (-10, 4, 1928), (-10, 6, 2154),
        (20, 3, 2551), (20, 4, 2551), (20, 6, 2551),
      ]) {
        final p = _with(_man(), pct);
        final now = _after(p, {'days_per_week': days});
        expect(now['tdee'], tdee, reason: '$pct% at $days days');
        expect((now['tdee'] as int) / formula[days]!,
            inInclusiveRange(0.7998, 1.2002));
        // Learned again today, at any allowed value.
        final again = {...p, 'days_per_week': days, ...now};
        for (final next in [-20, -7, 7, 20]) {
          final change = {...again, ..._set(again, next)!.patch};
          expect(change['burn_correction_basis'],
              'desk_job|${days == 3 ? 'light' : days == 4 ? 'moderate' : 'active'}|mifflin');
          expect(change['tdee'],
              closeTo(formula[days]! * (1 + next / 100), 0.51));
        }
        // And back to 3 days it is what it was.
        expect(_after(again, {'days_per_week': 3})['tdee'], p['tdee']);
      }
      // Learned at 6 days: 2692.775 * 1.2 is over 20% at 3 days.
      final six = _with(_man({'days_per_week': 6}), 20);
      expect(six['tdee'], 3231);
      expect(_after(six, {'days_per_week': 3})['tdee'], 2551);
    });

    test('another job: the formula, until the old answer is back', () {
      final p = _with(_man(), -10);
      final plain = _man({'lifestyle_activity': 'lightly_active'});
      final moved = _after(p, {'lifestyle_activity': 'lightly_active'});
      expect(_pack(moved), _pack(plain));
      final back = _after({...p, ...moved}, {'lifestyle_activity': 'desk_job'});
      expect(_pack(back), _pack(p));
      // A new accept there is learned on the new answer.
      expect(
          _set({...p, 'lifestyle_activity': 'lightly_active', ...moved}, 5)!
              .patch['burn_correction_basis'],
          'lightly_active|moderate|mifflin');
    });

    test('a first body fat value does not move it', () {
      // Katch at 12%: 370 + 21.6 * 61.6 - 50 = 1650.56, 1651.
      final p = _with(_man(), -10);
      expect(_man({'body_fat_percent': 12})['tdee'], 2170);
      final measured = _after(p, {'body_fat_percent': 12.0});
      expect(_pack(measured), _pack(p));
      expect(measured['bmr'], 1651);
    });

    test('learned with a body fat value: without one the formula can use, the '
        'percent stands on the other base', () {
      final p = _with(_man({'body_fat_percent': 12.0}), -10);
      expect(p['burn_correction_basis'], 'desk_job|light|katch');
      expect(p['tdee'], 1953); // (1651 * 1.375 - 100) * 0.9 = 1953.11
      for (final gone in <Object?>[null, 0, 75]) {
        expect(_after(p, {'body_fat_percent': gone})['tdee'], 1914,
            reason: '$gone: 2126.125 * 0.9');
      }
      expect(_after(p, const {}, noBodyFat: true)['tdee'], 1914,
          reason: 'the switch');
      // Learned while the switch is on: the base it was learned on.
      expect(
          _set(_man({'body_fat_percent': 12.0}), 5, noBodyFat: true)!
              .patch['burn_correction_basis'],
          'desk_job|light|mifflin');
      expect(
          _set(_man({'body_fat_percent': 75.0}), 5)!
              .patch['burn_correction_basis'],
          'desk_job|light|mifflin');
    });

    test('weight: the burn follows in percent', () {
      final p = _with(_man(), -10);
      // 10 kg less: BMR 1519, (1519 * 1.375 - 100) * 0.9 = 1789.76.
      expect(_after(p, {'current_weight_kg': 60.0})['tdee'], 1790);
    });
  });

  test('the numbers stand on the weight the stored targets stand on', () {
    // A weigh-in inside the band: 71 kg stored, the targets still on 70.
    final p = {..._man(), 'current_weight_kg': 71.0};
    expect(p[kTargetsBasisWeightKey], 70.0);
    final change = _set(p, -8)!;
    expect(change.caloriesAfter, 1956);
    expect(change.patch.keys,
        isNot(contains(anyOf(kTargetsBasisWeightKey, 'water_target_ml', 'bmr'))));
    // Without that key they stand on the current weight: 1629 * 1.375 - 100.
    final old = {...p}..remove(kTargetsBasisWeightKey);
    expect(_set(old, -8)!.caloriesAfter, 1969);
    for (final damaged in <Object?>['70', 0, -5, double.nan, double.infinity]) {
      expect(_set({...p, kTargetsBasisWeightKey: damaged}, -8)!.caloriesAfter,
          1969,
          reason: '$damaged');
    }
  });

  group('a revert hands back the pair it found', () {
    test('after a change of days before the accept: the earlier numbers', () {
      final first = _with(_man(), -10);
      final days = {
        ...first,
        'days_per_week': 4,
        ..._after(first, {'days_per_week': 4}),
      };
      final change = _set(days, 6)!;
      final accepted = {...days, ...change.patch};
      expect(_pack(accepted), isNot(_pack(days)));
      final back = _set(accepted, change.was!.pct, basis: change.was!.basis)!;
      expect(_pack({...accepted, ...back.patch}), _pack(days));
      expect(back.patch['burn_correction_basis'], 'desk_job|light|mifflin');
      // Learned today, the same percent is another number.
      expect(_set(accepted, change.was!.pct)!.patch['tdee'],
          isNot(back.patch['tdee']));
    });

    test('after a change of days since: the earlier pair on the new days', () {
      final p = _with(_man(), -10);
      final change = _set(p, 6)!;
      final later = {
        ...p,
        ...change.patch,
        'days_per_week': 6,
      };
      final back = _set(later, change.was!.pct, basis: change.was!.basis)!;
      expect(back.patch['tdee'], 2154);
    });

    test('nothing before: back to the formula', () {
      final man = _man();
      final change = _set(man, 6)!;
      final back = _set({...man, ...change.patch}, change.was?.pct ?? 0)!;
      expect(_pack({...man, ...change.patch, ...back.patch}), _pack(man));
      expect(back.patch['burn_correction_pct'], 0);
      expect(back.patch.containsKey('burn_correction_basis'), isFalse);
    });
  });

  test('refused: over the cap, a basis or a level that would not be read back, '
      'a profile without an answer', () {
    final man = _man();
    for (final pct in [21, -21, 100]) {
      expect(_set(man, pct), isNull);
    }
    for (final basis in ['', 'desk_job|light', 'desk_job|heavy|katch']) {
      expect(_set(man, 5, basis: basis), isNull, reason: basis);
    }
    // An older profile: no job answer, and a level the formula does not know.
    final legacy = {..._man(), 'activity_level': 'light'}
      ..remove('lifestyle_activity');
    expect(_set(legacy, 5)!.patch['burn_correction_basis'], '|light|mifflin');
    expect(_set({...legacy, 'activity_level': 'heavy'}, 5), isNull);
    expect(_set({...man, 'lifestyle_activity': 'a|b'}, 5), isNull);
    expect(_set({...man, 'lifestyle_activity': 'x' * 50}, 5), isNull,
        reason: 'longer than the column takes');
    for (final key in [
      'current_weight_kg', 'height_cm', 'date_of_birth', 'gender', //
      'primary_goal',
    ]) {
      final gone = {...man}..remove(key);
      gone.remove(kTargetsBasisWeightKey);
      expect(_set(gone, 5), isNull, reason: key);
    }
    // Outside the formula's guards it has no BMR.
    expect(_set({...man, 'height_cm': 301.0}, 5), isNull);
    expect(
        _after({...man, 'burn_correction_pct': 5,
          'burn_correction_basis': 'desk_job|light|mifflin'},
            {'height_cm': 301.0})['tdee'],
        -100,
        reason: 'as without a correction');
  });

  test('all of it stored already: an empty patch', () {
    final p = _with(_man(), -8);
    final same = _set(p, -8)!;
    expect(same.patch, isEmpty);
    expect((same.caloriesBefore, same.caloriesAfter, same.was!.pct),
        (1956, 1956, -8));
    expect(_set(_man(), 0)!.patch, isEmpty);
    expect(_set({...p, 'daily_calories': 2000}, -8)!.patch, isNotEmpty);
    expect(_set(p, -8, basis: 'desk_job|moderate|mifflin')!.patch, isNotEmpty);
  });

  test('both input rules hand the correction to the formula, and the formula\'s '
      'own burn does not move', () {
    final p = _with(_man(), -8);
    for (final policy in ProfileTargetPolicy.values) {
      final inputs =
          targetInputsFromProfile(p, now: _now, policy: policy)!;
      expect(inputs.burn, storedBurnCorrection(-8, 'desk_job|light|mifflin'));
      expect(targetsFor(inputs).tdee, 1956);
      expect(formulaTdeeFor(inputs), closeTo(2126.125, 0.001));
      final other = targetInputsFromProfile(
          {...p, 'lifestyle_activity': 'lightly_active'},
          now: _now, policy: policy)!;
      expect(other.burn, isNull);
    }
    // The screen fallback never asked for a job answer: a damaged one still
    // does not throw there.
    expect(
        targetInputsFromProfile({..._man(), 'lifestyle_activity': 7},
                now: _now, policy: ProfileTargetPolicy.screenFallback)!
            .burn,
        isNull);
  });
}
