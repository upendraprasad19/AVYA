// First month, piece 1d second slice (plan
// docs/plans/2026-12-29-first-month-1d2-move-day.md): Move day on the finish
// screen's next-workout card.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/features/train/widgets/swap_confirm_sheet.dart';
import 'package:icanbefitter/features/train/widgets/swap_picker_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/finish_summary.dart';
import 'package:icanbefitter/features/train/services/next_card.dart';
import 'package:icanbefitter/features/train/widgets/move_day_sheet.dart';

import '../features/train/log_exercise/card_harness.dart';

final _today = DateTime(2031, 3, 5); // a Wednesday
const _monday = '2031-03-03';

String _date(int inDays) => istDateStr(DateTime(2031, 3, 5 + inDays));
String _key(int inDays) => 'schedule_${_date(inDays)}';

Map<String, dynamic> _workout(String name, {String status = 'planned'}) => {
      'type': 'workout',
      'status': status,
      'workout_name': name,
      'workout_focus': 'Back',
      'exercises': [
        {'exercise_name': 'Row'}
      ],
    };

Map<String, dynamic> _rest() =>
    {'type': 'rest', 'status': 'rest', 'workout_name': 'Rest'};

/// Wed done, Thu Pull, Fri rest, Sat rest.
Map<String, Map<String, dynamic>> _week() => {
      _key(-1): _rest(),
      _key(0): _workout('Push', status: 'completed'),
      _key(1): _workout('Pull'),
      _key(2): _rest(),
      _key(3): _rest(),
    };

Future<ScreenHarness> _finished(
  WidgetTester tester, {
  required Map<String, Map<String, dynamic>> rows,
  String? time,
  bool keepFlags = false,
}) async {
  setTestClockTo(DateTime(2031, 3, 5, 9));
  addTearDown(resetTestClock);
  await ensureHive(tester);
  await tester.runAsync(() async {
    await HiveService.instance.workoutBox.clear();
    await HiveService.instance.userBox.clear();
    if (!keepFlags) {
      await HiveService.instance.configBox.delete('disable_day_swap_train_ui');
    }
    await HiveService.instance.workoutBox.putAll(rows);
    await HiveService.instance.userBox.put('profile', <String, dynamic>{
      'full_name': 'Rahul Sharma',
      'preferred_workout_time': ?time,
    });
  });
  return pumpScreen(
    tester,
    exercises: [exercise(name: 'Bench Press')],
    overrides: [finishRankProvider.overrideWithValue(null)],
    seed: (base) => base.copyWith(
      isComplete: true,
      isSaved: true,
      finishSummary: FinishSummary(
        sessionDate: _today,
        sets: 12,
        time: '40:00',
        volumeKg: 1000,
        reps: 90,
        seconds: 0,
        records: const [],
        firstWorkout: false,
      ),
    ),
  );
}

Future<ScreenHarness> _open(WidgetTester tester,
    {Map<String, Map<String, dynamic>>? rows}) async {
  final h = await _finished(tester, rows: rows ?? _week());
  return h;
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.ensureVisible(find.text('MOVE DAY'));
  await tester.runAsync(() => tester.tap(find.text('MOVE DAY')));
  await tester.pumpAndSettle();
}

/// A tap whose handler writes Hive.
Future<void> _tapReal(WidgetTester tester, Finder f) async {
  await tester.runAsync(() async {
    await tester.tap(f);
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 400));
  });
  await tester.pumpAndSettle();
}

