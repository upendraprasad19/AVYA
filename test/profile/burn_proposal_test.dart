// AS4a-4, D1: when the logs move the calorie target, and by how much. Plan
// docs/plans/athlete-state-as4a4-burn-cards.md. The numbers are worked out by
// hand.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart'
    show kBurnCorrectionMaxPct;
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/profile/services/burn_correction.dart';
import 'package:icanbefitter/features/profile/services/burn_proposal.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';

final _now = DateTime(2026, 12, 24);

/// A man of 26, 70 kg, 175 cm, desk job, 4 days: the formula's burn is 2,409.45
/// (1619 * 1.55 - 100). A Cut at the balanced pace plans 385 less a day, 0.35 kg
/// a week.
Map<String, dynamic> _man([Map<String, dynamic> more = const {}]) {
  final p = <String, dynamic>{
    'current_weight_kg': 70.0,
    'height_cm': 175.0,
    'date_of_birth': '2000-01-01',
    'gender': 'male',
    'primary_goal': 'lose_fat',
    'target_weight_kg': 64.0,
    'lifestyle_activity': 'desk_job',
    'days_per_week': 4,
    'pace_preference': 'balanced',
    ...more,
  };
  return {...p, ...?recomputeDerivedTargets(p, now: _now)};
}

Map<String, dynamic> _with(Map<String, dynamic> p, int pct) => {
      ...p,
      ...burnCorrectionPatch(p, pct, now: _now, bodyFatCalcDisabled: false)!
          .patch,
    };

/// A reading: [kcal] with an error of [error], the weight going [rate] kg a week.
DailyBurn _read(double kcal, double error, double rate,
        {double lowDays = 0,
        DailyBurnState state = DailyBurnState.known,
        bool thinWeekends = false,
        int window = 56}) =>
    (
      state: state,
      confidence: FactConfidence.high,
      kcal: state == DailyBurnState.known ? kcal : null,
      errorKcal: state == DailyBurnState.known ? error : null,
      kcalAsLogged: state == DailyBurnState.known ? kcal - lowDays : null,
      kgPerWeek: state == DailyBurnState.known ? rate : null,
      foodDays: 30,
      weighInDays: 20,
      windowDays: window,
      asOfKey: '2026-12-21',
      lowDaysWiden: false,
      weekendsThin: thinWeekends,
      missing: null,
    );

BurnProposal? _ask(Map<String, dynamic> p, DailyBurn? reading,
        {DailyBurn? lastWeeks,
        double? kg = 70,
        double floor = 1500,
        int farthest = kBurnProposalMaxPct}) =>
    burnProposalOf(p,
        reading: reading,
        lastWeeks: lastWeeks,
        kg: kg,
        floorKcal: floor,
        now: _now,
        bodyFatCalcDisabled: false,
        farthestPct: farthest);

/// [_ask] with the bound the app uses, which no caller gives.
BurnProposal? _askAsTheApp(Map<String, dynamic> p, DailyBurn? reading) =>
    burnProposalOf(p,
        reading: reading,
        lastWeeks: null,
        kg: 70,
        floorKcal: 1500,
        now: _now,
        bodyFatCalcDisabled: false);

/// The card in short: its code, percent, calories, and Gentle's two.
(ProposalCode, int, int, int?, int?)? _short(BurnProposal? p) => p == null
    ? null
    : (p.code, p.pct, p.full.caloriesAfter, p.gentlePct, p.gentle?.caloriesAfter);

const _n2 = ProposalCode.n2, _n5 = ProposalCode.n5;

