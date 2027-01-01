// What a past day shows under TODAY'S MEALS (docs/plans/meal-history-by-day.md,
// task 2). Pure: rows in, view out. Writer of the rows:
// NutritionWriteService.logMeal; the reader on screen is MealsByDaySection.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart'
    show DayTarget;
import 'package:icanbefitter/features/nutrition/services/past_meals.dart';

const _day = '2026-12-23';
const _today = '2026-12-24';

Map<String, dynamic> _item(
  String name,
  Object? kcal, {
  Object? grams = 100.0,
  Object? protein = 10,
  Object? carbs = 0,
  Object? fat = 0,
  List<String>? unknown,
}) =>
    {
      'name': name,
      'quantity_g': grams,
      'calories': kcal,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'fiber': 0,
      if (unknown != null) 'unknown': unknown,
    };

Map<String, dynamic> _row(
  String key, {
  String date = _day,
  Object? type = 'lunch',
  num kcal = 100,
  num protein = 10,
  Object? items,
  String at = '2026-12-23T07:00:00.000Z',
}) =>
    {
      'id': key,
      'log_key': key,
      'date': date,
      if (type != null) 'meal_type': type,
      'total_calories': kcal,
      'total_protein': protein,
      'created_at': at,
      if (items != null) 'items': items,
    };

const DayTarget _target = (
  calories: 2000,
  protein: 140,
  carbs: 200,
  fat: 60,
  assumed: false,
);

PastDay _build(List<Map<String, dynamic>> rows, {DayTarget? target = _target}) =>
    buildPastDay(dayKey: _day, todayKey: _today, rows: rows, target: target);

PastSlot _slot(PastDay d, String slot) =>
    d.slots.singleWhere((s) => s.slot == slot);

