// AS4a-1: what the user burns. Plan docs/plans/athlete-state-as4a1-daily-burn.md, D2.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';

/// A Monday.
const _asOf = '2026-12-21';

/// The key [ago] days before [asOf]. Ago 1, 8, 15 ... is a Sunday, 2, 9 ... a
/// Saturday.
String _key(int ago, {String asOf = _asOf}) =>
    dayKeyOf(parseDayKey(asOf)!.subtract(Duration(days: ago)));

/// A good logging day.
NutritionDay _day(int ago, double kcal,
        {String asOf = _asOf, Set<String> slots = const {'lunch', 'dinner'}}) =>
    NutritionDay(
      date: _key(ago, asOf: asOf),
      logged: true,
      calories: kcal,
      mealSlots: slots,
    );

Iterable<int> _range(int from, int to) => [for (var i = from; i <= to; i++) i];

List<NutritionDay> _food(Iterable<int> agos, {double kcal = 2000}) =>
    [for (final a in agos) _day(a, kcal)];

/// Weigh-ins on [agos]; [kgPerWeek] is the change, 80 kg on the last day.
List<(String, double)> _ins(Iterable<int> agos, {double kgPerWeek = 0}) =>
    [for (final a in agos) (_key(a), 80 - kgPerWeek * a / 7)];

/// 14 food days and 8 weigh-ins that just pass in the 28 days a goal set 27
/// days ago leaves: 6 food days before the middle and 8 after, 2 at a weekend.
const _bareFood = [26, 25, 24, 21, 20, 19, 12, 11, 10, 5, 4, 3, 2, 1];
const _bareIns = [27, 25, 23, 21, 9, 7, 5, 3];

DailyBurn _bareWith(double Function(int ago) kcal) => dailyBurnOf(
      [for (final a in _bareFood) _day(a, kcal(a))],
      _ins(_bareIns),
      asOfKey: _asOf,
      sinceKey: _key(27),
    );

DailyBurn _bare({
  Iterable<int> food = _bareFood,
  Iterable<int> ins = _bareIns,
}) =>
    dailyBurnOf(_food(food), _ins(ins),
        asOfKey: _asOf, sinceKey: _key(27));

