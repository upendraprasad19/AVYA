// test/widgets/log_workout_sheet_completed_day_test.dart
//
// OI-228 (Bug A) — LogWorkoutSheet._buildEmpty() used to show the generic
// "NO WORKOUT SCHEDULED TODAY" copy for a day whose workout was already
// completed, identical to a day with nothing scheduled at all. Founder
// screenshot showed this on a day he'd genuinely finished.
//
// Real widget-pump test. Two documented pitfalls apply (root CLAUDE.md's
// common-pitfalls table), both hit live while writing this file:
//
//   1. "await-ing real disk I/O inside a testWidgets body hangs until the
//      harness gives up" — confirmed: an earlier version of this file
//      awaited HiveUserSession/Hive box calls directly inside testWidgets
//      bodies and hung past a 120s timeout with zero output. Fixed by
//      wrapping every real Hive read/write in tester.runAsync().
//
//   2. "A widget test that mocks path_provider makes GoogleFonts fail
//      LOUDLY instead of degrading" — confirmed: mocking path_provider so
//      Hive can open a box walks GoogleFonts into its fetch-and-save path
//      (it shares that channel), and the network failure surfaced as a
//      test EXCEPTION (not a silent degrade) on two of the three widget
//      tests. Fixed the way test/contracts/exercise_plate_widgets_test.dart
//      documents: Hive/path_provider mocking is LAZY (never in setUpAll),
//      and the FIRST test in the file renders every font family+weight the
//      later tests need (JetBrains Mono via AppTypography.mono, DM Sans
//      via .bodyS, Fraunces via WardButton's h3) with NO mock installed
//      yet — letting GoogleFonts fail and cache the failure the ordinary
//      way before path_provider is ever intercepted.
//
// Run: flutter test test/widgets/log_workout_sheet_completed_day_test.dart

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/widgets/log_workout_sheet.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_button.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

const _fakeUserId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

/// A schedule exercise in the WRITER's shape: `PlannedExercise.toMap` stores
/// reps as TEXT (number-field 3c-0, diagnose 7b3d9e). A hand-written
/// `'reps': 8` is the reader's type and hid the crash.
Map<String, dynamic> _planned(String name, String reps,
        {int sets = 4, double? weight}) =>
    PlannedExercise(
      exerciseId: name,
      exerciseName: name,
      loggingType: 'weight_reps',
      sets: sets,
      reps: reps,
      restSeconds: 90,
      suggestedWeight: weight,
    ).toMap();
bool _hiveReady = false;

/// Opens Hive + mocks path_provider on first call. Idempotent, and
/// deliberately NOT a setUpAll — see the file header. Must be called from
/// inside tester.runAsync() (Hive.init/HiveService.init do real I/O).
Future<void> _ensureHive() async {
  if (_hiveReady) return;
  _hiveReady = true;
  final tmp = Directory.systemTemp.createTempSync('log_workout_sheet_').path;
  PathProviderPlatform.instance = _FakePathProvider(tmp);
  Hive.init(tmp);
  HiveService.debugMarkInitializedForTests();
  GuardedBox.testBypassOwnership = true;
}

/// Real Hive I/O — session open + box clear + optional schedule seed.
/// Always run inside tester.runAsync().
Future<void> _seed(WidgetTester tester, Map<String, dynamic>? todaySchedule) {
  return tester.runAsync(() async {
    await _ensureHive();
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(_fakeUserId);
    await HiveService.instance.workoutBox.clear();
    if (todaySchedule != null) {
      final todayKey = istDateStr(DateTime.now());
      await HiveService.instance.workoutBox
          .put('schedule_$todayKey', todaySchedule);
    }
  });
}