Future<void> _spend(WidgetTester tester) async {
  // Real time: Riverpod schedules the rebuild in the zone of the write.
  await tester.runAsync(() async {
    await DaySwapAllowance.instance.recordSwap(_monday, isPro: false);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pumpAndSettle();
}

String? _name(int inDays) => (HiveService.instance.workoutBox.get(_key(inDays))
    as Map?)?['workout_name'] as String?;

void main() {
  tearDown(() {
    SwapService.debugSwapWriteForTests = null;
  });

  test('the cost line names the week and the price', () {
    String line(String week, {int limit = 1}) => moveDayCostLine(
        DayAllowance(weekStart: week, used: 0, limit: limit),
        currentWeekStart: _monday);
    expect(line(_monday),
        'These are your rest days this week. It uses your 1 free move.');
    expect(line('2031-03-10'),
        "These are your rest days next week. It uses next week's free move.");
    expect(
        line('2031-03-17'),
        allOf(startsWith('These are your rest days for Mar 17'),
            endsWith("It uses that week's free move.")));
    expect(line(_monday, limit: 3),
        endsWith('It uses 1 of your 3 swaps this week.'));
  });

  testWidgets('the sheet lists the later rest days of the week only',
      (tester) async {
    await _open(tester);
    await _openSheet(tester);
    expect(find.text('Move Pull'), findsOneWidget);
    expect(find.text('Which day suits you?'), findsOneWidget);
    expect(find.text('Friday 7 Mar'), findsOneWidget);
    expect(find.text('Saturday 8 Mar'), findsOneWidget);
    expect(find.text('Tuesday 4 Mar'), findsNothing);
    expect(find.text('KEEP THURSDAY'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('tapping a day moves it; the card follows', (tester) async {
    await _open(tester);
    await _openSheet(tester);
    await _tapReal(tester, find.text('Saturday 8 Mar'));
    expect(_name(3), 'Pull');
    expect(_name(1), 'Rest');
    expect(find.text('Move Pull'), findsNothing);
    expect(find.text('Pull, Saturday'), findsOneWidget);
    expect(find.text('NEXT, IN 3 DAYS'), findsOneWidget);
    expect(find.textContaining('swapped.'), findsOneWidget);
    expect(find.textContaining('0 swaps left this week.'), findsOneWidget);
    // The week's move is spent.
    expect(find.text('MOVE DAY'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('a session in between becomes the next one', (tester) async {
    await _open(tester, rows: {..._week(), _key(2): _workout('Legs')});
    await _openSheet(tester);
    // A workout day is not a target: only rest days are.
    expect(find.text('Friday 7 Mar'), findsNothing);
    await _tapReal(tester, find.text('Saturday 8 Mar'));
    expect(find.text('Legs, Friday'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('Keep changes nothing', (tester) async {
    await _open(tester);
    await _openSheet(tester);
    await tester.tap(find.text('KEEP THURSDAY'));
    await tester.pumpAndSettle();
    expect(_name(1), 'Pull');
    expect(find.text('Which day suits you?'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('no rest day left in the week: no button', (tester) async {
    await _open(tester, rows: {
      _key(-1): _rest(),
      _key(0): _workout('Push', status: 'completed'),
      _key(1): _workout('Pull'),
    });
    expect(find.text("I'LL BE THERE"), findsOneWidget);
    expect(find.text('MOVE DAY'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('the free move already used: no button', (tester) async {
    await _open(tester);
    expect(find.text('MOVE DAY'), findsOneWidget);
    await _spend(tester);
    expect(find.text('MOVE DAY'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('the Train kill switch hides it', (tester) async {
    await _open(tester);
    await unmountScreen(tester);
    await tester.runAsync(() =>
        HiveService.instance.configBox.put('disable_day_swap_train_ui', true));
    await _finished(tester, rows: _week(), keepFlags: true);
    expect(find.text('MOVE DAY'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('a move refused after the sheet opened says why',
      (tester) async {
    await _open(tester);
    await _openSheet(tester);
    await _spend(tester);
    await _tapReal(tester, find.text('Saturday 8 Mar'));
    expect(_name(1), 'Pull');
    expect(find.text('Which day suits you?'), findsOneWidget);
    expect(find.text("This week's swap is spent."), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('a source turned into rest while open offers no day',
      (tester) async {
    final h = await _open(tester);
    await _openSheet(tester);
    await tester.runAsync(
        () => HiveService.instance.workoutBox.put(_key(1), _rest()));
    h.container.invalidate(currentPlanProvider);
    await tester.pumpAndSettle();
    expect(find.text('Friday 7 Mar'), findsNothing);
    expect(find.text('KEEP THURSDAY'), findsOneWidget);
    await unmountScreen(tester);
  });

  testWidgets('a second tap while one move writes does nothing',
      (tester) async {
    final gate = Completer<WriteResult>();
    var writes = 0;
    SwapService.debugSwapWriteForTests = (
        {required dateA, required dateB, required build}) {
      writes++;
      return gate.future;
    };
    await _open(tester);
    await _openSheet(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Saturday 8 Mar'));
      await tester.pump();
      await tester.tap(find.text('Friday 7 Mar'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    // Let the first one fail: a queued second tap would write then. The
    // completer is this zone's, so each step needs a pump and real time.
    gate.complete(WriteResult.fail('disk'));
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
    }
    await tester.pumpAndSettle();
    expect(writes, 1);
    await unmountScreen(tester);
  });

  testWidgets('the sheet cannot be closed while the move writes',
      (tester) async {
    final gate = Completer<WriteResult>();
    SwapService.debugSwapWriteForTests =
        ({required dateA, required dateB, required build}) => gate.future;
    await _open(tester);
    await _openSheet(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Saturday 8 Mar'));
      await tester.pump();
    });
    await Navigator.of(tester.element(find.byType(MoveDaySheet))).maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(MoveDaySheet), findsOneWidget);
    expect(
        tester
            .widget<WardButton>(
                find.widgetWithText(WardButton, 'KEEP THURSDAY'))
            .onPressed,
        isNull);
    gate.complete(WriteResult.fail('disk'));
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
    }
    await tester.pumpAndSettle();
    await unmountScreen(tester);
  });

  // A drag takes a sheet away without asking, and it stays mounted while it
  // slides out: the finished move must not pop the screen under it.
  Future<void> dragged(WidgetTester tester, Finder confirm) async {
    await tester.runAsync(() async {
      await tester.tap(confirm);
      await tester.pump();
      Navigator.of(tester.element(confirm)).pop();
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle();
    expect(_name(3), 'Pull');
    expect(find.text("I'LL BE THERE"), findsOneWidget);
  }

  testWidgets('a sheet closed while it moves leaves the finish screen',
      (tester) async {
    await _open(tester);
    await _openSheet(tester);
    await dragged(tester, find.text('Saturday 8 Mar'));
    await unmountScreen(tester);
  });

  testWidgets('the same for the swap picker', (tester) async {
    await _open(tester);
    unawaited(SwapPickerSheet.show(
        tester.element(find.text("I'LL BE THERE")),
        sourceDate: _date(1),
        origin: DaySwapOrigin.trainPicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text(DaySwapCopy.dayShort(_date(3))));
    await tester.pumpAndSettle();
    await dragged(
        tester,
        find.text(DaySwapCopy.pickerButton(_date(1), _date(3)).toUpperCase()));
    await unmountScreen(tester);
  });

  testWidgets('the same for the drag confirm sheet', (tester) async {
    final h = await _open(tester);
    final week = h.container.read(daySwapWeekProvider(_monday));
    DaySwapDayState day(int inDays) =>
        week.firstWhere((d) => d.date == _date(inDays));
    unawaited(SwapConfirmSheet.show(
        tester.element(find.text("I'LL BE THERE")),
        dayA: day(1),
        dayB: day(3),
        origin: DaySwapOrigin.trainDrag));
    await tester.pumpAndSettle();
    await dragged(tester, find.text(DaySwapCopy.confirmSwap.toUpperCase()));
    await unmountScreen(tester);
  });

  testWidgets('a source gone past midnight says so on the tap',
      (tester) async {
    await _open(tester);
    await _openSheet(tester);
    setTestClockTo(DateTime(2031, 3, 7, 0, 5));
    await _tapReal(tester, find.text('Saturday 8 Mar'));
    expect(_name(1), 'Pull');
    expect(find.text('This workout can no longer be moved.'), findsOneWidget);
    expect(find.text('Saturday 8 Mar'), findsNothing);
    await unmountScreen(tester);
  });

  testWidgets('no overflow with the sheet open, small phone, large text',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(tester, rows: {
      _key(1): _workout('Pull'),
      _key(2): _rest(),
      _key(3): _rest(),
      _key(4): _rest(),
    });
    await tester.drag(
        find.byType(SingleChildScrollView).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await _openSheet(tester);
    expect(find.byType(MoveDaySheet), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmountScreen(tester);
  });
}
