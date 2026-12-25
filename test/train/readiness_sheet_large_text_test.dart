// OI-715: the readiness sheet's two rows that show a measured night (SLEEP /
// SYNCED, and the synced box with its hours) with large system text on a
// 320-wide phone.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/widgets/readiness_sheet.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';

void main() {
  testWidgets('typography warmup: GoogleFonts caches before any Hive mock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: Column(children: [
          for (final w in FontWeight.values) ...[
            Text('a', style: AppTypography.mono.copyWith(fontWeight: w)),
            Text('b', style: AppTypography.monoXs.copyWith(fontWeight: w)),
            Text('c', style: AppTypography.h3.copyWith(fontWeight: w)),
            Text('d', style: AppTypography.bodyS.copyWith(fontWeight: w)),
          ],
          Text('e', style: AppTypography.body),
        ])),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'large text on a 320-wide phone: the readiness sheet SLEEP row and synced box stay inside the screen (scale 1.3)',
      (tester) async {
    late Directory dir;
    dir = (await tester.runAsync(setUpHiveForTests))!;
    setTestClockTo(DateTime.utc(2031, 3, 5, 4, 30)); // 10:00 IST
    await tester.runAsync(() => HiveService.instance.healthBox.put(
        'sleep_log_${sleepRowDateFor(nowWall())}',
        {'sleep_hours': 7.5, 'date': sleepRowDateFor(nowWall())}));
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => unawaited(showReadinessSheet(context)),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    });
    final mine = reportsIn(reports, ['readiness_sheet.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    for (final w in [
      'SLEEP',
      '\u25C6 SYNCED',
      '7h 30m',
      'Already synced\n\u2014 nothing to tap',
    ]) {
      final f = find.text(w);
      expect(f, findsOneWidget, reason: '$w is still there');
      expect(tester.getBottomRight(f).dx, lessThanOrEqualTo(320), reason: w);
    }
    resetTestClock();
    await tester.pumpWidget(const SizedBox());
    // drain the Hive writes started in the fake-async zone, then close
    var closed = false;
    unawaited(tearDownHiveForTests(dir).whenComplete(() => closed = true));
    for (var i = 0; !closed && i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(closed, isTrue);
  });
}
