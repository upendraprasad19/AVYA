// AS2b1 (OI-299), T4: the Captain's Log screen drawn from given logs.
// Plan docs/plans/athlete-state-as2b-captains-log-screen.md, D6.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart' show WeightMovement;
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_news_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/daily_burn_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/own_logs_back.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/widgets/captains_log/captains_log_entry_card.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

CaptainsLogEntry known(CaptainsLogKind kind, CaptainsLogReading reading,
        [FactConfidence c = FactConfidence.medium]) =>
    CaptainsLogEntry(
        kind: kind,
        state: CaptainsLogState.known,
        confidence: c,
        reading: reading);

WeightDirectionReading weight(WeightMovement m) => WeightDirectionReading(
    movement: m, perWeek: 0.9, metric: false, windowDays: 28);

DailyBurnReading burn(DailyBurnState s, {int? from, int? to, DailyBurnGap? missing}) =>
    DailyBurnReading(
      state: s,
      missing: missing,
      fromKcal: from,
      toKcal: to,
      foodDays: 41,
      weighInDays: 38,
      windowDays: 56,
      asOfKey: '2026-12-21',
      lowDaysWiden: true,
    );

CaptainsLogEntry more(CaptainsLogKind kind) => CaptainsLogEntry(
    kind: kind,
    state: CaptainsLogState.needsMore,
    progress: switch (kind) {
      CaptainsLogKind.trainingDays => (have: 4, need: 6, slot: null),
      CaptainsLogKind.proteinMeal => (have: 0, need: 3, slot: null),
      CaptainsLogKind.favouriteFoods => (have: 5, need: 7, slot: 'breakfast'),
      CaptainsLogKind.usualSleep => (have: 9, need: 14, slot: null),
      _ => null,
    },
    soFar: switch (kind) {
      CaptainsLogKind.dailyBurn =>
        const PlannedBurnReading(kcal: 2700, learned: false),
      CaptainsLogKind.usualSleep =>
        const UsualSleepReading(minutes: 410, nights: 9),
      CaptainsLogKind.usualSteps =>
        const UsualStepsReading(steps: 950, days: 3),
      _ => null,
    },
    reading: switch (kind) {
      CaptainsLogKind.weightDirection => weight(WeightMovement.unknown),
      CaptainsLogKind.dailyBurn =>
        burn(DailyBurnState.needsMore, missing: DailyBurnGap.foodDays),
      CaptainsLogKind.trainingDays =>
        TrainingSoFarReading(sessions: 4, spanDays: 16),
      _ => null,
    });

/// From 102.25 kg × 12 to 101.25 kg × 15, called [movement].
({String name, LiftProgress progress}) _lift(
        String name, LiftMovement movement) =>
    (
      name: name,
      progress: (
        confidence: FactConfidence.medium,
        early: _set(102.25, 12),
        late: _set(101.25, 15),
        movement: movement,
        change: 0,
        loggedDays: 4,
        lastDay: '2026-12-20',
      ),
    );
BestSet _set(double kg, int reps) =>
    (weight: kg, reps: reps, e1rm: kg, heaviest: kg, fromSets: true);

final full = CaptainsLog([
  known(
      CaptainsLogKind.trainingDays,
      const TrainingDaysReading(weekdays: [1, 2, 3, 4, 5, 6], hour: 19),
      FactConfidence.high),
  known(CaptainsLogKind.liftProgress, LiftProgressReading(lifts: [
    _lift('Dumbbell Over Bench Single Arm Neutral Wrist Curl', LiftMovement.up),
    _lift('Dumbbell Over Bench Single Arm Reverse Wrist Curl', LiftMovement.down),
    _lift('Kettlebell Bottoms Up Clean From the Hang Position', LiftMovement.steady),
  ])),
  known(CaptainsLogKind.weightDirection, weight(WeightMovement.down)),
  known(CaptainsLogKind.dailyBurn,
      burn(DailyBurnState.known, from: 2100, to: 2700)),
  known(CaptainsLogKind.loggingDays,
      const LoggingDaysReading(goodDays: 11, windowDays: 28)),
  known(
      CaptainsLogKind.proteinMeal,
      const ProteinMealReading(
          sentence: 'Breakfast is your lowest-protein meal. Adding 30 g there '
              'gets you to 90% of your current 120 g target.')),
  known(
      CaptainsLogKind.favouriteFoods,
      const FavouriteFoodsReading(windowDays: 28, meals: [
        (
          slot: 'breakfast',
          foods: [
            'Homemade multigrain vegetable uttapam with coconut chutney',
            'Unsweetened filter coffee with double-toned milk',
            'Boiled eggs',
          ]
        ),
      ])),
  known(CaptainsLogKind.usualSleep,
      const UsualSleepReading(minutes: 410, nights: 19)),
  known(CaptainsLogKind.usualSteps,
      const UsualStepsReading(steps: 7400, days: 12), FactConfidence.high),
]);

