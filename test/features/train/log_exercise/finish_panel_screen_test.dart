// The finish panel through the REAL `ActiveWorkoutScreen` (spec
// docs/superpowers/specs/2026-12-27-workout-finish-panel-design.md): every line
// of its Behaviour and Edge cases. The session facts under it are pinned in
// test/contracts/active_workout_finish_panel_behavioral_test.dart.
//
// `tapWithRealIo` taps in the REAL zone, so the panel's delay Timer is a real
// one: both "it opens" and "it does not open" wait with [panelTime].
@Timeout(Duration(minutes: 6))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/set_log_copy.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/screens/active_workout/exercise_header_tile.dart';
import 'package:icanbefitter/features/train/screens/active_workout/exercise_media_viewer.dart';
import 'package:icanbefitter/features/train/screens/active_workout/screen.dart';
import 'package:icanbefitter/features/train/services/chat_logged_exercises.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';

import 'card_harness.dart';

final panel = find.byKey(const Key('finish_panel'));
final fixedFinish = find.byKey(const Key('finish_fixed_button'));
final finishText = find.text(WardroomCopy.activeFinishButton);
final dialog = find.text('Complete Workout?');
Finder inPanel(String text) =>
    find.descendant(of: panel, matching: find.text(text));
Finder panelBox(int i) =>
    find.descendant(of: panel, matching: find.byType(TextField)).at(i);
String boxText(WidgetTester tester, int i) =>
    tester.widget<TextField>(panelBox(i)).controller!.text;

const _notYet = WardroomCopy.activeFinishPanelNotYet;
const _complete = WardroomCopy.activeFinishPanelComplete;
const _add = WardroomCopy.activeAddExercise;

