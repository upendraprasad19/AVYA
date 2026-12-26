// OI-711: the places that draw the ONE goal forecast and are pumped as widgets.
//
//  - The Reports line (`OneForecastLine`) and the Home / Reports weight card
//    run on REAL Hive with the REAL `goalForecastProvider` (the session is open
//    here), so the chain stored data -> provider -> widget is whole.
//  - The photo viewer runs in its own harness, which opens no Hive session
//    (the real provider would answer null there): the provider is overridden
//    with the fixture state's view, so the case proves "the viewer draws what
//    the provider gives". That the provider gives that view from stored data
//    is test/contracts/goal_forecast_provider_behavioral_test.dart.
// Plan docs/plans/flip-one-forecast.md.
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
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast_view.dart';
import 'package:icanbefitter/features/profile/widgets/one_forecast_line.dart';
import 'package:icanbefitter/features/profile/widgets/photo_timeline_graph_view.dart';
import 'package:icanbefitter/features/profile/widgets/report_weight_trend_card.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/photo_timeline_harness.dart';

const _reachedFooter = "You've reached your goal weight!";

void main() {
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
    group('OneForecastLine', () {
      testWidgets('every kind draws its sentence in its look', (tester) async {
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
          final c = await pump(tester, const OneForecastLine());
          expect(find.text(s.sentence), findsOneWidget,
              reason: s.name);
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
          expect(c.exists(goalForecastProvider), isTrue);
          expect(tester.takeException(), isNull);
          seen.add(s.kind);
        }
        // Every kind with a sentence was drawn at least once.
        expect(seen, {...ForecastKind.values}..remove(ForecastKind.none));
      });

      testWidgets('no sentence (an empty profile) draws nothing',
          (tester) async {
        await tester.runAsync(() async {
          await HiveService.instance.healthBox.clear();
          await HiveService.instance.userBox.put('profile', <String, dynamic>{});
        });
        await pump(tester, const OneForecastLine());
        expect(find.byType(OneForecastLine), findsOneWidget);
        expect(lineText(), findsNothing);
        expect(find.byType(Icon), findsNothing);
        // Nothing to draw takes no room.
        expect(tester.getSize(find.byType(OneForecastLine)).height, 0);
      });

      testWidgets('no view (signed out of the forecast) draws nothing and '
          'takes no room', (tester) async {
        await seed(tester, kOnTrackState);
        await pump(tester, const OneForecastLine(),
            overrides: [goalForecastProvider.overrideWithValue(null)]);
        expect(find.byType(OneForecastLine), findsOneWidget);
        expect(lineText(), findsNothing);
        expect(find.byType(Icon), findsNothing);
        expect(tester.getSize(find.byType(OneForecastLine)).height, 0);
      });

      testWidgets('the longest Maintain line wraps on a 320 px card',
          (tester) async {
        // 41.9 kg above a target with a decimal, on a weigh-in of last year.
        await tester.runAsync(() async {
          final hive = HiveService.instance;
          await hive.healthBox.clear();
          await hive.userBox.put('profile', {
            ...kMaintainOffState.profile,
            'current_weight_kg': 120.0,
            'target_weight_kg': 78.1,
          });
        });
        await pump(tester, const SizedBox(width: 288, child: OneForecastLine()));
        expect(tester.takeException(), isNull);
        expect(find.textContaining('41.9 kg above your 78.1 kg target'),
            findsOneWidget);
        expect(tester.getSize(lineText()).width, lessThanOrEqualTo(268));
        expect(tester.getSize(lineText()).height, greaterThan(26),
            reason: 'more than one line');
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

      testWidgets('the same sentence under every range chip',
          (tester) async {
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

      testWidgets('reached: the sentence once, and no second "reached" '
          'row from the chart (a footer replaces it)', (tester) async {
        await seed(tester, kReachedState);
        await pump(tester, ReportWeightTrendCard(profile: kReachedState.profile));
        expect(find.text(_reachedFooter), findsOneWidget);
        expect(
            find.descendant(
                of: find.byType(OneForecastLine),
                matching: find.text(_reachedFooter)),
            findsOneWidget);
      });

    });

    // ── N1: the Home chart footer ───────────────────────────────────────
    group('HomeWeightTrendCard footer', () {
      Future<ProviderContainer> home(WidgetTester tester, OneForecastState s,
              {List<Object> overrides = const []}) =>
          pump(tester, HomeWeightTrendCard(targetWeight: s.targetKg),
              overrides: overrides);

      testWidgets('a Cut: the row follows the forecast', (tester) async {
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

      testWidgets('a Cut: the forecast says reached where the chart\'s '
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
        expect(find.text(_reachedFooter), findsOneWidget);
      });

      testWidgets('Maintain on target: the chart\'s own rule decides, as '
          'before', (tester) async {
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

      testWidgets('Maintain off target from a stale weigh-in: no row',
          (tester) async {
        await seed(tester, kMaintainStaleState);
        final c = await home(tester, kMaintainStaleState);
        expect(c.read(goalForecastProvider)!.forecast.kind,
            ForecastKind.maintainOffTarget);
        expect(find.text(_reachedFooter), findsNothing);
      });

      testWidgets('no view (signed out of the forecast): the chart\'s own '
          'rule', (tester) async {
        await seed(tester, kStaleWeighInState);
        await home(tester, kStaleWeighInState,
            overrides: [goalForecastProvider.overrideWithValue(null)]);
        expect(find.text(_reachedFooter), findsOneWidget);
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
    final graph = find.byType(PhotoTimelineGraphView);

    Future<PtHarness> open(WidgetTester tester,
        {OneForecastState? state,
        bool noView = false,
        Size size = const Size(360, 800),
        double scale = 1,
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
            textScale: scale,
            extraOverrides: [
            if (noView)
              goalForecastProvider.overrideWithValue(null)
            else if (state != null)
              goalForecastProvider.overrideWithValue(state.view),
          ]);
    }

    testWidgets('the line is the forecast sentence', (tester) async {
      for (final s in [kOnTrackState, kNotMovingState, kMaintainOffState]) {
        final h = await open(tester, state: s);
        expect(ptText(tester, 'photo_viewer_prediction'), s.sentence);
        expect(h.container.exists(goalForecastProvider), isTrue);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('a forecast with no sentence draws no line', (tester) async {
      // No view at all (the provider's signed-out answer).
      final h = await open(tester, noView: true);
      expect(find.byKey(prediction), findsNothing);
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
      expect(tester.takeException(), isNull);
    });

    testWidgets('no line with the photo alone, on a short screen, or with '
        'a single weigh-in (no graph is drawn)', (tester) async {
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

    // The test font is wider than the app's: the longest sentence takes 4 lines
    // at 360 px here, 2 on a phone.
    testWidgets('the graph gives the sentence its room, as it is laid out on '
        'this phone: the photo keeps its 200 px', (tester) async {
      for (final size in const [Size(360, 640), Size(320, 640), Size(430, 640)]) {
        for (final s in [null, kReachedState, kLongestState]) {
          await open(tester, state: s, noView: s == null, size: size);
          final h = s == null ? 0.0 : tester.getSize(find.byKey(prediction)).height;
          expect(tester.widget<PhotoTimelineGraphView>(graph).boxHeight, (size.height - 384 - h).floorToDouble(),
              reason: '$size ${s?.name}');
          expect(tester.getSize(tapArea).height, greaterThanOrEqualTo(200),
              reason: '$size ${s?.name}');
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('the graph and its sentence are drawn only where they fit; at '
        'twice the text size too nothing overflows', (tester) async {
      var drawn = 0, hidden = 0;
      for (final scale in [1.0, 2.0]) {
        for (final width in [320.0, 360.0, 430.0]) {
          for (var height = 500.0; height <= 800; height += 20) {
            await open(tester,
                state: kLongestState, size: Size(width, height), scale: scale);
            final why = '$width x $height, text x $scale';
            expect(tester.takeException(), isNull, reason: why);
            if (find.byKey(prediction).evaluate().isEmpty) {
              expect(graph, findsNothing,
                  reason: why);
              hidden++;
              continue;
            }
            drawn++;
            final h = tester.getSize(find.byKey(prediction)).height;
            expect(height, greaterThanOrEqualTo(520), reason: why);
            expect(height, greaterThanOrEqualTo(507 + h), reason: why);
            expect(graph, findsOneWidget,
                reason: why);
          }
        }
      }
      expect(drawn, greaterThan(10));
      expect(hidden, greaterThan(10));
    });
  });
}
