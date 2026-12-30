// O3 of the web check: a day logged very low counts in the burn only with the
// user's word for it. From meals written by the real writer, through the box
// and `dailyBurnProvider`, to the Captain's Log and its question. Expected
// values are written out. Plan docs/plans/web-check-coach-food-home.md, A.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/daily_burn_provider.dart';
import 'package:icanbefitter/features/profile/providers/low_food_days_provider.dart';
import 'package:icanbefitter/features/profile/services/burn_proposal.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/services/low_food_days.dart';
import 'package:icanbefitter/features/profile/widgets/captains_log/low_food_day_card.dart';

import '../helpers/captains_log_fixture.dart';
import '../helpers/hive_test_setup.dart';

const _asOf = '2026-12-21'; // a Monday
String _key(int ago) =>
    dayKeyOf(parseDayKey(_asOf)!.subtract(Duration(days: ago)));

NutritionDay _day(int ago, double kcal) => NutritionDay(
      date: _key(ago),
      logged: true,
      calories: kcal,
      mealSlots: const {'lunch', 'dinner'},
    );

/// 55 food days of 2,000 kcal but [low], which hold [lowKcal]; 80 kg every day.
DailyBurn _burn(
  Set<int> low, {
  double lowKcal = 340,
  Map<String, LowDayAnswer> answers = const {},
  double? resting = 1600,
  Iterable<int>? foodAgos,
  Iterable<int>? inAgos,
}) =>
    dailyBurnOf(
      [
        for (final a in foodAgos ?? [for (var i = 1; i <= 55; i++) i])
          _day(a, low.contains(a) ? lowKcal : 2000),
      ],
      [for (final a in inAgos ?? [for (var i = 0; i <= 55; i++) i]) (_key(a), 80.0)],
      asOfKey: _asOf,
      restingKcal: resting,
      answers: answers,
    );

Map<String, LowDayAnswer> _said(Iterable<int> agos,
        {required bool all, int kcal = 340}) =>
    {for (final a in agos) _key(a): (kcal: kcal, all: all)};

