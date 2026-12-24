// TODAY'S MEALS with the days before it (docs/plans/meal-history-by-day.md,
// task 5): MealsByDaySection, PastMealCard, the day picker and the reset when
// the page is hidden. The data comes from the overridden providers; the rules
// behind them are pinned in test/features/nutrition/past_meals_test.dart and
// meals_by_day_provider_test.dart, the writer in
// test/contracts/meal_relog_writer_to_reader_test.dart.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/meals_by_day_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/past_meals.dart';
import 'package:icanbefitter/features/nutrition/widgets/meals_by_day_section.dart';

const _longName = 'Homemade chicken biryani with raita and onion';

/// The longest amount the app stores (40 characters).
const _longAmount = '2 medium bowls with a little extra gravy';

const _lunch = PastSlot(
  slot: 'lunch',
  foods: [
    PastFood(name: _longName, kcal: 680, protein: 34),
    PastFood(name: 'Own mix', kcal: 1035, amount: '150 g'),
    PastFood(name: 'Thali', kcal: 0, protein: 0, amount: _longAmount),
  ],
  kcal: 1715,
  protein: 105,
  relogKeys: ['k1', 'k2'],
);

PastDay _day(String key,
        {PastSlot lunch = _lunch, int kcal = 1715, bool target = true}) =>
    PastDay(
      dayKey: key,
      slots: [
        const PastSlot(
          slot: 'breakfast',
          foods: [PastFood(name: 'Oats', kcal: 260, protein: 11)],
          kcal: 300,
          protein: 11,
          totalDiffers: true,
        ),
        lunch,
        const PastSlot(slot: 'dinner'),
        const PastSlot(slot: 'snack'),
      ],
      kcal: kcal,
      protein: 105,
      targetKcal: target ? 2000 : null,
      targetProtein: target ? 140 : null,
    );

class _Relog {
  final calls = <List<String>>[];
  final undone = <RelogReceipt>[];
  Future<({WriteResult result, RelogReceipt? receipt})> Function() answer =
      () async => (
            result: WriteResult.ok('k'),
            receipt: RelogReceipt(entryIds: const {'e'}, at: DateTime(2026)),
          );

  MealRelogger get fn => (
        relog: ({required logKeys}) {
          calls.add(logKeys);
          return answer();
        },
        undo: (r) async {
          undone.add(r);
          return 1;
        },
      );
}

class _Daily extends DailyNutritionNotifier {
  @override
  // A new value each time, as the real one gives: that is what refreshes the
  // days when it is invalidated.
  // ignore: prefer_const_constructors
  DailyNutritionData build() => DailyNutritionData();
}

const _days = (
  firstDay: '2026-11-28',
  logged: <String>{'2026-11-28', '2026-12-22', '2026-12-23', '2026-12-24'},
);

