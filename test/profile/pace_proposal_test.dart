// AS8b (docs/plans/slower-pace-card.md, section 2): when falling lifts ask for a
// slower pace, each bar from both sides, and what the step stores. Numbers by
// hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/profile/services/burn_correction.dart';
import 'package:icanbefitter/features/profile/services/pace_proposal.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

final _now = DateTime(2026, 12, 27);

/// A man of 26, 80 kg, 175 cm, desk job, 4 days: 1719 * 1.55 - 100 = 2564.45.
/// A Cut takes 220, 440 or 660 of it, by the pace.
Map<String, dynamic> _man([Map<String, dynamic> more = const {}]) {
  final p = <String, dynamic>{
    'current_weight_kg': 80.0,
    'height_cm': 175.0,
    'date_of_birth': '2000-06-01',
    'gender': 'male',
    'primary_goal': 'lose_fat',
    'target_weight_kg': 74.0,
    'lifestyle_activity': 'desk_job',
    'days_per_week': 4,
    'pace_preference': 'balanced',
    ...more,
  };
  return {...p, ...?recomputeDerivedTargets(p, now: _now)};
}

WeightTrend _trend(double? rate,
        {double? kg = 80, FactConfidence confidence = FactConfidence.medium}) =>
    (
      confidence: confidence,
      kgPerWeek: rate,
      kgPerWeekError: 0.1,
      nowKg: kg,
      earlyDays: 6,
      lateDays: 6,
      centreGapDays: 14,
      fromKey: null,
      toKey: null,
    );

PaceProposal? _ask(Map<String, dynamic> p, WeightTrend t) => paceProposalOf(p,
    trend: t, now: _now, bodyFatCalcDisabled: false);

LiftProgress _lift(LiftMovement? m,
        [FactConfidence confidence = FactConfidence.medium]) =>
    (
      confidence: confidence,
      early: null,
      late: null,
      movement: m,
      change: null,
      loggedDays: 4,
      lastDay: null,
    );