void main() {
  test('always four slots, in the order of the card; a row with no meal type '
      'is under snack, as today', () {
    final d = _build([
      _row('s', type: null, kcal: 50, items: [_item('Tea', 50)]),
      _row('b', type: 'Breakfast', items: [_item('Oats', 100)]),
    ]);
    expect(d.slots.map((s) => s.slot),
        ['breakfast', 'lunch', 'dinner', 'snack']);
    expect(_slot(d, 'snack').foods.single.name, 'Tea');
    expect(_slot(d, 'breakfast').foods.single.name, 'Oats');
    expect(_slot(d, 'lunch').foods, isEmpty);
    expect(d.kcal, 150);
    expect(d.isEmpty, isFalse);
    expect(_build(const []).isEmpty, isTrue);
  });

  test('two entries of one slot: foods in the order they were logged, totals '
      'added, the time of the first', () {
    final s = _slot(
        _build([
          _row('late',
              kcal: 200,
              protein: 20,
              at: '2026-12-23T08:30:00.000Z',
              items: [_item('Curd', 200)]),
          _row('early', kcal: 300, protein: 5, items: [_item('Rice', 300)]),
        ]),
        'lunch');
    expect(s.foods.map((f) => f.name), ['Rice', 'Curd']);
    expect((s.kcal, s.protein), (500, 25));
    expect(s.firstLoggedAt, DateTime.utc(2026, 12, 23, 7));
    expect(s.relogKeys, ['early', 'late']);
    expect(s.totalDiffers, isFalse);
  });

  test('a total changed by hand is shown as it was saved, with the line', () {
    final s = _slot(
        _build([
          _row('a', kcal: 700, items: [_item('Rice', 400), _item('Dal', 240)])
        ]),
        'lunch');
    expect(s.kcal, 700);
    expect(s.totalDiffers, isTrue);
  });

  test('rounding and foods stored with 0 calories never bring the line up', () {
    final rounding = _slot(
        _build([
          _row('a',
              kcal: 402, items: [for (var i = 0; i < 4; i++) _item('F$i', 100.5)])
        ]),
        'lunch');
    expect(rounding.totalDiffers, isFalse);

    // 4 x 10 + 4 x 20 + 9 x 2 = 138, the fallback the stored total used.
    final fallback = _slot(
        _build([
          _row('a',
              kcal: 138, items: [_item('Powder', 0, carbs: 20, fat: 2)])
        ]),
        'lunch');
    expect(fallback.foods.single.kcal, 138);
    expect(fallback.totalDiffers, isFalse);
  });

  test('the amount shows only when it is known: 100 g is the placeholder', () {
    expect(foodAmountText(100), isNull);
    expect(foodAmountText(0), isNull);
    expect(foodAmountText(-5), isNull);
    expect(foodAmountText(double.nan), isNull);
    expect(foodAmountText(150), '150 g');
    expect(foodAmountText(32.4), '32 g');
    final s = _slot(
        _build([
          _row('a', kcal: 300, items: [
            _item('Roti', 200),
            _item('Paneer', 100, grams: 150),
          ])
        ]),
        'lunch');
    expect(s.foods.map((f) => f.amount), [null, '150 g']);
  });

  test('the amount in words wins over the grams, and is cleaned', () {
    Map<String, dynamic> food(Object? text, num grams) =>
        {..._item('Roti', 100, grams: grams), 'amount_text': text};
    final s = _slot(
        _build([
          _row('a', kcal: 500, items: [
            food('2 rotis', 100),
            food('250 ml', 250),
            food('x' * 300, 150),
            food(7, 100),
            food('1 serving', 100),
          ])
        ]),
        'lunch');
    expect(s.foods.map((f) => f.amount),
        ['2 rotis', '250 ml', '150 g', null, null]);
  });

  test('a protein value the user never entered is unknown, not 0', () {
    final s = _slot(
        _build([
          _row('a', items: [
            _item('Own food', 100, protein: 0, unknown: ['protein']),
          ])
        ]),
        'lunch');
    expect(s.foods.single.protein, isNull);
  });

  group('rows that cannot be read whole', () {
    test('no foods stored: the meal shows by name and total, no line, no log '
        'again for the whole slot', () {
      final s = _slot(
          _build([
            _row('old', kcal: 450, protein: 30),
            _row('ok', items: [_item('Curd', 100)]),
          ]),
          'lunch');
      expect(s.foods.map((f) => (f.name, f.kcal, f.protein)),
          [('Lunch', 450, 30), ('Curd', 100, 10)]);
      expect(s.kcal, 550);
      expect(s.totalDiffers, isFalse);
      expect(s.relogKeys, isEmpty);
    });

    for (final (what, bad) in <(String, Object)>[
      ('a member that is not a food', 'junk'),
      ('a food whose calories are text', _item('Bad', '120')),
      ('a food whose name is a number', {'name': 7, 'calories': 1}),
    ]) {
      test('$what: the good food shows, the bad one does not, no log again',
          () {
        final s = _slot(
            _build([
              _row('a', kcal: 100, items: [_item('Dal', 100), bad])
            ]),
            'lunch');
        expect(s.foods.map((f) => f.name), ['Dal']);
        expect(s.relogKeys, isEmpty);
      });
    }

    test('only bad foods, or a total that is text: still no throw', () {
      final s = _slot(
          _build([
            {
              ..._row('a', items: [
                {'name': 7}
              ]),
              'total_calories': 'x',
            }
          ]),
          'lunch');
      expect(s.foods.single.kcal, 0);
      expect(s.kcal, 0);
    });

    test('a row that only knows its log_key can be logged again', () {
      final row = _row('a', items: [_item('Dal', 100)])..remove('id');
      expect(_slot(_build([row]), 'lunch').relogKeys, ['a']);
    });

    test('no key: no log again', () {
      final row = _row('a', items: [_item('Dal', 100)])
        ..remove('id')
        ..remove('log_key');
      expect(_slot(_build([row]), 'lunch').relogKeys, isEmpty);
    });
  });

  test('canRelog: a non-empty list in which every member reads as a food', () {
    expect(canRelog(_row('a', items: [_item('Dal', 100)])), isTrue);
    expect(canRelog(_row('a')), isFalse);
    expect(canRelog(_row('a', items: const [])), isFalse);
    expect(canRelog(_row('a', items: 'x')), isFalse);
    expect(canRelog(_row('a', items: [_item('Dal', 100), 3])), isFalse);
  });

  group('the target of the day', () {
    PastDay day(num kcal, DayTarget? t) => _build([
          _row('a', kcal: kcal, protein: 105, items: [_item('Dal', kcal)])
        ], target: t);

    test('shown on a full day, also when it was passed', () {
      for (final kcal in [1715, 2430]) {
        final d = day(kcal, _target);
        expect((d.kcal, d.targetKcal, d.protein, d.targetProtein),
            (kcal, 2000, 105, 140));
      }
    });

    test('not on a barely logged day, without a target, or with one that was '
        'never recorded for that day', () {
      expect(day(270, _target).targetKcal, isNull);
      expect(day(270, _target).targetProtein, isNull);
      expect(day(1715, null).targetKcal, isNull);
      expect(
          day(1715, (
            calories: 2000,
            protein: 140,
            carbs: 200,
            fat: 60,
            assumed: true,
          )).targetKcal,
          isNull);
    });
  });

  test('the four titles', () {
    expect(mealsDayTitle(_today, _today), "TODAY'S MEALS");
    expect(mealsDayTitle(_day, _today), "YESTERDAY'S MEALS");
    expect(mealsDayTitle('2026-12-22', _today), 'MEALS · TUE 22 DEC');
    expect(mealsDayTitle('2026-12-31', '2027-01-01'), "YESTERDAY'S MEALS");
    expect(mealsDayTitle('2026-01-01', _today), 'MEALS · THU 1 JAN');
  });

  group('mealDaysOf', () {
    MealDays days(List<Map<String, dynamic>> rows, {int maxDays = 400}) =>
        mealDaysOf(rows, _today, maxDays: maxDays);

    test('the first day with a meal and every logged day up to today', () {
      final d = days([
        _row('a', date: '2026-12-20'),
        _row('b', date: '2026-12-22'),
        _row('c', date: _today),
      ]);
      expect(d.firstDay, '2026-12-20');
      expect(d.logged, {'2026-12-20', '2026-12-22', _today});
    });

    test('a meal with no meal type starts the calendar too: its day shows it',
        () {
      final d = days([
        _row('a', date: '2026-12-20', type: null),
        _row('b', date: '2026-12-22'),
      ]);
      expect(d.firstDay, '2026-12-20');
      expect(d.logged, {'2026-12-20', '2026-12-22'});
    });

    test('nothing logged, or only a day in the future: no day', () {
      expect(days(const []).firstDay, isNull);
      final future = days([_row('a', date: '2027-02-01')]);
      expect(future.firstDay, isNull);
      expect(future.logged, isEmpty);
    });

    test('a garbled old row does not start the calendar in 1970', () {
      final d = days([
        _row('x', date: '1970-01-01'),
        _row('a', date: '2026-12-20'),
      ], maxDays: 30);
      expect(d.firstDay, '2026-12-20');
      expect(d.logged, {'2026-12-20'});
    });
  });
}
