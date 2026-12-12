// OI-645 part A2 (plan docs/plans/web-obs-reports-weight-graph.md): the
// Reports screen's weight card is the SAME card as Home (one host), drawn
// taller, with the projection sentence as its footer. The sentence gets the
// weigh-in days INSIDE the chosen range (founder decisions W8 and W9 of
// 2026-12-07), a photo-only day is a green dot (W7) and a tap on a green dot
// opens the photo.
library;

import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/home_weight_trend_card.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';
import 'package:icanbefitter/features/profile/widgets/report_weight_trend_card.dart';
import 'package:icanbefitter/features/profile/widgets/weight_projection_callout.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';

import '../helpers/hive_test_setup.dart';

// Wednesday 9 Dec 2026, 10:00 IST.
final _now = DateTime.utc(2026, 12, 9, 4, 30);

final _tokenForTest = StateProvider<String>((_) => kTestUserId);

const _cut = <String, dynamic>{
  'target_weight_kg': 75.0,
  'primary_goal': 'lose_fat',
};

void main() {
  // GoogleFonts must cache every family the chart draws BEFORE the Hive setup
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
          Text('c', style: AppTypography.h3),
          Text('d', style: AppTypography.mono),
          Text('e', style: AppTypography.monoXs),
          Text('f', style: AppTypography.display),
          Text('g', style: AppTypography.numeric),
          // The chart's own states, so every weight it draws is cached: the
          // empty card (the anonymous token) and a drawn line.
          const WeightTrendChart(entries: []),
          const WeightTrendChart(entries: [
            WeightTrendPoint(date: '2026-12-01', weight: 80),
            WeightTrendPoint(date: '2026-12-08', weight: 78),
          ], targetWeight: 75),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsOneWidget);
  });

  group('ReportWeightTrendCard', () {
    late Directory tmp;

    setUp(() async {
      tmp = await setUpHiveForTests();
      setTestClockTo(_now);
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

    // Real disk writes must run outside the fake-async zone of a widget test
    // (root CLAUDE.md 4.9), so every seed goes through `tester.runAsync`.
    Future<void> seed(WidgetTester tester, Map<String, double> weighIns,
            {List<Map<String, dynamic>>? photos}) =>
        tester.runAsync(() async {
          for (final e in weighIns.entries) {
            await HiveService.instance.healthBox.put('weight_${e.key}',
                {'type': 'weight_log', 'date': e.key, 'weight_kg': e.value});
          }
          if (photos != null) {
            await HiveService.instance.userBox
                .put('progress_photo_index', photos);
          }
        });

    Future<void> pump(WidgetTester tester,
        {Map<String, dynamic> profile = _cut}) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(_tokenForTest)),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReportWeightTrendCard(profile: profile),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    Future<void> chip(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump();
    }

    /// The dates the projection sentence was given.
    List<String> sentenceDates(WidgetTester tester) => [
          for (final e in tester
              .widget<WeightProjectionLine>(find.byType(WeightProjectionLine))
              .entries)
            e['date'] as String,
        ];

    /// Whether the sentence draws any words.
    bool sentenceShown(WidgetTester tester) => find
        .descendant(
            of: find.byType(WeightProjectionLine), matching: find.byType(Text))
        .evaluate()
        .isNotEmpty;

    testWidgets('it is the Home host: the profile target, a 200 px plot, no '
        '"View full history" link, a tap handler for the photo dots',
        (tester) async {
      await seed(tester, {'2026-12-01': 80, '2026-12-08': 78});
      await pump(tester);
      expect(find.byType(HomeWeightTrendCard), findsOneWidget);
      final chart =
          tester.widget<WeightTrendChart>(find.byType(WeightTrendChart));
      expect(chart.targetWeight, 75);
      expect(chart.chartHeight, 200);
      expect(chart.onViewFullHistory, isNull);
      expect(find.textContaining('View full history'), findsNothing);
      expect(chart.onPhotoMarkerTap, isNotNull);
      expect(chart.footerBuilder, isNotNull);
      expect(tester.getSize(find.byType(WeightTrendGraph)).height, 200);
    });

    testWidgets('with a photo the card adds the photo lane above its 200 px '
        'plot (OI-648)', (tester) async {
      await seed(tester, {
        '2026-12-01': 80,
        '2026-12-08': 78
      }, photos: [
        {
          'id': 'p1',
          'storage_path': '$kTestUserId/p1.jpg',
          'body_area': 'checkin',
          'taken_at': '2026-12-08T04:00:00.000Z',
          'weight_kg_at_time': 78.0,
          'created_at': '2026-12-08T04:00:00.000Z',
        }
      ]);
      await pump(tester);
      expect(tester.getSize(find.byType(WeightTrendGraph)).height, 226);
      expect(tester.getSize(find.byType(LineChart)).height, 200);
      expect(find.byKey(const Key('weight_trend_lane_chip_0')), findsOneWidget);
    });

    testWidgets('a Cut with a falling series: the sentence is drawn under the '
        'graph from the weigh-ins of the range, and follows the chip',
        (tester) async {
      await seed(tester, {'2026-06-01': 86, '2026-11-10': 82, '2026-11-24': 81, '2026-12-08': 80});
      await pump(tester);
      // 3M counts back from 8 Dec: 9 Sep on. The June weigh-in is joined to
      // the line and is NOT part of the sentence.
      expect(sentenceDates(tester), ['2026-11-10', '2026-11-24', '2026-12-08']);
      expect(sentenceShown(tester), isTrue);
      expect(
          tester.widget<WeightTrendGraph>(find.byType(WeightTrendGraph)).days,
          hasLength(4));

      await chip(tester, 'All');
      expect(sentenceDates(tester),
          ['2026-06-01', '2026-11-10', '2026-11-24', '2026-12-08']);
      expect(sentenceShown(tester), isTrue);
    });

    testWidgets('W8: the range counts back from the LATEST weigh-in: a last '
        'weigh-in 40 days ago still has its week and its sentence on 1W',
        (tester) async {
      await seed(tester, {'2026-10-20': 84, '2026-10-24': 83.5, '2026-10-27': 83, '2026-10-30': 82.6});
      await pump(tester);
      await chip(tester, '1W');
      expect(sentenceDates(tester), ['2026-10-24', '2026-10-27', '2026-10-30']);
      expect(sentenceShown(tester), isTrue);
      expect(find.byType(WeightTrendGraph), findsOneWidget);
    });

    testWidgets('W9, the founder\'s example: 82.0 eight months ago and 81.0 '
        'now, chip 1W: the graph joins the two, the sentence does not count '
        'the old one; on All it does', (tester) async {
      await seed(tester, {'2026-04-01': 82, '2026-12-08': 81});
      await pump(tester);
      await chip(tester, '1W');
      expect(
          tester.widget<WeightTrendGraph>(find.byType(WeightTrendGraph)).days,
          hasLength(2));
      expect(sentenceDates(tester), ['2026-12-08']);
      expect(sentenceShown(tester), isFalse);

      await chip(tester, 'All');
      expect(sentenceDates(tester), ['2026-04-01', '2026-12-08']);
      expect(sentenceShown(tester), isTrue);
    });

    testWidgets('W7: a photo on a day with no weigh-in is a green dot of its '
        'own; a tap on a photo dot opens the viewer', (tester) async {
      await seed(tester, {'2026-12-01': 80, '2026-12-08': 78}, photos: [
        {
          'id': 'p5',
          'storage_path': '$kTestUserId/p5.jpg',
          'body_area': 'checkin',
          'taken_at': '2026-12-05T04:00:00.000Z',
          'weight_kg_at_time': 79.0,
          'created_at': '2026-12-05T04:00:00.000Z',
        }
      ]);
      await pump(tester);
      final graph =
          tester.widget<WeightTrendGraph>(find.byType(WeightTrendGraph));
      expect(graph.markers, hasLength(1));
      expect(graph.markers.single.dayIndex, isNull,
          reason: 'no weigh-in that day: a dot of its own');
      expect(graph.markers.single.photoIds, ['p5']);

      final chart =
          tester.widget<WeightTrendChart>(find.byType(WeightTrendChart));
      chart.onPhotoMarkerTap!(graph.markers.single);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
          tester
              .widget<PhotoTimelineViewer>(find.byType(PhotoTimelineViewer))
              .initialPhotoId,
          'p5');
    });

    testWidgets('no weigh-in: the shared empty card and no sentence; one '
        'weigh-in: its weight, the "log again" line and no sentence',
        (tester) async {
      await pump(tester);
      expect(find.text('Log your weight to see trends here'), findsOneWidget);
      expect(find.byType(WeightProjectionLine), findsNothing);

      await seed(tester, {'2026-12-08': 80});
      await pump(tester);
      expect(find.text('Log again to see your trend line'), findsOneWidget);
      expect(sentenceShown(tester), isFalse);
    });

    testWidgets('weigh-ins and no target: the graph, no sentence',
        (tester) async {
      await seed(tester, {'2026-12-01': 80, '2026-12-08': 78});
      await pump(tester, profile: const {});
      expect(find.byType(WeightTrendGraph), findsOneWidget);
      expect(
          tester
              .widget<WeightTrendChart>(find.byType(WeightTrendChart))
              .targetWeight,
          0);
      expect(sentenceShown(tester), isFalse);
    });
  });
}