void main() {
  test('the man of these cases', () {
    final man = _man();
    expect((man['tdee'], man['daily_calories']), (2409, 2024));
  });

  test('clearly less, and the weight stands still: Full and Gentle', () {
    // 2100 / 2409.45 - 1 = -12.84%, error 80 / 2409.45 = 3.32%.
    // Step -12.84 * 0.01 / (0.01 + 0.0011) = -11.56, held at -10.
    final p = _ask(_man(), _read(2100, 80, 0))!;
    // 2168.505 - 385 = 1783.505; 2288.98 - 385 = 1903.98
    expect(_short(p), (_n2, -10, 1784, -5, 1904));
    expect((p.why, p.lower), (BurnProposalWhy.logs, true));
    expect((p.assumedKcal, p.burnKcal), (2409, 2100.0));
    expect((p.full.caloriesBefore, p.full.was), (2024, null));
  });

  test('clearly more, and the weight falls faster than planned', () {
    // +16.21%, step 14.6, held at 10: 2650.395 - 385; Gentle 2529.92 - 385.
    final p = _ask(_man(), _read(2800, 80, -0.6))!;
    expect(_short(p), (_n2, 10, 2265, 5, 2145));
    expect(p.lower, isFalse);
  });

  test('how clear: 1.7 errors down, 2.5 for a raise above the formula', () {
    final man = _man();
    // 12.843% / 1.7 is 182.03 kcal; the wider error takes less of the gap:
    // -12.843 * 0.01 / (0.01 + 0.0757^2 = 0.00571) = -8.18.
    expect(_ask(man, _read(2100, 182, 0))!.pct, -8);
    expect(_ask(man, _read(2100, 183, 0)), isNull);
    // 16.209% / 2.5 is 156.2 kcal.
    expect(_ask(man, _read(2800, 156, -0.6)), isNotNull);
    expect(_ask(man, _read(2800, 157, -0.6)), isNull);
  });

  test('a difference under a twentieth is not worth it', () {
    final man = _man();
    // 2288.98 is 5% under.
    expect(_short(_ask(man, _read(2288, 10, 0))), (_n2, -5, 1904, -3, 1952));
    expect(_ask(man, _read(2290, 10, 0)), isNull);
    expect(_ask(man, _read(2530, 10, -0.6))!.pct, 5);
    expect(_ask(man, _read(2529, 10, -0.6)), isNull);
  });

  test('whoever goes as planned is asked nothing', () {
    // The target plans -0.35 kg a week; a tenth of a kilo is no difference.
    final man = _man();
    expect(_ask(man, _read(2100, 80, -0.24)), isNotNull);
    expect(_ask(man, _read(2100, 80, -0.26)), isNull);
    expect(_ask(man, _read(2100, 80, -0.9)), isNull);
    expect(_ask(man, _read(2800, 80, -0.46)), isNotNull);
    expect(_ask(man, _read(2800, 80, -0.44)), isNull);
    expect(_ask(man, _read(2800, 80, 0)), isNull);
  });

  test('against the plan of each goal', () {
    // Maintain plans 0, Build at the balanced pace +0.35.
    final level = _man({'primary_goal': 'general_fitness'});
    expect(_ask(level, _read(2100, 80, 0.11)), isNotNull);
    expect(_ask(level, _read(2100, 80, 0.09)), isNull);
    final build =
        _man({'primary_goal': 'build_muscle', 'target_weight_kg': 76.0});
    expect(build['daily_calories'], 2794);
    expect(_ask(build, _read(2100, 80, 0.44)), isNull);
    expect(_short(_ask(build, _read(2100, 80, 0.46))),
        (_n2, -10, 2554, -5, 2674));
    expect(_ask(build, _read(2800, 80, 0.24))!.pct, 10);
    expect(_ask(build, _read(2800, 80, 0.26)), isNull);
  });

  test('days logged by half: the reading nearer to the target counts', () {
    final man = _man();
    // -8.69% of the higher one, not -12.84%.
    final less = _ask(man, _read(2200, 80, 0, lowDays: 100))!;
    expect((less.pct, less.burnKcal), (-8, 2200.0));
    expect(_ask(man, _read(2450, 10, 0, lowDays: 400)), isNull,
        reason: 'the target lies between the two');
    // +9.98% of the lower one, not +12.06%.
    final more = _ask(man, _read(2700, 80, -0.6, lowDays: 50))!;
    expect((more.pct, more.burnKcal), (9, 2650.0),
        reason: 'the card names the one the step was worked out on');
  });

  test('less only for whoever logs weekends, and more than the least', () {
    final man = _man();
    expect(_ask(man, _read(2100, 80, 0, thinWeekends: true)), isNull);
    expect(_ask(man, _read(2800, 80, -0.6, thinWeekends: true)), isNotNull,
        reason: 'more food may come without them');
    // The usual logged day: 1700 - 0.18 * 1100 = 1502.
    expect(_ask(man, _read(1700, 80, -0.18)), isNotNull);
    expect(_ask(man, _read(1700, 80, -0.19)), isNull);
    expect(_ask(man, _read(1700, 80, -0.19), floor: 1200), isNotNull);
    // Of the two readings of a low day the one as logged.
    expect(_ask(man, _read(1750, 80, -0.18, lowDays: 60)), isNull);
  });

  test('the last four weeks must not say something else', () {
    final man = _man();
    DailyBurn last(double kcal, {DailyBurnState state = DailyBurnState.known}) =>
        _read(kcal, 150, 0, state: state, window: 28);
    final less = _read(2100, 80, 0), more = _read(2800, 80, -0.6);
    // 5% of the formula, 120.47, on the same side of the target's 2,409.
    expect(_ask(man, less, lastWeeks: last(2288)), isNotNull);
    expect(_ask(man, less, lastWeeks: last(2289)), isNull);
    expect(_ask(man, more, lastWeeks: last(2530)), isNotNull);
    expect(_ask(man, more, lastWeeks: last(2529)), isNull);
    for (final reading in [less, more]) {
      expect(
          _ask(man, reading,
              lastWeeks: last(0, state: DailyBurnState.tooFast)),
          isNull);
      for (final s in [DailyBurnState.needsMore, DailyBurnState.doesNotFit]) {
        expect(_ask(man, reading, lastWeeks: last(0, state: s)), isNotNull);
      }
    }
  });

  test('back toward the formula is N5, in one step, and never past it', () {
    final low = _with(_man(), -10);
    expect((low['tdee'], low['daily_calories']), (2169, 1784));
    // -10 and 0.0961 * 0.9006 = 8.65 back: -1.3.
    final p = _ask(low, _read(2400, 80, -0.6))!;
    expect(_short(p), (_n5, -1, 2000, null, null));
    expect((p.lower, p.full.was?.pct), (false, -10));
    // Over the formula: to the formula, not beyond.
    expect(_short(_ask(low, _read(2700, 80, -0.6))), (_n5, 0, 2024, null, null));
    // It needs no second word from the last weeks.
    expect(
        _ask(low, _read(2400, 80, -0.6),
            lastWeeks: _read(2100, 80, 0, window: 28)),
        isNotNull);

    final high = _with(_man(), 10);
    expect(high['daily_calories'], 2265);
    final down = _ask(high, _read(2100, 80, 0))!;
    expect(_short(down), (_n5, 0, 2024, null, null));
    expect(down.lower, isTrue);
    expect(
        _ask(high, _read(2100, 80, 0),
            lastWeeks: _read(2650, 80, 0, window: 28)),
        isNull,
        reason: 'less food needs it');
  });

  test('a small correction: a big step ends on the formula', () {
    // -3 and 10 up, 3 and 10 down.
    expect(_short(_ask(_with(_man(), -3), _read(2700, 80, -0.6))),
        (_n5, 0, 2024, null, null));
    expect(_short(_ask(_with(_man(), 3), _read(2100, 80, 0))),
        (_n5, 0, 2024, null, null));
  });

  test('the correction in force counts, not the percent stored', () {
    // Six days: 1619 * 1.725 - 100 = 2692.775 by the formula; the burn learned
    // at four days, 2,169, stays: -19.45% in force. 10 of it back is -9.45.
    final low = _with(_man(), -10);
    final moved = {...low, 'days_per_week': 6};
    final six = {...moved, ...?recomputeDerivedTargets(moved, now: _now)};
    final share = burnShareInForce(inputsOfStoredTargets(six,
        now: _now, bodyFatCalcDisabled: false)!);
    expect(share, closeTo(-0.1945, 0.0002));
    final p = _ask(six, _read(2700, 80, -1))!;
    expect((p.code, p.pct), (_n5, -9));
  });

  test('a second step the same way ends a tenth from the formula', () {
    final low = _with(_man(), -4);
    expect(low['daily_calories'], 1928);
    // 1900: -21.14%, 17.1 more, 16.2 of it held at 10: -14, held at -10.
    final p = _ask(low, _read(1900, 60, -0.2))!;
    expect((p.code, p.pct, p.full.caloriesAfter), (_n2, -10, 1784));
    expect(p.full.was?.pct, -4);
    expect(_askAsTheApp(low, _read(1900, 60, -0.2))!.pct, -10);
    expect(kBurnProposalMaxPct, lessThanOrEqualTo(kBurnCorrectionMaxPct));
    // There already: the same logs ask for nothing more.
    expect(_ask(_with(_man(), -10), _read(1800, 60, -0.2)), isNull);
    final high = _with(_man(), 4);
    expect(_ask(high, _read(3000, 60, -0.9))!.pct, 10);
    expect(_ask(_with(_man(), 10), _read(3100, 60, -0.9)), isNull);
  });

  test('with the later bound: up to a fifth of the formula', () {
    // 1800: -25.29%, 10.3 more, 9.7 of it: -24.7, held at -20.
    final p = _ask(_with(_man(), -15), _read(1800, 60, -0.2),
        farthest: kBurnCorrectionMaxPct)!;
    expect(_short(p), (_n2, -20, 1543, -18, 1591));
    expect(p.full.was?.pct, -15);
  });

  test('further out than a tenth already: held, or moved back by the logs alone',
      () {
    // No card gets there today; a stored one or a new training week can.
    final low = _with(_man(), -15);
    expect(low['daily_calories'], 1663);
    expect(_ask(low, _read(1800, 60, -0.2)), isNull, reason: 'not to -10');
    // 2250: -6.62%, 8.4 back, 7.9 of it: -7. 2180: -9.5%, 5.5 back, 5.2: -10.
    expect(_ask(low, _read(2250, 60, -0.6))!.pct, -7);
    final p = _ask(low, _read(2170, 30, -0.6))!;
    // -9.94%, 5.06 back, 4.98 of it.
    expect((p.code, p.pct), (_n5, -10));
    // -18 and 5.3 back is -13: the bound does not make it more.
    final further = _ask(_with(_man(), -18), _read(2105, 30, -0.7))!;
    expect((further.code, further.pct), (_n5, -13));
    // Over the formula the same: logs far above do not pull 15 back to 10.
    final high = _with(_man(), 15);
    expect(_ask(high, _read(3100, 60, -0.9)), isNull, reason: 'not to 10');
    // 2570: 6.6%, 8.4 back, 7.9 of it: 7.
    final back = _ask(high, _read(2570, 60, 0))!;
    expect((back.code, back.pct, back.lower), (_n5, 7, true));
  });

  test('a share between two whole percents, further out than a tenth: held where '
      'it rounds to', () {
    // Learned at six days (2692.775 by the formula), then three days (2126.125)
    // or four (2409.45): the burn learned stays, the share moves.
    (Map<String, dynamic>, double) moved(int pct, int days) {
      final six = _with(_man({'days_per_week': 6}), pct);
      final p = {...six, 'days_per_week': days};
      final now = {...p, ...?recomputeDerivedTargets(p, now: _now)};
      return (
        now,
        burnShareInForce(inputsOfStoredTargets(now,
            now: _now, bodyFatCalcDisabled: false)!)
      );
    }

    final (ten, share) = moved(-13, 3);
    expect(share, closeTo(0.1019, 0.0002));
    expect(_ask(ten, _read(2900, 60, -0.9)), isNull, reason: 'held at 10');
    final (fifteen, more) = moved(3, 4);
    expect(more, closeTo(0.1513, 0.0002));
    expect(_ask(fifteen, _read(3100, 60, -0.9)), isNull, reason: 'held at 15');
    // Less by the logs: 2250 is 5.8%, 4.4 back, 4.1 of it.
    final back = _ask(ten, _read(2250, 60, 0.3));
    expect((back?.code, back?.pct), (null, null), reason: 'under 5 points');
    // 2126 is the formula itself: 10.2 back, 9.4 of it.
    final home = _ask(ten, _read(2126, 60, 0.3))!;
    expect((home.code, home.pct), (_n5, 1));
  });

  test('Gentle is half the way over the formula too, a half upward', () {
    // 5 stored, held at 10: 2650.395 - 385. Half is 7.5: 2602.206 - 385.
    final p = _ask(_with(_man(), 5), _read(3000, 60, -0.9))!;
    expect(_short(p), (_n2, 10, 2265, 8, 2217));
  });

  test('a correction that rests: from the formula, and it names what it replaces',
      () {
    final rested = {
      ..._with(_man(), -10),
      'lifestyle_activity': 'on_feet',
    };
    final now = {
      ...rested,
      ...?recomputeDerivedTargets(rested, now: _now),
    };
    // 1619 * 1.55 - 100 again: this job with 4 days is the same level.
    expect(burnShareInForce(inputsOfStoredTargets(now,
        now: _now, bodyFatCalcDisabled: false)!), 0);
    final p = _ask(now, _read((now['tdee'] as int) * 0.87, 60, 0))!;
    expect((p.code, p.full.was?.pct), (_n2, -10));
  });

  test('the least the app plans', () {
    // A woman of 26, 50 kg, 157 cm: 500 + 981.25 - 130 - 161 - 50 = 1140.
    Map<String, dynamic> small(Map<String, dynamic> more) => _man({
          'gender': 'female',
          'current_weight_kg': 50.0,
          'height_cm': 157.0,
          'target_weight_kg': 47.0,
          ...more,
        });
    final atFloor = small({'days_per_week': 3});
    // 1140 * 1.375 - 100 = 1467.5; the pace of 275 less is 1192.5.
    expect(atFloor['daily_calories'], 1200);
    expect(_ask(atFloor, _read(1300, 30, 0), kg: 50, floor: 1200), isNull,
        reason: 'nothing would change');
    // Maintaining she stands at 1,468: 10% less is over the least.
    final level =
        small({'days_per_week': 3, 'primary_goal': 'general_fitness'});
    expect(_short(_ask(level, _read(1300, 30, 0.2), kg: 50, floor: 1200)),
        (_n2, -10, 1321, -5, 1394));
    // Slowly cutting at 1,330 she comes down to the least, and the card says so.
    final slow = small({'days_per_week': 3, 'pace_preference': 'slow'});
    final p = _ask(slow, _read(1250, 20, 0.2), kg: 50, floor: 1200)!;
    expect((p.full.caloriesAfter, p.full.floorHeld), (1200, true));
  });

  test('a Gentle only where the step is 100 kcal or more', () {
    final woman = _man({
      'gender': 'female',
      'current_weight_kg': 55.0,
      'height_cm': 160.0,
      'primary_goal': 'general_fitness',
      'days_per_week': 2,
    });
    // 550 + 1000 - 130 - 161 - 50 = 1209; * 1.375 - 100 = 1562.375 or its
    // neighbour: 5% of it is under 100.
    final f = (woman['tdee'] as int).toDouble();
    final p = _ask(woman, _read(f * 0.948, 10, 0.2), kg: 55, floor: 1200)!;
    expect(p.pct, -5);
    expect(p.full.caloriesBefore! - p.full.caloriesAfter, inInclusiveRange(50, 99));
    expect(p.gentlePct, isNull);
  });

  test('who no card may ask to eat less', () {
    final man = _man();
    final less = _read(2100, 80, 0), more = _read(2800, 80, -0.6);
    // 175 cm: 18.5 is 56.66 kg, by the newest weight, not the profile's.
    expect(_ask(man, less, kg: 56.7), isNotNull);
    expect(_ask(man, less, kg: 56.6), isNull);
    expect(_ask(man, less, kg: null), isNull);
    expect(_ask(man, more, kg: 56.6), isNotNull, reason: 'more is allowed');
    final young = _man({'date_of_birth': '2009-06-01'});
    expect(_ask(young, _read((young['tdee'] as int) * 0.87, 60, 0)), isNull);
    // On the way to an underweight target; for a goal that does not cut the
    // target weight says nothing.
    expect(_ask(_man({'target_weight_kg': 56.0}), less), isNull);
    expect(_ask(_man({'target_weight_kg': 56.7}), less), isNotNull);
    expect(
        _ask(
            _man({'target_weight_kg': 56.0, 'primary_goal': 'general_fitness'}),
            _read(2100, 80, 0.2)),
        isNotNull);
    // A goal to gain does not help here.
    final build =
        _man({'primary_goal': 'build_muscle', 'target_weight_kg': 76.0});
    expect(_ask(build, _read(2100, 80, 0.5), kg: 56.6), isNull);
  });

  test('a target under the formula does not stay for one of them', () {
    final low = _with(_man(), -10);
    // No reading is needed, and none says otherwise.
    for (final reading in [null, _read(2169, 80, 0), _read(1700, 40, 0.2)]) {
      final p = _ask(low, reading, kg: 56.6)!;
      expect(_short(p), (_n5, 0, 2024, null, null));
      expect((p.why, p.burnKcal, p.lower),
          (BurnProposalWhy.notForThem, null, false));
    }
    expect(_ask(low, null), isNull);
    expect(_short(_ask(low, null, kg: null)), (_n5, 0, 2024, null, null),
        reason: 'no weight is known');
    expect(_ask(_with(_man(), 10), null, kg: 56.6), isNull,
        reason: 'over the formula');
    expect(_ask(_with(_man(), -2), null, kg: 56.6), isNull,
        reason: '48 kcal');
  });

  test('no reading, or a profile the formula has no answer for', () {
    final man = _man();
    expect(_ask(man, null), isNull);
    for (final s in [
      DailyBurnState.needsMore,
      DailyBurnState.tooFast,
      DailyBurnState.doesNotFit,
    ]) {
      expect(_ask(man, _read(2100, 80, 0, state: s)), isNull);
    }
    final less = _read(2100, 80, 0);
    expect(_ask({}, less), isNull);
    for (final kcal in [null, '2024', double.nan, double.infinity]) {
      expect(_ask({...man, 'daily_calories': kcal}, less), isNull,
          reason: '$kcal');
    }
    expect(_ask({...man, 'date_of_birth': null}, less), isNull);
    for (final kcal in [2100.0, 2800.0]) {
      expect(_ask(man, _read(kcal, double.nan, kcal < 2400 ? 0 : -0.6)), isNull);
      for (final rate in [double.nan, double.infinity, double.negativeInfinity]) {
        expect(_ask(man, _read(kcal, 80, rate)), isNull, reason: '$rate');
      }
    }
  });

  test('the least a card changes is 50 kcal, and 100 for a Gentle beside it',
      () {
    final moved = <int>{}, beside = <int>{}, alone = <int>{};
    for (var kg = 60.0; kg <= 95; kg += 5) {
      // What is stored may lie some kcal off (another phone's rounding).
      for (var off = -140; off <= 60; off++) {
        final man = _man({'current_weight_kg': kg, 'target_weight_kg': kg - 3});
        final from = (man['daily_calories'] as int) + off;
        final burn = (man['tdee'] as int) * 0.94;
        final p = _ask({...man, 'daily_calories': from}, _read(burn, 10, 0),
            kg: kg, floor: 1200);
        if (p == null) continue;
        final by = from - p.full.caloriesAfter;
        moved.add(by);
        (p.gentle == null ? alone : beside).add(by);
      }
    }
    int least(Set<int> v) => v.reduce((a, b) => a < b ? a : b);
    int most(Set<int> v) => v.reduce((a, b) => a > b ? a : b);
    expect((least(moved), least(beside), most(alone)), (50, 100, 99));
  });

  test('a target a little off its own number moves to the card\'s', () {
    // A second phone rounds another weight in: the card starts from what is
    // stored and ends on what the formula gives.
    final p = _ask({..._man(), 'daily_calories': 2050}, _read(2100, 80, 0))!;
    expect((p.full.caloriesBefore, p.full.caloriesAfter), (2050, 1784));
  });

  test('a burn under the least the app plans is not printed', () {
    String said(bool higher) => ProposalCopy.calorieReason(
        weeks: 8, higher: higher, burn: null, assumed: 1150);
    expect(said(true), endsWith('higher than planned. By your logs it holds on '
        'less than the 1,150 kcal a day your target assumes.'));
    expect(said(false), endsWith('lower than planned. By your logs it holds on '
        'more than the 1,150 kcal a day your target assumes.'));
    // Nor the burn the target stands on.
    String without(int? burn) => ProposalCopy.calorieReason(
        weeks: 8, higher: false, burn: burn, assumed: null);
    expect(without(1450), endsWith('By your logs it holds at about 1,450 kcal a '
        'day, more than your target assumes.'));
    expect(without(null),
        endsWith('By your logs it holds on more than your target assumes.'));
  });

  test('the line of a correction the formula has caught up with', () {
    expect(ProposalCopy.burnLine(0), endsWith('the same as the formula.'));
    expect(ProposalCopy.burnLine(-1), endsWith('1% under the formula.'));
    expect(ProposalCopy.burnLine(1), endsWith('1% over the formula.'));
  });

  test('the simulation the plan speaks of has this very rule', () {
    // Written by `python3 docs/plans/athlete-state-as4a4-sim.py cases`.
    final cases = jsonDecode(
            File('test/fixtures/burn_card_cases.json').readAsStringSync())
        as List;
    expect(cases, hasLength(400));
    var cards = 0;
    for (final c in cases.cast<Map<String, dynamic>>()) {
      final male = c['male'] as bool;
      final start = _man({
        'gender': male ? 'male' : 'female',
        'current_weight_kg': c['kg'],
        'height_cm': (c['cm'] as num).toDouble(),
        'primary_goal': c['goal'],
        'pace_preference': c['pace'],
        'target_weight_kg':
            (c['kg'] as double) + (c['goal'] == 'build_muscle' ? 5 : -1),
      });
      final pct = c['pct'] as int;
      final last = c['last'];
      final card = _ask(
        pct == 0 ? start : _with(start, pct),
        _read(c['kcal'], c['error'], c['rate'],
            lowDays: (c['low_days'] as num).toDouble(),
            thinWeekends: c['thin']),
        lastWeeks: last == null
            ? null
            : last == 'fast'
                ? _read(0, 0, 0, state: DailyBurnState.tooFast, window: 28)
                : _read((last as num).toDouble(), 150, 0, window: 28),
        kg: c['kg'],
        floor: male ? 1500 : 1200,
        // The simulation's bound, the later one.
        farthest: kBurnCorrectionMaxPct,
      );
      expect(card?.pct, c['answer'], reason: '$c');
      if (card != null) cards++;
    }
    expect(cards, greaterThan(150));
  });
}
