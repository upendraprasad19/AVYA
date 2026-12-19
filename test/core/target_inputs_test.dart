// AS1a (OI-702): `targetsFor` forwards all nine inputs to the formula
// unchanged, and `targetInputsFromProfile` applies each site's own rules.
//
// The first group is half of the proof that routing the two onboarding sites
// through `targetsFor(TargetInputs(...))` changed no number: their nine
// argument expressions are pinned as text by
// test/contracts/plan_screen_targets_match_completeOnboarding_test.dart, and
// here the wrapper is shown to hand each of the nine to the formula as given.
// The profile sites are pinned cell by cell by
// test/contracts/target_inputs_characterisation_test.dart; the second group
// states their rules directly, on the inputs rather than on the outcome.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/target_inputs.dart';

void main() {
  group('targetsFor', () {
    // One base and, per argument, values that each change the result.
    const base = TargetInputs(
      weightKg: 82,
      heightCm: 178,
      age: 31,
      gender: 'male',
      activityLevel: 'moderate',
      goal: 'lose_fat',
      pacePreference: 'balanced',
      targetWeightKg: 80,
      bodyFatPercent: 24,
    );
    TargetInputs vary({
      double? weightKg,
      double? heightCm,
      int? age,
      String? gender,
      String? activityLevel,
      String? goal,
      String? pacePreference,
      double? targetWeightKg,
      bool dropTarget = false,
      double? bodyFatPercent,
      bool dropBodyFat = false,
    }) =>
        TargetInputs(
          weightKg: weightKg ?? base.weightKg,
          heightCm: heightCm ?? base.heightCm,
          age: age ?? base.age,
          gender: gender ?? base.gender,
          activityLevel: activityLevel ?? base.activityLevel,
          goal: goal ?? base.goal,
          pacePreference: pacePreference ?? base.pacePreference,
          targetWeightKg:
              dropTarget ? null : (targetWeightKg ?? base.targetWeightKg),
          bodyFatPercent:
              dropBodyFat ? null : (bodyFatPercent ?? base.bodyFatPercent),
        );

    final cases = <String, TargetInputs>{
      'base': base,
      'weightKg': vary(weightKg: 95.5),
      'heightCm (Mifflin)': vary(heightCm: 165, dropBodyFat: true),
      'age (Mifflin)': vary(age: 52, dropBodyFat: true),
      'gender (Mifflin)': vary(gender: 'female', dropBodyFat: true),
      'gender (floor)': vary(gender: 'female', weightKg: 48, heightCm: 150),
      'activityLevel': vary(activityLevel: 'very_active'),
      'goal': vary(goal: 'build_muscle'),
      'pacePreference': vary(pacePreference: 'aggressive'),
      'targetWeightKg': vary(targetWeightKg: 79.5),
      'targetWeightKg null': vary(dropTarget: true),
      'bodyFatPercent': vary(bodyFatPercent: 12),
      'bodyFatPercent null': vary(dropBodyFat: true),
    };

    Map<String, dynamic> direct(TargetInputs i) => BmrCalculator.calculateTargets(
          weightKg: i.weightKg,
          heightCm: i.heightCm,
          age: i.age,
          gender: i.gender,
          activityLevel: i.activityLevel,
          goal: i.goal,
          pacePreference: i.pacePreference,
          targetWeightKg: i.targetWeightKg,
          bodyFatPercent: i.bodyFatPercent,
        ).toMap();

    test('gives exactly what the formula gives for the same nine values', () {
      cases.forEach((name, i) {
        expect(targetsFor(i).toMap(), direct(i), reason: name);
      });
    });

    test('every one of the nine arguments reaches the formula: each case '
        'differs from the base', () {
      final baseMap = targetsFor(base).toMap();
      cases.forEach((name, i) {
        if (name == 'base') return;
        expect(targetsFor(i).toMap(), isNot(baseMap),
            reason: '$name: the varied value changed nothing, so this matrix '
                'could not see the wrapper dropping it');
      });
    });
  });

  group('targetInputsFromProfile', () {
    final now = DateTime(2026, 6, 15);
    Map<String, dynamic> profile([Map<String, dynamic> over = const {}]) => {
          'current_weight_kg': 78.5,
          'height_cm': 176.0,
          'date_of_birth': '1994-03-21',
          'gender': 'male',
          'primary_goal': 'lose_fat',
          'lifestyle_activity': 'lightly_active',
          'days_per_week': 4,
          'activity_level': 'light',
          'pace_preference': 'aggressive',
          'target_weight_kg': 72.0,
          'body_fat_percent': 22.0,
          ...over,
        };
    TargetInputs? derivation(Map<String, dynamic> p, {bool off = false}) =>
        targetInputsFromProfile(p,
            now: now,
            policy: ProfileTargetPolicy.derivation,
            bodyFatCalcDisabled: off);
    TargetInputs? fallback(Map<String, dynamic> p, {bool off = false}) =>
        targetInputsFromProfile(p,
            now: now,
            policy: ProfileTargetPolicy.screenFallback,
            bodyFatCalcDisabled: off);

    test('derivation: the nine values of a complete profile', () {
      final i = derivation(profile())!;
      expect(i.weightKg, 78.5);
      expect(i.heightCm, 176.0);
      expect(i.age, 32);
      expect(i.gender, 'male');
      expect(i.activityLevel, 'active',
          reason: 'resolved from lifestyle + days, not the stored light');
      expect(i.goal, 'lose_fat');
      expect(i.pacePreference, 'aggressive');
      expect(i.targetWeightKg, 72.0);
      expect(i.bodyFatPercent, 22.0);
    });

    test('derivation: no result without weight, height, date of birth, gender '
        'or goal, or without a usable age', () {
      for (final k in [
        'current_weight_kg', 'height_cm', 'date_of_birth', 'gender',
        'primary_goal',
      ]) {
        expect(derivation(profile({k: null})), isNull, reason: k);
      }
      expect(derivation(profile({'date_of_birth': 'not-a-date'})), isNull);
      expect(derivation(profile({'date_of_birth': '2026-01-10'})), isNull,
          reason: 'under one year is no usable age');
      expect(derivation(profile({'date_of_birth': '2025-06-15'}))!.age, 1);
    });

    test('derivation: defaults and guards', () {
      expect(
          derivation(profile({'lifestyle_activity': null}))!.activityLevel,
          'light',
          reason: 'no lifestyle: the stored activity level');
      expect(
          derivation(profile({'lifestyle_activity': null, 'activity_level': null}))!
              .activityLevel,
          'moderate');
      expect(derivation(profile({'days_per_week': null}))!.activityLevel, 'active',
          reason: 'days default to 4');
      expect(derivation(profile({'days_per_week': 6}))!.activityLevel,
          'very_active');
      expect(derivation(profile({'pace_preference': null}))!.pacePreference,
          'balanced');
      expect(derivation(profile({'target_weight_kg': 0}))!.targetWeightKg, isNull);
      expect(derivation(profile({'target_weight_kg': -3}))!.targetWeightKg, isNull);
      expect(derivation(profile({'target_weight_kg': null}))!.targetWeightKg,
          isNull);
      expect(derivation(profile(), off: true)!.bodyFatPercent, isNull,
          reason: 'the body-fat kill switch');
      expect(derivation(profile({'body_fat_percent': null}))!.bodyFatPercent,
          isNull,
          reason: 'never defaulted (c3f2d8)');
    });

    test('derivation: which wrong-typed value throws, and when', () {
      // The first five are cast before any null check.
      expect(() => derivation(profile({'date_of_birth': 123, 'current_weight_kg': null})),
          throwsA(isA<TypeError>()));
      // The rest are cast only after the early returns.
      for (final e in {
        'lifestyle_activity': 7,
        'days_per_week': 'x',
        'target_weight_kg': 'x',
        'body_fat_percent': 'x',
        'pace_preference': 7,
      }.entries) {
        expect(() => derivation(profile({e.key: e.value})),
            throwsA(isA<TypeError>()),
            reason: e.key);
        expect(derivation(profile({e.key: e.value, 'date_of_birth': 'not-a-date'})),
            isNull,
            reason: '${e.key}: an unusable age returns before the cast');
      }
      // The stored activity level is not read at all when lifestyle is set.
      expect(derivation(profile({'activity_level': 7}))!.activityLevel, 'active');
      expect(
          () => derivation(profile({'activity_level': 7, 'lifestyle_activity': null})),
          throwsA(isA<TypeError>()));
    });

    test('screenFallback: the nine values of a complete profile', () {
      final i = fallback(profile())!;
      expect(i.weightKg, 78.5);
      expect(i.heightCm, 176.0);
      expect(i.age, 32);
      expect(i.gender, 'male');
      expect(i.activityLevel, 'light',
          reason: 'the stored level as it is, never resolved from lifestyle');
      expect(i.goal, 'lose_fat');
      expect(i.pacePreference, 'aggressive');
      expect(i.targetWeightKg, 72.0);
      expect(i.bodyFatPercent, 22.0);
    });

    test('screenFallback: no result without weight and height above zero and '
        'a gender', () {
      for (final over in <Map<String, dynamic>>[
        {'current_weight_kg': null},
        {'current_weight_kg': 0},
        {'current_weight_kg': -1},
        {'current_weight_kg': double.nan},
        {'height_cm': null},
        {'height_cm': 0},
        {'gender': null},
      ]) {
        expect(fallback(profile(over)), isNull, reason: '$over');
      }
    });

    test('screenFallback: its own defaults, which differ from the derivation',
        () {
      expect(fallback(profile({'primary_goal': null}))!.goal, 'general_fitness');
      expect(fallback(profile({'activity_level': null}))!.activityLevel,
          'moderate');
      expect(fallback(profile({'date_of_birth': null}))!.age, 25);
      expect(fallback(profile({'date_of_birth': 'not-a-date'}))!.age, 25);
      expect(fallback(profile({'date_of_birth': '2026-01-10'}))!.age, 25,
          reason: 'age 0 keeps the fallback');
      expect(fallback(profile({'pace_preference': null}))!.pacePreference,
          'balanced');
      expect(fallback(profile({'target_weight_kg': 0}))!.targetWeightKg, 0,
          reason: 'passed raw (the formula guards it)');
      expect(fallback(profile(), off: true)!.bodyFatPercent, 22.0,
          reason: 'this site does not read the body-fat kill switch');
    });

    test('screenFallback: which wrong-typed value throws, and when', () {
      for (final e in {
        'primary_goal': 7,
        'activity_level': 7,
        'date_of_birth': 123,
        'body_fat_percent': 'x',
        'pace_preference': 7,
        'target_weight_kg': 'x',
      }.entries) {
        expect(() => fallback(profile({e.key: e.value})), throwsA(isA<TypeError>()),
            reason: e.key);
        expect(fallback(profile({e.key: e.value, 'current_weight_kg': null})),
            isNull,
            reason: '${e.key}: the guard fails before the cast');
      }
      // Keys this site never reads.
      expect(fallback(profile({'lifestyle_activity': 7, 'days_per_week': 'x'})),
          isNotNull);
    });
  });
}
