// Diagnose 5d2f8a (2026-12-16): the Train week row's "⇄ MOVED" CHIP squeezed
// the workout name to 0 dp on a moved day that was also TODAY (360 dp phone).
// The fix draws the same small gold ⇄ as Home's calendar beside the name.
//
// This is the layout half: it lays out the REAL production pieces the row is
// made of (DaySwapMovedMark, the fixed 32 dp ⇅ slot, the 40 dp EX box, the 78
// dp status box) at 360 dp with the widest case and asserts the name keeps
// width. The row builder itself is a private extension method, so the source
// half pins that week_rows.dart wires the same pieces.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/train/widgets/day_swap_row_trailing.dart';

import '../helpers/hive_test_setup.dart';

const wed = '2026-12-16';

class _Sub extends SubscriptionInfoNotifier {
  @override
  SubscriptionInfoData build() => const SubscriptionInfoData(isPro: true);
}

void main() {
  testWidgets('typography warmup', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('a')));
    expect(find.text('a'), findsOneWidget);
  });

  group('moved + today row at 360 dp', () {
    late Directory dir;
    setUp(() async {
      dir = await setUpHiveForTests();
      setTestClockTo(DateTime.utc(2026, 12, 16, 4, 30));
      ErrorTelemetry.debugOnLogEventForTests = (op, {message}) {};
      DaySwapAllowance.debugConsumeForTests = (_) async => null;
      SwapService.debugOnPlanPushForTests = () {};
      await HiveService.instance.workoutBox.put('schedule_$wed', {
        'date': wed,
        'type': 'workout',
        'workout_name': 'Push',
        'status': 'planned',
        'is_swapped': true,
        'exercises': <Map<String, dynamic>>[],
      });
    });
    tearDown(() async {
      ErrorTelemetry.debugOnLogEventForTests = null;
      DaySwapAllowance.debugConsumeForTests = null;
      SwapService.debugOnPlanPushForTests = null;
      resetTestClock();
      await tearDownHiveForTests(dir);
    });

    testWidgets('the name keeps real width beside the mark, the ⇅, EX and TODAY',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [subscriptionInfoProvider.overrideWith(_Sub.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Padding(
              // the card's 22 dp margin + the row's 14 dp padding
              padding: const EdgeInsets.symmetric(horizontal: 36),
              child: Row(children: [
                const SizedBox(width: 36, child: Text('WED')),
                const Expanded(
                  child: Row(children: [
                    Flexible(
                        child: Text('PUSH',
                            key: ValueKey('name'),
                            overflow: TextOverflow.ellipsis)),
                    DaySwapMovedMark(date: wed),
                  ]),
                ),
                const DaySwapRowTrailing(date: wed),
                const SizedBox(width: 8),
                const SizedBox(width: 40, child: Text('5 EX')),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 78),
                  child: const Text('TODAY'),
                ),
              ]),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('train_moved_mark_$wed')),
          findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('name'))).width,
          greaterThan(40));
    });
  });

  group('week_rows.dart wiring (source pin, presence only)', () {
    final src = File('lib/features/train/screens/train/week_rows.dart')
        .readAsStringSync();
    test('the name row carries the mark; no MOVED chip anywhere in lib', () {
      expect(src, contains('DaySwapMovedMark(date: istDateStr(day.date!))'));
      expect(src, contains('Flexible('));
      expect(src, isNot(contains('movedTag')));
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        expect(f.readAsStringSync(), isNot(contains("'⇄ MOVED'")),
            reason: f.path);
      }
    });
  });
}
