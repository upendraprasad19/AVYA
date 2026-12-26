// Regression for diagnose 9a4e2b (number-field 3a-1, found 2026-12-14): the
// Home weight sheet logged a weight outside 20..300 kg. `onChanged` copied
// ANY parse into `_weight`, and `_save` only refused to overwrite it, so
// typing "7" and SAVE reached `logWeight(7.0)` (the notifier has no range
// check). Now SAVE is disabled outside 20..300, `_save` re-checks, and the
// weight is read from the field's text. BEHAVIOURAL: a stub notifier records
// what would be logged.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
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

  group('the weight sheet logs only 20..300 kg', () {
    late Directory dir;
    late List<double> logged;

    setUp(() async {
      dir = await setUpHiveForTests();
      logged = <double>[];
    });

    tearDown(() async {
      await tearDownHiveForTests(dir);
    });

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // The fixed 160 px weight row overflows under the test font (Ahem) for
      // a value of four glyphs or more, as it always has
      // (weight_sheet_measurements_link_test's control); not this test's
      // subject, so the overflow report is captured, not thrown.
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

    Finder save() => find.ancestor(
        of: find.text('SAVE'), matching: find.byType(ElevatedButton));
    bool saveEnabled(WidgetTester t) =>
        t.widget<ElevatedButton>(save()).onPressed != null;
    Color? unitColor(WidgetTester t) =>
        t.widget<Text>(find.byKey(const Key('weight_sheet_unit'))).style?.color;

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }

    testWidgets('"7": SAVE disabled, the KG label warns, a tap logs nothing',
        (tester) async {
      await open(tester);
      await type(tester, '7');
      expect(saveEnabled(tester), isFalse);
      expect(unitColor(tester), AppColors.warn);
      await tester.tap(save(), warnIfMissed: false);
      await tester.pump();
      expect(logged, isEmpty);
    });

    testWidgets('_save itself refuses "7" (called past the disabled button)',
        (tester) async {
      await open(tester);
      await type(tester, '7');
      final state = tester.state(find.byType(WeightLogSheet)) as dynamic;
      // The state class is private: reach its test entry dynamically.
      // ignore: avoid_dynamic_calls
      await (state.saveForTest() as Future<void>);
      await tester.pump();
      expect(logged, isEmpty);
    });

    testWidgets('the edges: 19.9 and 300.5 refused, 20 and 300 accepted',
        (tester) async {
      await open(tester);
      for (final t in ['19.9', '300.5']) {
        await type(tester, t);
        expect(saveEnabled(tester), isFalse, reason: t);
      }
      for (final t in ['20', '300']) {
        await type(tester, t);
        expect(saveEnabled(tester), isTrue, reason: t);
        expect(unitColor(tester), AppColors.textMute, reason: t);
      }
    });

    testWidgets('an empty field: SAVE disabled, the KG label not warned',
        (tester) async {
      await open(tester);
      await type(tester, '');
      expect(saveEnabled(tester), isFalse);
      expect(unitColor(tester), AppColors.textMute);
    });

    testWidgets('a typed 72.5 is what SAVE logs (read from the field, never '
        'a stale copy)', (tester) async {
      await open(tester);
      await type(tester, '7');
      await type(tester, '72.5');
      expect(saveEnabled(tester), isTrue);
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(logged, [72.5]);
    });
  });
}