void main() {
  group('the rule', () {
    const three = {3, 17, 31};

    test('a low day waits; the rest of the days give the number', () {
      final r = _burn(three);
      expect((r.state, r.foodDays), (DailyBurnState.known, 52));
      expect(r.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    });

    test('without a resting burn every day counts, as before', () {
      final r = _burn(three, resting: null);
      expect(r.foodDays, 55);
      expect(r.kcalAsLogged, lessThan(1950));
    });

    test('"That was all" counts, and widens nothing', () {
      final r = _burn(three, answers: _said(three, all: true));
      expect(r.foodDays, 55);
      expect(r.kcal, lessThan(1950));
      expect(r.kcalAsLogged, r.kcal, reason: 'a known day is no doubt');
    });

    test('"I missed some" does not count', () {
      final r = _burn(three, answers: _said(three, all: false));
      expect(r.foodDays, 52);
      expect(r.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    });

    test('an answer holds only for the calories it was given for', () {
      final r = _burn(three, answers: _said(three, all: true, kcal: 300));
      expect(r.foodDays, 52);
    });

    test('exactly half of the resting burn is no low day', () {
      expect(_burn(three, lowKcal: 800).foodDays, 55);
      expect(_burn(three, lowKcal: 799).foodDays, 52);
    });

    test('a day between the two lines is not asked about and still widens', () {
      final r = _burn(three, lowKcal: 850);
      expect(r.foodDays, 55);
      expect(r.kcalAsLogged, lessThan(r.kcal!));
    });

    test('a fast every week without an answer: no number', () {
      final fasts = {for (var a = 3; a <= 55; a += 7) a}; // 8 of 55
      final open = _burn(fasts);
      expect((open.state, open.missing),
          (DailyBurnState.needsMore, DailyBurnGap.lowDays));
      expect(_burn(fasts, answers: _said(fasts, all: true)).state,
          DailyBurnState.known);
      expect(_burn(fasts, answers: _said(fasts, all: false)).state,
          DailyBurnState.known,
          reason: 'known to be unfinished, so they hide nothing');
    });

    test('one in ten is still allowed, one more is not', () {
      // Twenty days logged, all in the last four weeks.
      final agos = [for (var a = 1; a <= 27; a++) if (a % 4 != 0) a].take(20);
      DailyBurnGap? gap(Set<int> low) => dailyBurnOf(
            [for (final a in agos) _day(a, low.contains(a) ? 340 : 2000)],
            [for (var a = 0; a <= 27; a++) (_key(a), 80.0)],
            asOfKey: _asOf,
            windows: const [28],
            restingKcal: 1600,
          ).missing;
      expect(gap({3, 5}), isNot(DailyBurnGap.lowDays));
      expect(gap({3, 5, 6}), DailyBurnGap.lowDays);
    });

    test('short of food or of weigh-ins: that is said first', () {
      // 12 days logged, 3 of them low.
      expect(
          _burn({1, 2, 3}, foodAgos: [for (var a = 1; a <= 12; a++) a]).missing,
          DailyBurnGap.foodDays);
      // Enough days logged, and too few weigh-ins.
      expect(
          _burn({for (var a = 3; a <= 55; a += 7) a}, inAgos: [0, 1]).missing,
          DailyBurnGap.weighIns);
    });

    test('nobody is told to log more when only an answer lacks', () {
      final r = _burn({for (var a = 3; a <= 55; a += 7) a});
      expect(logAskDue(notMoving: true, reading: r, asAsked: false), isFalse);
    });

    test('the days asked about: from the window, before today, newest first',
        () {
      final days = [_day(60, 340), _day(30, 340), _day(2, 500.4), _day(0, 200)];
      List<LowFoodDay> ask(int from, [Map<String, LowDayAnswer> a = const {}]) =>
          lowDaysToAsk(days,
              fromKey: _key(from),
              todayKey: _asOf,
              restingKcal: 1600,
              answers: a);
      expect(ask(55), [
        (date: _key(2), kcal: 500),
        (date: _key(30), kcal: 340),
      ]);
      expect(ask(27), [(date: _key(2), kcal: 500)]);
      expect(ask(55, _said([2], all: true, kcal: 500)),
          [(date: _key(30), kcal: 340)]);
    });

    test('on every day of the week an answer about any day asked about is kept',
        () {
      final monday = parseDayKey(_asOf)!;
      for (var w = 0; w < 7; w++) {
        final today = dayKeyOf(monday.add(Duration(days: w)));
        final r = dailyBurnThisWeek(
          [for (var a = 1 - w; a <= 70; a++) _day(a, a == 55 ? 340 : 2000)],
          [for (var a = 0; a <= 70; a++) (_key(a), 80.0)],
          todayKey: today,
          restingKcal: 1600,
        );
        expect((r.state, r.asOfKey), (DailyBurnState.known, _asOf));
        final from = dayKeyOf(monday.subtract(Duration(days: r.windowDays - 1)));
        expect(from, _key(55));
        expect(
            lowDayAnswersWith(const {}, from, (kcal: 340, all: true),
                keepFromKey: oldestBurnDay(today)),
            hasLength(1),
            reason: today);
      }
    });

    test('a user who eats very little: a number there is gives no range', () {
      final burn = _burn(three, answers: _said(three, all: true));
      expect(burn.kcal, isNotNull);
      DailyBurnReading of({required bool tooLow}) =>
          dailyBurnEntry(burn, floorKcal: 1200, tooLow: tooLow)!.reading!
              as DailyBurnReading;
      expect(of(tooLow: false).toKcal, isNotNull);
      expect((of(tooLow: true).fromKcal, of(tooLow: true).toKcal), (null, null));
    });

    test('in the middle of a week the answers count too', () {
      DailyBurn read(Map<String, LowDayAnswer> answers) => dailyBurnThisWeek(
            [for (var a = 1; a <= 55; a++) _day(a, three.contains(a) ? 340 : 2000)],
            [for (var a = 0; a <= 55; a++) (_key(a), 80.0)],
            todayKey: _key(-2),
            restingKcal: 1600,
            answers: answers,
          );
      final open = read(const {}), said = read(_said(three, all: true));
      expect((open.asOfKey, said.asOfKey), (_asOf, _asOf));
      expect(said.foodDays, open.foodDays + 3);
    });

    test('stored answers: junk is left out and old days go', () {
      expect(
          lowDayAnswersOf({
            '2026-12-01': {'kcal': 340, 'all': true},
            '2026-12-02': {'kcal': '340', 'all': true},
            'x': {'kcal': 1, 'all': true},
            '2026-12-04': {'kcal': 340, 'all': 'yes'},
            '2026-12-03': 4,
          }),
          {'2026-12-01': (kcal: 340, all: true)});
      expect(lowDayAnswersOf('junk'), isEmpty);
      expect(
          lowDayAnswersWith({
            '2026-10-01': (kcal: 1, all: true),
            '2026-12-01': (kcal: 2, all: false),
          }, '2026-12-20', (kcal: 340, all: true), keepFromKey: '2026-10-25')
              .keys,
          ['2026-12-01', '2026-12-20']);
    });
  });

  group('from the meals to the log', () {
    late Directory tmp;
    HiveService hive() => HiveService.instance;
    setUp(() async {
      tmp = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
    });
    tearDown(() async {
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(tmp);
    });

    Future<void> eat(int daysAgo, double kcal) async {
      for (final meal in ['lunch', 'dinner']) {
        final r = await NutritionWriteService.instance.logMeal(
          date: DateTime.now().subtract(Duration(days: daysAgo)),
          mealType: meal,
          items: [
            FoodItem(
                name: 'Rice',
                quantityG: 100,
                calories: kcal / 2,
                protein: 20,
                carbs: 10,
                fat: 3,
                fiber: 2),
          ],
          source: NutritionWriteSource.aiText,
        );
        expect(r.success, isTrue, reason: r.errorMessage);
      }
    }

    Future<void> tenWeeks(double Function(int ago) kcal) async {
      for (var d = 70; d >= 1; d--) {
        await eat(d, kcal(d));
        final r = await HealthWriteService.instance.logWeight(
            date: DateTime.now().subtract(Duration(days: d)),
            weightKg: 80,
            source: WriteSource.manual);
        expect(r.success, isTrue);
      }
      await hive().userBox.put('profile', {
        'date_of_birth': '1996-05-01',
        'gender': 'male',
        'height_cm': 175.0,
        'current_weight_kg': 80.0,
        'target_weight_kg': 75.0,
        'primary_goal': 'lose_fat',
      });
    }

    ProviderContainer container() {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    CaptainsLogText burnText(ProviderContainer c) => captainsLogTextOf(c
        .read(captainsLogProvider)!
        .entries
        .singleWhere((e) => e.kind == CaptainsLogKind.dailyBurn));

    test('a fast every week: asked, answered, and then the number', () async {
      await tenWeeks((d) => d % 7 == 3 ? 340 : 2000);
      final c = container();
      c.listen(captainsLogProvider, (_, _) {});
      expect(burnText(c).lines,
          ['Answer for your low days to get your own number.']);
      expect(c.read(lowDaysToAskProvider).first,
          (date: daysAgo(3), kcal: 340));

      final notifier = c.read(lowFoodDaysProvider.notifier);
      while (c.read(lowDaysToAskProvider).isNotEmpty) {
        expect(
            await notifier.answer(c.read(lowDaysToAskProvider).first,
                all: true),
            isTrue);
        await c.pump();
      }
      expect(burnText(c).lines.single, startsWith('By your logs, your weight'));
      // Kept: another start of the app asks nothing again.
      expect(container().read(lowDaysToAskProvider), isEmpty);

      // More food on an answered day that is still low: asked again.
      await NutritionWriteService.instance.logMeal(
        date: DateTime.now().subtract(const Duration(days: 3)),
        mealType: 'breakfast',
        items: [
          FoodItem(
              name: 'Milk',
              quantityG: 100,
              calories: 60,
              protein: 3,
              carbs: 5,
              fat: 3,
              fiber: 0),
        ],
        source: NutritionWriteSource.aiText,
      );
      expect(container().read(lowDaysToAskProvider),
          [(date: daysAgo(3), kcal: 400)]);
    });

    test('a low day early in the window is asked about, and the last weeks '
        'leave one out as well', () async {
      await tenWeeks((d) => d == 45 || d == 10 ? 340 : 2000);
      final c = container();
      c.listen(captainsLogProvider, (_, _) {});
      expect([for (final d in c.read(lowDaysToAskProvider)) d.date],
          [daysAgo(10), daysAgo(45)]);
      final before = c.read(dailyBurnProvider)!.lastWeeks!.foodDays;
      await c.read(lowFoodDaysProvider.notifier).answer(
          c.read(lowDaysToAskProvider).first,
          all: true);
      await c.pump();
      expect(c.read(dailyBurnProvider)!.lastWeeks!.foodDays, before + 1);
    });

    test('somebody who eats very little is not asked, and sees no number',
        () async {
      await tenWeeks((_) => 600);
      final c = container();
      c.listen(captainsLogProvider, (_, _) {});
      final view = c.read(dailyBurnProvider)!;
      expect(view.tooLow, isTrue);
      expect(c.read(lowDaysToAskProvider), isEmpty);
      final t = burnText(c);
      expect(t.lines, ['Your logged days are too low to read a number from.']);
      expect((t.detail, t.chip, t.soFar), (null, null, null));
    });

    test('no answer is written for another account', () async {
      await tenWeeks((d) => d == 3 ? 340 : 2000);
      final c = container();
      c.listen(dailyBurnProvider, (_, _) {});
      final day = c.read(lowDaysToAskProvider).single;
      final notifier = c.read(lowFoodDaysProvider.notifier);
      await HiveUserSession.openForUser('7a1b2c3d-1111-2222-3333-444444444444');
      expect(await notifier.answer(day, all: true), isFalse);
      expect(hive().userBox.get(kLowFoodDayAnswersKey), isNull);
    });
  });

  group('the card', () {
    Future<List<(LowFoodDay, bool)>> pump(
        WidgetTester tester, List<LowFoodDay> ask,
        {bool keeps = true, double scale = 1}) async {
      final said = <(LowFoodDay, bool)>[];
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          lowDaysToAskProvider.overrideWithValue(ask),
          lowFoodDaysProvider
              .overrideWith(() => _Answers(said, keeps: keeps)),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const Scaffold(
                body: SingleChildScrollView(child: LowFoodDayCard())),
          ),
        ),
      ));
      return said;
    }

    const days = [
      (date: '2026-12-28', kcal: 1340),
      (date: '2026-12-20', kcal: 340),
      (date: '2026-12-13', kcal: 340),
    ];

    testWidgets('asks about the newest day, and both answers arrive',
        (tester) async {
      final said = await pump(tester, days);
      expect(
          find.text('Only 1,340 kcal logged on 28 Dec. Was that all you ate?'),
          findsOneWidget);
      expect(find.text('2 more low days wait for your answer.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('low_food_day_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('low_food_day_missed')));
      await tester.pumpAndSettle();
      expect(said, [(days.first, true), (days.first, false)]);
    });

    testWidgets('a double tap answers once', (tester) async {
      final said = await pump(tester, days);
      final all = find.byKey(const Key('low_food_day_all'));
      await tester.tap(all);
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(said, hasLength(1));
    });

    testWidgets('an answer that could not be kept is said', (tester) async {
      await pump(tester, [days.last], keeps: false);
      await tester.tap(find.byKey(const Key('low_food_day_all')));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      expect(find.text('Your answer could not be saved. Please try again.'),
          findsOneWidget);
    });

    testWidgets('large text on a small phone, and no day at all',
        (tester) async {
      await pump(tester, days, scale: 2);
      expect(tester.takeException(), isNull);
      for (final k in ['low_food_day_all', 'low_food_day_missed']) {
        expect(tester.getSize(find.byKey(Key(k))).height,
            greaterThanOrEqualTo(48));
      }
      await tester.pumpWidget(const SizedBox());
      await pump(tester, const []);
      expect(find.byKey(const Key('low_food_day_card')), findsNothing);
    });
  });
}

class _Answers extends LowFoodDaysNotifier {
  _Answers(this.said, {required this.keeps});
  final List<(LowFoodDay, bool)> said;
  final bool keeps;

  @override
  Map<String, LowDayAnswer> build() => const {};

  @override
  Future<bool> answer(LowFoodDay day, {required bool all}) async {
    said.add((day, all));
    // As a real save: the second tap comes while it runs.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return keeps;
  }
}
