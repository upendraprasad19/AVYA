// Regression for diagnose 3f8d1c (founder report 2026-12-14, number-field
// programme 3a-0): the water target could not be typed. The edit-target
// sheet clamped EVERY keystroke into 2500..4000 and rewrote the field, so a
// "3" became "2500" at once. BEHAVIOURAL, through the public door (Home's
// water sheet -> EDIT TARGET -> the target sheet) on real Hive.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/water_quick_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/hive_test_setup.dart';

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
              AppTypography.buttonLabel, AppTypography.displayItalicAccent,
              AppTypography.displayXL, AppTypography.displayL,
              AppTypography.displayM, AppTypography.titleL,
              AppTypography.titleM, AppTypography.titleS, AppTypography.bodyL,
              AppTypography.bodyM, AppTypography.bodyS, AppTypography.label,
              AppTypography.micro,
            ])
              Text('a', style: s),
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsWidgets);
  });

  group('the water target can be typed', () {
    late Directory dir;

    setUp(() async {
      dir = await setUpHiveForTests();
    });

    tearDown(() async {
      await tearDownHiveForTests(dir);
    });

    Future<void> openTargetSheet(WidgetTester tester,
        {Map<String, dynamic>? profile, int? own}) async {
      if (profile != null || own != null) {
        await tester.runAsync(() async {
          await HiveService.instance.userBox.put('profile', profile ?? {});
          await WaterTargetService.instance.setUserOverride(own);
        });
      }
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // A Save leaves Hive's box watchers waiting in the fake zone; close the
      // session HERE, with real time between pumps, or the next test's
      // closeAll hangs (memory: testwidgets save leaves hive close hang).
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        var closed = false;
        final closing =
            HiveUserSession.closeAll().whenComplete(() => closed = true);
        for (var i = 0; i < 80 && !closed; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)));
          await tester.pump();
        }
        await closing;
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [authUserIdTokenProvider.overrideWithValue(kTestUserId)],
        child: const MaterialApp(home: Scaffold(body: WaterQuickSheet())),
      ));
      await tester.pump();
      await tester.tap(find.text('EDIT TARGET'));
      await tester.pumpAndSettle();
      expect(find.text('SET WATER TARGET'), findsOneWidget);
    }

    Finder field() => find.descendant(
        of: find.byType(WardNumberInput), matching: find.byType(TextField));
    String text(WidgetTester t) => t.widget<TextField>(field()).controller!.text;
    bool saveEnabled(WidgetTester t) => t
        .widget<WardButton>(find.widgetWithText(WardButton, 'SAVE TARGET'))
        .onPressed != null;
    Color? rangeColor(WidgetTester t) => t
        .widget<Text>(find.byKey(const Key('water_target_range_line')))
        .style
        ?.color;

    /// SAVE pops the sheet and the Home sheet writes the override to Hive.
    /// That write is real disk I/O: let the real event loop run between
    /// pumps until the confirmation snackbar shows (bounded).
    Future<void> tapSaveAndLetItWrite(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(WardButton, 'SAVE TARGET'));
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Target updated ✓').evaluate().isNotEmpty) break;
      }
      expect(find.text('Target updated ✓'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    }

    testWidgets("the sheet starts without what today's steps add", (tester) async {
      await tester.runAsync(() => HiveService.instance.healthBox.put(
          'step_${istTodayStr()}',
          {'type': 'step_log', 'date': istTodayStr(), 'steps': 12000}));
      await openTargetSheet(tester,
          profile: {'current_weight_kg': 75.0, 'gender': 'male'});
      expect(find.text('12,000 steps today: 300 ml more.'), findsOneWidget);
      expect(text(tester), '3000');
      expect(
          find.text('Your own target counts every day, training or rest. The '
              "300 ml for today's steps are not in it."),
          findsOneWidget);
    });

    testWidgets('at the ceiling it starts without what the steps really add',
        (tester) async {
      final day = istTodayStr();
      await tester.runAsync(() async {
        await HiveService.instance.healthBox.put(
            'step_$day', {'type': 'step_log', 'date': day, 'steps': 26000});
        await HiveService.instance.workoutBox.put('schedule_$day',
            {'type': 'workout', 'status': 'planned', 'date': day});
      });
      await openTargetSheet(tester, profile: {
        'current_weight_kg': 95.0,
        'gender': 'male',
        'lifestyle_activity': 'very_active_job',
      });
      expect(text(tester), '4900');
      expect(find.textContaining('The 100 ml for'), findsOneWidget);
    });

    testWidgets('on a low phone with the keyboard up the sheet scrolls: SAVE '
        'and RESET are reached', (tester) async {
      await openTargetSheet(tester, own: 3000);
      tester.view.physicalSize = const Size(390, 568);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in ['SAVE TARGET', 'Reset to recommended']) {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.text(label)).bottom,
            lessThanOrEqualTo(568 - 280),
            reason: '$label is above the keyboard');
      }
    });

    testWidgets('3, 30, 300, 3000 show exactly as typed; SAVE stores 3000',
        (tester) async {
      await openTargetSheet(tester);
      for (final typed in ['3', '30', '300', '3000']) {
        await tester.enterText(field(), typed);
        await tester.pump();
        expect(text(tester), typed, reason: 'typing is never rewritten');
      }
      expect(saveEnabled(tester), isTrue);
      expect(rangeColor(tester), AppColors.textGhost);
      await tapSaveAndLetItWrite(tester);
      expect(WaterTargetService.instance.numbers().ownMl, 3000);
    });

    testWidgets('SAVE with the number the sheet opened with closes it and '
        'stores nothing: the target goes on following the weight (c8e4f1)',
        (tester) async {
      await openTargetSheet(tester);
      expect(saveEnabled(tester), isTrue);
      await tester.tap(find.widgetWithText(WardButton, 'SAVE TARGET'));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('SET WATER TARGET'), findsNothing);
      expect(find.text('Target updated ✓'), findsNothing);
      expect(WaterTargetService.instance.numbers().ownMl, isNull);
    });

    testWidgets('the same number, stepped back to, is one the user chose',
        (tester) async {
      await openTargetSheet(tester);
      final opened = text(tester);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(text(tester), opened);
      await tapSaveAndLetItWrite(tester);
      expect(WaterTargetService.instance.numbers().ownMl, int.parse(opened));
    });

    testWidgets('below the range: shown as typed, SAVE disabled, the range '
        'line in the warn colour', (tester) async {
      await openTargetSheet(tester);
      await tester.enterText(field(), '300');
      await tester.pump();
      expect(text(tester), '300');
      expect(saveEnabled(tester), isFalse);
      expect(rangeColor(tester), AppColors.warn);
    });

    testWidgets('9999: shown as typed, SAVE and + disabled; - gives 4900, '
        'which SAVE stores', (tester) async {
      await openTargetSheet(tester);
      await tester.enterText(field(), '9999');
      await tester.pump();
      expect(text(tester), '9999');
      expect(saveEnabled(tester), isFalse);
      expect(rangeColor(tester), AppColors.warn);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(text(tester), '9999', reason: '+ is disabled at the ceiling');
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(text(tester), '4900',
          reason: 'the steppers start from the typed value, brought into range');
      expect(saveEnabled(tester), isTrue);
      await tapSaveAndLetItWrite(tester);
      expect(WaterTargetService.instance.numbers().ownMl, 4900);
    });

    testWidgets('the range edges: 2500 and 5000 save, 2499 and 5001 do not',
        (tester) async {
      await openTargetSheet(tester);
      for (final (typed, ok) in const [
        ('2499', false),
        ('2500', true),
        ('5000', true),
        ('5001', false),
      ]) {
        await tester.enterText(field(), typed);
        await tester.pump();
        expect(saveEnabled(tester), ok, reason: typed);
        expect(rangeColor(tester), ok ? AppColors.textGhost : AppColors.warn,
            reason: typed);
      }
    });

    testWidgets('a woman can set 2.0 L, and has it on screen', (tester) async {
      await openTargetSheet(tester,
          profile: {'gender': 'female', 'current_weight_kg': 75});
      expect(text(tester), '2600');
      expect(find.text('2.0 – 5.0 L range'), findsOneWidget);
      await tester.enterText(field(), '1999');
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      await tester.enterText(field(), '2100');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(text(tester), '2000');
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(text(tester), '2000', reason: '- is disabled at the minimum');
      await tapSaveAndLetItWrite(tester);
      expect(WaterTargetService.instance.numbers().ownMl, 2000);
      expect(find.textContaining(' / 2,000 ML', findRichText: true),
          findsOneWidget);
    });

    testWidgets("a man's range starts at 2.5 L; an own number under it stays "
        'until he sets another or none', (tester) async {
      await openTargetSheet(tester,
          profile: {'gender': 'male', 'current_weight_kg': 75}, own: 2200);
      expect(text(tester), '2200');
      expect(find.text('2.5 – 5.0 L range'), findsOneWidget);
      expect(rangeColor(tester), AppColors.warn);
      expect(saveEnabled(tester), isFalse);
      expect(find.text('Your own target counts every day, training or rest.'),
          findsOneWidget);
      await tester.tap(find.text('Reset to recommended'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(WaterTargetService.instance.numbers().ownMl, isNull);
      expect(find.textContaining(' / 3,000 ML', findRichText: true),
          findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('cleared after an in-range value: + steps from that value',
        (tester) async {
      await openTargetSheet(tester);
      // A value no default could be, so the fallback is provably the typed
      // one and not the target the sheet opened with.
      final opened = text(tester);
      final typed = opened == '3700' ? '3300' : '3700';
      await tester.enterText(field(), typed);
      await tester.pump();
      await tester.enterText(field(), '');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(text(tester), '${int.parse(typed) + 100}');
    });

    testWidgets('an empty field: SAVE disabled (it would save an unseen '
        'value), the range line not warned', (tester) async {
      await openTargetSheet(tester);
      await tester.enterText(field(), '');
      await tester.pump();
      expect(saveEnabled(tester), isFalse);
      expect(rangeColor(tester), AppColors.textGhost);
    });
  });
}
