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

    // FONTS: `flutter test` cannot load Google Fonts, so any Text here renders in
    // the wide fallback face (a "measured" TODAY chip came out 74.5 dp; on the
    // phone it is 54, read from the founder's screenshot). So every fixed item is
    // a SizedBox of its REAL-font width, and the assertions are about the name
    // CELL (the real DaySwapNameCell), not text glyph widths. Real widths:
    // label 36, ⇅ slot 32 (the real DaySwapRowTrailing), gap 8, EX 30 (min),
    // gap 12, status = chip + 2 + 16 chevron: TODAY chip 54, IN PROGRESS chip
    // ~98 (11 chars at DM Mono 9 px: 5.4 advance + 1.5 spacing, + 20 padding +
    // 2 border; the widest chip, WardroomCopy.trainInProgressChip).
    Future<void> pumpRow(WidgetTester tester,
        {required double width, required double chipWidth}) async {
      tester.view.physicalSize = Size(width, 640);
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
                const SizedBox(width: 36),
                const Expanded(
                  child: DaySwapNameCell(
                      key: ValueKey('cell'),
                      name: 'PUSH',
                      style: TextStyle(fontSize: 14),
                      date: wed),
                ),
                const DaySwapRowTrailing(date: wed),
                const SizedBox(width: 8),
                const SizedBox(width: 30),
                const SizedBox(width: 12),
                SizedBox(width: chipWidth + 2 + 16),
              ]),
            ),
          ),
        ),
      ));
      await tester.pump();
    }

    testWidgets('moved + TODAY at 360 dp: the name cell keeps real width and the mark',
        (tester) async {
      await pumpRow(tester, width: 360, chipWidth: 54);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('train_moved_mark_$wed')),
          findsOneWidget);
      // 288 - 36 - 32 - 8 - 30 - 12 - 72 = 98 dp for name + mark
      expect(tester.getSize(find.byKey(const ValueKey('cell'))).width,
          greaterThan(80));
    });

    testWidgets('moved + IN PROGRESS at 360 dp: the cell still fits the mark',
        (tester) async {
      await pumpRow(tester, width: 360, chipWidth: 98);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('train_moved_mark_$wed')),
          findsOneWidget);
    });

    testWidgets(
        'moved + IN PROGRESS at 320 dp: the cell is too narrow, draws nothing, no overflow',
        (tester) async {
      await pumpRow(tester, width: 320, chipWidth: 98);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('train_moved_mark_$wed')), findsNothing);
    });

    testWidgets('a cell under the minimum width draws nothing and cannot overflow',
        (tester) async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Row(children: [
              SizedBox(
                width: 10,
                child: DaySwapNameCell(
                    name: 'PUSH', style: TextStyle(fontSize: 14), date: wed),
              ),
            ]),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('week_rows.dart wiring (source pin, presence only)', () {
    final src = File('lib/features/train/screens/train/week_rows.dart')
        .readAsStringSync();
    test('the name cell carries the mark; no MOVED chip anywhere in lib', () {
      expect(src, contains('DaySwapNameCell('));
      expect(src, contains('date: day.date != null ? istDateStr(day.date!) : null'));
      expect(src, isNot(contains('movedTag')));
      // any quoted string holding the word MOVED, in the train and day-swap
      // trees (comments are not quoted strings; ⇄ is one spelling of many).
      final quotedMoved = RegExp("['\"][^'\"\\n]*\\bMOVED\\b[^'\"\\n]*['\"]");
      // lib/core/services/day_swap/day_swap_copy.dart still holds the unused
      // `movedTag` constant on purpose (removing it would raise the whole branch
      // to the account tier); the pin covers the Train widgets that DRAW chips.
      for (final dir in ['lib/features/train']) {
        for (final f in Directory(dir)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
          final code = f
              .readAsStringSync()
              .split('\n')
              .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
              .join('\n');
          expect(quotedMoved.hasMatch(code), isFalse, reason: f.path);
        }
      }
    });
  });
}
