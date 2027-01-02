// AS4a-5: when the app asks for food in the log. Plan
// docs/plans/athlete-state-as4a5-ask-to-log.md, D1. The weeks and the readings
// come from food days and weigh-ins, not from hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/profile/services/burn_proposal.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';

/// A Monday: the two blocks before it are calendar weeks. Ago 1 and 8 are
/// Sundays, 2 and 9 Saturdays.
const _today = '2026-12-21';

String _key(int ago, [String today = _today]) =>
    dayKeyOf(parseDayKey(today)!.subtract(Duration(days: ago)));

NutritionDay _day(int ago,
        {double kcal = 2000, bool good = true, String today = _today}) =>
    NutritionDay(
      date: _key(ago, today),
      logged: true,
      calories: kcal,
      mealSlots: good ? const {'lunch', 'dinner'} : const {'lunch'},
    );

/// [logsAsAsked] of good days on [agos], with a history from [since] days ago.
bool _asked(Iterable<int> agos, {int since = 60, String today = _today}) =>
    logsAsAsked(loggingConsistency([
      _day(since, good: false, today: today),
      for (final a in agos) _day(a, today: today),
    ], today)
        .weeks);

/// 80 kg every day.
List<(String, double)> _ins([int days = 60]) =>
    [for (var a = 0; a <= days; a++) (_key(a), 80)];

DailyBurn _burn(Iterable<NutritionDay> food,
        {List<(String, double)>? ins, List<int> windows = kBurnWindows,
        double? restingKcal}) =>
    dailyBurnOf(food.toList(), ins ?? _ins(),
        asOfKey: _today, windows: windows, restingKcal: restingKcal);

void main() {
  group('the last two weeks hold what the ask asks for', () {
    const newer = [1, 3, 5], older = [8, 10, 12];

    test('both, and nothing less', () {
      expect(_asked([...newer, ...older]), isTrue);
      expect(_asked(newer), isFalse);
      expect(_asked(older), isFalse);
      expect(_asked(const []), isFalse);
      // The weeks before them do not count.
      expect(_asked([...older, 15, 17, 19, 22, 24, 26]), isFalse);
      expect(_asked([...newer, ...older, 15]), isTrue);
    });

    test('three days, one of them at a weekend, in each', () {
      expect(_asked([1, 3, ...older]), isFalse);
      expect(_asked([...newer, 8, 10]), isFalse);
      expect(_asked([3, 4, 5, 6, 7, ...older]), isFalse);
      expect(_asked([...newer, 10, 11, 12, 13, 14]), isFalse);
    });

    test('they are the 7 days to yesterday, not calendar weeks', () {
      // On a Thursday ago 4 and 5 are the weekend, 11 and 12 the one before.
      const thursday = '2026-12-24';
      expect(_asked([1, 4, 6, 8, 11, 13], today: thursday), isTrue);
      expect(_asked([0, 4, 6, 8, 11, 13], today: thursday), isFalse,
          reason: 'today is not over');
    });

    test('a history of 7, 10, 13 and 14 days, every day logged', () {
      List<int> all(int n) => [for (var a = 1; a <= n; a++) a];
      expect(_asked(all(7), since: 7), isFalse, reason: 'one week only');
      expect(_asked(all(10), since: 10), isFalse);
      expect(_asked(all(13), since: 13), isFalse);
      expect(_asked(all(14), since: 14), isTrue);
    });
  });

  group('the ask', () {
    bool due(DailyBurn? reading, {bool notMoving = true, bool asAsked = false}) =>
        logAskDue(notMoving: notMoving, reading: reading, asAsked: asAsked);

    /// One good day a week, on a Sunday.
    final thin = _burn([for (var a = 1; a <= 50; a += 7) _day(a)]);

    test('a weight that stands still over a thin log, and only then', () {
      expect((thin.state, thin.missing),
          (DailyBurnState.needsMore, DailyBurnGap.foodDays));
      expect(due(thin), isTrue);
      expect(due(thin, notMoving: false), isFalse);
      expect(due(thin, asAsked: true), isFalse);
      expect(due(null), isFalse, reason: 'no burn is shown to this user');
      expect(due(_burn([for (var a = 1; a <= 56; a++) _day(a)])), isFalse,
          reason: 'a reading: the calorie card speaks or nothing does');
    });

    test('what the burn is short of', () {
      final everyDay = [for (var a = 1; a <= 56; a++) _day(a)];
      final cases = {
        DailyBurnGap.weekend: (
          _burn([
            for (final d in everyDay)
              if (!isWeekendDayKey(d.date)) d,
          ]),
          true
        ),
        DailyBurnGap.spread: (
          _burn([for (var a = 1; a <= 15; a++) _day(a)]),
          true
        ),
        DailyBurnGap.weighIns: (_burn(everyDay, ins: _ins(5)), false),
        DailyBurnGap.lastWeighIn: (
          _burn(everyDay, ins: _ins().skip(10).toList()),
          false
        ),
        // Low days wait for an answer: more logging is not what is missing.
        DailyBurnGap.lowDays: (
          _burn([for (var a = 1; a <= 56; a++) _day(a, kcal: a % 4 == 0 ? 400 : 2200)],
              restingKcal: 1700),
          false
        ),
        DailyBurnGap.uneven: (
          _burn([
            for (var a = 1; a <= 56; a++) _day(a, kcal: a.isEven ? 400 : 5000),
          ]),
          false
        ),
      };
      cases.forEach((gap, c) {
        expect((c.$1.state, c.$1.missing), (DailyBurnState.needsMore, gap));
        expect(due(c.$1), c.$2, reason: gap.name);
      });
      // Every gap there is has been asked about.
      expect({DailyBurnGap.foodDays, ...cases.keys}, DailyBurnGap.values.toSet());
    });

    test('three days a week, one at a weekend, from nothing: a reading after '
        'the weeks the card names', () {
      expect(kLogAskWeeks, 5);
      // Monday, Thursday and Saturday, for [weeks] weeks.
      DailyBurn after(int weeks) => _burn([
            for (var w = 0; w < weeks; w++)
              for (final a in [7, 4, 2]) _day(w * 7 + a),
          ]);
      expect(after(4).state, DailyBurnState.needsMore);
      expect(after(5).state, DailyBurnState.known);
    });

    test('the words name the app\'s own numbers', () {
      expect(
          ProposalCopy.n6Change(
              days: kGoodLoggingDaysAskPerWeek, weeks: kLogAskWeeks),
          'Log food in two or more meals, on 3 days a week, one of them at a '
          'weekend. After about 5 weeks of that, your logs can show about how '
          'many calories keep your weight level.');
      expect(kGoodLoggingDaySlots, 2);
      expect(ProposalCopy.n6Ask(kGoodLoggingDaysAskPerWeek),
          'LOG 3 DAYS A WEEK');
    });
  });
}
