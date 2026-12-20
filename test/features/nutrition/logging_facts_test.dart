// AS1b4 (OI-712), T2: the three learned facts of the food log.
//
//   - a good logging day and the ask (isGoodLoggingDay, loggingConsistency,
//     meetsLoggingAsk), over NutritionDay.mealSlots and the one slot rule
//     mealRowSlot
//   - favourite foods per meal (topFoods(slot:), TopFoods.favourites,
//     favouriteFoodsConfidence)
//   - the protein-short meal (proteinShortFact)
//
// That the three EDITED functions return what they returned before is
// test/contracts/nutrition_history_as1b4_characterisation_test.dart.
// Plan: docs/plans/athlete-state-as1b4.md.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';

// 2026-12-20 is a Sunday. The 28 days before it are 2026-11-22 (a Sunday) to
// 2026-12-19 (a Saturday): four Sunday-to-Saturday blocks.
const today = '2026-12-20';
const good = {'breakfast', 'lunch'};

Map<String, Object?> item(Object? name, {double p = 0, double c = 0}) =>
    {'name': name, 'protein': p, 'calories': c};

Map<String, Object?> row(
  String date,
  Object? mealType, {
  double kcal = 0,
  double protein = 0,
  Object? items,
  bool typed = true,
}) =>
    {
      'date': date,
      if (typed) 'meal_type': mealType,
      'total_calories': kcal,
      'total_protein': protein,
      'items': ?items,
    };

NutritionDay dayWith(String key, [Set<String> slots = const {}]) =>
    NutritionDay(date: key, logged: slots.isNotEmpty, mealSlots: slots);

/// A continuous series from [from] to [to] (today included, as the History
/// series is), good on [goodKeys].
List<NutritionDay> hist(String from,
    {Set<String> goodKeys = const {}, String to = today}) {
  final out = <NutritionDay>[];
  for (var d = parseDayKey(from)!;
      !d.isAfter(parseDayKey(to)!);
      d = d.add(const Duration(days: 1))) {
    final key = dayKeyOf(d);
    out.add(dayWith(key, goodKeys.contains(key) ? good : const {'lunch'}));
  }
  return out;
}

String daysBefore(int n) =>
    dayKeyOf(parseDayKey(today)!.subtract(Duration(days: n)));

/// Every field of [c], comparable with `expect` (a record holding a List is
/// equal only to itself).
List<Object?> sig(LoggingConsistency c) => [
      c.fromDay,
      c.toDay,
      c.goodDays,
      c.windowDays,
      c.perWeek,
      c.confidence,
      c.weeks,
    ];

void expectBlocksAddUp(LoggingConsistency c) {
  expect(c.weeks.fold(0, (s, w) => s + w.days), c.windowDays);
  expect(c.weeks.fold(0, (s, w) => s + w.goodDays), c.goodDays);
  for (final w in c.weeks) {
    expect(w.days, inInclusiveRange(1, 7));
  }
}

/// The meal rows the per-slot tests read. d1..d4 = 2026-11-02..05.
List<Object?> slotRows() => [
      row('2026-11-02', 'breakfast', protein: 6, items: [
        item('Poha', p: 5, c: 200),
        item('Banana', p: 1, c: 100),
      ]),
      row('2026-11-02', 'lunch', protein: 10, items: [
        item('Rice', p: 4, c: 250),
        item('Roti', p: 6, c: 200),
      ]),
      row('2026-11-02', 'dinner', protein: 4, items: [
        item('Rice', p: 4, c: 250),
      ]),
      row('2026-11-02', 'snack', protein: 1, items: [
        item('Banana', p: 1, c: 100),
      ]),
      // Two entries of one food in one meal: a count of 2, one day.
      row('2026-11-03', 'breakfast', protein: 10, items: [
        item('Poha', p: 5, c: 200),
        item('Poha', p: 5, c: 200),
      ]),
      row('2026-11-03', 'lunch', protein: 4, items: [
        item('Rice', p: 4, c: 250),
      ]),
      row('2026-11-03', 'mid_morning', protein: 2, items: [
        item('Bananas', p: 2, c: 200),
      ]),
      row('2026-11-04', 'breakfast', protein: 7, items: [
        item('Poha', p: 5, c: 200),
        item('Bananas', p: 2, c: 200),
      ]),
      // No items: a meal without items, not an itemised day.
      row('2026-11-04', 'lunch', protein: 20, items: const []),
      // Items that hold no usable food: neither.
      row('2026-11-04', 'dinner', protein: 9, items: [
        'junk',
        item('', p: 9),
        item(7, p: 9),
      ]),
      row('2026-11-05', 'breakfast', protein: 5, items: [
        item('Poha', p: 5, c: 200),
      ]),
      row('2026-11-05', 'Lunch', protein: 16, items: [
        item('Rice', p: 4, c: 250),
        item('Dal', p: 12, c: 200),
      ]),
      // No meal type: in no slot, in no list.
      row('2026-11-05', null, protein: 28, typed: false, items: [
        item('Rice', p: 4, c: 250),
        item('Ghost food', p: 24, c: 330),
      ]),
      // Out of range.
      row('2026-12-01', 'breakfast', protein: 5, items: [
        item('Poha', p: 5, c: 200),
      ]),
    ];

