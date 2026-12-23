// AS2b1 (OI-299), T1 and T2: the entries of the Captain's Log and their words.
// Plan docs/plans/athlete-state-as2b-captains-log-screen.md, D1, D2, D9.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/services/health_habits.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';

const none = FactConfidence.notEnoughData;
const low = FactConfidence.low;
const medium = FactConfidence.medium;
const high = FactConfidence.high;

TrainingPattern pattern(FactConfidence c,
        {List<int> days = const [1, 3, 5], int sessions = 6, int span = 21}) =>
    (
      fromDay: '2026-11-01',
      lastDay: '2026-12-19',
      toDay: '2026-12-20',
      spanDays: span,
      sessions: sessions,
      byWeekday: const {1: 2, 3: 2, 5: 2},
      occurrences: const {},
      usualWeekdays: days,
      confidence: c,
    );

LoggingConsistency logging(FactConfidence c, {int good = 11, int window = 28}) =>
    (
      fromDay: '2026-11-22',
      toDay: '2026-12-19',
      goodDays: good,
      windowDays: window,
      perWeek: null,
      weeks: const [],
      confidence: c,
    );

TopFoods foods(int days, [List<String> favourites = const []]) => TopFoods(
      itemisedDays: days,
      favourites: [
        for (final f in favourites)
          FoodStat(name: f, count: 3, protein: 0, calories: 0, days: 3),
      ],
    );

const _today = '2026-12-20';

/// The weigh-in day [index] days into a window of [length] days ending today.
String _day(int index, int length) => dayKeyOf(
    parseDayKey(_today)!.subtract(Duration(days: length - 1 - index)));

/// The real trend of weigh-ins on [days] of a window of [length] days (28: no
/// goal day), falling [kgPerWeek] from 80 kg.
WeightTrend trendOf(Iterable<int> days,
        {int length = 28, double kgPerWeek = -0.4}) =>
    weightTrend(
      [for (final d in days) (_day(d, length), 80 + kgPerWeek * d / 7)],
      todayKey: _today,
      sinceKey: length == 28 ? null : _day(0, length),
    );

/// A usable trend with a rate chosen by hand.
WeightTrend rated(double rate, {FactConfidence c = medium}) => (
      confidence: c,
      kgPerWeek: rate,
      kgPerWeekError: 0.05,
      nowKg: 80,
      earlyDays: 7,
      lateDays: 7,
      centreGapDays: 14,
      fromKey: '2026-11-23',
      toKey: _today,
    );

CaptainsLogText weight(WeightTrend t, {bool metric = true}) =>
    captainsLogTextOf(weightDirectionEntry(t, metric: metric));

CaptainsLogEntry usual(Map<String, TopFoods> bySlot) =>
    favouriteFoodsEntry(bySlot, windowDays: 28);

List<String> lines(CaptainsLogEntry e) => captainsLogTextOf(e).lines;