final empty = CaptainsLog([for (final k in CaptainsLogKind.values) more(k)]);

/// [full] with a weight that moved too fast to be a pace, or to read a burn.
final fast = CaptainsLog([
  for (final e in full.entries)
    e.kind == CaptainsLogKind.weightDirection
        ? CaptainsLogEntry(
            kind: e.kind,
            state: CaptainsLogState.noPattern,
            confidence: FactConfidence.high,
            reading: weight(WeightMovement.fastDown))
        : e.kind == CaptainsLogKind.dailyBurn
            ? CaptainsLogEntry(
                kind: e.kind,
                state: CaptainsLogState.noPattern,
                reading: burn(DailyBurnState.tooFast))
            : e,
]);

void main() {
  Future<void> pump(WidgetTester tester, CaptainsLog? Function() log,
      {double scale = 1, bool back = true}) async {
    final router = GoRouter(initialLocation: '/profile/captains-log', routes: [
      GoRoute(
          path: '/profile',
          builder: (_, _) => const Text('PROFILE'),
          routes: [
            GoRoute(
                path: 'captains-log',
                builder: (_, _) => const CaptainsLogScreen()),
          ]),
      GoRoute(path: '/other', builder: (_, _) => const Text('OTHER')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        captainsLogProvider.overrideWith((ref) => log()),
        ownLogsBackProvider.overrideWithValue(back),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    ));
    await tester.pump();
  }

  Finder card(CaptainsLogKind k) => find.byKey(ValueKey('captains_log_${k.name}'));

  /// Every text on [k]'s card, scrolled to first.
  Future<List<String>> textsOf(WidgetTester tester, CaptainsLogKind k) async {
    await tester.scrollUntilVisible(card(k), 200,
        scrollable: find.byType(Scrollable).first);
    return [
      for (final t in tester.widgetList<Text>(
          find.descendant(of: card(k), matching: find.byType(Text))))
        t.data!,
    ];
  }

  testWidgets('each reading is on the card with its own title',
      (tester) async {
    await pump(tester, () => full);
    expect(find.text('What your logs show so far. More logging means surer '
        'entries.'), findsOneWidget);
    expect(await textsOf(tester, CaptainsLogKind.trainingDays), [
      'TRAINING DAYS',
      'Mon, Tue, Wed, Thu, Fri and Sat',
      'You usually log the finish around 7 pm.',
      'STRONG READING',
    ]);
    expect(await textsOf(tester, CaptainsLogKind.liftProgress), [
      'LIFT PROGRESS',
      'Dumbbell Over Bench Single Arm Neutral Wrist Curl: up, from 102.25 kg × 12 to 101.25 kg × 15',
      'Dumbbell Over Bench Single Arm Reverse Wrist Curl: down, from 102.25 kg × 12 to 101.25 kg × 15',
      'Kettlebell Bottoms Up Clean From the Hang Position: steady, 102.25 kg × 12 then 101.25 kg × 15',
      'Up to three lifts. Your best set, weight and reps together, of the last '
          'four weeks beside the four weeks before. An easy week, a break or '
          'eating less can do this.',
      'GOOD READING',
    ]);
    expect(await textsOf(tester, CaptainsLogKind.weightDirection), [
      'WEIGHT DIRECTION',
      'Going down about 0.9 lbs a week',
      'The middle of your later weigh-ins against the middle of your earlier '
          'ones, over the last 28 days.',
      'GOOD READING',
    ]);
    expect(await textsOf(tester, CaptainsLogKind.dailyBurn), [
      'DAILY BURN',
      'By your logs, your weight holds at about 2,100 to 2,700 kcal a day',
      'Worked out from 41 good logging days and 38 weigh-in days in the 56 '
          'days up to 21 Dec. This is not your calorie target. Some of those '
          'days hold under half of your usual food. If food is missing there, '
          'logging it narrows this.',
      'ROUGH READING',
    ]);
    expect(await textsOf(tester, CaptainsLogKind.loggingDays), [
      'FOOD LOGGING',
      '11 good days out of 28',
      'A good day has food at two or more different meals. Counted up to '
          'yesterday.',
      'GOOD READING',
    ]);
    expect((await textsOf(tester, CaptainsLogKind.proteinMeal)).take(2), [
      'PROTEIN BY MEAL',
      'Breakfast is your lowest-protein meal. Adding 30 g there gets you to '
          '90% of your current 120 g target.',
    ]);
    expect((await textsOf(tester, CaptainsLogKind.favouriteFoods)).first,
        'USUAL FOODS');
    expect(find.byKey(const Key('captains_log_retry')), findsNothing);
  });

  testWidgets('while the logs may still be on their way, an empty page says so; '
      'one that knows something does not', (tester) async {
    const waiting = 'Each entry fills in as you log. If you logged on another '
        'phone, that may not be here yet.';
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, () => empty, back: false);
    expect(find.text(waiting), findsOneWidget);
    expect(find.textContaining('opens here'), findsNothing);
    // Nothing counted: only what it will tell. A count that is there stays.
    expect(await textsOf(tester, CaptainsLogKind.proteinMeal),
        ['PROTEIN BY MEAL', 'How your protein spreads over your meals.']);
    expect(await textsOf(tester, CaptainsLogKind.weightDirection),
        hasLength(2));
    // The profile may be the old phone's too: no number the app plans with, and
    // none of days that may not be all.
    expect(await textsOf(tester, CaptainsLogKind.dailyBurn), hasLength(2));
    expect(await textsOf(tester, CaptainsLogKind.usualSteps), hasLength(2));
    expect(await textsOf(tester, CaptainsLogKind.trainingDays), [
      'TRAINING DAYS',
      'Which days you usually train.',
      '4 of 6 training days, covering 16 of 21 days.',
    ]);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, () => full, back: false);
    expect(find.text(waiting), findsNothing);
    expect(find.textContaining('What your logs show so far'), findsOneWidget);
  });

  testWidgets('nothing known: the empty intro and what fills each entry',
      (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, () => empty);
    expect(find.text('Your log opens here. Each entry fills in as you log.'),
        findsOneWidget);
    final heading = find.byKey(const Key('captains_log_coming'));
    expect(find.descendant(of: heading, matching: find.text("WHAT'S COMING")),
        findsOneWidget);
    expect(await textsOf(tester, CaptainsLogKind.trainingDays), [
      'TRAINING DAYS',
      'Which days you usually train.',
      '4 of 6 training days, covering 16 of 21 days.',
    ]);
    WardBar? bar(CaptainsLogKind k) => tester
        .widgetList<WardBar>(
            find.descendant(of: card(k), matching: find.byType(WardBar)))
        .singleOrNull;
    expect(bar(CaptainsLogKind.trainingDays)!.pct, 4 / 6);
    // No count: what it needs, as before. A count of nothing: where it starts.
    expect((await textsOf(tester, CaptainsLogKind.weightDirection)).last,
        startsWith('Needs weigh-ins spread well'));
    expect(bar(CaptainsLogKind.weightDirection), isNull);
    expect(await textsOf(tester, CaptainsLogKind.proteinMeal), [
      'PROTEIN BY MEAL',
      'How your protein spreads over your meals.',
      'Starts with your next full day of food.',
    ]);
    expect(bar(CaptainsLogKind.proteinMeal), isNull);
    // What is known so far stands between what it will tell and the count.
    expect((await textsOf(tester, CaptainsLogKind.usualSleep)).take(4), [
      'USUAL SLEEP',
      'How long you usually sleep.',
      'So far about 6h 50m a night, from 9 nights.',
      '9 of 14 nights.',
    ]);
    final soFar = find.text('So far about 6h 50m a night, from 9 nights.');
    expect(
        tester.getTopLeft(soFar).dy,
        lessThan(tester
            .getTopLeft(find.descendant(
                of: card(CaptainsLogKind.usualSleep),
                matching: find.byType(WardBar)))
            .dy));
    final handle = tester.ensureSemantics();
    expect(tester.getSemantics(card(CaptainsLogKind.usualSleep)).label,
        contains('So far about 6h 50m a night, from 9 nights.'));
    handle.dispose();
    expect((await textsOf(tester, CaptainsLogKind.dailyBurn))[2],
        startsWith('For now the app plans with about 2,700 kcal a day'));
    for (final k in CaptainsLogKind.values) {
      expect(await textsOf(tester, k), hasLength(greaterThan(2)),
          reason: k.name);
      expect(find.descendant(of: card(k), matching: find.byType(WardChip)),
          findsNothing);
    }
  });

  testWidgets('what is coming stands under what is known, each in the order of '
      'the log; TRY AGAIN between them', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    final log = CaptainsLog([
      more(CaptainsLogKind.trainingDays),
      const CaptainsLogEntry.failed(CaptainsLogKind.weightDirection),
      known(CaptainsLogKind.loggingDays,
          const LoggingDaysReading(goodDays: 11, windowDays: 28)),
      more(CaptainsLogKind.proteinMeal),
      const CaptainsLogEntry(
          kind: CaptainsLogKind.favouriteFoods,
          state: CaptainsLogState.noPattern),
    ]);
    await pump(tester, () => log);
    final heading = find.byKey(const Key('captains_log_coming'));
    final order = [
      card(CaptainsLogKind.weightDirection),
      card(CaptainsLogKind.loggingDays),
      card(CaptainsLogKind.favouriteFoods),
      find.byKey(const Key('captains_log_retry')),
      heading,
      card(CaptainsLogKind.trainingDays),
      card(CaptainsLogKind.proteinMeal),
    ];
    final tops = [for (final f in order) tester.getTopLeft(f).dy];
    expect(tops, [...tops]..sort());
    expect(tester.getSemantics(heading),
        isSemantics(label: "WHAT'S COMING", isHeader: true));
    handle.dispose();
    await tester.pumpWidget(const SizedBox());
    await pump(tester, () => full);
    expect(heading, findsNothing);
  });

  testWidgets('a fast change: the line, its detail and no quality chip',
      (tester) async {
    await pump(tester, () => fast);
    expect(await textsOf(tester, CaptainsLogKind.weightDirection), [
      'WEIGHT DIRECTION',
      'Down more than 1.5% of your weight a week.',
      'If it goes on, check that you are eating enough.',
    ]);
    expect(await textsOf(tester, CaptainsLogKind.dailyBurn), [
      'DAILY BURN',
      'Your weight is moving too fast to read a number from your logs.',
      'It reads again when the weeks are steadier.',
    ]);
  });

  testWidgets('no log (the session is closing): the intro alone',
      (tester) async {
    await pump(tester, () => null);
    expect(tester.takeException(), isNull);
    expect(card(CaptainsLogKind.trainingDays), findsNothing);
  });

  testWidgets('a failed entry offers TRY AGAIN, 48 dp high, which reads again',
      (tester) async {
    var broken = true;
    await pump(
        tester,
        () => broken
            ? CaptainsLog([
                const CaptainsLogEntry.failed(CaptainsLogKind.trainingDays),
                for (final e in full.entries)
                  if (e.kind != CaptainsLogKind.trainingDays) e,
              ])
            : full);
    expect(await textsOf(tester, CaptainsLogKind.trainingDays),
        ['TRAINING DAYS', 'This entry could not be read.']);
    final retry = find.byKey(const Key('captains_log_retry'));
    await tester.scrollUntilVisible(retry, 200,
        scrollable: find.byType(Scrollable).first);
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
    broken = false;
    await tester.tap(retry);
    await tester.pump();
    await tester.pump();
    expect(retry, findsNothing);
  });

  // Each source on its own: its error is kept until it is told to go.
  for (final source in ['food history', 'forecast', 'weigh-ins', 'burn']) {
    testWidgets('TRY AGAIN also re-reads a source that threw: $source',
        (tester) async {
      var broken = true;
      T or<T>(String name, T value) =>
          broken && name == source ? throw StateError(name) : value;
      await tester.pumpWidget(ProviderScope(
        retry: (_, _) => null,
        overrides: [
          nutritionHistoryProvider.overrideWith((ref) => or(
              'food history',
              const NutritionHistoryData(
                  todayKey: '2026-12-20', fromDay: '2026-12-20'))),
          weightHistoryProvider.overrideWith(
              () => _Weights(() => or('weigh-ins', const <WeightEntryData>[]))),
          goalForecastProvider.overrideWith((ref) {
            ref.watch(weightHistoryProvider);
            return or('forecast', null);
          }),
          dailyBurnProvider.overrideWith((ref) => or('burn', null)),
          captainsLogProvider.overrideWith((ref) {
            try {
              ref.watch(nutritionHistoryProvider);
              ref.watch(goalForecastProvider);
              ref.watch(dailyBurnProvider);
              return full;
            } catch (_) {
              return CaptainsLog([
                for (final k in CaptainsLogKind.values)
                  CaptainsLogEntry.failed(k),
              ]);
            }
          }),
        ],
        child: const MaterialApp(home: CaptainsLogScreen()),
      ));
      await tester.pump();
      broken = false;
      final retry = find.byKey(const Key('captains_log_retry'));
      await tester.scrollUntilVisible(retry, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(retry); // built is not yet on screen
      await tester.pump();
      await tester.tap(retry);
      await tester.pump();
      await tester.pump();
      expect(retry, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('text scale 2.0 on a 320 px and a 430 px phone: nothing overflows',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (width, log) in [
      for (final w in [320.0, 430.0])
        for (final l in [full, fast, empty]) (w, l),
    ]) {
      tester.view.physicalSize = Size(width, 640);
      await pump(tester, () => log, scale: 2);
      for (final k in CaptainsLogKind.values) {
        await textsOf(tester, k);
        expect(tester.takeException(), isNull, reason: k.name);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a card is one semantics node outside a list too, the chip in '
      'words', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Column(children: [
      const Text('BEFORE'),
      CaptainsLogEntryCard(
          key: const ValueKey('captains_log_trainingDays'),
          entry: full.entries.first),
    ]))));
    final label =
        tester.getSemantics(card(CaptainsLogKind.trainingDays)).label;
    for (final part in ['TRAINING DAYS', 'Fri and Sat', '7 pm', 'STRONG READING']) {
      expect(label, contains(part));
    }
    expect(label, isNot(contains('BEFORE')));
    handle.dispose();
  });

  testWidgets('opened from another page, the back arrow goes back there',
      (tester) async {
    await pump(tester, () => full);
    final router =
        GoRouter.of(tester.element(find.byType(CaptainsLogScreen)));
    router.go('/profile');
    await tester.pumpAndSettle();
    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    unawaited(router.push('/profile/captains-log'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('captains_log_back')));
    await tester.pumpAndSettle();
    expect(find.text('OTHER'), findsOneWidget);
  });

  testWidgets('under a review opened from Home the log is not told as read; '
      'uncovered it is', (tester) async {
    final news = _News();
    final router = GoRouter(
        initialLocation: '/profile/captains-log/progress-review',
        routes: [
          GoRoute(
              path: '/profile',
              builder: (_, _) => const Text('PROFILE'),
              routes: [
                GoRoute(
                    path: 'captains-log',
                    builder: (_, _) => const CaptainsLogScreen(),
                    routes: [
                      GoRoute(
                          path: 'progress-review',
                          builder: (_, _) => const Scaffold(body: Text('REVIEW'))),
                    ]),
              ]),
        ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        captainsLogProvider.overrideWith((ref) => full),
        ownLogsBackProvider.overrideWithValue(true),
        captainsLogNewsProvider.overrideWith(() => news),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    expect(find.text('REVIEW'), findsOneWidget);
    expect(news.told, isEmpty);
    router.go('/profile/captains-log');
    await tester.pumpAndSettle();
    expect(news.told, [knownKindsOf(full)]);
  });

  testWidgets('the back arrow goes to Profile', (tester) async {
    await pump(tester, () => full);
    await tester.tap(find.byKey(const Key('captains_log_back')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('PROFILE'), findsOneWidget);
  });
}

class _News extends CaptainsLogNewsNotifier {
  final told = <Set<CaptainsLogKind>>[];
  @override
  bool opened(Set<CaptainsLogKind> known) {
    told.add(known);
    return true;
  }
}

class _Weights extends WeightHistoryNotifier {
  _Weights(this.read);
  final List<WeightEntryData> Function() read;
  @override
  List<WeightEntryData> build() => read();
}
