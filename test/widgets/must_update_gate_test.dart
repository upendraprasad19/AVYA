// The screen of a version too old for our servers lies over everything
// (docs/plans/android-update-prompt.md).

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/must_update_copy.dart';
import 'package:icanbefitter/core/services/version_floor.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/widgets/must_update_gate.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';

final _day = WorkoutDayData(dayNumber: 1, name: 'A', exercises: const []);

class _Workout extends ActiveWorkoutNotifier {
  bool paused = false;
  @override
  ActiveWorkoutData build() => const ActiveWorkoutData();
  @override
  bool get isPaused => paused && state.hasInProgressSession;
  void put(ActiveWorkoutData s) => state = s;
}

void main() {
  late Directory dir;
  late DateTime now;
  late int floorOnServer;
  late VersionFloor floor;
  late GoRouter router;
  late ProviderContainer box;
  late List<String> system;
  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() => tearDownHiveForTests(dir));

  final title = find.text(MustUpdateCopy.title);

  Future<void> open(WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    now = DateTime.utc(2031);
    floorOnServer = 0;
    floor = VersionFloor(
        ownBuild: () => 54,
        clock: () => now,
        onScreen: () => true,
        read: () async => floorOnServer);
    system = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      system.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    router = GoRouter(initialLocation: '/', routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('FIRST')),
        routes: [
          GoRoute(
              path: 'page',
              builder: (_, _) =>
                  const Scaffold(body: Column(children: [Text('PAGE'), TextField()]))),
        ],
      ),
    ]);
    box = ProviderContainer(
        overrides: [activeWorkoutProvider.overrideWith(_Workout.new)]);
    addTearDown(box.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: box,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => MustUpdateGate(floor: floor, child: child!),
      ),
    ));
    await tester.pumpAndSettle();
    router.go('/page');
    await tester.pumpAndSettle();
  }

  Future<void> raise(WidgetTester tester, int to) async {
    floorOnServer = to;
    now = now.add(const Duration(minutes: 11));
    await floor.check();
    await tester.pumpAndSettle();
  }

  /// The hourly timer must be gone before the test ends.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  }

  Finder tappable(Finder f) => f.hitTestable();

  testWidgets('covers a page, a sheet and a dialog, and gives the page back as '
      'it was', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'typed');
    final page = tester.element(find.text('PAGE'));
    unawaited(showDialog<void>(
        context: page, builder: (_) => const AlertDialog(title: Text('DIALOG'))));
    unawaited(showModalBottomSheet<void>(
        context: page, builder: (_) => const SizedBox(child: Text('SHEET'))));
    await tester.pumpAndSettle();
    expect(tappable(find.text('SHEET')), findsOneWidget);

    await raise(tester, 55);
    expect(tappable(title), findsOneWidget);
    for (final below in ['PAGE', 'DIALOG', 'SHEET']) {
      expect(tappable(find.text(below)), findsNothing, reason: below);
    }
    // Not even where the screen itself takes no touch.
    expect(
        tester
            .widget<AbsorbPointer>(find
                .descendant(
                    of: find.byType(MustUpdateGate),
                    matching: find.byType(AbsorbPointer))
                .first)
            .absorbing,
        isTrue);
    expect(tester.getSize(find.byType(MustUpdateScreen)),
        tester.getSize(find.byType(MaterialApp)));

    await raise(tester, 54);
    expect(title, findsNothing);
    expect(tappable(find.text('SHEET')), findsOneWidget);
    expect(find.text('typed'), findsOneWidget);
    expect(tester.element(find.text('PAGE')), same(page));
    await close(tester);
  });

  testWidgets('Back leaves the app and turns no page; without the screen it '
      'turns the page', (tester) async {
    await open(tester);
    await raise(tester, 55);
    system.clear();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(system, contains('SystemNavigator.pop'));
    expect(find.text('PAGE'), findsOneWidget);

    await raise(tester, 0);
    system.clear();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(system, isNot(contains('SystemNavigator.pop')));
    expect((find.text('PAGE').evaluate().length, find.text('FIRST').evaluate().length),
        (0, 1));
    await close(tester);
  });

  testWidgets('the keyboard goes and nothing below is read out or focused',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.semantics.byLabel('PAGE'), findsOne);
    await raise(tester, 55);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.semantics.byLabel('PAGE'), findsNothing);
    expect(find.semantics.byLabel(MustUpdateCopy.title), findsOne);
    semantics.dispose();
    await close(tester);
  });

  testWidgets('a running workout is not cut off, a paused one does not wait',
      (tester) async {
    await open(tester);
    final workout = box.read(activeWorkoutProvider.notifier) as _Workout;
    final running = ActiveWorkoutData(
        workoutDay: _day);
    expect(running.hasInProgressSession, isTrue);
    workout.put(running);
    await raise(tester, 55);
    expect(title, findsNothing);
    workout.put(const ActiveWorkoutData());
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);

    workout.paused = true;
    workout.put(running);
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    await close(tester);
  });

  testWidgets('does not create the workout before somebody asks for it',
      (tester) async {
    await open(tester);
    await raise(tester, 55);
    expect(title, findsOneWidget);
    expect(box.exists(activeWorkoutProvider), isFalse);
    await close(tester);
  });

  testWidgets('asks when the app comes back', (tester) async {
    await open(tester);
    floorOnServer = 55;
    now = now.add(const Duration(minutes: 11));
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    await close(tester);
  });

  testWidgets('UPDATE: Play, else its page, else words; and again',
      (tester) async {
    final opened = <String>[];
    var works = <String>{'market'};
    await tester.pumpWidget(MaterialApp(home: MustUpdateScreen(open: (uri) async {
      opened.add('$uri');
      if (uri.scheme == 'https' && works.isEmpty) throw PlatformException(code: 'x');
      return works.contains(uri.scheme);
    })));
    final button = find.text(MustUpdateCopy.update);
    await tester.tap(button);
    await tester.pump();
    expect(opened, ['market://details?id=com.icanbefitter.icanbefitter']);
    works = {'https'};
    await tester.tap(button);
    await tester.pump();
    expect(opened.last,
        'https://play.google.com/store/apps/details?id=com.icanbefitter.icanbefitter');
    expect(find.text(MustUpdateCopy.byHand), findsNothing);
    works = {};
    await tester.tap(button);
    await tester.pump();
    expect(find.text(MustUpdateCopy.byHand), findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(opened, hasLength(7));
  });

  testWidgets('the words, whole on a narrow phone with the largest text',
      (tester) async {
    useLargeTextPhone(tester, textScale: 2.0, height: 600);
    final reports = await collectOverflows(() =>
        tester.pumpWidget(const MaterialApp(home: MustUpdateScreen())));
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(textsPastTheEdge(tester), isEmpty);
    for (final words in [
      'Time for an update',
      'This version of AVYA no longer works with our servers. '
          'Update to carry on. It takes about a minute.',
      'Your logs are safe.',
    ]) {
      expect(find.text(words), findsOneWidget);
    }
    await tester.ensureVisible(find.text('UPDATE'));
  });

  test('the app has the gate round everything, inside the web frame', () {
    expect(
        File('lib/app.dart').readAsStringSync().replaceAll(RegExp(r'\s+'), ' '),
        contains('MobileFrame( child: MustUpdateGate(child: child ??'));
  });
}
