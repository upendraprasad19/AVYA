// AS1b3 (OI-711), T6a: the forecast sites that are pumped as widgets.
//
//  - The Reports line (`WeightProjectionLine` -> `OneForecastLine`) and the
//    Home / Reports weight card run on REAL Hive with the REAL
//    `goalForecastProvider` (the session is open here), so the chain stored
//    data -> provider -> widget is whole.
//  - The photo viewer runs in its own harness, which opens no Hive session
//    (the real provider would answer null there): the provider is overridden
//    with the fixture state's view, so the case proves "the viewer draws what
//    the provider gives". That the provider gives that view from stored data
//    is test/contracts/goal_forecast_provider_behavioral_test.dart.
//
// Every case runs with the switch OFF as well: the legacy text, and the
// provider never created.
// Plan docs/plans/athlete-state-as1b3.md.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/home_weight_trend_card.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast_view.dart';
import 'package:icanbefitter/features/profile/services/one_forecast_flag.dart';
import 'package:icanbefitter/features/profile/widgets/one_forecast_line.dart';
import 'package:icanbefitter/features/profile/widgets/report_weight_trend_card.dart';
import 'package:icanbefitter/features/profile/widgets/weight_projection_callout.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/photo_timeline_harness.dart';

const _reachedFooter = "You've reached your goal weight!";