void main() {
  const down = LiftMovement.down, up = LiftMovement.up;
  const steady = LiftMovement.steady;

  test('the lifts: at least two fell, and more than half of the usable ones',
      () {
    for (final (moves, want) in [
      (<LiftMovement>[], null),
      ([down], null),
      ([down, down], (fell: 2, of: 2)),
      ([down, down, up], (fell: 2, of: 3)),
      ([down, down, up, steady], null),
      ([down, down, down, up, steady], (fell: 3, of: 5)),
      ([up, up, steady], null),
    ]) {
      expect(liftsFell(moves.map(_lift)), want, reason: '$moves');
    }
  });

  test('a lift without a usable reading counts on neither side', () {
    final none = _lift(null, FactConfidence.notEnoughData);
    expect(liftsFell([_lift(down), _lift(down), none, none, none]),
        (fell: 2, of: 2));
    expect(
        liftsFell([
          _lift(down),
          _lift(down, FactConfidence.notEnoughData),
        ]),
        isNull);
  });

  test('from Balanced to Slow, and from Aggressive to Balanced', () {
    final slow = _ask(_man(), _trend(-0.4))!;
    expect((slow.from, slow.to, slow.caloriesBefore, slow.caloriesAfter),
        ('balanced', 'slow', 2124, 2344));
    final balanced =
        _ask(_man({'pace_preference': 'aggressive'}), _trend(-0.6))!;
    expect(
        (balanced.from, balanced.to, balanced.caloriesBefore,
            balanced.caloriesAfter),
        ('aggressive', 'balanced', 1904, 2124));
    expect(_ask(_man({'pace_preference': 'slow'}), _trend(-0.4)), isNull);
    expect(_ask(_man({'pace_preference': 'fast'}), _trend(-0.4)), isNull);
    expect(_ask(_man()..remove('pace_preference'), _trend(-0.4))?.to, 'slow',
        reason: 'the app reads a missing pace as Balanced');
  });

  test('the patch is what Edit Profile would store for that pace, and only '
      'the pace and the targets', () {
    final p = _man();
    final patch = _ask(p, _trend(-0.4))!.patch;
    final edited = recomputeDerivedTargets(
        {...p, 'pace_preference': 'slow'}, now: _now)!;
    expect(patch.keys.toSet(), {'pace_preference', ...correctedTargetKeys});
    for (final k in correctedTargetKeys) {
      expect(patch[k], edited[k], reason: k);
      expect(patch[k], isNotNull, reason: k);
    }
    expect(patch['pace_preference'], 'slow');
  });

  test('a correction of the burn in force stays in the new target', () {
    final p = _man();
    final corrected = {
      ...p,
      ...burnCorrectionPatch(p, -10, now: _now, bodyFatCalcDisabled: false)!
          .patch,
    };
    // 2308.005 less 440, then less 220.
    final step = _ask(corrected, _trend(-0.4))!;
    expect((step.caloriesBefore, step.caloriesAfter), (1868, 2088));
  });

  test('only for a goal to lose', () {
    for (final goal in ['build_muscle', 'general_fitness']) {
      expect(_ask(_man({'primary_goal': goal}), _trend(-0.4)), isNull,
          reason: goal);
    }
    for (final goal in ['junk', null, 3]) {
      expect(_ask({..._man(), 'primary_goal': goal}, _trend(-0.4)), isNull,
          reason: '$goal');
    }
  });

  test('a real deficit: a usable trend of at least 0.25% of the weight a week',
      () {
    expect(_ask(_man(), _trend(-0.2)), isNotNull, reason: 'exactly 0.25%');
    expect(_ask(_man(), _trend(-0.199)), isNull);
    expect(_ask(_man(), _trend(0.4)), isNull);
    expect(_ask(_man(), _trend(double.nan)), isNull);
    expect(_ask(_man(), _trend(null)), isNull);
    expect(_ask(_man(), _trend(-0.4, kg: null)), isNull);
    expect(
        _ask(_man(),
            _trend(-0.4, confidence: FactConfidence.notEnoughData)),
        isNull);
  });

  test('no step when it would not give 50 kcal more', () {
    // 2,344 is the slower target.
    expect(_ask({..._man(), 'daily_calories': 2294}, _trend(-0.4))
        ?.caloriesAfter, 2344);
    expect(_ask({..._man(), 'daily_calories': 2295}, _trend(-0.4)), isNull);
    expect(_ask({..._man(), 'daily_calories': 'x'}, _trend(-0.4)), isNull);
    expect(_ask({..._man(), 'daily_calories': double.nan}, _trend(-0.4)),
        isNull);
    expect(_ask(_man()..remove('height_cm'), _trend(-0.4)), isNull);
  });

  /// 160 cm, 26, desk job, 3 days, on Aggressive: held at the least of 1,200.
  Map<String, dynamic> woman(double kg) => _man({
        'gender': 'female',
        'height_cm': 160.0,
        'current_weight_kg': kg,
        'target_weight_kg': kg - 5,
        'days_per_week': 3,
        'pace_preference': 'aggressive',
      });

  test('at the least the app plans: one step that gives too little is left out '
      'for the next one', () {
    PaceProposal? ask(double kg) => _ask(woman(kg), _trend(-0.4, kg: kg));
    expect(woman(50)['daily_calories'], 1200);
    final far = ask(50)!;
    expect((far.from, far.to, far.caloriesBefore), ('aggressive', 'slow', 1200));
    expect(far.caloriesAfter, greaterThanOrEqualTo(1250));
    expect(far.patch['pace_preference'], 'slow');
    final near = ask(55)!;
    expect((near.to, near.caloriesAfter - 1200 >= 50), ('balanced', true));
    expect(ask(40), isNull, reason: 'at the least with every pace');
  });

  test('a weight that falls faster than any pace explains: none', () {
    expect(_ask(_man(), _trend(-1.2)), isNotNull, reason: 'exactly 1.5%');
    expect(_ask(_man(), _trend(-1.21)), isNull);
  });

  test('the bar of a change by hand lies between the weight and a step', () {
    // A step is 0.25% of the weight a week at 7,700 kcal a kilogram.
    expect(kPaceMovedKcalPerKg, lessThan(0.0025 * 7700 / 7 / 2),
        reason: 'the older goal takes half a step');
    // Four weeks at 1.5%: 10 kcal a kilogram times 1.9, less the deficit.
    expect(kPaceMovedKcalPerKg, greaterThan(0.06 * (10 * 1.9 - 5.5)));
  });

  test('the names are those of Edit Profile', () {
    expect(['slow', 'balanced', 'aggressive', null].map(paceNameOf),
        ['Slow', 'Balanced', 'Aggressive', 'Balanced']);
  });
}
