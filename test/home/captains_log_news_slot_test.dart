// AS2c, T3 to T5: Home's "new in your Captain's Log" notice. The slot is drawn
// alone (no test mounts all of Home); a source pin holds its one line there.
// Plan docs/plans/athlete-state-as2c-home-news.md, D3.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/captains_log_news_slot.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_news_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_announced.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';

import '../helpers/captains_log_fixture.dart';
import '../helpers/hive_test_setup.dart';

class _News extends CaptainsLogNewsNotifier {
  _News(this.kinds, {this.intro = false});
  final List<CaptainsLogKind> kinds;
  final bool intro;
  int checks = 0, reads = 0;
  final opens = <Set<CaptainsLogKind>>[];
  bool accepts = true;

  @override
  CaptainsLogNews build() => (kinds: kinds, intro: intro);
  @override
  void check() => checks++;
  @override
  bool opened(Set<CaptainsLogKind> known) {
    opens.add(known);
    return accepts;
  }
  @override
  void markRead() {
    reads++;
    state = (kinds: const [], intro: false);
  }
}

const _card = ValueKey('captains-log-news');
const _open = ValueKey('captains-log-news-open');
const _dismiss = ValueKey('captains-log-news-dismiss');

/// Every entry failed, but [also], and the protein one in the state given.
CaptainsLog _log(CaptainsLogState protein, {CaptainsLogKind? also}) =>
    CaptainsLog([
      for (final k in CaptainsLogKind.values)
        CaptainsLogEntry(
            kind: k,
            state: k == CaptainsLogKind.proteinMeal
                ? protein
                : k == also
                    ? CaptainsLogState.known
                    : CaptainsLogState.failed,
            reading: const ProteinMealReading(sentence: null)),
    ]);
final _oneKnown = _log(CaptainsLogState.known);