void main() {
  setUp(() {
    // A leak from an earlier test would silently turn a later one ON.
    expect(OneForecastFlag.debugOverride, isNull);
  });

  // GoogleFonts must cache every family the cards draw BEFORE the Hive setup
  // mocks path_provider (root CLAUDE.md 4.9).
  testWidgets('typography warmup - GoogleFonts caches before any Hive mock',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('a', style: AppTypography.body),
          Text('b', style: AppTypography.bodySm),
          Text('b5', style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w500)),
          Text('b6', style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w600)),
          Text('c', style: AppTypography.h3),
          Text('d', style: AppTypography.mono),
          Text('e', style: AppTypography.monoXs),
          Text('f', style: AppTypography.display),
          Text('g', style: AppTypography.numeric),
          const WeightTrendChart(entries: []),
          const WeightTrendChart(entries: [
            WeightTrendPoint(date: '2026-06-10', weight: 80),
            WeightTrendPoint(date: '2026-06-20', weight: 78),
          ], targetWeight: 75),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsOneWidget);
  });

  group('on real Hive, the real provider', () {
    late Directory tmp;

    setUp(() async {
      tmp = await setUpHiveForTests();
      setTestClockTo(kOneForecastNow);
      ProgressPhotoRepository.debugIndexUserIdOverride =
          () => HiveUserSession.currentOwnerFullId;
      ProgressPhotoRepository.debugIndexRowsOverride =
          () => Future.error(StateError('offline'));
    });

    tearDown(() async {
      ProgressPhotoRepository.debugIndexRowsOverride = null;
      ProgressPhotoRepository.debugIndexUserIdOverride = null;
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    // Real disk writes run outside the fake-async zone (root CLAUDE.md 4.9).
    Future<void> seed(WidgetTester tester, OneForecastState s,
            {Map<String, Map<String, dynamic>>? rows}) =>
        tester.runAsync(() async {
          final hive = HiveService.instance;
          await hive.healthBox.clear();
          await hive.healthBox.putAll(rows ?? s.healthRows);
          await hive.userBox.put('profile', s.profile);
        });

    Future<ProviderContainer> pump(WidgetTester tester, Widget child,
        {List<Object> overrides = const []}) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
        ...overrides.cast(),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ));
      await tester.pump();
      await tester.pump();
      return container;
    }

    Finder lineText() => find.descendant(
        of: find.byType(OneForecastLine), matching: find.byType(Text));
    Icon lineIcon(WidgetTester tester) => tester.widget<Icon>(find.descendant(
        of: find.byType(OneForecastLine), matching: find.byType(Icon)));

    // ── S4: the Reports line ────────────────────────────────────────────
    group('WeightProjectionLine', () {
      // Two windows of the same history, and a clock of its own: the legacy
      // callout reads all three; the forecast line reads none of them.
      List<Map<String, dynamic>> window(List<(String, double)> ins) =>
          [for (final (d, kg) in ins) {'date': d, 'weight_kg': kg}];

      testWidgets('ON: every kind draws its sentence in its look, and the '
          'line ignores the window and the clock it is handed', (tester) async {
        useOneForecast(true);
        final looks = <ForecastKind, (IconData, Color, Color)>{
          ForecastKind.planOnly:
              (Icons.trending_down, AppColors.green, AppColors.ok),
          ForecastKind.onTrack:
              (Icons.trending_down, AppColors.green, AppColors.ok),
          ForecastKind.behind:
              (Icons.trending_flat, AppColors.textDim, AppColors.textDim),
          ForecastKind.notMoving:
              (Icons.trending_flat, AppColors.textDim, AppColors.textDim),
          ForecastKind.reached:
              (Icons.check_circle, AppColors.green, AppColors.ok),
          ForecastKind.maintainOnTarget:
              (Icons.check_circle, AppColors.green, AppColors.ok),
          ForecastKind.maintainOffTarget:
              (Icons.warning_amber, AppColors.orange, AppColors.warn),
        };
        final seen = <ForecastKind>{};
        for (final s in kOneForecastStates) {
          await seed(tester, s);
          for (final entries in [
            window(s.ins),
            window(s.ins.take(1).toList()),
            const <Map<String, dynamic>>[],
          ]) {
            final c = await pump(
              tester,
              WeightProjectionLine(
                profile: s.profile,
                entries: entries,
                now: DateTime.utc(2031, 1, 1),
              ),
            );
            expect(find.text(s.sentence), findsOneWidget,
                reason: '${s.name} ${entries.length}');
            expect(lineText(), findsOneWidget);
            final (icon, iconColor, textColor) = looks[s.kind]!;
            expect(lineIcon(tester).icon, icon, reason: s.name);
            expect(lineIcon(tester).color, iconColor, reason: s.name);
            expect(tester.widget<Text>(lineText()).style?.color, textColor,
                reason: s.name);
            // The whole look of the one new line (code review, delta note
            // n3): the body-small style, bold only for "reached", and a
            // sentence that wraps (no line cap, no centring).
            final line = tester.widget<Text>(lineText());
            expect(
                line.style,
                AppTypography.bodySm.copyWith(
                    fontWeight: s.kind == ForecastKind.reached
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: textColor),
                reason: s.name);
            expect(line.maxLines, isNull);
            expect(line.textAlign, isNull);
            expect(line.overflow, isNull);
            expect(line.softWrap, isNull);
            // No legacy callout under it.
            expect(find.byType(WeightProjectionCallout), findsNothing);
            expect(find.textContaining('At current rate'), findsNothing);
            expect(find.textContaining('Adjust your'), findsNothing);
            expect(c.exists(goalForecastProvider), isTrue);
            expect(tester.takeException(), isNull);
          }
          seen.add(s.kind);
        }
        // Every kind with a sentence was drawn at least once.
        expect(seen, {...ForecastKind.values}..remove(ForecastKind.none));
      });

      testWidgets('ON: no sentence (an empty profile) draws nothing',
          (tester) async {
        useOneForecast(true);
        await tester.runAsync(() async {
          await HiveService.instance.healthBox.clear();
          await HiveService.instance.userBox.put('profile', <String, dynamic>{});
        });
        await pump(
            tester,
            WeightProjectionLine(
                profile: kOnTrackState.profile,
                entries: window(kOnTrackState.ins)));
        expect(find.byType(OneForecastLine), findsOneWidget);
        expect(lineText(), findsNothing);
        expect(find.byType(Icon), findsNothing);
        // Nothing to draw takes no room: the legacy line is a zero-height box
        // there too, so the card's spacing is the same with the switch on.
        expect(tester.getSize(find.byType(OneForecastLine)).height, 0);
      });

      testWidgets('ON: no view (signed out of the forecast) draws nothing and '
          'takes no room, whatever the arguments say', (tester) async {
        useOneForecast(true);
        await seed(tester, kOnTrackState);
        await pump(
            tester,
            WeightProjectionLine(
                profile: kOnTrackState.profile,
                entries: window(kOnTrackState.ins)),
            overrides: [goalForecastProvider.overrideWithValue(null)]);
        expect(find.byType(OneForecastLine), findsOneWidget);
        expect(lineText(), findsNothing);
        expect(find.byType(Icon), findsNothing);
        expect(find.byType(WeightProjectionCallout), findsNothing);
        expect(tester.getSize(find.byType(OneForecastLine)).height, 0);
      });

      testWidgets('OFF: the legacy callout, from the window it is handed, and '
          'the provider is never created', (tester) async {
        final s = kOnTrackState;
        await seed(tester, s);
        final c = await pump(
          tester,
          WeightProjectionLine(
            profile: s.profile,
            entries: window(s.ins),
            now: kOneForecastNow,
          ),
        );
        expect(find.byType(OneForecastLine), findsNothing);
        expect(find.byType(WeightProjectionCallout), findsOneWidget);
        // 84.0 on 26 May to 81.2 on 21 June: 2.8 kg in 26 days (0.754 a
        // week); 11.2 kg to go = 14.9 -> 15 weeks, 105 days after 21 June.
        expect(
            find.text("At current rate, you'll reach 70kg in ~15 weeks "
                '(around Oct 2026)'),
            findsOneWidget);
        expect(find.text(s.sentence), findsNothing);
        expect(c.exists(goalForecastProvider), isFalse);
      });
    });

    // ── S4 in its card, and the "footer wins" rule ───────────────────────
    group('ReportWeightTrendCard', () {
      Future<void> chip(WidgetTester tester, String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.pump();
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump();
      }

      testWidgets('ON: the same sentence under every range chip',
          (tester) async {
        useOneForecast(true);
        final s = kOnTrackState;
        await seed(tester, s);
        await pump(tester, ReportWeightTrendCard(profile: s.profile));
        for (final label in ['3M', '1W', '1M', 'All', '6M', '1Y']) {
          await chip(tester, label);
          expect(find.text(s.sentence), findsOneWidget, reason: label);
          expect(find.textContaining('At current rate'), findsNothing,
              reason: label);
          expect(tester.takeException(), isNull, reason: label);
        }
      });

      testWidgets('ON, reached: the sentence once, and no second "reached" '
          'row from the chart (a footer replaces it)', (tester) async {
        useOneForecast(true);
        await seed(tester, kReachedState);
        await pump(tester, ReportWeightTrendCard(profile: kReachedState.profile));
        expect(find.text(_reachedFooter), findsOneWidget);
        expect(
            find.descendant(
                of: find.byType(OneForecastLine),
                matching: find.text(_reachedFooter)),
            findsOneWidget);
      });

      testWidgets('OFF: the legacy sentence follows the chip, and the '
          'provider is never created', (tester) async {
        final s = kOnTrackState;
        await seed(tester, s);
        final c =
            await pump(tester, ReportWeightTrendCard(profile: s.profile));
        expect(find.textContaining('At current rate'), findsOneWidget);
        expect(find.text(s.sentence), findsNothing);
        await chip(tester, '1W');
        // One week back from 21 June: 17 and 21 June only (81.9 -> 81.2).
        expect(find.textContaining('At current rate'), findsOneWidget);
        expect(find.byType(OneForecastLine), findsNothing);
        expect(c.exists(goalForecastProvider), isFalse);
      });
    });

    // ── N1: the Home chart footer ───────────────────────────────────────
    group('HomeWeightTrendCard footer', () {
      Future<ProviderContainer> home(WidgetTester tester, OneForecastState s,
              {List<Object> overrides = const []}) =>
          pump(tester, HomeWeightTrendCard(targetWeight: s.targetKg),
              overrides: overrides);

      testWidgets('OFF: the chart\'s own rule (the latest weigh-in of any '
          'age), and the provider is never created', (tester) async {
        // Each of these has a latest weigh-in within 0.5 kg of the target.
        for (final s in [
          kReachedState,
          kStaleWeighInState,
          kMaintainOnState,
          kMaintainStaleState,
        ]) {
          await seed(tester, s);
          final c = await home(tester, s);
          expect(find.text(_reachedFooter), findsOneWidget, reason: s.name);
          expect(c.exists(goalForecastProvider), isFalse, reason: s.name);
        }
        for (final s in [kPlanOnlyState, kMaintainOffState]) {
          await seed(tester, s);
          await home(tester, s);
          expect(find.text(_reachedFooter), findsNothing, reason: s.name);
        }
      });

      testWidgets('ON, a Cut: the row follows the forecast', (tester) async {
        useOneForecast(true);
        await seed(tester, kReachedState);
        final c = await home(tester, kReachedState);
        expect(find.text(_reachedFooter), findsOneWidget);
        expect(c.exists(goalForecastProvider), isTrue);

        // The old weigh-in says reached; the forecast reads the profile
        // weight (78) and gives a plan date: no row.
        await seed(tester, kStaleWeighInState);
        await home(tester, kStaleWeighInState);
        expect(find.text(_reachedFooter), findsNothing);

        await seed(tester, kPlanOnlyState);
        await home(tester, kPlanOnlyState);
        expect(find.text(_reachedFooter), findsNothing);
      });

      testWidgets('ON, a Cut: the forecast says reached where the chart\'s '
          'own rule does not (a weigh-in dated after today)', (tester) async {
        // 70.3 yesterday, 80.0 dated tomorrow. The chart reads the last row
        // (80: not reached); the forecast skips the future one (70.3).
        final rows = {
          ...kReachedState.healthRows,
          'weight_2026-06-22': <String, dynamic>{
            'type': 'weight_log',
            'date': '2026-06-22',
            'weight_kg': 80.0,
          },
        };
        await seed(tester, kReachedState, rows: rows);
        await home(tester, kReachedState);
        expect(find.text(_reachedFooter), findsNothing, reason: 'OFF');

        useOneForecast(true);
        await home(tester, kReachedState);
        expect(find.text(_reachedFooter), findsOneWidget, reason: 'ON');
      });

      testWidgets('ON, Maintain on target: the chart\'s own rule decides, as '
          'before', (tester) async {
        useOneForecast(true);
        // 0.4 kg from the target: inside the chart's 0.5 kg rule.
        await seed(tester, kMaintainOnState);
        await home(tester, kMaintainOnState);
        expect(find.text(_reachedFooter), findsOneWidget);
        // 2.0 kg from the target: still "on target" for the forecast (3 kg
        // window), outside the chart's rule: no row.
        await seed(tester, kMaintainOnState, rows: {
          'weight_2026-06-20': <String, dynamic>{
            'type': 'weight_log',
            'date': '2026-06-20',
            'weight_kg': 77.0,
          },
        });
        final c = await home(tester, kMaintainOnState);
        expect(c.read(goalForecastProvider)!.forecast.kind,
            ForecastKind.maintainOnTarget);
        expect(find.text(_reachedFooter), findsNothing);
      });

      testWidgets('ON, Maintain off target from a stale weigh-in: no row',
          (tester) async {
        useOneForecast(true);
        await seed(tester, kMaintainStaleState);
        final c = await home(tester, kMaintainStaleState);
        expect(c.read(goalForecastProvider)!.forecast.kind,
            ForecastKind.maintainOffTarget);
        expect(find.text(_reachedFooter), findsNothing);
      });

      testWidgets('ON, no view (signed out of the forecast): the chart\'s own '
          'rule', (tester) async {
        useOneForecast(true);
        await seed(tester, kStaleWeighInState);
        await home(tester, kStaleWeighInState,
            overrides: [goalForecastProvider.overrideWithValue(null)]);
        expect(find.text(_reachedFooter), findsOneWidget);
      });

      testWidgets('the dev toggle\'s weigh-in invalidate makes the open card '
          're-read the switch', (tester) async {
        await seed(tester, kStaleWeighInState);
        final c = await home(tester, kStaleWeighInState);
        expect(find.text(_reachedFooter), findsOneWidget, reason: 'OFF');
        // The toggle's steps, the weigh-in half: the flag, then the invalidate.
        useOneForecast(true);
        await tester.pump();
        expect(find.text(_reachedFooter), findsOneWidget,
            reason: 'nothing has rebuilt the card yet');
        c.invalidate(weightHistoryProvider);
        // Riverpod flushes an invalidate on a zero-duration timer: the fake
        // clock has to move for it to run.
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text(_reachedFooter), findsNothing, reason: 'ON');
      });
    });
  });

  // ── S6: the photo viewer (its own harness, the provider overridden) ────
  group('the photo viewer', () {
    const weighIns = [
      WeightEntryData(date: '2026-12-01', weight: 80.0),
      WeightEntryData(date: '2026-12-02', weight: 79.5),
      WeightEntryData(date: '2026-12-05', weight: 79.0),
      WeightEntryData(date: '2026-12-08', weight: 78.0),
    ];
    const cut = {'primary_goal': 'lose_fat', 'target_weight_kg': 70.0};
    final all = [ptP1, ptP2, ptP3, ptP4];
    const prediction = Key('photo_viewer_prediction');
    final tapArea = find.byKey(const Key('photo_viewer_image_tap'));

    Future<PtHarness> open(WidgetTester tester,
        {OneForecastState? state,
        bool noView = false,
        Size size = const Size(360, 800),
        List<WeightEntryData> w = weighIns}) async {
      // A second open in one test starts from an empty tree (the first
      // viewer's route would otherwise still be on the navigator).
      await tester.pumpWidget(const SizedBox.shrink());
      return ptOpen(tester,
            photos: all,
            initial: 'p4',
            group: const ['p4'],
            weighIns: w,
            profile: cut,
            answer: ptPng,
            size: size,
            extraOverrides: [
            if (noView)
              goalForecastProvider.overrideWithValue(null)
            else if (state != null)
              goalForecastProvider.overrideWithValue(state.view),
          ]);
    }

    testWidgets('OFF: the Journey rule\'s line, and the provider is never '
        'created', (tester) async {
      final h = await open(tester, state: kOnTrackState);
      // 80.0 to 78.0 in 7 days: 2 kg a week; 8 kg to go.
      expect(ptText(tester, 'photo_viewer_prediction'),
          'At this rate: ~4 weeks to goal');
      expect(h.container.exists(goalForecastProvider), isFalse);
    });

    testWidgets('ON: the line is the forecast sentence', (tester) async {
      useOneForecast(true);
      for (final s in [kOnTrackState, kNotMovingState, kMaintainOffState]) {
        final h = await open(tester, state: s);
        expect(ptText(tester, 'photo_viewer_prediction'), s.sentence);
        expect(find.textContaining('At this rate'), findsNothing);
        expect(h.container.exists(goalForecastProvider), isTrue);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('ON: a forecast with no sentence draws no line, and the '
        'Journey rule does not come back as a second forecast', (tester) async {
      // The premise: for these weigh-ins the legacy rule HAS a line (the OFF
      // case above prints it).
      expect(
          journeyTrajectory(
            goal: 'lose_fat',
            target: 70.0,
            first: (DateTime.utc(2026, 12, 1), 80.0),
            last: (DateTime.utc(2026, 12, 8), 78.0),
          ).etaText,
          'At this rate: ~4 weeks to goal');
      useOneForecast(true);
      // No view at all (the provider's signed-out answer).
      final h = await open(tester, noView: true);
      expect(find.byKey(prediction), findsNothing);
      expect(find.textContaining('At this rate'), findsNothing);
      expect(h.container.exists(goalForecastProvider), isTrue);
      // A view of kind `none` (a profile with no goal and no target).
      final none = goalForecastViewOf(
          profile: const <String, dynamic>{},
          ins: const [],
          now: kOneForecastNow);
      expect(none.sentence, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: ptPng,
          size: const Size(360, 800),
          extraOverrides: [goalForecastProvider.overrideWithValue(none)]);
      expect(find.byKey(prediction), findsNothing);
      expect(find.textContaining('At this rate'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ON: no line with the photo alone, on a short screen, or with '
        'a single weigh-in (no graph is drawn)', (tester) async {
      useOneForecast(true);
      await open(tester, state: kOnTrackState);
      expect(find.byKey(prediction), findsOneWidget);
      await tester.tap(tapArea);
      await tester.pumpAndSettle();
      expect(find.byKey(prediction), findsNothing, reason: 'photo alone');

      await open(tester, state: kOnTrackState, size: const Size(700, 400));
      expect(find.byKey(prediction), findsNothing, reason: 'short screen');

      await open(tester,
          state: kOnTrackState,
          w: const [WeightEntryData(date: '2026-12-08', weight: 78.0)]);
      expect(find.byKey(prediction), findsNothing, reason: 'one weigh-in');
      expect(tester.takeException(), isNull);
    });

    testWidgets('ON: the longest sentence on the smallest screen that draws '
        'the graph (360 x 520): no overflow, and the photo keeps a floor',
        (tester) async {
      // OFF first: the height the photo has today.
      await open(tester, state: kLongestState, size: const Size(360, 520));
      final before = tester.getSize(tapArea).height;
      expect(before, greaterThanOrEqualTo(170));
      expect(before, _kPhotoOff,
          reason: 'the height the flip re-measures against (OI-711)');

      useOneForecast(true);
      await open(tester, state: kLongestState, size: const Size(360, 520));
      expect(ptText(tester, 'photo_viewer_prediction'), kLongestState.sentence);
      expect(tester.takeException(), isNull);
      final after = tester.getSize(tapArea).height;
      // The sentence wraps (4 lines in the test font, where a glyph is as
      // wide as the font size; 2 or 3 on a phone), and the photo gives up
      // that height and no more.
      expect(after, lessThan(before));
      expect(after, greaterThanOrEqualTo(_kPhotoFloor));
    });
  });
}

/// The photo's height at 360 x 520 with the longest sentence, in the test
/// font (the widest case: one glyph is one font size wide, so the sentence
/// takes four lines). Measured on the first run: 194 px with the switch off,
/// 155 px with it on. Recorded in OI-711 for the flip, which re-measures the
/// viewer's height rule for a wrapped sentence.
const double _kPhotoFloor = 155;

/// The photo's height on the same screen with the switch off.
const double _kPhotoOff = 194;