Future<void> _pumpSheet(WidgetTester tester) async {
  await tester.pumpWidget(
    const ProviderScope(
      child: MaterialApp(
        home: Scaffold(body: Center(child: LogWorkoutSheet())),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  tearDownAll(() async {
    if (!_hiveReady) return;
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
  });

  // MUST run first, and MUST be the only test that touches these font
  // families before _ensureHive() ever runs — see file header pitfall 2.
  testWidgets(
      'font priming — renders every family+weight this file needs before '
      'any Hive/path_provider mock exists', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('mono',
              style: AppTypography.mono.copyWith(
                  fontSize: 11,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w800,
                  color: AppColors.accent)),
          Text('body', style: AppTypography.bodyS.copyWith(color: AppColors.textMute)),
          WardButton(label: 'PRIME', onPressed: () {}),
        ]),
      ),
    ));
    await tester.pump();
    expect(find.text('mono'), findsOneWidget);
  });

  group('LogWorkoutSheet — completed-day empty state (OI-228 Bug A)', () {
    testWidgets('nothing scheduled today shows the generic empty copy',
        (tester) async {
      await _seed(tester, null);
      await _pumpSheet(tester);

      expect(find.text('NO WORKOUT SCHEDULED TODAY'), findsOneWidget);
      expect(find.text('WORKOUT ALREADY LOGGED'), findsNothing);
    });

    testWidgets(
        "today's COMPLETED workout shows distinct 'already logged' copy, "
        'not the generic empty state', (tester) async {
      await _seed(tester, {
        'type': 'workout',
        'status': 'completed',
        'exercises': [
          _planned('Bench Press', '8'),
        ],
      });
      await _pumpSheet(tester);

      expect(find.text('WORKOUT ALREADY LOGGED'), findsOneWidget);
      expect(find.text('NO WORKOUT SCHEDULED TODAY'), findsNothing);
      // The old generic empty-state body copy must not appear either.
      expect(
        find.textContaining('Log anything you did from the Train screen'),
        findsNothing,
      );
    });

    testWidgets('a PLANNED workout still shows the loggable form, not '
        'either empty state', (tester) async {
      await _seed(tester, {
        'type': 'workout',
        'status': 'planned',
        'exercises': [
          _planned('Bench Press', '8'),
        ],
      });
      await _pumpSheet(tester);

      expect(find.text('LOG TODAY\'S WORKOUT'), findsOneWidget);
      expect(find.text('WORKOUT ALREADY LOGGED'), findsNothing);
      expect(find.text('NO WORKOUT SCHEDULED TODAY'), findsNothing);
    });
  });

  group('LogWorkoutSheet — a planned day in the writer\'s shape (3c-0, 7b3d9e)',
      () {
    testWidgets(
        'reps "8-12", "10" and "AMRAP" open the form (no throw): the boxes '
        'hold 10, 10 and blank; sets and the plan weight prefill',
        (tester) async {
      await _seed(tester, {
        'type': 'workout',
        'status': 'planned',
        'exercises': [
          _planned('Bench Press', '8-12', weight: 62.25),
          _planned('Squat', '10', sets: 3),
          _planned('Plank Hold', 'AMRAP', sets: 2),
        ],
      });
      await _pumpSheet(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('LOG TODAY\'S WORKOUT'), findsOneWidget);
      String? textOf(TextField f) => f.controller?.text;
      final texts = tester
          .widgetList<TextField>(find.byType(TextField))
          .map(textOf)
          .toList();
      // Per row: SETS, REPS, KG.
      expect(texts, ['4', '10', '62.25', '3', '10', '', '2', '', '']);
    });
    testWidgets(
        'number-field 3c-1: the shared field; Next on every box but the last '
        "row's KG (Done); REPS refuses a 4th digit and a sign", (tester) async {
      await _seed(tester, {
        'type': 'workout',
        'status': 'planned',
        'exercises': [
          _planned('Bench Press', '8-12', weight: 62.25),
          _planned('Squat', '10', sets: 3),
        ],
      });
      await _pumpSheet(tester);
      final fields =
          tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields.map((f) => f.textInputAction).toList(), [
        TextInputAction.next, TextInputAction.next, TextInputAction.next,
        TextInputAction.next, TextInputAction.next, TextInputAction.done,
      ]);
      final reps = find.byType(TextField).at(1);
      await tester.enterText(reps, '1234');
      expect(tester.widget<TextField>(reps).controller!.text, '10');
      await tester.enterText(reps, '-5');
      expect(tester.widget<TextField>(reps).controller!.text, '10');
    });
  });

  group('LogWorkoutSheet — the logging rule (OI-604)', () {
    const line = Key('log_workout_sheet_bounds_error');
    bool enabled(WidgetTester tester) =>
        tester.widget<WardButton>(find.byType(WardButton)).onPressed != null;
    Future<void> open(WidgetTester tester, {String reps = '10'}) async {
      await _seed(tester, {
        'type': 'workout',
        'status': 'planned',
        'exercises': [
          _planned('Bench Press', '8-12', weight: 62.25),
          _planned('Squat', reps, sets: 3, weight: 80),
        ],
      });
      await _pumpSheet(tester);
    }

    testWidgets(
        'reps 61, weight 501 and 21 sets each disable LOG WORKOUT and show '
        'the rule\'s message with the exercise\'s name; 60 / 500 / 20 do not',
        (tester) async {
      await open(tester);
      expect(find.byKey(line), findsNothing);
      expect(enabled(tester), isTrue);
      // Row 2 (Squat): boxes 3 (SETS), 4 (REPS), 5 (KG).
      final sets = find.byType(TextField).at(3);
      final reps = find.byType(TextField).at(4);
      final kg = find.byType(TextField).at(5);

      await tester.enterText(reps, '61');
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(line)).data,
          'Squat: Reps must be ≤ 60 per set. Typo?');
      expect(enabled(tester), isFalse);
      await tester.enterText(reps, '60');
      await tester.pump();
      expect(find.byKey(line), findsNothing);
      expect(enabled(tester), isTrue);

      await tester.enterText(reps, '0');
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(line)).data,
          'Squat: Reps must be at least 1 per set.');
      expect(enabled(tester), isFalse);
      await tester.enterText(reps, '8');
      await tester.pump();

      await tester.enterText(kg, '501');
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(line)).data,
          'Squat: Weight must be ≤ 500 kg per set. Typo?');
      expect(enabled(tester), isFalse);
      await tester.enterText(kg, '500');
      await tester.pump();
      expect(find.byKey(line), findsNothing);
      expect(enabled(tester), isTrue);

      await tester.enterText(sets, '21');
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(line)).data,
          'Squat: A log holds at most 20 sets.');
      expect(enabled(tester), isFalse);
      await tester.enterText(sets, '20');
      await tester.pump();
      expect(find.byKey(line), findsNothing);
      expect(enabled(tester), isTrue);

      // B-pass dd7ec5413 finding 1: 0 sets was confirmed here and refused by
      // the writer.
      for (final zero in ['0', '00']) {
        await tester.enterText(sets, zero);
        await tester.pump();
        expect(tester.widget<Text>(find.byKey(line)).data,
            'Squat: A log needs at least 1 set.');
        expect(enabled(tester), isFalse);
      }
      await tester.enterText(sets, '1');
      await tester.pump();
      expect(find.byKey(line), findsNothing);
      expect(enabled(tester), isTrue);
    });

    testWidgets('an empty box is incomplete, not out of range: no line',
        (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).at(4), '');
      await tester.pump();
      expect(find.byKey(line), findsNothing);
      expect(enabled(tester), isFalse);
    });

    testWidgets(
        'a plan prefill already past the rule ("60-90" prefills 75) shows '
        'the line on open', (tester) async {
      await open(tester, reps: '60-90');
      expect(
          tester.widget<TextField>(find.byType(TextField).at(4)).controller!.text,
          '75');
      expect(tester.widget<Text>(find.byKey(line)).data,
          'Squat: Reps must be ≤ 60 per set. Typo?');
      expect(enabled(tester), isFalse);
    });
  });

  group('plan prefill readers (pure)', () {
    test('reps: number or text, never a throw', () {
      expect(planRepsText('8-12'), '10');
      expect(planRepsText('10'), '10');
      expect(planRepsText('6-AMRAP'), '9');
      expect(planRepsText('AMRAP'), isNull);
      expect(planRepsText('30s'), isNull);
      expect(planRepsText(8), '8');
      expect(planRepsText(null), isNull);
      expect(planRepsText(true), isNull);
    });
    test('sets and weight: number or text, never a throw', () {
      expect(planSetsText(4), '4');
      expect(planSetsText('3'), '3');
      expect(planSetsText('x'), isNull);
      expect(planWeightText(62.25), '62.25');
      expect(planWeightText(27.900000000000002), '27.9');
      expect(planWeightText(60), '60');
      expect(planWeightText('40.5'), '40.5');
      expect(planWeightText(0), isNull);
      expect(planWeightText(double.nan), isNull);
    });
  });
}
