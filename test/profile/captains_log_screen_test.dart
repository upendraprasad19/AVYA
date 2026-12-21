// AS2b1 (OI-299), T4: the Captain's Log screen drawn from given logs.
// Plan docs/plans/athlete-state-as2b-captains-log-screen.md, D6.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/widgets/captains_log/captains_log_entry_card.dart';

CaptainsLogEntry known(CaptainsLogKind kind, CaptainsLogReading reading,
        [FactConfidence c = FactConfidence.medium]) =>
    CaptainsLogEntry(
        kind: kind,
        state: CaptainsLogState.known,
        confidence: c,
        reading: reading);

CaptainsLogEntry more(CaptainsLogKind kind) =>
    CaptainsLogEntry(kind: kind, state: CaptainsLogState.needsMore);

final full = CaptainsLog([
  known(
      CaptainsLogKind.trainingDays,
      const TrainingDaysReading(weekdays: [1, 2, 3, 4, 5, 6], hour: 19),
      FactConfidence.high),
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
]);

final empty = CaptainsLog([for (final k in CaptainsLogKind.values) more(k)]);

void main() {
  Future<void> pump(WidgetTester tester, CaptainsLog? Function() log,
      {double scale = 1}) async {
    final router = GoRouter(initialLocation: '/profile/captains-log', routes: [
      GoRoute(
          path: '/profile',
          builder: (_, _) => const Text('PROFILE'),
          routes: [
            GoRoute(
                path: 'captains-log',
                builder: (_, _) => const CaptainsLogScreen()),
          ]),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [captainsLogProvider.overrideWith((ref) => log())],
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

  testWidgets('nothing known: the empty intro and what fills each entry',
      (tester) async {
    await pump(tester, () => empty);
    expect(find.text('Your log opens here. Each entry fills in as you log.'),
        findsOneWidget);
    for (final k in CaptainsLogKind.values) {
      expect((await textsOf(tester, k)).last, 'NOT ENOUGH DATA YET');
    }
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
                ...full.entries.skip(1),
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

  testWidgets('TRY AGAIN also re-reads a food history that threw: its error is '
      'kept until it is told to go', (tester) async {
    var broken = true;
    await tester.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        nutritionHistoryProvider.overrideWith((ref) =>
            broken
                ? throw StateError('history')
                : const NutritionHistoryData(
                    todayKey: '2026-12-20', fromDay: '2026-12-20')),
        captainsLogProvider.overrideWith((ref) {
          try {
            ref.watch(nutritionHistoryProvider);
            return full;
          } catch (_) {
            return CaptainsLog([
              for (final k in CaptainsLogKind.values) CaptainsLogEntry.failed(k),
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
    await tester.tap(retry);
    await tester.pump();
    await tester.pump();
    expect(retry, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('text scale 2.0 on a 320 px phone: nothing overflows',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final log in [full, empty]) {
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

  testWidgets('the back arrow goes to Profile', (tester) async {
    await pump(tester, () => full);
    await tester.tap(find.byKey(const Key('captains_log_back')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('PROFILE'), findsOneWidget);
  });
}