Future<void> realWait(WidgetTester tester, int ms) async {
  await tester
      .runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Longer than the panel's delay.
Future<void> panelTime(WidgetTester tester) =>
    realWait(tester, kFinishPanelDelay.inMilliseconds + 200);

/// Taps the LOG of the open card. The input guard runs on a real clock.
Future<void> logOpenCard(WidgetTester tester, {String label = 'LOG 3 SETS ✓'}) async {
  await realWait(tester, 450);
  final log = find.text(label).hitTestable();
  if (log.evaluate().isEmpty) {
    await tester.ensureVisible(find.text(label).first);
    await tester.pump(const Duration(milliseconds: 500));
  }
  await tapWithRealIo(tester, find.text(label).first);
}

List<ExerciseData> two() =>
    [exercise(name: 'Bench Press'), exercise(name: 'Row')];

/// Both exercises logged, the last at [lastLog] seconds, the clock then at
/// [now]; the panel is NOT awaited.
Future<ScreenHarness> logBoth(WidgetTester tester,
    {int lastLog = 3120,
    int now = 4000,
    List<Map<String, dynamic>> libraryRows = const [],
    ActiveWorkoutNotifier Function(ActiveWorkoutData)? notifierFor}) async {
  final h = await pumpScreen(tester,
      exercises: two(), libraryRows: libraryRows, notifierFor: notifierFor);
  h.notifier.setElapsedSeconds(1000);
  await logOpenCard(tester);
  h.notifier.setElapsedSeconds(lastLog);
  await tester.pump();
  await logOpenCard(tester);
  expect(h.state.isExerciseDone(0) && h.state.isExerciseDone(1), isTrue);
  h.notifier.setElapsedSeconds(now);
  await tester.pump();
  return h;
}

Future<ScreenHarness> openPanel(WidgetTester tester,
    {List<Map<String, dynamic>> libraryRows = const [],
    ActiveWorkoutNotifier Function(ActiveWorkoutData)? notifierFor}) async {
  final h = await logBoth(tester,
      libraryRows: libraryRows, notifierFor: notifierFor);
  await panelTime(tester);
  expect(panel, findsOneWidget);
  return h;
}

/// Taps COMPLETE on the panel and waits in real time until [done].
Future<void> completeFromPanel(
    WidgetTester tester, bool Function() done) async {
  await tester.ensureVisible(inPanel(_complete));
  await tester.pump();
  await tester.runAsync(() => tester.tap(inPanel(_complete)));
  await pumpUntilRealIoDone(tester, done, what: 'the save');
  await tester.pump(const Duration(milliseconds: 500));
}

/// Everything logged, as `logSets` leaves it: for the cases that start there.
ActiveWorkoutData allLogged(ActiveWorkoutData b, {bool latched = true}) =>
    b.copyWith(
      checkedSets: {
        for (var e = 0; e < b.exercises.length; e++)
          for (var s = 0; s < 3; s++) '$e-$s': true,
      },
      setInputValues: {
        for (var e = 0; e < b.exercises.length; e++)
          for (var s = 0; s < 3; s++)
            '$e-$s': const SetInputValues(weight: 60, reps: 8),
      },
      elapsedSeconds: 4000,
      everythingLoggedOnce: latched,
      logSeconds: {
        for (final e in b.exercises)
          for (var s = 0; s < 3; s++) logSecondsKey(e.name, s): 3120,
      },
    );

class _CountingNotifier extends SeededNotifier {
  _CountingNotifier(super.seed);
  int completes = 0;
  @override
  Future<void> completeWorkout() {
    completes++;
    return super.completeWorkout();
  }
}

class _FailingNotifier extends SeededNotifier {
  _FailingNotifier(super.seed);
  // Made by the call: an error never crosses from one error zone to another.
  late Completer<void> gate;
  @override
  Future<void> completeWorkout() => (gate = Completer<void>()).future;
}

const _curl = {
  'id': 'FP_CURL',
  'name': 'Cable Curl',
  'category': 'pull',
  'logging_type': 'weight_reps',
  'default_sets': 3,
  'default_reps': '10',
};

Future<void> addCurlFromPanel(WidgetTester tester) async {
  await tester.ensureVisible(inPanel(_add));
  await tester.pump();
  await tester.tap(inPanel(_add));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Cable Curl').last);
  await tester.pumpAndSettle();
}

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  group('opens', () {
    testWidgets('a second after the last LOG, with sets, kg and the time of '
        'that LOG; the list stays usable', (tester) async {
      final h = await logBoth(tester);
      expect(panel, findsNothing);
      expect(fixedFinish, findsOneWidget);
      await panelTime(tester);
      expect(panel, findsOneWidget);
      expect(fixedFinish, findsNothing);
      expect(inPanel(WardroomCopy.activeFinishPanelTitle), findsOneWidget);
      expect(inPanel('6 sets · 2880 KG'), findsOneWidget);
      expect(boxText(tester, 0), '52');
      expect(boxText(tester, 1), '00');
      expect(h.state.isComplete, isFalse, reason: 'never by itself');

      // Not modal: a logged exercise can be opened and re-opened behind it.
      await tester.tap(find.text('✓ DONE').hitTestable().first);
      await tester.pump(const Duration(seconds: 1));
      expect(panel, findsOneWidget);
      final logged = find.text('LOGGED ✓').first;
      await tester.ensureVisible(logged);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(logged);
      await tester.pump(const Duration(seconds: 1));
      expect(h.state.reopenedExercises, isNotEmpty);
      expect(panel, findsNothing);
      expect(fixedFinish, findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('in any order: the second exercise first', (tester) async {
      final h = await pumpScreen(tester, exercises: two());
      await tester.runAsync(() async => h.notifier.logSets(1, {0, 1, 2}));
      await tester.pump();
      await panelTime(tester);
      expect(panel, findsNothing);
      await logOpenCard(tester);
      await panelTime(tester);
      expect(panel, findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('one exercise of one set reads "1 set"', (tester) async {
      await pumpScreen(tester,
          exercises: [exercise(name: 'Bench Press', sets: '1')]);
      await logOpenCard(tester, label: 'LOG 1 SET ✓');
      await panelTime(tester);
      expect(inPanel('1 set · 480 KG'), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('not while one exercise is skipped: FINISH stays at the end '
        'of the list and opens the dialog', (tester) async {
      final h = await pumpScreen(tester, exercises: two());
      await logOpenCard(tester);
      await panelTime(tester);
      expect(panel, findsNothing);
      expect(fixedFinish, findsNothing);
      h.notifier.setElapsedSeconds(1800);
      await openFinish(tester);
      expect(dialog, findsOneWidget);
      await unmountScreen(tester);
    });
  });

  group('complete', () {
    testWidgets('saves at once with the time of the last LOG, then today\'s '
        'screen with the share button', (tester) async {
      final h = await openPanel(tester);
      await tester.runAsync(() => HiveService.instance.workoutBox
          .put('active_session', <String, dynamic>{'x': 1}));
      await completeFromPanel(tester, () => h.state.isComplete);
      expect(h.state.isSaved, isTrue);
      expect(h.state.elapsedSeconds, 3120);
      expect(dialog, findsNothing);
      expect(panel, findsNothing);
      expect(find.textContaining('SHARE YOUR SESSION'), findsOneWidget);
      expect(HiveService.instance.workoutBox.get('active_session'), isNull);
      await unmountScreen(tester);
    });

    testWidgets('a typed time is saved as typed; 90 seconds is refused in '
        'words', (tester) async {
      final h = await openPanel(tester);
      await tester.enterText(panelBox(0), '40');
      await tester.enterText(panelBox(1), '90');
      await tester.pump();
      expect(inPanel(kFinishDurationInvalidMessage), findsOneWidget);
      await tester.ensureVisible(inPanel(_complete));
      await tester.tap(inPanel(_complete));
      await tester.pump();
      expect(panel, findsOneWidget);
      await tester.enterText(panelBox(1), '30');
      await tester.pump();
      await completeFromPanel(tester, () => h.state.isComplete);
      expect(h.state.elapsedSeconds, 2430);
      await unmountScreen(tester);
    });

    testWidgets('two taps save once', (tester) async {
      late _CountingNotifier n;
      final h = await openPanel(tester,
          notifierFor: (d) => n = _CountingNotifier(d));
      final onTap = tester
          .widget<InkWell>(find.ancestor(
              of: inPanel(_complete), matching: find.byType(InkWell)))
          .onTap!;
      await tester.runAsync(() async {
        onTap();
        onTap();
      });
      await pumpUntilRealIoDone(tester, () => h.state.isComplete,
          what: 'the save');
      expect(n.completes, 1);
      await unmountScreen(tester);
    });

    testWidgets('no FINISH while the save runs; after a failed save it is '
        'back', (tester) async {
      late _FailingNotifier n;
      await openPanel(tester, notifierFor: (d) => n = _FailingNotifier(d));
      final errors = <Object>[];
      // In the real zone: COMPLETE clears the coach snapshot on disk.
      await tester.runAsync(() async => runZonedGuarded(() {
        tester
            .widget<InkWell>(find.ancestor(
                of: inPanel(_complete), matching: find.byType(InkWell)))
            .onTap!();
      }, (e, _) => errors.add(e)));
      await tester.pump();
      expect(panel, findsNothing);
      expect(finishText, findsNothing);
      await tester.runAsync(() async {
        n.gate.completeError(StateError('disk'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      expect(errors, hasLength(1), reason: 'the failure is not swallowed');
      expect(fixedFinish, findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('something un-logged in the same frame: nothing is saved, the '
        'panel closes', (tester) async {
      final h = await openPanel(tester);
      final onTap = tester
          .widget<InkWell>(find.ancestor(
              of: inPanel(_complete), matching: find.byType(InkWell)))
          .onTap!;
      h.notifier.unlogSets(1, {0, 1, 2}, exerciseName: 'Row');
      // In the real zone: if it did save, that writes to disk.
      await tester.runAsync(() async {
        onTap();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(h.state.isComplete, isFalse);
      expect(h.notifier.isCompleting, isFalse);
      expect(h.state.elapsedSeconds, 4000, reason: 'no time applied');
      expect(panel, findsNothing);
      await unmountScreen(tester);
    });
  });

  group('not yet', () {
    testWidgets('leaves ONE fixed FINISH, does not nag, and opens again on a '
        'tap', (tester) async {
      await openPanel(tester);
      await tester.tap(inPanel(_notYet));
      await tester.pump();
      expect(panel, findsNothing);
      expect(fixedFinish, findsOneWidget);
      final list = tester.widget<ListView>(find.byType(ListView)).controller!;
      for (var i = 0; i < 4; i++) {
        list.jumpTo(list.position.maxScrollExtent);
        await tester.pump();
      }
      expect(find.text('✕ CANCEL'), findsOneWidget, reason: 'the list end');
      expect(finishText, findsOneWidget);
      await panelTime(tester);
      expect(panel, findsNothing);
      await tester.tap(finishText);
      await tester.pump();
      expect(panel, findsOneWidget);
      expect(boxText(tester, 0), '52');
      await unmountScreen(tester);
    });

    testWidgets('FINISH tapped and NOT YET, both within the first second: it '
        'stays closed', (tester) async {
      await logBoth(tester);
      await tester.tap(finishText);
      await tester.pump();
      await tester.tap(inPanel(_notYet));
      await panelTime(tester);
      expect(panel, findsNothing);
      expect(fixedFinish, findsOneWidget);
      await unmountScreen(tester);
    });
  });

  group('add exercise', () {
    testWidgets('the list closed without a pick: the panel is there',
        (tester) async {
      await openPanel(tester, libraryRows: [_curl]);
      await tester.tap(inPanel(_add));
      await tester.pumpAndSettle();
      expect(find.text('Cable Curl'), findsOneWidget);
      Navigator.of(tester.element(find.text('Cable Curl'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Cable Curl'), findsNothing);
      expect(panel.hitTestable(), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('added: its card is in view, the fixed FINISH opens the '
        'dialog that names it, and removing it opens the panel again',
        (tester) async {
      final h = await openPanel(tester, libraryRows: [_curl]);
      await addCurlFromPanel(tester);
      expect(h.state.exercises.last.name, 'Cable Curl');
      expect(panel, findsNothing);
      expect(find.text('LOG 3 SETS ✓').hitTestable(), findsOneWidget);
      await tester.tap(finishText);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(
          find.textContaining(RegExp('Cable Curl')), findsAtLeastNWidgets(2));
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
      h.notifier.setElapsedSeconds(4100);
      await tester.runAsync(() async => h.notifier.removeExercise(2));
      await tester.pump();
      await panelTime(tester);
      expect(panel, findsOneWidget);
      expect(boxText(tester, 0), '52', reason: 'still the last logged set');
      await unmountScreen(tester);
    });

    testWidgets('added and logged: the panel opens with its time',
        (tester) async {
      final h = await openPanel(tester, libraryRows: [_curl]);
      await addCurlFromPanel(tester);
      h.notifier.setElapsedSeconds(4200);
      await tester.pump();
      await logOpenCard(tester);
      await panelTime(tester);
      expect(panel, findsOneWidget);
      expect(boxText(tester, 0), '70');
      expect(inPanel('9 sets · 4320 KG'), findsOneWidget);
      await unmountScreen(tester);
    });
  });

  testWidgets('an exercise removed while the panel is open: sets, kg and time '
      'follow what is left', (tester) async {
    final h = await openPanel(tester);
    await tester.runAsync(() async => h.notifier.removeExercise(1));
    await tester.pump();
    expect(inPanel('3 sets · 1440 KG'), findsOneWidget);
    expect(boxText(tester, 0), '16');
    expect(boxText(tester, 1), '40');
    await unmountScreen(tester);
  });

  testWidgets('UNDO within the first second: no panel, the fixed FINISH stays',
      (tester) async {
    final h = await logBoth(tester);
    await realWait(tester, 450);
    await tester.tap(find.text(WardroomCopy.activeLogUndo));
    await tester.pump();
    expect(h.state.isExerciseDone(1), isFalse);
    await panelTime(tester);
    expect(panel, findsNothing);
    expect(fixedFinish, findsOneWidget);
    await unmountScreen(tester);
  });

  group('stays away', () {
    testWidgets('a day logged only in chat: today\'s FINISH and its line',
        (tester) async {
      ChatLoggedExercise chat(String name) => ChatLoggedExercise(
            loggedName: name,
            loggingType: 'weight_reps',
            sets: const [ExerciseSet(weightKg: 60, reps: 8)],
            coachCount: 1,
            plannedSets: 1,
          );
      final h = await pumpScreen(tester,
          exercises: two(),
          seed: (b) => b.copyWith(loggedInChat: {
                chatLoggedKey('Bench Press'): chat('Bench Press'),
                chatLoggedKey('Row'): chat('Row'),
              }));
      await tester.runAsync(() async => h.notifier.setElapsedSeconds(5));
      await panelTime(tester);
      expect(panel, findsNothing);
      expect(fixedFinish, findsNothing);
      await openFinish(tester);
      expect(
          find.text(WardroomCopy.activeFinishAllLoggedInChat), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('review of a saved workout', (tester) async {
      await pumpScreen(tester,
          exercises: two(), seed: (b) => allLogged(b).copyWith(isSaved: true));
      expect(panel, findsNothing);
      expect(fixedFinish, findsNothing);
      final list = tester.widget<ListView>(find.byType(ListView)).controller!;
      for (var i = 0; i < 4; i++) {
        list.jumpTo(list.position.maxScrollExtent);
        await tester.pump();
      }
      expect(find.text('✓ SAVED · SEE SUMMARY'), findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('flag OFF: no dock, FINISH at the end, the timer in the '
        'dialog, and the keyboard is left alone', (tester) async {
      final h = await pumpScreen(tester,
          exercises: two(),
          logMode: false,
          seed: (b) {
            final all = allLogged(b, latched: false);
            return all.copyWith(
                checkedSets: {...all.checkedSets}..remove('1-2'));
          });
      await tester.tap(find.byType(TextField).hitTestable().first);
      await tester.pump();
      final focus = FocusManager.instance.primaryFocus;
      await tester.runAsync(() async => h.notifier.toggleSet(1, 2));
      await panelTime(tester);
      expect(h.state.everythingLoggedOnce, isTrue);
      expect(FocusManager.instance.primaryFocus, same(focus));
      expect(panel, findsNothing);
      expect(fixedFinish, findsNothing);
      await openFinish(tester);
      final minutes = find
          .descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField))
          .first;
      expect(tester.widget<TextField>(minutes).controller!.text, '66');
      await unmountScreen(tester);
    });
  });

  testWidgets('leave the screen and come back: the fixed FINISH, and the time '
      'of the last LOG', (tester) async {
    await ensureHive(tester);
    final h = await openPanel(tester);
    // In the real zone: leaving clears the coach snapshot on disk.
    await tester.runAsync(() => tester.pumpWidget(UncontrolledProviderScope(
        container: h.container, child: const MaterialApp(home: SizedBox()))));
    await tester.pumpWidget(UncontrolledProviderScope(
        container: h.container,
        child: const MaterialApp(home: ActiveWorkoutScreen())));
    await tester.pump();
    expect(panel, findsNothing);
    await tester.tap(finishText);
    await tester.pump();
    expect(boxText(tester, 0), '52');
    await unmountScreen(tester);
  });

  group('waits', () {
    testWidgets('for superset pairing to end', (tester) async {
      final h = await logBoth(tester);
      h.notifier.startSupersetGrouping(0);
      await panelTime(tester);
      expect(panel, findsNothing);
      expect(fixedFinish, findsNothing);
      h.notifier.cancelSupersetGrouping();
      await tester.pump();
      expect(panel, findsOneWidget);
      await unmountScreen(tester);
    });

    testWidgets('for move mode to end', (tester) async {
      // A logged exercise cannot move, so the mode is on BEFORE the last LOG.
      final h = await pumpScreen(tester, exercises: [
        exercise(name: 'Bench Press'),
        exercise(name: 'Row'),
      ]);
      await tester.tap(find.byIcon(Icons.swap_vert).first);
      await tester.pump();
      final cancelMove = find.text(WardroomCopy.activeMoveCancel.toUpperCase());
      expect(cancelMove, findsOneWidget);
      await tester.runAsync(() async {
        for (var e = 0; e < 2; e++) {
          for (var s = 0; s < 3; s++) {
            h.notifier.recordSetValues(
                e, s, const SetInputValues(weight: 60, reps: 8));
          }
          h.notifier.logSets(e, {0, 1, 2});
        }
      });
      await panelTime(tester);
      expect(panel, findsNothing);
      expect(fixedFinish, findsNothing);
      await tester.tap(cancelMove);
      await tester.pump();
      expect(panel, findsOneWidget);
      await unmountScreen(tester);
    });
  });

  // The app's tab shell is a Scaffold with a bottom bar: it takes the keyboard
  // inset out of the MediaQuery the screen sees.
  Future<ScreenHarness> pumpLogged(WidgetTester tester,
      {required bool shell, bool open = true}) async {
    await ensureHive(tester);
    final h = await pumpScreen(tester,
        exercises: two(), seed: (b) => allLogged(b));
    if (shell) {
      await tester.runAsync(() => tester.pumpWidget(UncontrolledProviderScope(
        container: h.container,
        child: const MaterialApp(
          home: Scaffold(
            body: ActiveWorkoutScreen(),
            bottomNavigationBar: SizedBox(height: 60),
          ),
        ),
      )));
      await tester.pump();
    }
    if (open) {
      await tester.tap(finishText);
      await tester.pump();
      expect(panel, findsOneWidget);
    }
    return h;
  }

  void view(WidgetTester tester, Size size,
      {double keyboard = 0, double scale = 1}) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  for (final shell in [false, true]) {
    group(shell ? 'keyboard, inside the tab shell' : 'keyboard', () {
      testWidgets('of a set box hides the panel, which keeps a typed time',
          (tester) async {
        view(tester, const Size(400, 900));
        await pumpLogged(tester, shell: shell);
        await tester.enterText(panelBox(0), '41');
        final setBox = find
            .descendant(
                of: find.byType(ListView), matching: find.byType(TextField))
            .first;
        await tester.ensureVisible(setBox);
        await tester.pump();
        await tester.tap(setBox);
        await tester.pump();
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pump();
        expect(panel, findsNothing);
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pump();
        expect(panel, findsOneWidget);
        expect(boxText(tester, 0), '41');
        await unmountScreen(tester);
      });

      testWidgets('of a set box hides the fixed FINISH', (tester) async {
        view(tester, const Size(400, 900));
        await pumpLogged(tester, shell: shell, open: false);
        final setBox = find
            .descendant(
                of: find.byType(ListView), matching: find.byType(TextField))
            .first;
        await tester.ensureVisible(setBox);
        await tester.pump();
        await tester.tap(setBox);
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pump();
        expect(fixedFinish, findsNothing);
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pump();
        expect(fixedFinish, findsOneWidget);
        await unmountScreen(tester);
      });

      testWidgets('of the panel\'s own box keeps the panel', (tester) async {
        view(tester, const Size(400, 900));
        await pumpLogged(tester, shell: shell);
        await tester.tap(panelBox(0));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pump();
        expect(panel, findsOneWidget);
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pump();
        expect(panel, findsOneWidget, reason: 'the keyboard is closing');
        await unmountScreen(tester);
      });
    });
  }

  testWidgets('type in a box, then LOG with the keyboard up: the box loses '
      'focus and the panel shows', (tester) async {
    view(tester, const Size(400, 900));
    await pumpScreen(tester, exercises: [exercise(name: 'Bench Press')]);
    await tester.tap(fieldAt(0));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    await tester.enterText(fieldAt(0), '62');
    expect(hasFocus(tester, 0), isTrue);
    await logOpenCard(tester);
    expect(hasFocus(tester, 0), isFalse);
    tester.view.viewInsets = FakeViewPadding.zero;
    await panelTime(tester);
    expect(panel, findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('the last LOG from the full-screen viewer: the panel is there '
      'when it closes', (tester) async {
    await pumpScreen(tester, exercises: [
      exercise(name: 'Barbell Bench Press')
    ], libraryRows: [
      {
        'id': 'FP_BENCH',
        'name': 'Barbell Bench Press',
        'media_slug': '0025-barbell-bench-press',
        'media_version': 1,
      }
    ]);
    await tester.pump();
    await tester.tap(find.byType(ExerciseHeaderTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final viewer = find.byType(ExerciseMediaViewer);
    expect(viewer, findsOneWidget);
    await tapWithRealIo(
        tester,
        find.descendant(of: viewer, matching: find.text('LOG 3 SETS ✓')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(viewer, findsNothing);
    await panelTime(tester);
    expect(panel.hitTestable(), findsOneWidget);
    await unmountScreen(tester);
  });

  group('small phones', () {
    testWidgets('320 × 640: COMPLETE is on the screen without scrolling',
        (tester) async {
      view(tester, const Size(320, 640));
      await pumpLogged(tester, shell: true);
      expect(inPanel(_complete).hitTestable(), findsOneWidget);
      expect(inPanel(_notYet).hitTestable(), findsOneWidget);
      expect(tester.getSize(panel).height, lessThanOrEqualTo(320));
      await unmountScreen(tester);
    });

    // The test font is one em wide, so at 2.0 the header's own lines wrap to
    // more than a 640 dp phone leaves above a keyboard, panel or no panel:
    // that pair is tested on 900 dp.
    for (final (height, scale, keyboard) in [
      (640.0, 2.0, 0.0),
      (640.0, 1.3, 260.0),
      (900.0, 2.0, 260.0),
    ]) {
      testWidgets('320 × $height at text $scale, keyboard $keyboard: no overflow, '
          'COMPLETE and NOT YET can be reached', (tester) async {
        view(tester, Size(320, height), scale: scale);
        await pumpLogged(tester, shell: true);
        if (keyboard > 0) {
          await tester.ensureVisible(panelBox(0));
          await tester.tap(panelBox(0));
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
        expect(tester.getSize(panel).height, lessThanOrEqualTo(height / 2));
        for (final label in [_complete, _notYet]) {
          await tester.ensureVisible(inPanel(label));
          await tester.pump();
          expect(inPanel(label).hitTestable(), findsOneWidget);
        }
        await unmountScreen(tester);
      });
    }
  });
}
