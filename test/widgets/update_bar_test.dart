// The update bar above the bottom tabs (docs/plans/web-update-bar.md, for
// Android docs/plans/play-update-prompt.md): when it stands there, when it stands
// back, and what a tap on it does.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/play_update_copy.dart';
import 'package:icanbefitter/core/copy/update_bar_copy.dart';
import 'package:icanbefitter/core/copy/web_update_copy.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/router/open_on_tabs.dart';
import 'package:icanbefitter/core/router/tab_navigator_keys.dart';
import 'package:icanbefitter/core/router/unsaved_work.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/update_source.dart';
import 'package:icanbefitter/core/services/web_update.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/shared/widgets/update_bar.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';
import '../helpers/play_answer.dart';

const _mine = '0123456789abcdef';
const _newer = 'fedcba9876543210';

class _Scan extends ScanMealNotifier {
  void put(ScanMealState s) => state = s;
}

class _Cart extends CartAuditorNotifier {
  void put(CartAuditorState s) => state = s;
}

class _Meal extends AiBreakdownNotifier {
  void put(AiBreakdownData? s) => state = s;
}

class _Sending extends SendMessageNotifier {
  void put(bool s) => state = s;
}

class _Draft extends WorkoutDraftNotifier {
  void put(WorkoutDraft? s) => state = s;
}

/// Google Play's news, as the bar sees it.
class _Play extends UpdateSource {
  _Play(this.words);
  @override
  UpdateWords words;
  @override
  bool get restarts => words == PlayUpdateCopy.downloaded;
  @override
  bool showable = true;
  @override
  bool busy = false;
  String? line;
  int acts = 0;
  @override
  Future<void> check() async {}
  @override
  Future<String?> act() async {
    acts++;
    return line;
  }

  @override
  void dismiss() {}
  void tell() => notifyListeners();
}