TopFoods slotFoods(String? slot, {int limit = 8}) => topFoods(slotRows(),
    fromDay: '2026-11-01', toDay: '2026-11-30', limit: limit, slot: slot);

List<Object?> brief(FoodStat s) => [s.name, s.count, s.days];

DayTarget? targetOf(double? protein) => protein == null
    ? null
    : (calories: 2000, protein: protein, carbs: 250, fat: 60, assumed: false);

/// [n] full days with [pslots] protein per slot, judged against [target].
List<JudgedDay> proteinDays(int n, Map<String, double> pslots,
        {required double? target, int partialDays = 0}) =>
    judgeDays([
      for (var i = 0; i < n + partialDays; i++)
        NutritionDay(
          date: dayKeyOf(parseDayKey('2026-09-01')!.add(Duration(days: i))),
          logged: true,
          // A day under a quarter of the calorie target is not a full day.
          calories: i < n ? 2000 : 100,
          protein: pslots.values.fold(0.0, (a, b) => a + b),
          proteinBySlot: pslots,
        ),
    ], (_) => targetOf(target), '2099-01-01');

Map<String, double> slots(double b, double l, double d, [double s = 0]) =>
    {'breakfast': b, 'lunch': l, 'dinner': d, 'snacks': s};

void main() {
  group('mealRowSlot: the one slot rule', () {
    test('a String type is a meal row in the slot mealSlotOf gives', () {
      expect(mealRowSlot({'meal_type': 'breakfast'}), 'breakfast');
      expect(mealRowSlot({'meal_type': 'Lunch'}), 'lunch');
      expect(mealRowSlot({'meal_type': 'DINNER'}), 'dinner');
      expect(mealRowSlot({'meal_type': 'snack'}), 'snacks');
      expect(mealRowSlot({'meal_type': 'snacks'}), 'snacks');
      expect(mealRowSlot({'meal_type': 'mid_morning'}), 'snacks');
      expect(mealRowSlot({'meal_type': ''}), 'snacks');
      expect(mealRowSlot({'meal_type': 'Breakfast '}), 'snacks');
    });

    test('anything else is in no slot', () {
      expect(mealRowSlot({'meal_type': null}), isNull);
      expect(mealRowSlot(<String, Object?>{}), isNull);
      expect(mealRowSlot({'meal_type': 3}), isNull);
      expect(mealRowSlot({'meal_type': const ['lunch']}), isNull);
    });
  });

  group('NutritionDay.mealSlots', () {
    NutritionDay built(List<Object?> rows) => buildNutritionDays(
        rows, const {},
        fromDay: '2026-11-01', toDay: '2026-11-01').single;

    test('a row with no meal type is summed under snacks and is in no slot',
        () {
      final d = built([
        row('2026-11-01', 'lunch', kcal: 600),
        row('2026-11-01', null, kcal: 400, typed: false),
      ]);
      expect(d.caloriesBySlot, {'lunch': 600.0, 'snacks': 400.0});
      expect(d.mealSlots, {'lunch'});
      expect(d.logged, isTrue);
    });

    test('a day whose only row has calories and no type: logged, no slot', () {
      final d = built([row('2026-11-01', null, kcal: 400, typed: false)]);
      expect(d.logged, isTrue);
      expect(d.mealSlots, isEmpty);
    });

    test('the legacy override row: a snacks key, no slot, not logged', () {
      final d = built([
        {'date': '2026-11-01', 'delta_kcal': -200, 'reason': 'x'},
      ]);
      expect(d.caloriesBySlot, {'snacks': 0.0});
      expect(d.mealSlots, isEmpty);
      expect(d.logged, isFalse);
    });

    test('two rows in one slot are one slot; odd types fall in snacks', () {
      final d = built([
        row('2026-11-01', 'lunch', kcal: 300),
        row('2026-11-01', 'Lunch', kcal: 300),
        row('2026-11-01', 'mid_morning', kcal: 50),
        row('2026-11-01', '', kcal: 50),
      ]);
      expect(d.mealSlots, {'lunch', 'snacks'});
    });

    test('the set cannot be changed', () {
      final d = built([row('2026-11-01', 'lunch', kcal: 300)]);
      expect(() => d.mealSlots.add('dinner'), throwsUnsupportedError);
    });

    test('a day built by hand has none unless it passes them', () {
      const byHand = NutritionDay(
          date: '2026-11-01', logged: true, caloriesBySlot: {'lunch': 500});
      expect(byHand.mealSlots, isEmpty);
      expect(dayWith('2026-11-01', good).mealSlots, good);
    });

    test('for every built day: the slots are among the summed slots, and a '
        'day with a slot is logged', () {
      final days = buildNutritionDays(
          [
            ...slotRows(),
            {'date': '2026-11-06', 'delta_kcal': -200},
            row('2026-11-07', null, kcal: 400, typed: false),
            row('2026-11-08', 'breakfast'),
          ],
          const {},
          fromDay: '2026-11-01',
          toDay: '2026-11-10');
      var withSlots = 0;
      for (final d in days) {
        expect(d.caloriesBySlot.keys.toSet().containsAll(d.mealSlots), isTrue,
            reason: d.date);
        if (d.mealSlots.isNotEmpty) {
          withSlots++;
          expect(d.logged, isTrue, reason: d.date);
        }
      }
      expect(withSlots, 5);
    });
  });

  group('isGoodLoggingDay', () {
    test('2 or more slots', () {
      expect(kGoodLoggingDaySlots, 2);
      expect(isGoodLoggingDay(dayWith('2026-11-01')), isFalse);
      expect(isGoodLoggingDay(dayWith('2026-11-01', {'lunch'})), isFalse);
      expect(isGoodLoggingDay(dayWith('2026-11-01', {'lunch', 'snacks'})),
          isTrue);
      expect(
          isGoodLoggingDay(
              dayWith('2026-11-01', {'breakfast', 'lunch', 'dinner'})),
          isTrue);
      expect(isGoodLoggingDay(dayWith('2026-11-01', kMealSlots.toSet())),
          isTrue);
    });

    test('it reads the slots alone, never the logged flag', () {
      // Two slots on a day whose `logged` is false (a hand-built day).
      const twoSlots =
          NutritionDay(date: '2026-11-01', mealSlots: {'lunch', 'dinner'});
      expect(twoSlots.logged, isFalse);
      expect(isGoodLoggingDay(twoSlots), isTrue);
      // A logged day with one slot, and one with none.
      expect(
          isGoodLoggingDay(const NutritionDay(
              date: '2026-11-01', logged: true, mealSlots: {'lunch'})),
          isFalse);
      expect(
          isGoodLoggingDay(const NutritionDay(date: '2026-11-01', logged: true)),
          isFalse);
    });

    test('from real rows: what counts as a second slot', () {
      bool goodDay(List<Object?> rows) => isGoodLoggingDay(buildNutritionDays(
          rows, const {},
          fromDay: '2026-11-01', toDay: '2026-11-01').single);
      final lunch = row('2026-11-01', 'lunch', kcal: 600);
      expect(goodDay([lunch]), isFalse);
      expect(goodDay([lunch, row('2026-11-01', 'lunch', kcal: 200)]), isFalse);
      // A row with calories and no meal type is not a second slot.
      expect(
          goodDay([lunch, row('2026-11-01', null, kcal: 400, typed: false)]),
          isFalse);
      // Nor is the legacy override row.
      expect(
          goodDay([
            lunch,
            {'date': '2026-11-01', 'delta_kcal': -200},
          ]),
          isFalse);
      // A 0-kcal meal row (black coffee at breakfast) is.
      expect(goodDay([lunch, row('2026-11-01', 'breakfast')]), isTrue);
      expect(goodDay([lunch, row('2026-11-01', 'mid_morning', kcal: 80)]),
          isTrue);
    });
  });

  group('loggingConsistency: the window', () {
    test('a long history: the 28 days before today', () {
      final c = loggingConsistency(
          hist('2026-10-01', goodKeys: {
            '2026-11-21', // the day before the window
            '2026-11-22', // its first day
            '2026-12-19', // its last day
            today, // still being logged
          })
            ..add(dayWith('2026-12-25', good)), // a future day
          today);
      expect((c.fromDay, c.toDay), ('2026-11-22', '2026-12-19'));
      expect((c.windowDays, c.goodDays), (28, 2));
      expect(c.perWeek, 0.5);
      expect(c.confidence, FactConfidence.high);
      expect([for (final w in c.weeks) w.fromDay],
          ['2026-11-22', '2026-11-29', '2026-12-06', '2026-12-13']);
      expect([for (final w in c.weeks) w.days], [7, 7, 7, 7]);
      expect([for (final w in c.weeks) w.goodDays], [1, 0, 0, 1]);
      expectBlocksAddUp(c);
    });

    test('a history of 10 days: a cut block keeps its nominal start', () {
      final c = loggingConsistency(
          hist('2026-12-10', goodKeys: {
            '2026-12-12', // Saturday
            '2026-12-13', // Sunday
            '2026-12-16', // Wednesday
            '2026-12-19', // Saturday
          }),
          today);
      expect((c.fromDay, c.toDay), ('2026-12-10', '2026-12-19'));
      expect((c.windowDays, c.goodDays), (10, 4));
      expect(c.perWeek, 4 * 7 / 10);
      expect(c.confidence, FactConfidence.low);
      expect(c.weeks, [
        (fromDay: '2026-12-06', days: 3, goodDays: 1, weekendGoodDay: true),
        (fromDay: '2026-12-13', days: 7, goodDays: 3, weekendGoodDay: true),
      ]);
      expect([for (final w in c.weeks) meetsLoggingAsk(w)], [false, true]);
      expectBlocksAddUp(c);
    });

    test('each block counts its own days; a day on an edge is in one block',
        () {
      final c = loggingConsistency(
          hist('2026-10-01', goodKeys: {
            '2026-11-22', '2026-11-28', // block 1: first and last day
            '2026-11-29', '2026-12-05', // block 2: first and last day
            '2026-12-06', '2026-12-07', '2026-12-12', // block 3
            '2026-12-13', '2026-12-14', '2026-12-15', '2026-12-19', // block 4
          }),
          today);
      expect([for (final w in c.weeks) w.goodDays], [2, 2, 3, 4]);
      expect(c.goodDays, 11);
      expect(c.perWeek, 11 / 4);
      expect([for (final w in c.weeks) meetsLoggingAsk(w)],
          [false, false, true, true]);
      expectBlocksAddUp(c);
    });

    test('the confidence follows the days of history, not the good days', () {
      const want = {
        6: FactConfidence.notEnoughData,
        7: FactConfidence.low,
        13: FactConfidence.low,
        14: FactConfidence.medium,
        27: FactConfidence.medium,
        28: FactConfidence.high,
        40: FactConfidence.high,
      };
      want.forEach((n, confidence) {
        final none = loggingConsistency(hist(daysBefore(n)), today);
        final all = loggingConsistency(
            hist(daysBefore(n), goodKeys: {
              for (var i = 0; i <= n; i++) daysBefore(i),
            }),
            today);
        final windowDays = n > 28 ? 28 : n;
        expect((none.windowDays, none.goodDays), (windowDays, 0), reason: '$n');
        expect((all.windowDays, all.goodDays), (windowDays, windowDays),
            reason: '$n');
        expect(none.confidence, confidence, reason: '$n days, none good');
        expect(all.confidence, confidence, reason: '$n days, all good');
        expect(none.perWeek, n < 7 ? isNull : 0.0, reason: '$n');
        expect(all.perWeek, n < 7 ? isNull : 7.0, reason: '$n');
        expectBlocksAddUp(none);
        expectBlocksAddUp(all);
      });
    });

    test('any list is defined', () {
      final goodKeys = {'2026-12-12', '2026-12-13', '2026-12-16'};
      final series = hist('2026-12-01', goodKeys: goodKeys);
      final want = loggingConsistency(series, today);
      expect((want.windowDays, want.goodDays), (19, 3));

      // Order does not matter.
      expect(sig(loggingConsistency(series.reversed.toList(), today)), sig(want));
      // A day missing from the list is a day with no meal: the window holds.
      final gapped = [...series]
        ..removeWhere((d) => d.date == '2026-12-08' || d.date == '2026-12-09');
      expect(sig(loggingConsistency(gapped, today)), sig(want));
      // A date that is not a day key is ignored.
      expect(
          sig(loggingConsistency(
              [...series, dayWith('garbage', good), dayWith('', good)], today)),
          sig(want));
      // A key that occurs twice counts once, and its last entry decides.
      final lastGood = loggingConsistency(
          [...series, dayWith('2026-12-10', good)], today);
      expect((lastGood.windowDays, lastGood.goodDays), (19, 4));
      final lastNotGood = loggingConsistency(
          [dayWith('2026-12-12', good), ...series, dayWith('2026-12-12')],
          today);
      expect((lastNotGood.windowDays, lastNotGood.goodDays), (19, 2));
    });

    test('a sparse list: the history starts at its earliest key, wherever '
        'that key is', () {
      // One key years back and one in the window: the user has 28 days of
      // history, and the days with no entry are days with no meal.
      final sparse = loggingConsistency(
          [dayWith('2020-01-01', good), dayWith('2026-12-19', good)], today);
      expect((sparse.fromDay, sparse.toDay), ('2026-11-22', '2026-12-19'));
      expect((sparse.windowDays, sparse.goodDays), (28, 1));
      expect((sparse.perWeek, sparse.confidence), (0.25, FactConfidence.high));
      expect([for (final w in sparse.weeks) w.days], [7, 7, 7, 7]);
      expect([for (final w in sparse.weeks) w.goodDays], [0, 0, 0, 1]);
      expectBlocksAddUp(sparse);
      // Every key before the window: still a full window, with no good day.
      final old = loggingConsistency([dayWith('2020-01-01', good)], today);
      expect((old.fromDay, old.toDay), ('2026-11-22', '2026-12-19'));
      expect((old.windowDays, old.goodDays), (28, 0));
      expect((old.perWeek, old.confidence), (0.0, FactConfidence.high));
      expectBlocksAddUp(old);
      // The earliest key inside the window cuts it, whatever comes later.
      final cut = loggingConsistency(
          [dayWith('2026-12-19', good), dayWith('2026-12-06')], today);
      expect((cut.fromDay, cut.windowDays, cut.goodDays),
          ('2026-12-06', 14, 1));
      expect(cut.confidence, FactConfidence.medium);
    });

    test('nothing to say', () {
      const empty = <Object?>[
        null,
        null,
        0,
        0,
        null,
        FactConfidence.notEnoughData,
        <LoggingWeek>[],
      ];
      expect(sig(loggingConsistency(const [], today)), empty);
      expect(sig(loggingConsistency(hist('2026-10-01'), 'not a day')), empty);
      // A history that starts today.
      expect(sig(loggingConsistency([dayWith(today, good)], today)), empty);
      // Future days only.
      expect(
          sig(loggingConsistency(
              [dayWith('2026-12-24', good), dayWith('2026-12-25', good)],
              today)),
          empty);
      // A history of one day: yesterday.
      final one = loggingConsistency(hist('2026-12-19', goodKeys: {'2026-12-19'}),
          today);
      expect((one.fromDay, one.toDay, one.windowDays, one.goodDays),
          ('2026-12-19', '2026-12-19', 1, 1));
      expect((one.perWeek, one.confidence),
          (null, FactConfidence.notEnoughData));
      expect(one.weeks,
          [(fromDay: '2026-12-13', days: 1, goodDays: 1, weekendGoodDay: true)]);
    });
  });

  group('the ask: 3 good logging days in a whole week', () {
    test('the numbers', () {
      expect(kGoodLoggingDaysAskPerWeek, 3);
      expect(kLoggingWindowDays, 28);
    });

    test('3 or more, a whole week, and nothing about weekends', () {
      LoggingWeek week(int days, int goodDays, {bool weekend = false}) => (
            fromDay: '2026-12-13',
            days: days,
            goodDays: goodDays,
            weekendGoodDay: weekend,
          );
      expect(meetsLoggingAsk(week(7, 2, weekend: true)), isFalse);
      expect(meetsLoggingAsk(week(7, 3)), isTrue);
      expect(meetsLoggingAsk(week(7, 3, weekend: true)), isTrue);
      expect(meetsLoggingAsk(week(7, 7)), isTrue);
      expect(meetsLoggingAsk(week(6, 6, weekend: true)), isFalse);
    });

    test('weekendGoodDay: a good day on a Saturday or a Sunday', () {
      LoggingWeek lastBlock(Set<String> goodKeys) =>
          loggingConsistency(hist('2026-10-01', goodKeys: goodKeys), today)
              .weeks
              .last;
      // Monday to Wednesday: the ask is met with no weekend day.
      final weekdays = lastBlock({'2026-12-14', '2026-12-15', '2026-12-16'});
      expect((weekdays.goodDays, weekdays.weekendGoodDay), (3, false));
      expect(meetsLoggingAsk(weekdays), isTrue);
      expect(lastBlock({'2026-12-18'}).weekendGoodDay, isFalse); // Friday
      expect(lastBlock({'2026-12-19'}).weekendGoodDay, isTrue); // Saturday
      expect(lastBlock({'2026-12-13'}).weekendGoodDay, isTrue); // Sunday
      expect(lastBlock({'2026-12-17'}).weekendGoodDay, isFalse); // Thursday
      // A weekend day that is logged but not good does not count: with Monday
      // the only good day, the block's Sunday (12-13) and Saturday (12-19) are
      // logged with one slot each.
      final monday = lastBlock({'2026-12-14'});
      expect((monday.goodDays, monday.weekendGoodDay), (1, false));
    });

    test('weekendGoodDay reads the calendar day, not the place in the block',
        () {
      // Today is a Wednesday, so each block runs Wednesday to Tuesday and its
      // Saturday and Sunday are its 4th and 5th days.
      const wednesday = '2026-12-16';
      LoggingWeek lastBlock(Set<String> goodKeys) => loggingConsistency(
              hist('2026-10-01', goodKeys: goodKeys, to: wednesday), wednesday)
          .weeks
          .last;
      final edges = lastBlock({'2026-12-09', '2026-12-15'});
      expect(edges.fromDay, '2026-12-09'); // a Wednesday
      // Good on the block's first and last day, a Wednesday and a Tuesday.
      expect((edges.days, edges.goodDays, edges.weekendGoodDay), (7, 2, false));
      expect(lastBlock({'2026-12-12'}).weekendGoodDay, isTrue); // Saturday
      expect(lastBlock({'2026-12-13'}).weekendGoodDay, isTrue); // Sunday
      expect(lastBlock({'2026-12-11'}).weekendGoodDay, isFalse); // Friday
      expect(lastBlock({'2026-12-14'}).weekendGoodDay, isFalse); // Monday
      // Every weekday as today: the 28 days hold 4 Saturdays and 4 Sundays,
      // and a block has a weekend good day exactly when one of them is good.
      for (var shift = 0; shift < 7; shift++) {
        final todayKey = dayKeyOf(
            parseDayKey('2026-12-14')!.add(Duration(days: shift)));
        final weekend = <String>{
          for (var back = 1; back <= 28; back++)
            if (isWeekendDayKey(dayKeyOf(
                parseDayKey(todayKey)!.subtract(Duration(days: back)))))
              dayKeyOf(parseDayKey(todayKey)!.subtract(Duration(days: back))),
        };
        expect(weekend.length, 8, reason: todayKey);
        final onWeekends = loggingConsistency(
            hist('2026-10-01', goodKeys: weekend, to: todayKey), todayKey);
        expect([for (final w in onWeekends.weeks) w.weekendGoodDay],
            [true, true, true, true],
            reason: todayKey);
        expect(onWeekends.goodDays, 8, reason: todayKey);
        final weekdays = <String>{
          for (var back = 1; back <= 28; back++)
            dayKeyOf(parseDayKey(todayKey)!.subtract(Duration(days: back))),
        }.difference(weekend);
        final onWeekdays = loggingConsistency(
            hist('2026-10-01', goodKeys: weekdays, to: todayKey), todayKey);
        expect([for (final w in onWeekdays.weeks) w.weekendGoodDay],
            [false, false, false, false],
            reason: todayKey);
        expect(onWeekdays.goodDays, 20, reason: todayKey);
      }
    });
  });

  group('topFoods(slot:): favourite foods per meal', () {
    test('each slot is about that slot alone', () {
      final b = slotFoods('breakfast');
      expect([for (final s in b.mostLogged) brief(s)], [
        ['Poha', 5, 4],
        ['Banana', 2, 2],
      ]);
      expect((b.mealsWithoutItems, b.itemisedDays), (0, 4));
      expect([for (final s in b.topProtein) (s.name, s.protein)],
          [('Poha', 25.0), ('Banana', 3.0)]);
      expect(b.mostLogged.first.proteinShare, closeTo(25 / 28, 1e-12));

      final l = slotFoods('lunch');
      expect([for (final s in l.mostLogged) brief(s)], [
        ['Rice', 3, 3],
        ['Dal', 1, 1],
        ['Roti', 1, 1],
      ]);
      // The item-less lunch is a meal without items and not an itemised day.
      expect((l.mealsWithoutItems, l.itemisedDays), (1, 3));

      final d = slotFoods('dinner');
      expect([for (final s in d.mostLogged) brief(s)], [
        ['Rice', 1, 1],
      ]);
      // The junk-only dinner adds no food, no itemised day, and is not a
      // "meal without items" (as before this landing).
      expect((d.mealsWithoutItems, d.itemisedDays), (0, 1));

      // `snack` and `mid_morning` rows are the snacks slot.
      final s = slotFoods('snacks');
      expect([for (final x in s.mostLogged) brief(x)], [
        ['Banana', 2, 2],
      ]);
      expect((s.mealsWithoutItems, s.itemisedDays), (0, 2));
    });

    test('every slot: a row with no meal type is in none', () {
      for (final slot in kMealSlots) {
        final names = slotFoods(slot, limit: 1000).mostLogged.map((s) => s.name);
        expect(names, isNot(contains('Ghost food')), reason: slot);
      }
      expect(slotFoods(null, limit: 1000).mostLogged.map((s) => s.name),
          isNot(contains('Ghost food')));
    });

    test('a value that is not a slot gives the empty answer', () {
      for (final slot in ['snack', '', 'Lunch', 'brekfast', 'BREAKFAST']) {
        final f = slotFoods(slot);
        expect(f.mostLogged, isEmpty, reason: slot);
        expect(f.topProtein, isEmpty, reason: slot);
        expect(f.favourites, isEmpty, reason: slot);
        expect((f.mealsWithoutItems, f.itemisedDays, f.concentration),
            (0, 0, null),
            reason: slot);
      }
      const empty = TopFoods();
      expect((empty.mealsWithoutItems, empty.itemisedDays, empty.concentration),
          (0, 0, null));
    });

    test('what adds up across the four slots', () {
      final all = slotFoods(null, limit: 1000);
      final parts = [for (final slot in kMealSlots) slotFoods(slot, limit: 1000)];
      int counts(TopFoods f) => f.mostLogged.fold(0, (s, x) => s + x.count);
      double protein(TopFoods f) =>
          f.mostLogged.fold(0.0, (s, x) => s + x.protein);
      double calories(TopFoods f) =>
          f.mostLogged.fold(0.0, (s, x) => s + x.calories);
      expect(counts(all), 15);
      expect(parts.fold(0, (s, f) => s + counts(f)), counts(all));
      expect(parts.fold(0, (s, f) => s + f.mealsWithoutItems),
          all.mealsWithoutItems);
      expect(parts.fold(0.0, (s, f) => s + protein(f)),
          closeTo(protein(all), 1e-9));
      expect(parts.fold(0.0, (s, f) => s + calories(f)),
          closeTo(calories(all), 1e-9));
      // Within a slot that has protein the shares sum to 1.
      for (final f in [all, ...parts]) {
        expect(f.mostLogged.fold(0.0, (s, x) => s + x.proteinShare),
            closeTo(1, 1e-9));
      }
      // Itemised days do not add up: one day can hold several slots.
      expect(all.itemisedDays, 4);
      expect(parts.fold(0, (s, f) => s + f.itemisedDays), 10);
    });

    test('a concentration is the slot\'s own', () {
      final rows = [
        for (var d = 1; d <= 5; d++) ...[
          row('2026-11-0$d', 'lunch', protein: 34, items: [
            item('Paneer', p: 30, c: 300),
            item('Rice', p: 4, c: 250),
          ]),
          row('2026-11-0$d', 'dinner', protein: 100, items: [
            item('Roti', p: 1, c: 100),
          ]),
        ],
      ];
      TopFoods of(String? slot) => topFoods(rows,
          fromDay: '2026-11-01', toDay: '2026-11-30', slot: slot);
      // All slots: 175 g of item protein against 670 g of day protein.
      expect(of(null).concentration, isNull);
      // Lunch alone: 170 g of 170 g, and paneer is 150 of them.
      final c = of('lunch').concentration;
      expect(c, isNotNull);
      expect(c!.foods, 1);
      expect(c.share, closeTo(150 / 170, 1e-12));
      // Dinner alone: 5 items, under the 10-item minimum.
      expect(of('dinner').concentration, isNull);
    });
  });

  group('FoodStat.days and TopFoods.favourites', () {
    test('days are distinct days; a fold takes the union', () {
      final all = slotFoods(null, limit: 1000);
      final byName = {for (final s in all.mostLogged) s.name: s};
      // Poha: five entries on four days.
      expect((byName['Poha']!.count, byName['Poha']!.days), (5, 4));
      // Rice at lunch and dinner on 11-02: one day.
      expect((byName['Rice']!.count, byName['Rice']!.days), (4, 3));

      // A plural and its singular on one shared day and one day each.
      final toast = topFoods([
        row('2026-11-01', 'lunch', items: [item('Toast'), item('Toasts')]),
        row('2026-11-02', 'lunch', items: [item('Toast')]),
        row('2026-11-03', 'lunch', items: [item('Toasts')]),
      ], fromDay: '2026-11-01', toDay: '2026-11-30')
          .mostLogged
          .single;
      expect((toast.count, toast.days), (4, 3));

      // A family counts the days of all its kinds.
      final whey = topFoods([
        row('2026-11-01', 'breakfast', items: [item('Whey protein')]),
        row('2026-11-02', 'breakfast', items: [
          item('Whey isolate'),
          item('Whey protein'),
        ]),
      ], fromDay: '2026-11-01', toDay: '2026-11-30')
          .mostLogged
          .single;
      expect((whey.name, whey.isFamily, whey.count, whey.days),
          ('Whey', true, 3, 2));
    });

    test('a favourite is logged on 3 or more distinct days', () {
      expect(kFavouriteMinDays, 3);
      // Most days first, then count, then name (Banana and Rice tie on both).
      expect([for (final s in slotFoods(null).favourites) brief(s)], [
        ['Poha', 5, 4],
        ['Banana', 4, 3],
        ['Rice', 4, 3],
      ]);
      expect([for (final s in slotFoods('breakfast').favourites) brief(s)], [
        ['Poha', 5, 4],
      ]);
      expect([for (final s in slotFoods('lunch').favourites) brief(s)], [
        ['Rice', 3, 3],
      ]);
      // Two days is not a favourite, whatever the count.
      expect(slotFoods('snacks').favourites, isEmpty);
      expect(slotFoods('dinner').favourites, isEmpty);
      // Cut to the limit.
      expect([for (final s in slotFoods(null, limit: 1).favourites) s.name],
          ['Poha']);
    });

    test('days before count: a food on more days leads one with more entries',
        () {
      final f = topFoods([
        for (var d = 1; d <= 3; d++)
          row('2026-11-0$d', 'lunch', items: [
            item('Khichdi'),
            item('Khichdi'),
            item('Khichdi'),
          ]),
        for (var d = 1; d <= 4; d++)
          row('2026-11-0$d', 'dinner', items: [item('Upma')]),
      ], fromDay: '2026-11-01', toDay: '2026-11-30');
      expect([for (final s in f.mostLogged) brief(s)], [
        ['Khichdi', 9, 3],
        ['Upma', 4, 4],
      ]);
      expect([for (final s in f.favourites) s.name], ['Upma', 'Khichdi']);
    });

    test('tied on days: the food with more entries leads, whatever its name',
        () {
      final f = topFoods([
        for (var d = 1; d <= 3; d++)
          row('2026-11-0$d', 'lunch', items: [
            item('Apple'),
            item('Zucchini'),
            item('Zucchini'),
          ]),
      ], fromDay: '2026-11-01', toDay: '2026-11-30');
      expect([for (final s in f.favourites) brief(s)], [
        ['Zucchini', 6, 3],
        ['Apple', 3, 3],
      ]);
      // A third food on the same days with the lower count: the name decides
      // between the two that tie on days and count.
      final three = topFoods([
        for (var d = 1; d <= 3; d++)
          row('2026-11-0$d', 'lunch', items: [
            item('Mango'),
            item('Apple'),
            item('Zucchini'),
            item('Zucchini'),
          ]),
      ], fromDay: '2026-11-01', toDay: '2026-11-30');
      expect([for (final s in three.favourites) s.name],
          ['Zucchini', 'Apple', 'Mango']);
    });

    test('from the full list: a favourite outside the shown top 8', () {
      const crowd = [
        'Apple', 'Burger', 'Cake', 'Dosa', 'Fries', 'Grapes', 'Halwa', 'Idli',
        'Jalebi',
      ];
      final f = topFoods([
        // Nine foods, four entries each, all on one day.
        row('2026-11-01', 'snacks', items: [
          for (final name in crowd)
            for (var k = 0; k < 4; k++) item(name),
        ]),
        // One food, once a day on three days.
        for (var d = 2; d <= 4; d++)
          row('2026-11-0$d', 'lunch', items: [item('Khichdi')]),
      ], fromDay: '2026-11-01', toDay: '2026-11-30');
      expect(f.mostLogged.length, 8);
      expect(f.mostLogged.map((s) => s.name), isNot(contains('Khichdi')));
      expect([for (final s in f.favourites) brief(s)], [
        ['Khichdi', 3, 3],
      ]);
    });
  });

  group('favouriteFoodsConfidence: by itemised days', () {
    test('the edges', () {
      expect(kFavouriteMediumDays, 7);
      expect(kFavouriteHighDays, 14);
      const want = {
        0: FactConfidence.notEnoughData,
        2: FactConfidence.notEnoughData,
        3: FactConfidence.low,
        6: FactConfidence.low,
        7: FactConfidence.medium,
        13: FactConfidence.medium,
        14: FactConfidence.high,
        60: FactConfidence.high,
      };
      want.forEach((days, confidence) {
        expect(favouriteFoodsConfidence(TopFoods(itemisedDays: days)),
            confidence,
            reason: '$days itemised days');
      });
      expect(favouriteFoodsConfidence(slotFoods('breakfast')),
          FactConfidence.low);
      expect(favouriteFoodsConfidence(slotFoods('dinner')),
          FactConfidence.notEnoughData);
    });

    test('14 days, 14 different foods: a confident "no usual food"', () {
      const names = [
        'Apple', 'Burger', 'Cake', 'Dosa', 'Fries', 'Grapes', 'Halwa', 'Idli',
        'Jalebi', 'Khichdi', 'Laddu', 'Mango', 'Noodles', 'Omelette',
      ];
      final f = topFoods([
        for (var d = 0; d < 14; d++)
          row('2026-11-${(d + 1).toString().padLeft(2, '0')}', 'dinner',
              items: [item(names[d])]),
      ], fromDay: '2026-11-01', toDay: '2026-11-30', slot: 'dinner');
      expect(f.itemisedDays, 14);
      expect(favouriteFoodsConfidence(f), FactConfidence.high);
      expect(f.favourites, isEmpty);
    });
  });

  group('proteinShortFact: the protein-short meal', () {
    ProteinShortFact fact(Map<String, double> p, double? target,
            {int n = 3, int partialDays = 0}) =>
        proteinShortFact(
            proteinDays(n, p, target: target, partialDays: partialDays));

    test('the lowest main meal, the gap, the amount named, the target', () {
      expect(fact(slots(20, 25, 30), 100), (
        confidence: FactConfidence.medium,
        meal: (slot: 'breakfast', gapG: 15, addG: 15, targetG: 100),
      ));
      // A gap over 30 g: the amount named is capped, the gap is not.
      expect(fact(slots(30, 5, 10), 100).meal,
          (slot: 'lunch', gapG: 45, addG: 30, targetG: 100));
      // A tie: breakfast, then lunch, then dinner.
      expect(fact(slots(10, 10, 10), 100).meal!.slot, 'breakfast');
      expect(fact(slots(30, 10, 10), 100).meal!.slot, 'lunch');
      // Snacks are never the meal named, however low.
      expect(fact(slots(20, 20, 20, 0), 100).meal!.slot, 'breakfast');
      // The gap boundary: exactly 30 and exactly 35.
      expect(fact(slots(33, 33, 33, 33), 180).meal,
          (slot: 'breakfast', gapG: 30, addG: 30, targetG: 180));
      expect(fact(slots(33, 33, 7.5), 120.5).meal,
          (slot: 'dinner', gapG: 35, addG: 30, targetG: 121));
      // The target prints rounded, half away from zero.
      expect(fact(slots(20, 20, 20), 120.5).meal!.targetG, 121);
      expect(fact(slots(20, 20, 20), 120.4999).meal!.targetG, 120);
      // The gap rounds up to 5 g: 90 - 89.5.
      expect(fact(slots(29.5, 30, 30), 100).meal!.gapG, 5);
    });

    test('the sentence is built from the fact', () {
      final days = proteinDays(3, slots(30, 5, 10), target: 100);
      expect(slotProteinLine(days),
          'Lunch is your lowest-protein meal. Adding 30 g there closes part '
          'of the gap to 90% of your current 100 g target.');
    });

    test('no meal is short: a usable confidence and no meal', () {
      // Exactly at 90 % of the target.
      expect(fact(slots(22.5, 22.5, 22.5, 22.5), 100),
          (confidence: FactConfidence.medium, meal: null));
      expect(fact(slots(40, 40, 40), 100),
          (confidence: FactConfidence.medium, meal: null));
    });

    test('nothing can be said: not enough data, never "no meal is short"', () {
      const unknown = (confidence: FactConfidence.notEnoughData, meal: null);
      expect(fact(slots(5, 5, 5), null), unknown, reason: 'no target');
      expect(fact(slots(5, 5, 5), 0), unknown, reason: 'a target of 0');
      expect(fact(slots(5, 5, 5), -5), unknown, reason: 'a negative target');
      expect(fact(slots(5, 5, 5), 100, n: 2), unknown, reason: '2 full days');
      expect(fact(slots(5, 5, 5), null, n: 20), unknown,
          reason: 'many days, no target');
      expect(proteinShortFact(const []), unknown);
    });

    test('the confidence follows the full days', () {
      expect(kProteinShortHighDays, 14);
      const want = {
        2: FactConfidence.notEnoughData,
        3: FactConfidence.medium,
        13: FactConfidence.medium,
        14: FactConfidence.high,
        30: FactConfidence.high,
      };
      want.forEach((n, confidence) {
        expect(fact(slots(5, 5, 5), 100, n: n).confidence, confidence,
            reason: '$n full days, short');
        if (n >= 3) {
          expect(fact(slots(40, 40, 40), 100, n: n).confidence, confidence,
              reason: '$n full days, not short');
        }
      });
      // A day that is not a full day does not count.
      expect(fact(slots(5, 5, 5), 100, n: 13, partialDays: 5).confidence,
          FactConfidence.medium);
      expect(fact(slots(5, 5, 5), 100, n: 2, partialDays: 5).confidence,
          FactConfidence.notEnoughData);
    });
  });
}