void main() {
  group('training days', () {
    test('under the bar', () {
      for (final c in [none, low]) {
        final e = trainingDaysEntry(pattern(c, sessions: 5), 19);
        expect(e.state, CaptainsLogState.needsMore);
        expect(e.reading, isNull);
        expect(e.idle, isFalse);
        expect(lines(e), ['Shows from 6 training days spread over three weeks.']);
      }
    });

    test('at the bar and not usable is the idle line; one session or one day '
        'of span less is not', () {
      expect(trainingDaysEntry(pattern(low), 19).idle, isTrue);
      expect(lines(trainingDaysEntry(pattern(low), 19)).single,
          startsWith('No session in the last two weeks.'));
      expect(trainingDaysEntry(pattern(low, sessions: 5), 19).idle, isFalse);
      expect(trainingDaysEntry(pattern(low, span: 20), 19).idle, isFalse);
    });

    test('usable with no usual weekday', () {
      final e = trainingDaysEntry(pattern(high, days: const []), 19);
      expect(e.state, CaptainsLogState.noPattern);
      expect(e.confidence, high);
      expect(captainsLogTextOf(e).title, 'TRAINING DAYS');
      expect(captainsLogTextOf(e).detail, isNull);
      expect(captainsLogTextOf(e).chip, 'STRONG READING');
      expect(lines(e),
          ['No fixed days so far. Your sessions move around the week.']);
    });

    test('known, with and without a usual hour', () {
      final t = captainsLogTextOf(trainingDaysEntry(pattern(medium), 19));
      expect(t.lines, ['Mon, Wed and Fri']);
      expect(t.detail, 'You usually log the finish around 7 pm.');
      expect(t.chip, 'GOOD READING');
      expect(captainsLogTextOf(trainingDaysEntry(pattern(high), null)).detail,
          isNull);
    });
  });

  group('weight direction', () {
    const daily = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, //
      14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27];
    const time = 'Counts from the day your goal was last set. Shows after about '
        'three weeks of regular weigh-ins.';
    String needs(int days) =>
        'Needs weigh-ins spread well over the last $days days: at least '
        'four days in the first half, four in the second, one in the last week.';

    test('daily weigh-ins over 28 days, in kg and in lbs', () {
      final e = weightDirectionEntry(trendOf(daily), metric: true);
      expect(e.state, CaptainsLogState.known);
      expect(e.confidence, high);
      final t = captainsLogTextOf(e);
      expect(t.title, 'WEIGHT DIRECTION');
      expect(t.lines, ['Going down about 0.4 kg a week']);
      expect(
          t.detail,
          'The middle of your later weigh-ins against the middle of your '
          'earlier ones, over the last 28 days.');
      expect(t.chip, 'STRONG READING');
      expect(weight(trendOf(daily), metric: false).lines,
          ['Going down about 0.9 lbs a week']);
      expect(weight(trendOf(daily, kgPerWeek: 0.4)).lines,
          ['Going up about 0.4 kg a week']);
    });

    test('steady says no number; just over the floor never prints a zero', () {
      expect(weight(rated(-0.1)).lines, ['Holding steady']);
      expect(weight(rated(0)).detail, contains('28 days'));
      expect(weight(rated(-0.101)).lines, ['Going down about 0.1 kg a week']);
      expect(weight(rated(0.101), metric: false).lines,
          ['Going up about 0.2 lbs a week']);
      expect(weight(rated(0.15)).lines, ['Going up about 0.2 kg a week']);
      expect(weight(rated(-0.4)).chip, 'GOOD READING');
    });

    test('faster than 1.5% a week: said without a number to trust or a chip',
        () {
      final down = weightDirectionEntry(rated(-1.3, c: high), metric: true);
      expect(down.state, CaptainsLogState.noPattern);
      final d = captainsLogTextOf(down);
      expect(d.lines, ['Down more than 1.5% of your weight a week.']);
      expect(
          d.detail, 'If it goes on, check that you are eating enough.');
      expect(d.chip, isNull);
      final u = weight(rated(1.3));
      expect(u.lines, ['Up more than 1.5% of your weight a week.']);
      expect(
          u.detail,
          'Weigh-ins on the same scale, at the same time of day, compare '
          'best.');
      expect(u.chip, isNull);
    });

    test('a window cut by the goal day: a daily weigher reads on day 20', () {
      for (final length in [1, 13, 14, 19]) {
        final e = weightDirectionEntry(
            trendOf(daily.take(length), length: length),
            metric: true);
        expect(e.state, CaptainsLogState.needsMore, reason: '$length');
        expect(lines(e), [time], reason: '$length');
        expect(captainsLogTextOf(e).chip, 'NOT ENOUGH DATA YET');
      }
      final t = weight(trendOf(daily.take(20), length: 20));
      expect(t.lines, ['Going down about 0.4 kg a week']);
      expect(t.detail, endsWith('over the last 20 days.'));
    });

    test('weigh-ins that reach a reading in 14 days get it, not the line', () {
      // Middles 1.5 and 11.5: ten days apart.
      final t = trendOf([0, 1, 2, 3, 10, 11, 12, 13], length: 14);
      expect(weight(t).lines, ['Going down about 0.4 kg a week']);
      expect(weight(t).detail, endsWith('over the last 14 days.'));
    });

    test('a long enough window names what is missing, whatever it is', () {
      for (final days in <List<int>>[
        [], // nothing
        [0, 4, 8, 14, 18, 22, 27], // three days in the first half
        [0, 4, 8, 12, 18, 22, 27], // three in the second
        [10, 11, 12, 13, 14, 15, 16, 21], // bunched in the middle
        [0, 3, 6, 9, 14, 16, 18, 19], // the last one 8 days ago
      ]) {
        expect(weight(trendOf(days)).lines, [needs(28)], reason: '$days');
      }
      expect(weight(trendOf([0, 9], length: 20)).lines, [needs(20)]);
    });

    test('a goal day after today, and no window at all', () {
      final future = weightTrend([(_today, 80)],
          todayKey: _today, sinceKey: '2026-12-25');
      expect(weight(future).lines, [time]);
      final broken = weightTrend([(_today, 80)], todayKey: 'today');
      expect(() => weightDirectionEntry(broken, metric: true),
          throwsStateError);
    });
  });

  // AS4a-1, D4. The readings are built by hand: the rule has its own test.
  group('daily burn', () {
    DailyBurn burn(
      DailyBurnState state, {
      double? kcal,
      double? error,
      FactConfidence c = none,
      int food = 17,
      int ins = 12,
      int window = 28,
      String asOf = '2026-12-21',
      bool lowDays = false,
      DailyBurnGap? missing,
    }) =>
        (
          state: state,
          confidence: c,
          kcal: kcal,
          errorKcal: error,
          kcalAsLogged: kcal,
          foodDays: food,
          weighInDays: ins,
          windowDays: window,
          asOfKey: asOf,
          lowDaysWiden: lowDays,
          missing: missing,
        );
    CaptainsLogEntry known(double kcal, double error,
            {FactConfidence c = medium,
            double floor = 1200,
            bool low = false,
            int window = 28}) =>
        dailyBurnEntry(
            burn(DailyBurnState.known,
                kcal: kcal,
                error: error,
                c: c,
                lowDays: low,
                window: window),
            floorKcal: floor)!;
    const detail =
        'Worked out from 17 good logging days and 12 weigh-in days in the 28 '
        'days up to 21 Dec. This is not your calorie target.';

    test('no reading, no entry', () {
      expect(dailyBurnEntry(null, floorKcal: 1200), isNull);
    });

    test('a rough reading', () {
      final e = known(2400, 510);
      expect((e.state, e.confidence), (CaptainsLogState.known, medium));
      final t = captainsLogTextOf(e);
      expect(t.title, 'DAILY BURN');
      expect(t.lines,
          ['By your logs, your weight holds at about 1,900 to 2,900 kcal a day']);
      expect(t.detail,
          '$detail The first weeks are rough; more logging narrows it.');
      expect(t.chip, 'ROUGH READING');
      // The longest window is not the first weeks any more.
      final late = captainsLogTextOf(known(2400, 510, window: 56)).detail!;
      expect(late, endsWith(' This is not your calorie target. Uneven days keep '
          'this wide; steady logging and weigh-ins narrow it.'));
      expect(captainsLogTextOf(known(2400, 510, window: 55)).detail,
          endsWith('The first weeks are rough; more logging narrows it.'));
    });

    test('a good one: never narrower than a tenth either way, never strong', () {
      final t = captainsLogTextOf(known(2400, 100, c: high));
      expect(t.lines,
          ['By your logs, your weight holds at about 2,200 to 2,600 kcal a day']);
      expect(t.detail, detail);
      expect(t.chip, 'GOOD READING');
      expect(lines(known(2400, 240, c: high)), t.lines);
      expect(lines(known(2400, 260)),
          ['By your logs, your weight holds at about 2,100 to 2,700 kcal a day']);
    });

    test('rough because of low days: what would narrow it', () {
      expect(
          captainsLogTextOf(known(2400, 300, low: true)).detail,
          '$detail Some of those days hold under half of your usual food. If '
          'food is missing there, logging it narrows this.');
    });

    test('a lower end under the floor of the app is not printed', () {
      // 1,149 rounds to 1,100; 1,150 to 1,200.
      expect(lines(known(1400, 251)),
          ['By your logs, your weight holds at about 1,700 kcal a day or less']);
      expect(lines(known(1400, 250)),
          ['By your logs, your weight holds at about 1,200 to 1,700 kcal a day']);
      expect(lines(known(1400, 250, floor: 1500)),
          ['By your logs, your weight holds at about 1,700 kcal a day or less']);
      // Nor an upper end under it.
      expect(lines(known(1000, 100)),
          ['By your logs, your weight holds at about 1,200 kcal a day or less']);
      expect(lines(known(1000, 100, floor: 1500)),
          ['By your logs, your weight holds at about 1,500 kcal a day or less']);
      // One more sentence, whatever else could be said.
      for (final e in [
        known(1000, 90, c: high),
        known(1000, 200),
        known(1000, 200, low: true),
      ]) {
        expect(
            captainsLogTextOf(e).detail,
            '${detail.replaceFirst('target.', 'target, and not a limit on what to eat.')} '
            'Food or drinks that were not logged make this number too low.');
      }
    });

    CaptainsLogText more(DailyBurnGap gap, {int food = 9, int ins = 5}) {
      final e = dailyBurnEntry(
          burn(DailyBurnState.needsMore, missing: gap, food: food, ins: ins),
          floorKcal: 1200)!;
      expect(e.state, CaptainsLogState.needsMore);
      return captainsLogTextOf(e);
    }

    test('the learning, bar by bar', () {
      for (final gap in [DailyBurnGap.foodDays, DailyBurnGap.weighIns]) {
        final t = more(gap);
        expect(t.lines, [
          'Learning what you burn: 9 of 14 food days and 5 of 8 weigh-ins.',
        ]);
        expect(t.detail, 'A food day has food at two or more different meals.');
        expect(t.chip, 'NOT ENOUGH DATA YET');
      }
      expect(more(DailyBurnGap.foodDays, food: 0, ins: 0).lines,
          ['Learning what you burn: 0 of 14 food days and 0 of 8 weigh-ins.']);
      expect(more(DailyBurnGap.weighIns, food: 40).lines,
          ['Learning what you burn: 14 of 14 food days and 5 of 8 weigh-ins.']);
      expect(more(DailyBurnGap.foodDays, ins: 30).lines,
          ['Learning what you burn: 9 of 14 food days and 8 of 8 weigh-ins.']);
      final rest = {
        DailyBurnGap.lastWeighIn: 'it needs a weigh-in from the last 7 days.',
        DailyBurnGap.weekend: 'it needs food from two weekend days.',
        DailyBurnGap.spread:
            'enough days, but it needs them spread over more weeks.',
      };
      rest.forEach((gap, text) {
        final t = more(gap);
        expect(t.lines, ['Learning what you burn: $text']);
        expect(t.detail, isNull);
      });
      final uneven = more(DailyBurnGap.uneven);
      expect(uneven.lines, [
        'Learning what you burn: your days differ too much for a number yet.',
      ]);
      expect(uneven.detail, 'Whole days of food and steady weigh-ins bring it.');
    });

    test('too fast, and what does not fit: no number and no chip', () {
      final cases = {
        DailyBurnState.tooFast: (
          'Your weight is moving too fast to read what you burn.',
          'It reads again when the weeks are steadier.',
        ),
        DailyBurnState.doesNotFit: (
          'Your logs and your weight do not add up to a number.',
          'The usual causes are food or drinks that were not logged, or a meal '
              'logged twice.',
        ),
      };
      cases.forEach((state, words) {
        final e = dailyBurnEntry(burn(state), floorKcal: 1200)!;
        expect(e.state, CaptainsLogState.noPattern);
        final t = captainsLogTextOf(e);
        expect((t.lines.single, t.detail), words);
        expect(t.chip, isNull);
      });
    });

    test('every day of a year in the words', () {
      String on(String key) => CaptainsLogCopy.burnDetail(
          foodDays: 17,
          weighInDays: 12,
          windowDays: 28,
          asOfKey: key,
          atMost: false);
      expect(on('2026-01-05'), contains('up to 5 Jan.'));
      expect(on('2026-12-28'), contains('up to 28 Dec.'));
    });
  });

  group('food logging', () {
    test('under the bar', () {
      for (final c in [none, low]) {
        final e = loggingDaysEntry(logging(c));
        expect(e.state, CaptainsLogState.needsMore);
        expect(lines(e), ['Shows once you have two weeks of history.']);
      }
    });

    test('usable: known from one good day, no pattern at none', () {
      final known = captainsLogTextOf(loggingDaysEntry(logging(high)));
      expect(known.lines, ['11 good days out of 28']);
      expect(known.detail,
          'A good day has food at two or more different meals. Counted up to '
          'yesterday.');
      expect(lines(loggingDaysEntry(logging(medium, good: 1, window: 15))),
          ['1 good day out of 15']);
      final zero = loggingDaysEntry(logging(medium, good: 0, window: 15));
      expect(zero.state, CaptainsLogState.noPattern);
      expect(lines(zero), [
        'No good days in the 15 days before today. Food at two different meals '
            'makes one.',
      ]);
    });
  });

  group('protein by meal', () {
    test('under the bar', () {
      final e = proteinMealEntry((confidence: none, meal: null), null);
      expect(e.state, CaptainsLogState.needsMore);
      expect(lines(e), ['Needs three full days of food and a protein target.']);
    });

    test('a short meal prints the History sentence; none short says so', () {
      const meal = (slot: 'lunch', gapG: 12, addG: 12, targetG: 120);
      final short = captainsLogTextOf(
          proteinMealEntry((confidence: medium, meal: meal), 'THE SENTENCE'));
      expect(short.lines, ['THE SENTENCE']);
      expect(short.detail,
          'From the full days of food in the 28 days before today.');
      expect(short.chip, 'GOOD READING');
      final fine = proteinMealEntry((confidence: high, meal: null), null);
      expect(fine.state, CaptainsLogState.known);
      expect(lines(fine),
          ['Across your full days, protein is close to target or above.']);
    });
  });

  group('usual foods', () {
    test('no meal at the bar', () {
      expect(usual(const {}).state, CaptainsLogState.needsMore);
      // A favourite under the bar is not shown either.
      final e = usual({'lunch': foods(6, ['Rice'])});
      expect(e.state, CaptainsLogState.needsMore);
      expect(e.confidence, low);
      expect(lines(e),
          ['Shows once one meal has a week of days with its foods logged.']);
    });

    test('a meal at the bar with no favourite', () {
      final e = usual({'lunch': foods(7), 'dinner': foods(2)});
      expect(e.state, CaptainsLogState.noPattern);
      expect(e.confidence, medium);
      expect(lines(e), ['No usual foods so far. Your meals vary.']);
    });

    test('known: meals in day order, three foods each, the lowest confidence '
        'among the listed meals only', () {
      final e = usual({
        'snacks': foods(14, ['Chai']),
        'dinner': foods(3, ['Dal']), // under the bar: not listed
        'lunch': foods(7), // at the bar, no favourite: not listed
        'breakfast': foods(20, ['Idli', 'Milk', 'Egg', 'Poha']),
      });
      expect(e.confidence, high, reason: 'lunch (medium) is not listed');
      final t = captainsLogTextOf(e);
      expect(t.lines, ['Breakfast: Idli, Milk, Egg', 'Snacks: Chai']);
      expect(t.detail,
          'Each logged on three or more of the 28 days before today.');
      expect(
          usual({
            'breakfast': foods(20, ['Idli']),
            'lunch': foods(7, ['Rice']),
          }).confidence,
          medium);
    });
  });

  group('the log', () {
    CaptainsLogEntry entry(CaptainsLogKind k) =>
        CaptainsLogEntry(kind: k, state: CaptainsLogState.needsMore);

    test('every kind once, in order', () {
      final log = captainsLogOf(entry, onError: (_, _, _) => fail('no error'));
      expect([for (final e in log.entries) e.kind], [
        CaptainsLogKind.trainingDays,
        CaptainsLogKind.liftProgress,
        CaptainsLogKind.weightDirection,
        CaptainsLogKind.dailyBurn,
        CaptainsLogKind.loggingDays,
        CaptainsLogKind.proteinMeal,
        CaptainsLogKind.favouriteFoods,
        CaptainsLogKind.usualSleep,
        CaptainsLogKind.usualSteps,
      ]);
      expect(log.hasKnown, isFalse);
      expect(log.hasFailed, isFalse);
    });

    test('an entry the user has no data for is left out', () {
      final log = captainsLogOf(
          (k) => k == CaptainsLogKind.usualSleep ? null : entry(k),
          onError: (_, _, _) => fail('no error'));
      expect([for (final e in log.entries) e.kind], [
        for (final k in CaptainsLogKind.values)
          if (k != CaptainsLogKind.usualSleep) k,
      ]);
    });

    test('one entry that throws is failed and told; the others stand', () {
      final told = <CaptainsLogKind>[];
      final log = captainsLogOf(
        (k) => k == CaptainsLogKind.loggingDays
            ? throw StateError('x')
            : loggingDaysEntry(logging(high)),
        onError: (k, _, _) => told.add(k),
      );
      expect(told, [CaptainsLogKind.loggingDays]);
      expect([
        for (final e in log.entries)
          if (e.state != CaptainsLogState.known) (e.kind, e.state),
      ], [
        (CaptainsLogKind.loggingDays, CaptainsLogState.failed),
      ]);
      expect(log.entries.length, 9);
      expect(log.hasKnown, isTrue);
      expect(log.hasFailed, isTrue);
      final t = captainsLogTextOf(log.entries
          .singleWhere((e) => e.state == CaptainsLogState.failed));
      expect(t.lines, ['This entry could not be read.']);
      expect(t.chip, isNull);
    });
  });

  group('usual sleep and usual steps (AS2d4)', () {
    UsualFact fact(double middle, FactConfidence c, [int days = 12]) =>
        (count: days, middle: middle, confidence: c);
    CaptainsLogText sleep(double hours, [FactConfidence c = medium]) =>
        captainsLogTextOf(usualSleepEntry(fact(hours, c, 19))!);
    CaptainsLogText steps(double count, [FactConfidence c = medium]) =>
        captainsLogTextOf(usualStepsEntry(fact(count, c))!);

    test('no fact, no entry', () {
      expect(usualSleepEntry(null), isNull);
      expect(usualStepsEntry(null), isNull);
    });

    test('the words, the chip and the count behind them', () {
      final s = sleep(6.83);
      expect([s.title, ...s.lines, s.detail, s.chip], [
        'USUAL SLEEP',
        'About 6h 50m',
        'The middle of 19 nights in the last 28 days.',
        'GOOD READING',
      ]);
      final w = steps(7431, high);
      expect([w.title, ...w.lines, w.detail, w.chip], [
        'USUAL STEPS',
        'About 7,400 a day',
        'The middle of 12 days with steps, out of 14.',
        'STRONG READING',
      ]);
    });

    test('rounding: ten minutes from ten, a hundred steps from 1,000', () {
      String h(double hours) => sleep(hours).lines.single;
      expect(h(7 + 4 / 60), 'About 7h');
      expect(h(7 + 5 / 60), 'About 7h 10m');
      expect(h(7.96), 'About 8h');
      expect(h(11 / 60), 'About 10m');
      expect(h(9 / 60), 'About 9m');
      expect(h(0.001), 'About 1m');
      expect(h(1 + 50 / 60), 'About 1h 50m');
      String s(double count) => steps(count).lines.single;
      expect(s(4), 'About 4 a day');
      expect(s(999), 'About 999 a day');
      expect(s(1000), 'About 1,000 a day');
      expect(s(1049), 'About 1,000 a day');
      expect(s(1050), 'About 1,100 a day');
      expect(s(10040), 'About 10,000 a day');
    });

    test('under the bar: what it takes, no number, no reading', () {
      const none = FactConfidence.notEnoughData;
      final e = usualSleepEntry(fact(7, none, 3))!;
      expect(e.state, CaptainsLogState.needsMore);
      expect(e.reading, isNull);
      expect(sleep(7, none).lines, [
        'Shows from $kUsualSleepMedium nights in four weeks, one of them in '
            'the last 7 days.'
      ]);
      expect(kUsualSleepDays, 28, reason: 'the words say 28 and four weeks');
      expect(steps(7000, none).lines, [
        'Shows from $kUsualStepsMedium days with steps in two weeks, one of '
            'them in the last 7 days, checked against your phone.'
      ]);
      expect(kUsualStepsDays, 14, reason: 'the words say 14 and two weeks');
      expect(kUsualFreshDays, 7, reason: 'the words say the last 7 days');
      expect(steps(7000, none).chip, 'NOT ENOUGH DATA YET');
      expect(steps(7000, none).detail, isNull);
    });
  });

  group('the words', () {
    test('weekdays and hours', () {
      expect(CaptainsLogCopy.trainingDays([2]), 'Tue');
      expect(CaptainsLogCopy.trainingDays([4, 7]), 'Thu and Sun');
      expect(CaptainsLogCopy.trainingDays([1, 2, 3, 4, 5, 6]),
          'Mon, Tue, Wed, Thu, Fri and Sat');
      expect(CaptainsLogCopy.trainingDays([1, 2, 3, 4, 5, 6, 7]), 'Every day');
      final hours = {0: '12 am', 11: '11 am', 12: '12 pm', 23: '11 pm'};
      hours.forEach((h, text) => expect(CaptainsLogCopy.trainingHour(h),
          'You usually log the finish around $text.'));
    });

    // The bars are proposals (OQ-AS2). Change one, and its sentence must follow.
    test('every number in the words is the bar of its rule', () {
      const words = {2: 'two', 3: 'three', 6: '6', 7: 'a week', 14: 'two weeks', 21: 'three weeks'};
      String w(int n) => words[n]!;
      expect(CaptainsLogCopy.trainingNeedsMore,
          'Shows from ${w(kPatternUsableSessions)} training days spread over '
          '${w(kPatternUsableSpanDays)}.');
      expect(CaptainsLogCopy.trainingIdle,
          startsWith('No session in the last ${w(kPatternRecentDays)}.'));
      const counts = {4: 'four'};
      final four = counts[kWeightTrendUsableDaysPerHalf]!;
      expect(CaptainsLogCopy.weightNeedsMore(28),
          contains('$four days in the first half, $four in the second, one in '
              'the last week'));
      expect(kWeightTrendMaxLastWeighInAgeDays, 7, reason: 'the last week');
      expect(2 * kWeightTrendMinCentreGapDays, 20,
          reason: 'weightNeedsTime says about three weeks');
      final share = '${(kTrendMaxSharePerWeek * 100).toStringAsFixed(1)}%';
      expect(CaptainsLogCopy.weightFastDown, contains('more than $share'));
      expect(CaptainsLogCopy.weightFastUp, contains('more than $share'));
      expect(CaptainsLogCopy.burnFoodDay,
          contains('at ${w(kGoodLoggingDaySlots)} or more different meals'));
      expect(CaptainsLogCopy.burnNeedsWeekend,
          contains('from ${w(kBurnMinWeekendDays)} weekend days'));
      expect(CaptainsLogCopy.burnLowDays, contains('under half of'));
      expect(kBurnLowDayShare, 0.5);
      expect(CaptainsLogCopy.loggingDetail,
          contains('at ${w(kGoodLoggingDaySlots)} or more different meals'));
      expect(CaptainsLogCopy.loggingNone(28),
          contains('Food at ${w(kGoodLoggingDaySlots)} different meals'));
      expect(CaptainsLogCopy.proteinNeedsMore,
          startsWith('Needs ${w(kSlotMinDays)} full days of food'));
      expect(CaptainsLogCopy.foodsNeedsMore,
          contains('has ${w(kFavouriteMediumDays)} of days'));
      expect(CaptainsLogCopy.foodsDetail(28),
          startsWith('Each logged on ${w(kFavouriteMinDays)} or more'));
    });

    // "two weeks of history" is a literal of `loggingConsistency`, not a named
    // bar: asked of the rule itself.
    test('food logging needs two weeks of history, no more and no less', () {
      FactConfidence after(int days) => loggingConsistency([
            for (var n = days; n >= 0; n--)
              NutritionDay(
                  date: dayKeyOf(parseDayKey('2026-12-20')!
                      .subtract(Duration(days: n)))),
          ], '2026-12-20')
              .confidence;
      expect(after(13).usable, isFalse);
      expect(after(14).usable, isTrue);
      expect(CaptainsLogCopy.loggingNeedsMore, contains('two weeks of history'));
    });

    test('no price, no PRO, no upgrade, no exclamation mark', () {
      final all = [
        CaptainsLogCopy.title,
        CaptainsLogCopy.rowSubtitle,
        CaptainsLogCopy.introKnown,
        CaptainsLogCopy.introEmpty,
        CaptainsLogCopy.chipGood,
        CaptainsLogCopy.chipStrong,
        CaptainsLogCopy.chipNeedsMore,
        CaptainsLogCopy.failed,
        CaptainsLogCopy.tryAgain,
        CaptainsLogCopy.trainingNoPattern,
        CaptainsLogCopy.trainingIdle,
        CaptainsLogCopy.trainingNeedsMore,
        CaptainsLogCopy.trainingHour(7),
        CaptainsLogCopy.weightTitle,
        CaptainsLogCopy.weightSteady,
        CaptainsLogCopy.weightDown(0.4, metric: true),
        CaptainsLogCopy.weightUp(0.4, metric: false),
        CaptainsLogCopy.weightDetail(28),
        CaptainsLogCopy.weightFastDown,
        CaptainsLogCopy.weightFastDownDetail,
        CaptainsLogCopy.weightFastUp,
        CaptainsLogCopy.weightFastUpDetail,
        CaptainsLogCopy.weightNeedsTime,
        CaptainsLogCopy.weightNeedsMore(28),
        CaptainsLogCopy.chipRough,
        CaptainsLogCopy.burnTitle,
        CaptainsLogCopy.burnRange(1900, 2900),
        CaptainsLogCopy.burnAtMost(1300),
        CaptainsLogCopy.burnDetail(
            foodDays: 17,
            weighInDays: 12,
            windowDays: 28,
            asOfKey: '2026-12-21',
            atMost: true),
        CaptainsLogCopy.burnUnlogged,
        CaptainsLogCopy.burnEarly,
        CaptainsLogCopy.burnLowDays,
        CaptainsLogCopy.burnProgress(9, 14, 5, 8),
        CaptainsLogCopy.burnFoodDay,
        CaptainsLogCopy.burnNeedsWeighIn,
        CaptainsLogCopy.burnNeedsWeekend,
        CaptainsLogCopy.burnNeedsSpread,
        CaptainsLogCopy.burnTooFast,
        CaptainsLogCopy.burnTooFastDetail,
        CaptainsLogCopy.burnDoesNotFit,
        CaptainsLogCopy.burnDoesNotFitDetail,
        CaptainsLogCopy.loggingDetail,
        CaptainsLogCopy.loggingNeedsMore,
        CaptainsLogCopy.loggingNone(28),
        CaptainsLogCopy.proteinTitle,
        CaptainsLogCopy.proteinNoneShort,
        CaptainsLogCopy.proteinDetail(28),
        CaptainsLogCopy.proteinNeedsMore,
        CaptainsLogCopy.foodsNoPattern,
        CaptainsLogCopy.foodsNeedsMore,
        CaptainsLogCopy.foodsDetail(28),
      ];
      final banned = RegExp(r'!|₹|\bPRO\b|upgrade', caseSensitive: false);
      for (final s in all) {
        expect(banned.hasMatch(s), isFalse, reason: s);
      }
      expect(banned.hasMatch('Go PRO'), isTrue);
    });
  });
}