void main() {
  Future<_News> pump(WidgetTester tester, List<CaptainsLogKind> kinds,
      {double scale = 1, bool intro = false}) async {
    final news = _News(kinds, intro: intro);
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
              body: ListView(children: const [CaptainsLogNewsSlot()]))),
      GoRoute(
          path: '/profile/captains-log', builder: (_, _) => const Text('LOG')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [captainsLogNewsProvider.overrideWith(() => news)],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
      ),
    ));
    await tester.pump();
    return news;
  }

  // First on purpose: it draws every font of this file before the Hive helper
  // mocks path_provider, after which a font that is not there throws.
  testWidgets('the fonts of the log and the notice', (tester) async {
    // Tall: the whole log is drawn, down to TRY AGAIN.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        captainsLogProvider.overrideWith((ref) => _oneKnown),
        captainsLogNewsProvider
            .overrideWith(() => _News(const [CaptainsLogKind.proteinMeal])),
      ],
      child: const MaterialApp(
          home: Column(children: [
        Material(child: CaptainsLogNewsSlot()),
        Expanded(child: CaptainsLogScreen()),
      ])),
    ));
    await tester.pump();
    expect(find.byKey(_card), findsOneWidget);
  });

  testWidgets('no news: nothing is drawn', (tester) async {
    await pump(tester, const []);
    expect(find.byKey(_card), findsNothing);
  });

  testWidgets('it looks at its first frame, on resume and on the restore tick',
      (tester) async {
    final news = await pump(tester, const []);
    expect(news.checks, 1);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(news.checks, 2);
    SyncService.instance.bumpRestoreCompleted();
    // The tick reaches its listeners on a timer of no length: let time pass.
    await tester.pump(const Duration(milliseconds: 20));
    expect(news.checks, 3);
  });

  testWidgets('a tap marks and opens the log; the X only marks',
      (tester) async {
    final a = await pump(tester, const [CaptainsLogKind.weightDirection]);
    expect(find.text("NEW IN YOUR CAPTAIN'S LOG"), findsOneWidget);
    expect(find.text('Your logs now show: weight direction.'), findsOneWidget);
    await tester.tap(find.byKey(_dismiss));
    await tester.pumpAndSettle();
    expect(a.reads, 1);
    expect(find.byKey(_card), findsNothing);
    expect(find.text('LOG'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    final b = await pump(tester, const [CaptainsLogKind.weightDirection]);
    await tester.tap(find.byKey(_open));
    await tester.pumpAndSettle();
    expect(b.reads, 1);
    expect(find.text('LOG'), findsOneWidget);
  });

  testWidgets('an empty log is introduced on the same card, once',
      (tester) async {
    const line = 'It learns from what you log. Open it to see what is coming '
        'and how far it is.';
    final a = await pump(tester, const [], intro: true);
    expect(find.text("YOUR CAPTAIN'S LOG"), findsOneWidget);
    expect(find.text(line), findsOneWidget);
    expect(find.textContaining('NEW IN'), findsNothing);
    await tester.tap(find.byKey(_dismiss));
    await tester.pump();
    expect(a.reads, 1);
    expect(find.byKey(_card), findsNothing);

    await tester.pumpWidget(const SizedBox());
    final b = await pump(tester, const [], intro: true);
    await tester.tap(find.byKey(_open));
    await tester.pumpAndSettle();
    expect(b.reads, 1);
    expect(find.text('LOG'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await pump(tester, const [], intro: true, scale: 2);
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel("YOUR CAPTAIN'S LOG. $line"), findsOneWidget);
    handle.dispose();
  });

  testWidgets('it looks at its first frame, and again when a restore ended, '
      'at its end or short of it (OI-744)', (tester) async {
    final news = await pump(tester, const []);
    expect(news.checks, 1);
    SyncService.instance.restoreCompletedTick.value++;
    await tester.pump(const Duration(milliseconds: 1)); // riverpod's zero timer
    expect(news.checks, 2);
    SyncService.instance.restoreGaveUpTick.value++;
    await tester.pump(const Duration(milliseconds: 1)); // riverpod's zero timer
    expect(news.checks, 3);
  });

  testWidgets('two buttons for a screen reader, the X 44 dp, and no overflow '
      'at text scale 2.0 on a 320 px phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await pump(tester, CaptainsLogKind.values, scale: 2);
    expect(tester.takeException(), isNull);
    expect(
        find.bySemanticsLabel("NEW IN YOUR CAPTAIN'S LOG. Your logs now show: "
            'training days, lift progress, weight direction, daily burn, '
            'food logging, protein by meal, usual foods, usual sleep and usual steps.'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Dismiss'), findsOneWidget);
    expect(tester.getSize(find.byKey(_dismiss)), const Size(44, 44));
    handle.dispose();
  });

  group('with the real providers', () {
    late Directory tmp;
    setUp(() async {
      tmp = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      await CaptainsLogFlag.debugSet(true);
      await HiveService.instance.userBox
          .put(CaptainsLogAnnounced.key, <String, String>{});
    });
    tearDown(() async {
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(tmp);
    });

    test('rows that arrive with a restore are news once its tick moves', () async {
      // The slot's own listener, without a frame.
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(c.dispose);
      final news = c.read(captainsLogNewsProvider.notifier);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      final tick = c.listen(
          restoreCompletedTickProvider, (_, _) => news.check());
      addTearDown(tick.close);
      news.check();
      expect(c.read(captainsLogNewsProvider).kinds, isEmpty);
      final rows = eightWeeks();
      await HiveService.instance.nutritionBox.putAll(rows.food);
      await HiveService.instance.workoutBox.putAll(rows.workouts);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      SyncService.instance.bumpRestoreCompleted();
      await c.pump();
      expect(c.read(captainsLogNewsProvider).kinds, [
        CaptainsLogKind.trainingDays,
        CaptainsLogKind.loggingDays,
        CaptainsLogKind.favouriteFoods,
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });

    // The stand-in, not the real notifier: a Hive write begun inside a widget
    // test never ends, and the box then cannot close. What `opened` stores is
    // in captains_log_announced_behavioral_test.dart.
    testWidgets('the log tells Home what is on it, once an opening, and not '
        'with the switch off', (tester) async {
      final news = _News(const []);
      CaptainsLog? log;
      final c = ProviderContainer(overrides: [
        captainsLogNewsProvider.overrideWith(() => news),
        captainsLogProvider.overrideWith((ref) => log),
      ]);
      addTearDown(c.dispose);
      // One scope for the whole test, as in the app; only the screen goes.
      Future<void> show(Widget screen) async {
        await tester.pumpWidget(UncontrolledProviderScope(
            container: c, child: MaterialApp(home: screen)));
        await tester.pump(const Duration(milliseconds: 20));
      }

      Future<void> open() => show(const CaptainsLogScreen(key: ValueKey('log')));
      Future<void> close() => show(const SizedBox());

      Future<void> again() async {
        c.invalidate(captainsLogProvider);
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      await open();
      expect(news.opens, isEmpty, reason: 'no log yet');
      log = _oneKnown;
      await again();
      expect(news.opens, [
        {CaptainsLogKind.proteinMeal}
      ]);
      log = _log(CaptainsLogState.failed);
      await again();
      log = _log(CaptainsLogState.known);
      await again();
      expect(news.opens, hasLength(1), reason: 'the same opening');
      await close();
      // An entry that becomes known while the log is open, on a call Home
      // could not take yet: said again with the next change.
      news.accepts = false;
      log = _log(CaptainsLogState.failed);
      c.invalidate(captainsLogProvider);
      await open();
      expect(news.opens, hasLength(2), reason: 'a new opening');
      expect(news.opens.last, isEmpty, reason: 'nothing known: said all the same');
      log = _log(CaptainsLogState.failed);
      await again();
      expect(news.opens, hasLength(3), reason: 'it was not taken');
      log = _oneKnown;
      await again();
      expect(news.opens, hasLength(4));
      news.accepts = true;
      log = _log(CaptainsLogState.known);
      await again();
      expect(news.opens, hasLength(5), reason: 'it was not taken');
      log = _log(CaptainsLogState.known);
      await again();
      expect(news.opens, hasLength(5), reason: 'it was taken');
      // A retry brings a second entry back while the log is open.
      log = _log(CaptainsLogState.known, also: CaptainsLogKind.loggingDays);
      await again();
      expect(news.opens.last,
          {CaptainsLogKind.proteinMeal, CaptainsLogKind.loggingDays});

      await close();
      await tester.runAsync(() => CaptainsLogFlag.debugSet(false));
      await open();
      expect(news.opens, hasLength(6), reason: 'switched off');
      await close();
      await tester.pump(const Duration(milliseconds: 20));
    });
  });

  test('Home mounts it behind the switch, last of the notices about the user, '
      'and nothing else does', () {
    final home =
        File('lib/features/home/screens/home_screen.dart').readAsStringSync();
    expect(
        RegExp(r'const GoalReachedSlot\(\),\s*(?://[^\n]*\n\s*)*'
                r'if \(ProgressReviewFlag\.enabled\) const ProgressReviewNewsSlot\(\),'
                r'\s*(?://[^\n]*\n\s*)*'
                r'if \(CaptainsLogFlag\.enabled\) const CaptainsLogNewsSlot\(\),'
                r'\s*(?://[^\n]*\n\s*)*const PwaInstallBanner\(\),')
            .allMatches(home)
            .length,
        1);
    final mounts = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('CaptainsLogNewsSlot()'))
          f.path,
    ];
    expect(mounts, ['lib/features/home/screens/home_screen.dart']);
  });
}