void main() {
  group('the estimate', () {
    test('losing half a kilo a week on 2,000 burns 2,550', () {
      final r = dailyBurnOf(_food(_range(1, 90)),
          _ins(_range(0, 90), kgPerWeek: -0.5),
          asOfKey: _asOf);
      expect(r.state, DailyBurnState.known);
      expect(r.kcal, moreOrLessEquals(2550, epsilon: 0.01));
      expect(r.kcalAsLogged, r.kcal);
      expect(r.confidence, FactConfidence.high);
      expect(r.kgPerWeek, moreOrLessEquals(-0.5, epsilon: 1e-3));
      expect((r.foodDays, r.weighInDays, r.windowDays, r.asOfKey, r.missing),
          (55, 56, 56, _asOf, null));
      // Weights on a line and equal days: only what cannot be seen is left.
      expect(r.errorKcal,
          moreOrLessEquals(2550 * 0.12 * math.pow(0.5, 1.5), epsilon: 0.01));
    });

    test('weekends logged less than half as often as the other days', () {
      // 55 days before today: 16 at a weekend, 39 others, all of these logged.
      final others = [for (final a in _range(1, 55)) if (a % 7 != 1 && a % 7 != 2) a];
      final weekends = [for (final a in _range(1, 55)) if (a % 7 == 1 || a % 7 == 2) a];
      expect((others.length, weekends.length), (39, 16));
      bool thin(Iterable<int> logged) {
        final r = dailyBurnOf(_food([...others, ...logged]), _ins(_range(0, 60)),
            asOfKey: _asOf);
        expect((r.state, r.windowDays), (DailyBurnState.known, 56));
        return r.weekendsThin;
      }

      expect(thin(weekends), isFalse);
      expect(thin(weekends.take(8)), isFalse, reason: 'exactly half');
      expect(thin(weekends.take(7)), isTrue);
      // Half of all days logged, weekends like the others.
      final r = dailyBurnOf(
          _food([for (final a in _range(1, 55)) if (a.isOdd) a]), _ins(_range(0, 60)),
          asOfKey: _asOf);
      expect(r.weekendsThin, isFalse);
    });

    test('gaining 0.35 kg a week on 2,000 burns 1,615', () {
      final r = dailyBurnOf(_food(_range(1, 60)),
          _ins(_range(0, 60), kgPerWeek: 0.35),
          asOfKey: _asOf);
      expect(r.kcal, moreOrLessEquals(1615, epsilon: 0.01));
    });

    test('two weekend days in seven, however many were logged', () {
      // 12 weekdays at 2,000 and two weekend days at 2,700.
      final r = dailyBurnOf(
        [
          for (final a in _bareFood) _day(a, a <= 2 ? 2700 : 2000),
        ],
        _ins(_bareIns),
        asOfKey: _asOf,
        sinceKey: _key(27),
      );
      expect(r.kcal, moreOrLessEquals(2200, epsilon: 0.01));
    });

    test('the food of the day of the reading does not count', () {
      final before = _bare();
      final r = dailyBurnOf([..._food(_bareFood), _day(0, 9000)],
          _ins(_bareIns),
          asOfKey: _asOf, sinceKey: _key(27));
      expect(r, before);
      expect(before.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    });

    test('days after the reading do not count, food or weight', () {
      final r = dailyBurnOf(
        [..._food(_bareFood), _day(-1, 9000), _day(-2, 9000)],
        [..._ins(_bareIns), (_key(-1), 40.0)],
        asOfKey: _asOf,
        sinceKey: _key(27),
      );
      expect(r, _bare());
    });
  });

  group('which days count', () {
    test('one meal slot is no food day, whatever it holds', () {
      final r = dailyBurnOf(
        [
          for (final a in _bareFood)
            _day(a, 2000, slots: a == 26 ? const {'dinner'} : const {
              'breakfast',
              'snacks',
            }),
        ],
        _ins(_bareIns),
        asOfKey: _asOf,
        sinceKey: _key(27),
      );
      expect((r.foodDays, r.missing), (13, DailyBurnGap.foodDays));
    });

    test('no calories, less than none, or not a number: no food day', () {
      for (final bad in [
        0.0,
        -200.0,
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        final r = dailyBurnOf(
          [for (final a in _bareFood) _day(a, a == 26 ? bad : 2000)],
          _ins(_bareIns),
          asOfKey: _asOf,
          sinceKey: _key(27),
        );
        expect((r.foodDays, r.missing), (13, DailyBurnGap.foodDays),
            reason: '$bad');
      }
    });

    test('a key that is no day is skipped, a repeated one counts once, the last',
        () {
      final r = dailyBurnOf(
        [
          const NutritionDay(
              date: 'yesterday',
              logged: true,
              calories: 9000,
              mealSlots: {'lunch', 'dinner'}),
          _day(26, 9000),
          ..._food(_bareFood),
        ],
        _ins(_bareIns),
        asOfKey: _asOf,
        sinceKey: _key(27),
      );
      expect(r, _bare());
    });

  });

  group('low days: low, or not finished', () {
    /// 55 days of logs at 2,000, those on [lows] at [kcal].
    DailyBurn of(Iterable<int> lows, {double kcal = 600}) => dailyBurnOf(
          [for (final a in _range(1, 55)) _day(a, lows.contains(a) ? kcal : 2000)],
          _ins(_range(0, 55)),
          asOfKey: _asOf,
        );

    test('the range spans both readings', () {
      final r = _bareWith((a) => a == 26 ? 600 : 2000);
      // Counted: 11 weekdays at 2,000 and one at 600; left out: 2,000.
      const counted = (5 * (11 * 2000 + 600) / 12 + 2 * 2000) / 7;
      expect(r.foodDays, 14);
      expect(r.kcal, moreOrLessEquals((counted + 2000) / 2, epsilon: 0.01));
      expect(r.kcalAsLogged, moreOrLessEquals(counted, epsilon: 0.01));
      const spread = 11 * 1400 * 1400 / 12 / 12; // the one far from its mean
      final own = math.sqrt(spread * (25 / 49 / 12 + 4 / 49 / 2) +
          math.pow(counted * 0.12 * math.pow(14 / 18, 1.5), 2));
      expect(r.errorKcal,
          moreOrLessEquals(own + (2000 - counted) / 2, epsilon: 0.01));
    });

    test('half of the middle day is no low day, a little less is', () {
      final half = of(const [3], kcal: 1000), less = of(const [3], kcal: 999);
      // 39 weekdays: counted, the one takes 1,000 / 39 x 5 / 7 off.
      expect(half.kcal, moreOrLessEquals(2000 - 5000 / 7 / 39, epsilon: 0.01));
      expect(less.kcal,
          moreOrLessEquals(2000 - 5005 / 7 / 39 / 2, epsilon: 0.01));
    });

    test('the middle of an even number of days lies between the two', () {
      // Seven days of 1,000 and seven of 3,000: the middle is 2,000, and 1,000
      // is not under half of it.
      final r = _bareWith((a) => a.isEven ? 1000 : 3000);
      expect(r.kcal, r.kcalAsLogged);
      final less = _bareWith((a) => a == 4 ? 900 : a.isEven ? 1000 : 3000);
      expect(less.kcal, greaterThan(less.kcalAsLogged!));
    });

    test('a group with nothing but low days keeps them', () {
      final weekend = [
        for (final a in _range(1, 55))
          if (a % 7 == 1 || a % 7 == 2) a,
      ];
      final r = of(weekend, kcal: 500);
      expect(r.kcal, moreOrLessEquals((5 * 2000 + 2 * 500) / 7, epsilon: 0.01));
      expect(r.lowDaysWiden, isFalse);
    });

    test('they are named only when they alone keep the reading from a good one',
        () {
      // Every Tuesday: ago 6, 13, 20 ...
      final weekly = of([for (final a in _range(1, 55)) if (a % 7 == 6) a]);
      expect((weekly.confidence, weekly.lowDaysWiden),
          (FactConfidence.medium, true));
      final one = of(const [6]);
      expect((one.confidence, one.lowDaysWiden), (FactConfidence.high, false));
      // Four weeks alone are rough already, low day or not.
      final short = dailyBurnOf(
        [for (final a in _range(1, 27)) _day(a, a == 6 ? 600 : 2000)],
        _ins(_range(0, 27)),
        asOfKey: _asOf,
        sinceKey: _key(27),
      );
      expect((short.confidence, short.lowDaysWiden),
          (FactConfidence.medium, false));
    });
  });

  test('an error over a third of the estimate is no number', () {
    // Every second day 3,600 and 400 by turns: the wider the turns, the wider
    // the error, at the same middle.
    DailyBurn swing(double by) => _bareWith(
        (ago) => 2000 + (_bareFood.indexOf(ago).isEven ? by : -by));
    final fits = swing(300);
    expect(fits.state, DailyBurnState.known);
    expect(fits.errorKcal! / fits.kcal!, lessThan(1 / 3));
    final wide = swing(1900);
    expect((wide.state, wide.missing, wide.kcal, wide.errorKcal),
        (DailyBurnState.needsMore, DailyBurnGap.uneven, null, null));
    expect((wide.foodDays, wide.weighInDays), (14, 8));
    expect(wide.confidence, FactConfidence.notEnoughData);
  });

  group('the bars, one below and at each', () {
    test('at every bar at once there is a reading', () {
      final r = _bare();
      expect(r.state, DailyBurnState.known);
      expect((r.foodDays, r.weighInDays, r.windowDays, r.missing),
          (14, 8, 28, null));
      expect(r.lowDaysWiden, isFalse);
    });

    void short(String name, DailyBurnGap gap,
        {Iterable<int> food = _bareFood, Iterable<int> ins = _bareIns}) {
      test(name, () {
        final r = _bare(food: food, ins: ins);
        expect((r.state, r.missing), (DailyBurnState.needsMore, gap));
        expect((r.kcal, r.errorKcal, r.confidence),
            (null, null, FactConfidence.notEnoughData));
        expect((r.foodDays, r.weighInDays), (food.length, ins.length));
      });
    }

    short('13 food days', DailyBurnGap.foodDays, food: _bareFood.skip(1));
    short('7 weigh-ins', DailyBurnGap.weighIns, ins: _bareIns.skip(1));
    short('the last weigh-in 8 days old', DailyBurnGap.lastWeighIn,
        ins: const [27, 25, 23, 21, 12, 11, 10, 8]);
    short('one weekend day', DailyBurnGap.weekend,
        food: const [26, 25, 24, 21, 20, 19, 12, 11, 10, 6, 5, 4, 3, 1]);
    short('5 food days before the middle', DailyBurnGap.spread,
        food: const [26, 25, 24, 21, 20, 13, 12, 11, 10, 5, 4, 3, 2, 1]);
    short('5 food days after the middle', DailyBurnGap.spread,
        food: const [27, 26, 25, 24, 21, 20, 19, 18, 17, 5, 4, 3, 2, 1]);
    short('3 weigh-ins before the middle', DailyBurnGap.spread,
        ins: const [27, 25, 23, 11, 9, 7, 5, 3]);
    short('the halves\' weigh-ins 9.5 days apart', DailyBurnGap.spread,
        ins: const [18, 17, 16, 15, 11, 8, 6, 1]);

    test('the last weigh-in 7 days old, and 6 food days after the middle, pass',
        () {
      expect(_bare(ins: const [27, 25, 23, 21, 12, 11, 10, 7]).state,
          DailyBurnState.known);
      expect(
          _bare(food: const [27, 26, 25, 24, 21, 20, 19, 18, 6, 5, 4, 3, 2, 1])
              .state,
          DailyBurnState.known);
      expect(_bare(ins: const [18, 17, 16, 15, 11, 7, 6, 1]).state,
          DailyBurnState.known);
    });

    test('weekends only: 16 of them and one other day are not a week', () {
      final weekend = [
        for (final a in _range(1, 56))
          if (a % 7 == 1 || a % 7 == 2) a,
      ];
      DailyBurn of(List<int> others) => dailyBurnOf(
          _food([...weekend, ...others]), _ins(_range(0, 55)),
          asOfKey: _asOf);
      final one = of([3]);
      expect((one.state, one.missing, one.foodDays),
          (DailyBurnState.needsMore, DailyBurnGap.spread, 17));
      expect(of([3, 4]).state, DailyBurnState.known);
    });

    test('of several bars the first is named', () {
      // Two food days, none at a weekend, no weigh-in.
      expect(_bare(food: const [4, 3], ins: const []).missing,
          DailyBurnGap.foodDays);
      const weekdaysOnly = [
        27, 26, 25, 24, 21, 20, 19, 18, 17, 14, 13, 12, 11, 10, //
      ];
      expect(_bare(food: weekdaysOnly, ins: const [27]).missing,
          DailyBurnGap.weighIns);
      expect(_bare(food: weekdaysOnly, ins: _range(14, 27)).missing,
          DailyBurnGap.lastWeighIn);
      expect(_bare(food: weekdaysOnly, ins: _range(0, 9)).missing,
          DailyBurnGap.weekend);
    });

    test('a weigh-in that is no weight does not make the last one fresh', () {
      final r = dailyBurnOf(
        _food(_bareFood),
        [
          ..._ins(const [27, 25, 23, 21, 12, 11, 10, 8]),
          (_key(1), 0.0),
          (_key(2), double.nan),
          ('soon', 80.0),
        ],
        asOfKey: _asOf,
        sinceKey: _key(27),
      );
      expect((r.missing, r.weighInDays), (DailyBurnGap.lastWeighIn, 8));
    });

    test('nor does one of a day after the reading', () {
      final old = _ins(const [27, 25, 23, 21, 12, 11, 10, 8]);
      final r = dailyBurnOf(_food(_bareFood), [...old, (_key(-1), 80.0)],
          asOfKey: _asOf, sinceKey: _key(27));
      expect(r.missing, DailyBurnGap.lastWeighIn);
      // The same on a Tuesday whose own reading has that weigh-in: Monday is
      // not known, today is.
      final week = dailyBurnThisWeek(
          _food([..._bareFood, 0]), [...old, (_key(-1), 80.0)],
          todayKey: _key(-1), sinceKey: _key(27));
      expect((week.state, week.asOfKey), (DailyBurnState.known, _key(-1)));
    });

    test('nothing logged at all', () {
      final r = dailyBurnOf(const [], const [],
          asOfKey: _asOf);
      expect(
          (r.state, r.missing, r.foodDays, r.weighInDays, r.windowDays),
          (DailyBurnState.needsMore, DailyBurnGap.foodDays, 0, 0, 56));
    });
  });

  group('the windows', () {
    test('the longest one that passes answers', () {
      // 2,000 a day for four weeks, 2,600 in the four before.
      final r = dailyBurnOf(
        [
          for (final a in _range(1, 55)) _day(a, a <= 28 ? 2000 : 2600),
        ],
        _ins(_range(0, 55)),
        asOfKey: _asOf,
      );
      expect(r.windowDays, 56);
      expect(r.kcal, greaterThan(2200));
    });

    test('28 days of logs are read by the window of 42', () {
      final r = dailyBurnOf(_food(_range(1, 27)), _ins(_range(0, 27)),
          asOfKey: _asOf);
      expect((r.state, r.windowDays, r.foodDays), (DailyBurnState.known, 42, 27));
    });

    test('20 days of logs, daily, are read by the window of 28', () {
      final r = dailyBurnOf(_food(_range(1, 19)), _ins(_range(0, 19)),
          asOfKey: _asOf);
      expect((r.state, r.windowDays, r.foodDays, r.weighInDays),
          (DailyBurnState.known, 28, 19, 20));
    });

    test('only the windows asked', () {
      final r = dailyBurnOf(_food(_range(1, 90)), _ins(_range(0, 90)),
          asOfKey: _asOf, windows: const [28]);
      expect((r.state, r.windowDays, r.foodDays), (DailyBurnState.known, 28, 27));
    });

    test('a goal changed inside the window: nothing before it counts', () {
      final days = [
        for (final a in _range(1, 55)) _day(a, a <= 30 ? 2000 : 3000),
      ];
      final r = dailyBurnOf(days, _ins(_range(0, 55)),
          asOfKey: _asOf, sinceKey: _key(30));
      expect((r.windowDays, r.foodDays), (31, 30));
      expect(r.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    });

    test('a goal changed on the day of the reading, and after it', () {
      for (final (ago, length) in [(0, 1), (-1, 0), (-9, 0)]) {
        final r = dailyBurnOf(_food(_range(1, 55)), _ins(_range(0, 55)),
            asOfKey: _asOf, sinceKey: _key(ago));
        expect((r.state, r.missing, r.foodDays, r.windowDays),
            (DailyBurnState.needsMore, DailyBurnGap.foodDays, 0, length),
            reason: 'changed $ago days ago');
      }
    });

    test('the progress is that of the longest window', () {
      // Two weeks of daily logs six weeks ago, one week now: 21 food days in 56
      // days, 7 in 28.
      final agos = [..._range(1, 7), ..._range(42, 55)];
      final r = dailyBurnOf(_food(agos), _ins([0, 2, 4]),
          asOfKey: _asOf);
      expect((r.missing, r.foodDays, r.weighInDays, r.windowDays),
          (DailyBurnGap.weighIns, 21, 3, 56));
    });

    test('ten years of days read like the last eight weeks', () {
      expect(
        dailyBurnOf(_food(_range(1, 3650)), _ins(_range(0, 3650)),
            asOfKey: _asOf),
        dailyBurnOf(_food(_range(1, 55)), _ins(_range(0, 55)),
            asOfKey: _asOf),
      );
    });
  });

  group('too fast', () {
    test('every window: no number, the counts of the longest', () {
      final r = dailyBurnOf(
          _food(_range(1, 55)), _ins(_range(0, 55), kgPerWeek: -1.5),
          asOfKey: _asOf);
      expect((r.state, r.kcal, r.errorKcal, r.missing),
          (DailyBurnState.tooFast, null, null, null));
      expect(r.confidence, FactConfidence.notEnoughData);
      expect((r.foodDays, r.weighInDays, r.windowDays), (55, 56, 56));
    });

    test('and the same upward', () {
      final r = dailyBurnOf(
          _food(_range(1, 55)), _ins(_range(0, 55), kgPerWeek: 1.5),
          asOfKey: _asOf);
      expect(r.state, DailyBurnState.tooFast);
    });

    test('a drop five weeks ago: the last four weeks answer', () {
      final r = dailyBurnOf(
        _food(_range(1, 55)),
        [for (final a in _range(0, 55)) (_key(a), a >= 28 ? 90.0 : 80.0)],
        asOfKey: _asOf,
      );
      expect((r.state, r.windowDays), (DailyBurnState.known, 28));
      expect(r.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    });

    test('a long window too fast and the short one under a bar: too fast', () {
      // The last weeks hold too few food days for the 28-day window.
      final r = dailyBurnOf(
        _food(_range(10, 55)),
        [for (final a in _range(0, 55)) (_key(a), a >= 28 ? 90.0 : 80.0)],
        asOfKey: _asOf,
      );
      expect((r.state, r.windowDays), (DailyBurnState.tooFast, 56));
    });
  });

  group('the error', () {
    // 28 days, daily weigh-ins, all but the day of the reading logged; the
    // halves' middle days are 14 apart.
    double blind(double kcal) => kcal * 0.12;

    test('the weigh-ins', () {
      // A scale that reads 0.7 over and under in turn, seven of each a half.
      final r = dailyBurnOf(
        _food(_range(1, 27)),
        [for (final a in _range(0, 27)) (_key(a), a.isEven ? 80.7 : 79.3)],
        asOfKey: _asOf,
        sinceKey: _key(27),
      );
      expect(r.kcal, moreOrLessEquals(2000, epsilon: 0.01));
      // Per half: the squares sum to 14 x 0.49, over 13, over 14.
      final rate = 1.25 * math.sqrt(2 * 0.49 / 13) / 2;
      expect(
          r.errorKcal,
          moreOrLessEquals(
              math.sqrt(math.pow(rate * 1100, 2) + math.pow(blind(2000), 2)),
              epsilon: 0.6)); // the rate's error is kept to three decimals
    });

    test('the food', () {
      // 27 days: 8 at a weekend (1,900 and 2,300 in turn), 19 others at 2,000
      // but two at 1,800 and 2,200.
      final days = [
        for (final a in _range(1, 27))
          _day(
              a,
              a % 7 == 1
                  ? 1900
                  : a % 7 == 2
                      ? 2300
                      : a == 4
                          ? 1800
                          : a == 5
                              ? 2200
                              : 2000),
      ];
      final r = dailyBurnOf(days, _ins(_range(0, 27)),
          asOfKey: _asOf, sinceKey: _key(27));
      const kcal = (5 * 2000 + 2 * 2100) / 7;
      expect(r.kcal, moreOrLessEquals(kcal, epsilon: 0.01));
      const spread = (2 * 200 * 200 + 8 * 200 * 200) / 25;
      const food = spread * (25 / 49 / 19 + 4 / 49 / 8);
      expect(
          r.errorKcal,
          moreOrLessEquals(math.sqrt(food + math.pow(blind(kcal), 2)),
              epsilon: 0.01));
    });

    test('a good reading up to 10% of it', () {
      // Weights on a line, equal days: 12% x (14 / gap)^1.5 is 10% at a gap of
      // 15.81 days. Daily: a window of 31 days has a gap of 15.5, one of 32 has
      // 16.
      DailyBurn since(int ago) =>
          dailyBurnOf(_food(_range(1, 55)), _ins(_range(0, 55)),
              asOfKey: _asOf, sinceKey: _key(ago));
      expect(since(30).confidence, FactConfidence.medium);
      expect(since(31).confidence, FactConfidence.high);
    });
  });

  group('does not fit', () {
    DailyBurn of(double kcal) =>
        dailyBurnOf(_food(_range(1, 55), kcal: kcal), _ins(_range(0, 55)),
            asOfKey: _asOf);

    test('when even the upper end is under 800', () {
      // Eight daily weeks: a tenth either way.
      expect(of(727).state, DailyBurnState.doesNotFit); // up to 799.7
      expect(of(728).state, DailyBurnState.known); // up to 800.8
    });

    test('a wider range reaches further', () {
      // Four daily weeks: 12% either way.
      DailyBurn four(double kcal) => dailyBurnOf(
          _food(_range(1, 27), kcal: kcal), _ins(_range(0, 27)),
          asOfKey: _asOf, sinceKey: _key(27));
      expect(four(714).state, DailyBurnState.doesNotFit);
      expect(four(715).state, DailyBurnState.known);
    });

    test('over 6,000, and at it', () {
      expect(of(6001).state, DailyBurnState.doesNotFit);
      expect(of(6000).state, DailyBurnState.known);
    });

    test('no number comes with it, and no shorter window is asked', () {
      // 500 a day for four weeks, then 900: the last 28 days would fit.
      final r = dailyBurnOf(
        [for (final a in _range(1, 55)) _day(a, a >= 28 ? 500 : 900)],
        _ins(_range(0, 55)),
        asOfKey: _asOf,
      );
      expect((r.state, r.kcal, r.errorKcal, r.kcalAsLogged, r.missing),
          (DailyBurnState.doesNotFit, null, null, null, null));
      expect(r.confidence, FactConfidence.notEnoughData);
      expect((r.foodDays, r.windowDays), (55, 56));
    });
  });

  group('one reading a week', () {
    /// Eight weeks up to and with the Sunday after [_asOf]; every day from
    /// Monday on is dearer than those before.
    final days = [
      for (final a in _range(-6, 60)) _day(a, a <= 0 ? 3500 : 2000),
    ];
    final ins = _ins(_range(-6, 60));
    DailyBurn on(int daysAfterMonday, {String? sinceKey}) => dailyBurnThisWeek(
        days, ins,
        todayKey: _key(-daysAfterMonday), sinceKey: sinceKey);

    test('Monday to Sunday give the reading of Monday', () {
      final monday = dailyBurnOf(days, ins, asOfKey: _asOf);
      for (final d in _range(0, 6)) {
        expect(on(d), monday, reason: '$d days after Monday');
      }
      expect(monday.asOfKey, _asOf);
      expect(monday.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    });

    test('the next Monday moves on', () {
      final next = on(7);
      expect(next.asOfKey, _key(-7));
      expect(next.kcal, greaterThan(2050));
    });

    test('a first reading comes the day it can, not the next Monday', () {
      // The 14th food day is Wednesday: Monday had 12.
      const agos = [26, 25, 24, 21, 20, 19, 10, 5, 4, 3, 2, 1, 0, -1];
      DailyBurn at(int d) => dailyBurnThisWeek(_food(agos),
          _ins(const [26, 25, 23, 21, 9, 7, 5, 3]),
          todayKey: _key(-d), sinceKey: _key(26));
      expect((at(1).state, at(1).foodDays, at(1).asOfKey),
          (DailyBurnState.needsMore, 13, _key(-1)));
      expect((at(2).state, at(2).foodDays, at(2).asOfKey),
          (DailyBurnState.known, 14, _key(-2)));
    });

    test('a goal changed on Tuesday starts the count again', () {
      final r = on(3, sinceKey: _key(-1));
      expect((r.state, r.missing, r.foodDays, r.asOfKey),
          (DailyBurnState.needsMore, DailyBurnGap.foodDays, 2, _key(-3)));
    });

    test('a Monday reading stands when today no longer fits', () {
      // The meals of Monday and Tuesday were barely logged.
      final low = [for (final a in _range(-1, 55)) _day(a, a <= 0 ? 1 : 728)];
      final r = dailyBurnThisWeek(low, _ins(_range(-2, 55)),
          todayKey: _key(-2));
      expect(
          dailyBurnOf(low, _ins(_range(-2, 55)),
                  asOfKey: _key(-2))
              .state,
          DailyBurnState.doesNotFit);
      expect((r.state, r.asOfKey), (DailyBurnState.known, _asOf));
    });

    test('a meal added or deleted on Tuesday leaves it equal', () {
      expect(
          dailyBurnThisWeek([...days, _day(-1, 5)], ins,
              todayKey: _key(-1)),
          on(1));
    });

    test('only the windows asked', () {
      final r = dailyBurnThisWeek(days, ins,
          todayKey: _key(-3), windows: const [28]);
      expect((r.windowDays, r.asOfKey), (28, _asOf));
      // No Monday reading in a window nobody can fill: today is asked alike.
      final none = dailyBurnThisWeek(_food([1]), _ins([1]),
          todayKey: _key(-3), windows: const [28]);
      expect((none.windowDays, none.asOfKey), (28, _key(-3)));
    });

    test('a today that is no day throws', () {
      expect(
          () => dailyBurnThisWeek(days, ins, todayKey: 'today'),
          throwsA(isA<Error>()));
      expect(() => dailyBurnOf(days, ins, asOfKey: 'today'),
          throwsA(isA<Error>()));
    });

    test('a Monday that does not fit does not hold the week', () {
      // Monday reads under the floor; Tuesday no longer does.
      final r = dailyBurnThisWeek(
        [for (final a in _range(0, 55)) _day(a, a == 0 ? 3000 : 720)],
        _ins(_range(-1, 55)),
        todayKey: _key(-1),
      );
      expect((r.state, r.asOfKey), (DailyBurnState.known, _key(-1)));
    });
  });
}