void main() {
  late Directory dir;
  late GoRouter router;
  late ProviderContainer box;
  // Null: the app's own.
  late UpdateSource? update;
  late String live;
  late int reloads, asked;
  late DateTime now;
  late TextEditingController homeText, coachText;
  var unsaved = false, readOnly = false;

  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() => tearDownHiveForTests(dir));
  setUp(() {
    live = _newer;
    reloads = asked = 0;
    now = DateTime.utc(2031, 3, 4, 6);
    unsaved = readOnly = false;
    homeText = TextEditingController();
    coachText = TextEditingController();
    update = WebUpdate(
      ownId: _mine,
      clock: () => now,
      reload: () => reloads++,
      fetch: () async {
        asked++;
        return '{"id":"$live"}';
      },
    );
  });

  final bar = find.text(WebUpdateCopy.words.ready);
  final refresh = find.descendant(
      of: find.byType(UpdateBar), matching: find.text(WebUpdateCopy.words.action));
  final question = find.text(WebUpdateCopy.words.askTitle);

  GoRouter makeRouter() {
    var i = 0;
    StatefulShellBranch tab(String path, Widget body) => StatefulShellBranch(
          navigatorKey: appTabNavigatorKeys[i++],
          observers: [TabActivityObserver()],
          routes: [
            GoRoute(
              path: path,
              builder: (_, _) => Scaffold(body: body),
              routes: [
                GoRoute(
                    path: 'page',
                    builder: (_, _) => const Scaffold(body: Text('A PAGE'))),
              ],
            ),
          ],
        );
    return GoRouter(initialLocation: '/home', routes: [
      GoRoute(path: '/out', builder: (_, _) => const Scaffold()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => MainShell(
          navigationShell: shell,
          updateBar: UpdateBar(update: update),
        ),
        branches: [
          tab('/home', TextField(controller: homeText)),
          tab('/train', const Text('TRAIN')),
          tab('/nutrition', const Text('FOOD')),
          tab(
            '/ai-coach',
            UnsavedWork(
              isUnsaved: () => unsaved,
              child: StatefulBuilder(
                  builder: (_, _) =>
                      TextField(controller: coachText, readOnly: readOnly)),
            ),
          ),
          tab('/profile', const Text('ME')),
        ],
      ),
    ]);
  }

  Future<void> open(WidgetTester tester) async {
    await tester.runAsync(() async {
      await HiveService.instance.configBox.delete(WebUpdate.dismissedOnKey);
      await HiveService.instance.configBox.delete('paymentInFlightOrder');
    });
    router = makeRouter();
    box = ProviderContainer(overrides: [
      scanMealProvider.overrideWith(_Scan.new),
      cartAuditorProvider.overrideWith(_Cart.new),
      aiBreakdownProvider.overrideWith(_Meal.new),
      sendMessageProvider.overrideWith(_Sending.new),
      workoutDraftProvider.overrideWith(_Draft.new),
    ]);
    addTearDown(box.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: box, child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
  }

  void sheetOn(int tab) => showModalBottomSheet<void>(
      context: appTabNavigatorKeys[tab].currentContext!,
      builder: (_) => const SizedBox(height: 100, child: Text('A SHEET')));

  testWidgets('stands above the tabs, and a tap reloads at once',
      (tester) async {
    await open(tester);
    expect(bar, findsOneWidget);
    expect(tester.getBottomLeft(find.byType(UpdateBar)).dy,
        tester.getTopLeft(find.byType(NavigationBar)).dy);
    expect(tester.getSize(find.byType(IconButton)).height,
        greaterThanOrEqualTo(44));
    await tester.tap(refresh);
    await tester.pump();
    expect(reloads, 1);
    expect(question, findsNothing);
  });

  testWidgets('nothing to say: no height at all', (tester) async {
    live = _mine;
    await open(tester);
    expect(bar, findsNothing);
    expect(tester.getSize(find.byType(UpdateBar)).height, 0);
    // The shell is as it was without the bar.
    final tabs = tester.getRect(find.byType(NavigationBar));
    expect((tabs.left, tabs.right, tabs.bottom), (0, 800, 600));
    expect(tester.getRect(find.byType(StatefulNavigationShell)),
        Rect.fromLTRB(0, 0, 800, tabs.top));
  });

  testWidgets('away while a sheet is open on the tab, back when it closes',
      (tester) async {
    await open(tester);
    sheetOn(0);
    await tester.pumpAndSettle();
    expect(find.text('A SHEET'), findsOneWidget);
    expect(bar, findsNothing);
    appTabNavigatorKeys[0].currentState!.pop();
    await tester.pumpAndSettle();
    expect(bar, findsOneWidget);
  });

  testWidgets('away while a page is open on ANOTHER tab', (tester) async {
    await open(tester);
    router.go('/train/page');
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    await tester.tap(find.text('Daily'));
    await tester.pumpAndSettle();
    expect(find.text('A PAGE'), findsNothing);
    expect(bar, findsNothing);
  });

  testWidgets('tabs taken down with a sheet open do not keep it away',
      (tester) async {
    await open(tester);
    sheetOn(0);
    await tester.pumpAndSettle();
    router.go('/out');
    await tester.pumpAndSettle();
    router.go('/home');
    await tester.pumpAndSettle();
    expect(bar, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('away with the keyboard up', (tester) async {
    await open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    expect(bar, findsNothing);
  });

  testWidgets('away while something is under way, back after it',
      (tester) async {
    await open(tester);
    final scan = box.read(scanMealProvider.notifier) as _Scan;
    final cart = box.read(cartAuditorProvider.notifier) as _Cart;
    final send = box.read(sendMessageProvider.notifier) as _Sending;
    final analyse = box.read(aiAnalysingProvider.notifier);
    for (final (name, start, stop) in <(String, VoidCallback, VoidCallback)>[
      ('coach', () => send.put(true), () => send.put(false)),
      ('food text', () => analyse.set(true), () => analyse.set(false)),
      (
        'scan',
        () => scan.put(const ScanMealState(isScanning: true)),
        () => scan.put(const ScanMealState())
      ),
      (
        'cart',
        () => cart.put(const CartAuditorState(isAnalysing: true)),
        () => cart.put(const CartAuditorState())
      ),
    ]) {
      start();
      await tester.pump();
      expect(bar, findsNothing, reason: name);
      stop();
      await tester.pump();
      expect(bar, findsOneWidget, reason: name);
    }
  });

  testWidgets('a payment being confirmed: gone when the app hears of it, and a '
      'tap before that does not reload', (tester) async {
    await open(tester);
    await tester.runAsync(() => HiveService.instance.configBox.put(
        'paymentInFlightOrder', {
      'order_id': 'o1',
      'started_at': DateTime.now().toIso8601String(),
    }));
    await tester.pump();
    expect(bar, findsOneWidget, reason: 'the record itself tells nobody');
    await tester.tap(refresh);
    await tester.pump();
    expect((reloads, bar.evaluate().length), (0, 0));

    await tester.runAsync(() =>
        HiveService.instance.configBox.delete('paymentInFlightOrder'));
    box.invalidate(subscriptionInfoProvider);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(bar, findsOneWidget);
  });

  testWidgets('asks first when something would be lost', (tester) async {
    await open(tester);
    await tester.tap(find.text('Coach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Daily'));
    await tester.pumpAndSettle();
    final scan = box.read(scanMealProvider.notifier) as _Scan;
    final cart = box.read(cartAuditorProvider.notifier) as _Cart;
    final meal = box.read(aiBreakdownProvider.notifier) as _Meal;
    final draft = box.read(workoutDraftProvider.notifier) as _Draft;
    final cases = <(String, VoidCallback, VoidCallback)>[
      ('typed here', () => homeText.text = 'dal', homeText.clear),
      ('typed on a hidden tab', () => coachText.text = 'hi', coachText.clear),
      ('marked', () => unsaved = true, () => unsaved = false),
      (
        'scan result',
        () => scan.put(const ScanMealState(result: {'a': 1})),
        () => scan.put(const ScanMealState())
      ),
      (
        'cart result',
        () => cart.put(const CartAuditorState(result: {'a': 1})),
        () => cart.put(const CartAuditorState())
      ),
      (
        'meal',
        () => meal.put(const AiBreakdownData(
            mealName: 'm', totalKcal: 1, items: [])),
        () => meal.put(null)
      ),
      (
        'workout card',
        () => draft.put(WorkoutDraft(
            id: 'd', exercises: const [], date: DateTime.utc(2031))),
        () => draft.put(null)
      ),
    ];
    for (final (name, start, stop) in cases) {
      start();
      await tester.pump();
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget, reason: name);
      await tester.tap(find.text(UpdateBarCopy.notNow));
      await tester.pumpAndSettle();
      expect(reloads, 0, reason: name);
      stop();
      await tester.pump();
    }
    homeText.text = 'dal';
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('REFRESH')));
    await tester.pumpAndSettle();
    expect(reloads, 1);
  });

  testWidgets('blanks in a field, or a mark that is gone, are nothing to lose',
      (tester) async {
    unsaved = true;
    await open(tester);
    await tester.tap(find.text('Coach'));
    await tester.pumpAndSettle();
    router.go('/out');
    await tester.pumpAndSettle();
    homeText.text = '  ';
    router.go('/home');
    await tester.pumpAndSettle();
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect((reloads, question.evaluate().length), (1, 0));
  });

  testWidgets('dictated words in a read-only field count', (tester) async {
    readOnly = true;
    coachText.text = 'spoken';
    await open(tester);
    await tester.tap(find.text('Coach'));
    await tester.pumpAndSettle();
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(question, findsOneWidget);
  });

  testWidgets('something that starts during the question stops the reload',
      (tester) async {
    await open(tester);
    homeText.text = 'dal';
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    sheetOn(0);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('REFRESH')));
    await tester.pumpAndSettle();
    expect(reloads, 0);
  });

  testWidgets('the x hides it for today', (tester) async {
    await open(tester);
    // It writes to the box: in real time, or the next write hangs.
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip(UpdateBarCopy.close));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(bar, findsNothing);
    expect(HiveService.instance.configBox.get(WebUpdate.dismissedOnKey),
        isNotNull);
    expect(reloads, 0);
  });

  testWidgets('asks at the start, on return and when something opens or closes; '
      'never after it is gone', (tester) async {
    live = _mine;
    await open(tester);
    expect(asked, 1);
    void later() => now = now.add(const Duration(minutes: 6));

    later();
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(asked, 2);

    later();
    sheetOn(0);
    await tester.pumpAndSettle();
    expect(asked, 3);
    later();
    live = _newer;
    appTabNavigatorKeys[0].currentState!.pop();
    await tester.pumpAndSettle();
    expect((asked, bar.evaluate().length), (4, 1));

    router.go('/out');
    await tester.pumpAndSettle();
    final before = asked;
    later();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(asked, before);
  });

  group('Android', () {
    Finder button(String text) =>
        find.descendant(of: find.byType(UpdateBar), matching: find.text(text));

    testWidgets('Update asks nothing though words are typed', (tester) async {
      final play = _Play(PlayUpdateCopy.available);
      update = play;
      await open(tester);
      homeText.text = 'dal';
      await tester.pump();
      expect(find.text('An update is ready.'), findsOneWidget);
      await tester.tap(button('Update'));
      await tester.pumpAndSettle();
      expect(play.acts, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Restart asks when words are typed', (tester) async {
      final play = _Play(PlayUpdateCopy.downloaded);
      update = play;
      await open(tester);
      homeText.text = 'dal';
      await tester.pump();
      expect(find.text('Update downloaded.'), findsOneWidget);
      await tester.tap(button('Restart'));
      await tester.pumpAndSettle();
      expect(find.text('Restart now?'), findsOneWidget);
      expect(play.acts, 0);
      await tester.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('RESTART')));
      await tester.pumpAndSettle();
      expect(play.acts, 1);
    });

    testWidgets('a tap that could do nothing says so', (tester) async {
      update = _Play(PlayUpdateCopy.available)..line = PlayUpdateCopy.noAnswer;
      await open(tester);
      await tester.tap(button('Update'));
      await tester.pumpAndSettle();
      expect(find.text(PlayUpdateCopy.noAnswer), findsOneWidget);
    });

    testWidgets('no second tap while one is worked on; away while downloading',
        (tester) async {
      final play = _Play(PlayUpdateCopy.available);
      update = play;
      await open(tester);
      play
        ..busy = true
        ..tell();
      await tester.pump();
      await tester.tap(button('Update'));
      await tester.pump();
      expect(play.acts, 0);
      play
        ..showable = false
        ..tell();
      await tester.pump();
      expect(tester.getSize(find.byType(UpdateBar)).height, 0);
    });

    testWidgets('the app\'s own bar hears of an update from the plugin, and a '
        'screen reader says it', (tester) async {
      const plugin = MethodChannel('de.ffuf.in_app_update/methods');
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(plugin, (_) async => playHasAnUpdate);
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(plugin, null));
      update = null;
      await open(tester);
      final line = find.text('An update is ready.');
      expect(line, findsOneWidget);
      expect(tester.getSemantics(line), isSemantics(isLiveRegion: true));
    });

    for (final words in [PlayUpdateCopy.available, PlayUpdateCopy.downloaded]) {
      testWidgets('whole with the largest text: ${words.action}',
          (tester) async {
        update = _Play(words);
        useLargeTextPhone(tester, textScale: 2.0, height: 800);
        final reports = await collectOverflows(() => open(tester));
        expect(reports, isEmpty, reason: reports.join('\n'));
        expect(textsPastTheEdge(tester), isEmpty);
        expect(tester.getSize(button(words.action)).height, lessThan(40));
      });
    }
  });

  testWidgets('whole on a narrow phone with the largest text', (tester) async {
    useLargeTextPhone(tester, textScale: 2.0, height: 800);
    final reports = await collectOverflows(() => open(tester));
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(textsPastTheEdge(tester), isEmpty);
    expect(tester.getSize(refresh).height, lessThan(40),
        reason: 'one line, not broken in the word');
  });
}
