// The weight sheet's field (number-field 3a-1, founder 2026-12-14): your
// last weight is SELECTED when the sheet opens (one keystroke replaces it);
// with no weigh-in the field is EMPTY (no made-up 70.0); the +/- steppers
// start from what is in the field, else the last weight, else 70.0.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/weight_log_sheet.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart';

import '../helpers/flutter_error_capture.dart';
import '../helpers/hive_test_setup.dart';

class _RecordingWeightLog extends WeightLogNotifier {
  _RecordingWeightLog(this.logged);
  final List<double> logged;

  @override
  Future<WeightLogResult> logWeight(double weightKg) async {
    logged.add(weightKg);
    return const WeightLogResult(wrote: true, targetsMoved: false);
  }
}

void main() {
  testWidgets('typography warmup - GoogleFonts caches before any Hive mock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            for (final s in <TextStyle>[
              AppTypography.display, AppTypography.h1, AppTypography.h2,
              AppTypography.h3, AppTypography.body, AppTypography.bodySm,
              AppTypography.mono, AppTypography.monoXs, AppTypography.numeric,
              AppTypography.buttonLabel, AppTypography.titleS,
              AppTypography.bodyS, AppTypography.label, AppTypography.micro,
            ])
              Text('a', style: s),
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsWidgets);
  });

  group('the weight sheet field', () {
    late Directory dir;
    late List<double> logged;

    setUp(() async {
      dir = await setUpHiveForTests();
      logged = <double>[];
    });

    tearDown(() async {
      await tearDownHiveForTests(dir);
    });

    Future<void> seedWeight(WidgetTester tester, String date, double kg) =>
        tester.runAsync(() => HiveService.instance.healthBox.put(
            'weight_$date', {'type': 'weight_log', 'weight_kg': kg, 'date': date}));

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final errors = FlutterErrorCapture()..start();
      addTearDown(errors.stop);
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          authUserIdTokenProvider.overrideWithValue(kTestUserId),
          measurementsEnabledProvider.overrideWithValue(false),
          weightLogNotifierProvider
              .overrideWith(() => _RecordingWeightLog(logged)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: ctx,
                  backgroundColor: Colors.transparent,
                  isScrollControlled: true,
                  builder: (_) => const WeightLogSheet(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    TextEditingController field(WidgetTester t) =>
        t.widget<TextField>(find.byType(TextField)).controller!;

    testWidgets('the last weight is selected when the sheet opens; one '
        'keystroke replaces it', (tester) async {
      await seedWeight(tester, '2026-11-18', 80.4);
      await open(tester);
      final c = field(tester);
      expect(c.text, '80.4');
      expect(c.selection,
          const TextSelection(baseOffset: 0, extentOffset: 4));
      tester.testTextInput.updateEditingValue(const TextEditingValue(
          text: '7', selection: TextSelection.collapsed(offset: 1)));
      await tester.pump();
      expect(field(tester).text, '7');
    });

    testWidgets('no weigh-in: the field is empty; + starts from 70.0',
        (tester) async {
      await open(tester);
      expect(field(tester).text, isEmpty);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(field(tester).text, '70.1');
    });

    testWidgets('the steppers start from the field: typed 72.5 then + is '
        '72.6; cleared then + falls back to the last weight', (tester) async {
      await seedWeight(tester, '2026-11-18', 80.0);
      await open(tester);
      await tester.enterText(find.byType(TextField), '72.5');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(field(tester).text, '72.6');
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(field(tester).text, '79.9',
          reason: 'an emptied field steps from the last weight, never from '
              'the 72.6 that was cleared');
    });
  });
}
