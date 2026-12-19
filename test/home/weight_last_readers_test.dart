// HARNESS NOTE (GoogleFonts pitfall, root CLAUDE.md section 4.9): the FIRST test is a typography
// warmup that runs before any path_provider mock is installed. Harness copied from
// weight_sheet_target_snackbar_test.dart. The sheet is only OPENED, never saved (a Save leaves a
// Hive close hanging into the next test).
@Timeout(Duration(minutes: 4))
library;

// OI-538 Landing 3b B-pass (seat C F1, diagnose c7d4e2): the weight sheet's "LAST:" line and the
// stat snapshot's `weight_kg` are the latest entry of the ONE weigh-in list (`weightEntriesOf`),
// the weight Home's chart and the coach show. Before: the sheet kept the first row in box order on
// a tie and took a weight of 0; the snapshot took the row WRITTEN last (`created_at`), so a weight
// back-dated to an earlier day became "latest".
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/stat_snapshot_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/weight_log_sheet.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';

import '../helpers/flutter_error_capture.dart';
import '../helpers/hive_test_setup.dart';

Map<String, dynamic> _row(
  String date,
  num kg, {
  int updatedAtMs = 0,
  String createdAt = '',
}) => {
  'type': 'weight_log',
  'date': date,
  'weight_kg': kg,
  'updated_at_ms': updatedAtMs,
  'created_at': createdAt,
};

void main() {
  testWidgets('typography warmup - GoogleFonts caches before any Hive mock', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('a', style: AppTypography.body),
              Text('b', style: AppTypography.bodyS),
              Text('c', style: AppTypography.titleS),
              Text('d', style: AppTypography.mono),
              Text('e', style: AppTypography.monoXs),
              Text('f', style: AppTypography.display),
              Text('g', style: AppTypography.label),
              Text('h', style: AppTypography.numeric),
              Text('i', style: AppTypography.buttonLabel),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsOneWidget);
  });

  group('the last weight', () {
    late Directory dir;
    late FlutterErrorCapture errors;

    setUp(() async {
      dir = await setUpHiveForTests();
      errors = FlutterErrorCapture();
    });

    tearDown(() async {
      errors.stop();
      await tearDownHiveForTests(dir);
    });

    Future<void> seed(Map<String, Map<String, dynamic>> rows) async {
      for (final e in rows.entries) {
        await HiveService.instance.healthBox.put(e.key, e.value);
      }
    }

    Future<String> lastLine(WidgetTester tester) async {
      errors.start();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            authUserIdTokenProvider.overrideWithValue(kTestUserId),
            measurementsEnabledProvider.overrideWithValue(false),
          ],
          child: const MaterialApp(home: Scaffold(body: WeightLogSheet())),
        ),
      );
      await tester.pump();
      errors.stop();
      final texts = tester
          .widgetList<Text>(find.textContaining('LAST:'))
          .map((t) => t.data ?? '')
          .toList();
      expect(texts, hasLength(1));
      return texts.single;
    }

    testWidgets('sheet: of two weigh-ins on one day, the one written later', (
      tester,
    ) async {
      await tester.runAsync(
        () => seed({
          // Box order puts w1 first; it was written earlier.
          'weight_w1': _row('2026-11-25', 76, updatedAtMs: 1000),
          'weight_w2': _row('2026-11-25', 74, updatedAtMs: 2000),
          'weight_w0': _row('2026-11-20', 78, updatedAtMs: 3000),
        }),
      );
      expect(await lastLine(tester), 'LAST: 74.0 KG · NOV 25');
      expect(StatSnapshotService.instance.latestWeightForTest(), 74.0);
    });

    testWidgets('sheet: a weight of 0 on a later day is not a weigh-in', (
      tester,
    ) async {
      await tester.runAsync(
        () => seed({
          'weight_2026-11-25': _row('2026-11-25', 74.5),
          'weight_2026-11-26': _row('2026-11-26', 0),
        }),
      );
      expect(await lastLine(tester), 'LAST: 74.5 KG · NOV 25');
    });

    Future<void> profileWeight(double kg) =>
        HiveService.instance.userBox.put('profile', {'current_weight_kg': kg});

    testWidgets(
      'sheet: a weigh-in wins over the profile weight (delta seat F2)',
      (tester) async {
        await tester.runAsync(() async {
          await profileWeight(90);
          await seed({'weight_2026-11-25': _row('2026-11-25', 74)});
        });
        expect(await lastLine(tester), 'LAST: 74.0 KG \u00B7 NOV 25');
      },
    );

    testWidgets('sheet: with no weigh-in, the profile weight and no date', (
      tester,
    ) async {
      await tester.runAsync(() => profileWeight(90));
      expect(await lastLine(tester), 'LAST: 90.0 KG');
    });

    testWidgets(
      'stat snapshot: a weight back-dated to an earlier day is not the latest',
      (tester) async {
        await tester.runAsync(
          () => seed({
            'weight_2026-11-25': _row(
              '2026-11-25',
              74,
              createdAt: '2026-11-25T03:00:00Z',
            ),
            // Logged on the 27th for the 20th.
            'weight_2026-11-20': _row(
              '2026-11-20',
              79,
              createdAt: '2026-11-27T03:00:00Z',
            ),
          }),
        );
        expect(StatSnapshotService.instance.latestWeightForTest(), 74.0);
        expect(await lastLine(tester), 'LAST: 74.0 KG · NOV 25');
      },
    );
  });
}