void main() {
  late _Relog relog;
  late DateTime clock;
  var broken = false;

  setUp(() {
    relog = _Relog();
    broken = false;
    clock = DateTime.utc(2026, 12, 24, 6);
    setTestClock(() => clock);
  });
  tearDown(resetTestClock);

  Widget app({
    MealDays days = _days,
    ValueNotifier<bool>? visible,
    Widget? above,
    double textScale = 1,
    PastSlot lunch = _lunch,
    bool target = true,
  }) =>
      ProviderScope(
        overrides: [
          authUserIdTokenProvider.overrideWithValue('u'),
          dailyNutritionProvider.overrideWith(_Daily.new),
          mealDaysProvider.overrideWith((ref) {
            ref.watch(dailyNutritionProvider);
            return days;
          }),
          pastDayProvider.overrideWith((ref, key) {
            ref.watch(dailyNutritionProvider);
            if (broken) throw StateError('unreadable');
            return key == '2026-12-21'
                ? PastDay(dayKey: key, slots: const [
                    PastSlot(slot: 'breakfast'),
                    PastSlot(slot: 'lunch'),
                    PastSlot(slot: 'dinner'),
                    PastSlot(slot: 'snack'),
                  ])
                : _day(key, lunch: lunch, target: target);
          }),
          mealReloggerProvider.overrideWithValue(relog.fn),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible ?? ValueNotifier(true),
              builder: (_, on, child) => TickerMode(enabled: on, child: child!),
              child: MealsDayResetWhenHidden(
                child: ListView(children: [
                  ?above,
                  const MealsByDaySection(today: Text('TODAY CARD')),
                ]),
              ),
            ),
          ),
        ),
      );

  Finder tip(String t) => find.byTooltip(t);
  bool enabled(WidgetTester t, String name) =>
      t
          .widget<IconButton>(find.ancestor(
              of: tip(name), matching: find.byType(IconButton)))
          .onPressed !=
      null;
  Future<void> back(WidgetTester t) async {
    await t.tap(tip('Day before'));
    await t.pumpAndSettle();
  }

  testWidgets('today is the given card; no day after it; one step back is '
      'yesterday, and back again', (t) async {
    await t.pumpWidget(app());
    expect(find.text("TODAY'S MEALS"), findsOneWidget);
    expect(find.text('TODAY CARD'), findsOneWidget);
    expect(find.text('BACK TO TODAY'), findsNothing);
    expect(enabled(t, 'Day after'), isFalse);

    await back(t);
    expect(find.text("YESTERDAY'S MEALS"), findsOneWidget);
    expect(find.text('TODAY CARD'), findsNothing);
    expect(find.textContaining('1,715 of 2,000 kcal · 105 of 140 g protein',
        findRichText: true), findsOneWidget);
    expect(find.text('Nothing logged'), findsNWidgets(2));

    await back(t);
    expect(find.text('MEALS · TUE 22 DEC'), findsOneWidget);
    await t.tap(tip('Day after'));
    await t.pumpAndSettle();
    expect(find.text("YESTERDAY'S MEALS"), findsOneWidget);
    await t.tap(find.text('BACK TO TODAY'));
    await t.pumpAndSettle();
    expect(find.text('TODAY CARD'), findsOneWidget);
  });

  testWidgets('with no earlier day there is nothing to go back to', (t) async {
    await t.pumpWidget(
        app(days: (firstDay: '2026-12-24', logged: const {'2026-12-24'})));
    expect(enabled(t, 'Day before'), isFalse);
    expect(enabled(t, 'Pick a day'), isFalse);
  });

  testWidgets('a day with nothing says so', (t) async {
    await t.pumpWidget(app());
    for (var i = 0; i < 3; i++) {
      await back(t);
    }
    expect(find.text('Nothing logged on this day.'), findsOneWidget);
    expect(find.text('Nothing logged'), findsNothing);
  });

  testWidgets('one meal open at a time, with its foods; view only', (t) async {
    await t.pumpWidget(app());
    await back(t);
    expect(find.text('Total'), findsNothing);

    await t.tap(find.text('LUNCH'));
    await t.pumpAndSettle();
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Own mix'), findsOneWidget);
    expect(find.text('150 g'), findsOneWidget);
    expect(find.text('?'), findsOneWidget, reason: 'protein never entered');
    expect(find.text('+ LOG AGAIN TODAY'), findsOneWidget);
    expect(find.text('The saved total differs from the foods above.'),
        findsNothing);

    await t.tap(find.text('BREAKFAST'));
    await t.pumpAndSettle();
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Own mix'), findsNothing);
    expect(find.text('The saved total differs from the foods above.'),
        findsOneWidget);
    expect(find.text('260'), findsOneWidget, reason: 'the food');
    expect(find.text('300'), findsOneWidget, reason: 'the total as saved');
    expect(find.text('+ LOG AGAIN TODAY'), findsNothing,
        reason: 'this meal has no keys to copy');

    await t.tap(find.text('BREAKFAST'));
    await t.pumpAndSettle();
    expect(find.text('Total'), findsNothing);

    // Nothing that would change a past day.
    expect(find.text('MOVE'), findsNothing);
    expect(find.text('+ LOG'), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.byType(Dismissible), findsNothing);
    await t.longPress(find.text('LUNCH'));
    await t.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('a day with no target says what was logged; a meal says when',
      (t) async {
    final at = DateTime(2026, 12, 23, 13, 5);
    await t.pumpWidget(app(
      target: false,
      lunch: PastSlot(
          slot: 'lunch', foods: _lunch.foods, kcal: 1715, firstLoggedAt: at),
    ));
    await back(t);
    expect(find.text('1,715 kcal · 105 g protein logged', findRichText: true),
        findsOneWidget);
    expect(find.text('· 1:05 PM'), findsOneWidget);
  });

  testWidgets('a screen reader hears the title alone, and each empty meal by '
      'its own name', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(app());
    String heard(Finder f) => t.getSemantics(f).label;
    expect(heard(find.text("TODAY'S MEALS")), "TODAY'S MEALS");
    expect(heard(find.text('TODAY CARD')), 'TODAY CARD');
    await back(t);
    expect(heard(find.text("YESTERDAY'S MEALS")), "YESTERDAY'S MEALS");
    expect(heard(find.text('DINNER')), 'DINNER\nNothing logged');
    expect(heard(find.text('SNACK')), 'SNACK\nNothing logged');
    handle.dispose();
  });

  testWidgets('another day starts closed', (t) async {
    await t.pumpWidget(app());
    await back(t);
    await t.tap(find.text('LUNCH'));
    await t.pumpAndSettle();
    await back(t);
    expect(find.text('Total'), findsNothing);
  });

  group('the calendar', () {
    Future<void> open(WidgetTester t) async {
      await t.tap(tip('Pick a day'));
      await t.pumpAndSettle();
    }

    testWidgets('jumps to a day of an earlier month', (t) async {
      await t.pumpWidget(app());
      await open(t);
      expect(find.text('December 2026'), findsOneWidget);
      expect(enabled(t, 'Month after'), isFalse);
      await t.tap(tip('Month before'));
      await t.pumpAndSettle();
      expect(find.text('November 2026'), findsOneWidget);
      expect(enabled(t, 'Month before'), isFalse);
      await t.tap(find.byKey(const ValueKey('meal_day_2026-11-28')));
      await t.pumpAndSettle();
      expect(find.text('MEALS · SAT 28 NOV'), findsOneWidget);
    });

    testWidgets('days after today and before the first meal are off; each day '
        'is spoken with whether it has meals', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(app());
      await open(t);
      expect(find.bySemanticsLabel('23 December, meals logged'),
          findsOneWidget);
      expect(find.bySemanticsLabel('21 December'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('meal_day_2026-12-25')),
          warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.text('December 2026'), findsOneWidget, reason: 'still open');
      await t.tap(tip('Month before'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('meal_day_2026-11-27')),
          warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.text('November 2026'), findsOneWidget, reason: 'still open');
      handle.dispose();
    });

    testWidgets('a screen reader can pick a day, knows the shown one, and '
        'cannot pick a day that is off', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(app());
      await back(t);
      await open(t);
      SemanticsData day(String label) =>
          t.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();
      bool selected(String label) =>
          day(label).flagsCollection.isSelected == Tristate.isTrue;
      expect(selected('23 December, meals logged'), isTrue);
      expect(selected('22 December, meals logged'), isFalse);
      expect(day('25 December').hasAction(SemanticsAction.tap), isFalse);

      t.semantics.tap(find.semantics.byLabel('22 December, meals logged'));
      await t.pumpAndSettle();
      expect(find.text('MEALS · TUE 22 DEC'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('28 November 2026 is a Saturday: the sixth column', (t) async {
      await t.pumpWidget(app());
      await open(t);
      await t.tap(tip('Month before'));
      await t.pumpAndSettle();
      double x(int day) => t
          .getCenter(find.byKey(ValueKey(
              'meal_day_2026-11-${day.toString().padLeft(2, '0')}')))
          .dx;
      expect(x(28), closeTo(x(7), 0.1));
      expect(x(28), greaterThan(x(27)));
      expect(x(29), greaterThan(x(28)));
      expect(x(30), lessThan(x(24)), reason: 'a Monday starts the row');
    });
  });

  group('LOG AGAIN TODAY', () {
    Future<void> openLunch(WidgetTester t) async {
      await back(t);
      await t.tap(find.text('LUNCH'));
      await t.pumpAndSettle();
    }

    Future<void> tapRelog(WidgetTester t) async {
      await t.tap(find.text('+ LOG AGAIN TODAY'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }

    testWidgets('goes to today and says so; UNDO takes it back once; the bar '
        'goes away by itself', (t) async {
      await t.pumpWidget(app());
      await openLunch(t);
      await tapRelog(t);
      expect(relog.calls, [
        ['k1', 'k2']
      ]);
      expect(find.text('TODAY CARD'), findsOneWidget);
      expect(find.text("Added to today's lunch"), findsOneWidget);
      await t.tap(find.text('UNDO'));
      await t.pumpAndSettle();
      expect(relog.undone.single.entryIds, {'e'});
      expect(find.text("Added to today's lunch"), findsNothing);

      await openLunch(t);
      await tapRelog(t);
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
      expect(find.text('UNDO'), findsNothing);
      expect(relog.undone, hasLength(1));
    });

    testWidgets('a failure keeps the day and says so', (t) async {
      relog.answer =
          () async => (result: WriteResult.fail('x'), receipt: null);
      await t.pumpWidget(app());
      await openLunch(t);
      await tapRelog(t);
      expect(find.text('Could not add this meal. Please try again.'),
          findsOneWidget);
      expect(find.text("YESTERDAY'S MEALS"), findsOneWidget);
      expect(find.text('UNDO'), findsNothing);
    });

    testWidgets('a double tap logs once', (t) async {
      final gate =
          Completer<({WriteResult result, RelogReceipt? receipt})>();
      relog.answer = () => gate.future;
      await t.pumpWidget(app());
      await openLunch(t);
      await t.tap(find.text('+ LOG AGAIN TODAY'));
      await t.pump();
      await t.tap(find.text('+ LOG AGAIN TODAY'));
      await t.pump();
      expect(relog.calls, hasLength(1));
      gate.complete((
        result: WriteResult.ok('k'),
        receipt: RelogReceipt(entryIds: const {'e'}, at: DateTime(2026)),
      ));
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
      expect(find.text("Added to today's lunch"), findsOneWidget);
    });

    testWidgets('a second one replaces the first bar instead of queueing behind '
        'it', (t) async {
      await t.pumpWidget(app());
      await openLunch(t);
      await tapRelog(t);
      relog.answer = () async => (
            result: WriteResult.ok('k'),
            receipt: RelogReceipt(entryIds: const {'second'}, at: DateTime(2026)),
          );
      await openLunch(t);
      await tapRelog(t);
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(find.text('UNDO'));
      await t.pumpAndSettle();
      expect(relog.undone.single.entryIds, {'second'});
      expect(find.text('UNDO'), findsNothing, reason: 'none waits behind');
    });

    testWidgets('scrolled away while it is saved: still said, still undone',
        (t) async {
      final gate = Completer<({WriteResult result, RelogReceipt? receipt})>();
      relog.answer = () => gate.future;
      await t.pumpWidget(app(above: const SizedBox(height: 10)));
      await openLunch(t);
      await t.tap(find.text('+ LOG AGAIN TODAY'));
      await t.pump();
      await t.pump(const Duration(seconds: 1)); // a ripple keeps it alive
      await t.pumpWidget(app(above: const SizedBox(height: 5000)));
      await t.pump();
      expect(find.byType(MealsByDaySection), findsNothing);
      gate.complete((
        result: WriteResult.ok('k'),
        receipt: RelogReceipt(entryIds: const {'e'}, at: DateTime(2026)),
      ));
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text("Added to today's lunch"), findsOneWidget);
      await t.tap(find.text('UNDO'));
      await t.pumpAndSettle();
      expect(relog.undone, hasLength(1));
      await t.pumpWidget(app(above: const SizedBox(height: 10)));
      await t.pumpAndSettle();
      expect(find.text('TODAY CARD'), findsOneWidget);
    });

    testWidgets('also after the section was scrolled away and back, no bar '
        'waits behind another', (t) async {
      await t.pumpWidget(app(above: const SizedBox(height: 10)));
      await openLunch(t);
      await tapRelog(t);
      await t.pumpWidget(app(above: const SizedBox(height: 5000)));
      await t.pump();
      await t.pumpWidget(app(above: const SizedBox(height: 10)));
      await t.pump();
      await openLunch(t);
      await tapRelog(t);
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(find.text('UNDO'));
      await t.pumpAndSettle();
      expect(find.text('UNDO'), findsNothing);
    });

    testWidgets('a failure right after a success is seen at once', (t) async {
      await t.pumpWidget(app());
      await openLunch(t);
      await tapRelog(t);
      relog.answer =
          () async => (result: WriteResult.fail('x'), receipt: null);
      await openLunch(t);
      await tapRelog(t);
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('Could not add this meal. Please try again.'),
          findsOneWidget);
    });

    testWidgets('the bar of a deleted meal is not taken away, also after an '
        'own bar', (t) async {
      await t.pumpWidget(app());
      await openLunch(t);
      await tapRelog(t);
      await t.tap(find.text('UNDO'));
      await t.pumpAndSettle();
      ScaffoldMessenger.of(t.element(find.text('TODAY CARD')))
          .showSnackBar(const SnackBar(
        content: Text('Meal deleted'),
        duration: Duration(seconds: 5),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await openLunch(t);
      await tapRelog(t);
      expect(find.text('Meal deleted'), findsOneWidget);
    });
  });

  testWidgets("after midnight YESTERDAY'S MEALS becomes the dated day",
      (t) async {
    await t.pumpWidget(app());
    await back(t);
    clock = DateTime.utc(2026, 12, 24, 18, 45); // 00:15 IST on the 25th
    ProviderScope.containerOf(t.element(find.byType(MealsByDaySection)))
        .invalidate(dailyNutritionProvider); // what the rollover does
    await t.pumpAndSettle();
    expect(find.text('MEALS · WED 23 DEC'), findsOneWidget);
  });

  testWidgets('leaving the tab goes back to today, also with the section '
      'scrolled out of the list', (t) async {
    final visible = ValueNotifier(true);
    await t.pumpWidget(app(visible: visible));
    await back(t);
    visible.value = false;
    await t.pump();
    visible.value = true;
    await t.pumpAndSettle();
    expect(find.text('TODAY CARD'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app(visible: visible, above: const SizedBox(height: 10)));
    await back(t);
    final container =
        ProviderScope.containerOf(t.element(find.byType(ListView)));
    expect(container.read(mealsViewDayProvider), '2026-12-23');
    await t.pumpWidget(
        app(visible: visible, above: const SizedBox(height: 5000)));
    await t.pump();
    expect(find.byType(MealsByDaySection), findsNothing);
    visible.value = false;
    await t.pump();
    await t.pump();
    expect(container.read(mealsViewDayProvider), isNull);
  });

  testWidgets('a day that cannot be read offers a retry; today is untouched',
      (t) async {
    broken = true;
    await t.pumpWidget(app());
    expect(find.text('TODAY CARD'), findsOneWidget);
    await back(t);
    expect(find.text('Failed to load this day'), findsOneWidget);
    expect(find.text('BACK TO TODAY'), findsOneWidget);
    broken = false;
    await t.tap(find.text('RETRY'));
    await t.pumpAndSettle();
    expect(find.text('LUNCH'), findsOneWidget);
  });

  testWidgets('320 dp with large text: nothing overflows and nothing is cut',
      (t) async {
    t.view.physicalSize = const Size(320, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(textScale: 1.3));
    await back(t);
    await back(t);
    await t.tap(find.text('LUNCH'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    void whole(Finder f) {
      final p = t.renderObject<RenderParagraph>(
          find.descendant(of: f, matching: find.byType(RichText)).first);
      expect(p.didExceedMaxLines, isFalse);
      final box = MatrixUtils.transformRect(
          p.getTransformTo(null), Offset.zero & p.size);
      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.right, lessThanOrEqualTo(320));
      // Word by word: the space a line ends with hangs over the edge.
      final words = RegExp(r'\S+').allMatches(p.text.toPlainText());
      expect(words, isNotEmpty);
      for (final w in words) {
        for (final b in p.getBoxesForSelection(
            TextSelection(baseOffset: w.start, extentOffset: w.end))) {
          expect(b.right, lessThanOrEqualTo(p.size.width + 1.5),
              reason: w[0]); // letter spacing, rounded
        }
      }
    }

    final title = find.text('MEALS · TUE 22 DEC');
    whole(title);
    expect(
        t.getRect(title).right,
        lessThanOrEqualTo(t.getRect(tip('Day before')).left + 0.5),
        reason: 'the date does not run under the arrows');
    whole(find.ancestor(
        of: find.textContaining('1,715 of 2,000 kcal', findRichText: true),
        matching: find.byWidgetPredicate((w) => w is Text)));
    whole(find.text(_longName));
    expect(_longAmount, hasLength(40));
    whole(find.text(_longAmount));

    await t.tap(tip('Pick a day'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    whole(find.text('December 2026'));
    whole(find.text('Meals logged'));
    for (final b in ['Day before', 'Pick a day', 'Day after']) {
      expect(t.getSize(tip(b)).shortestSide, greaterThanOrEqualTo(44));
    }
  });

  test('a past day is never judged by a colour', () {
    for (final f in [
      'meals_by_day_section.dart',
      'past_meal_card.dart',
      'meal_day_picker_sheet.dart',
    ]) {
      final src = File('lib/features/nutrition/widgets/$f').readAsStringSync();
      expect(RegExp(r'AppColors\.(bad|warn|ok)\b|statusColor').hasMatch(src),
          isFalse,
          reason: f);
    }
  });
}
