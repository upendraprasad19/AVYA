// Weight photo timeline, slice 2b-i (docs/plans/weight-photo-markers.md, 10.3,
// 10.5): Home's WEIGHT TREND card feeds the chart the user's photos and asks
// for a photo-index refresh when it mounts, when the account changes and when
// the app comes back to the foreground, never for the anonymous token.
//
// The rows read here always fails (an offline device): this file counts the
// CALLS. What a successful refresh writes, and that a fresh mark stops the
// calls, is test/contracts/photo_timeline_provider_behavioral_test.dart.
library;

import 'dart:io';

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
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

import '../helpers/hive_test_setup.dart';

// Wednesday 9 Dec 2026, 10:00 IST.
final _now = DateTime.utc(2026, 12, 9, 4, 30);

final _tokenForTest = StateProvider<String>((_) => kTestUserId);

class _Profile extends UserProfileNotifier {
  _Profile(this._initial);
  final Map<String, dynamic> _initial;
  @override
  Map<String, dynamic> build() => _initial;
  void set(Map<String, dynamic> next) => state = next;
}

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

  group('HomeWeightTrendCard', () {
  late Directory tmp;
  late int reads;

  setUp(() async {
    tmp = await setUpHiveForTests();
    setTestClockTo(_now);
    reads = 0;
    ProgressPhotoRepository.debugIndexUserIdOverride =
        () => HiveUserSession.currentOwnerFullId;
    ProgressPhotoRepository.debugIndexRowsOverride = () {
      reads++;
      return Future.error(StateError('offline'));
    };
    final hive = HiveService.instance;
    await hive.healthBox.put('weight_2026-12-01',
        {'type': 'weight_log', 'date': '2026-12-01', 'weight_kg': 80.0});
    await hive.healthBox.put('weight_2026-12-08',
        {'type': 'weight_log', 'date': '2026-12-08', 'weight_kg': 78.0});
    await hive.userBox.put('progress_photo_index', [
      {
        'id': 'p1',
        'storage_path': '$kTestUserId/p1.jpg',
        'body_area': 'checkin',
        'taken_at': '2026-12-08T04:00:00.000Z',
        'weight_kg_at_time': 78.0,
        'created_at': '2026-12-08T04:00:00.000Z',
      }
    ]);
  });

  tearDown(() async {
    ProgressPhotoRepository.debugIndexRowsOverride = null;
    ProgressPhotoRepository.debugIndexUserIdOverride = null;
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  Future<ProviderContainer> pump(WidgetTester tester,
      {String token = kTestUserId,
      double target = 75,
      Map<String, dynamic>? profile}) async {
    // Wide: the empty card's one-line message is wider in the test font.
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(_tokenForTest)),
      if (profile != null)
        userProfileProvider.overrideWith(() => _Profile(profile)),
    ]);
    addTearDown(container.dispose);
    container.read(_tokenForTest.notifier).state = token;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeWeightTrendCard(targetWeight: target),
          ),
        ),
      ),
    ));
    await tester.pump();
    return container;
  }

  testWidgets('the chart gets the weigh-ins, the target and the photos',
      (tester) async {
    await pump(tester);
    final chart = tester.widget<WeightTrendChart>(find.byType(WeightTrendChart));
    expect([for (final e in chart.entries) e.date],
        ['2026-12-01', '2026-12-08']);
    expect(chart.targetWeight, 75);
    expect(chart.chartHeight, 150, reason: 'Home\'s plot height (Reports asks for more)');
    expect(chart.footerBuilder, isNull, reason: 'Home keeps the built-in footer');
    expect(chart.onViewFullHistory, isNull);
    expect(chart.goal, '', reason: 'no profile row: the no-direction arm');
    expect(chart.photos, hasLength(1));
    expect(chart.photos.single.id, 'p1');
    expect(chart.photos.single.day, DateTime.utc(2026, 12, 8));
    expect(chart.photos.single.weightKg, 78.0);
  });

  testWidgets('a tap on a ring opens the viewer on the ring\'s LATEST photo, '
      'with the ring\'s photos as its group', (tester) async {
    await pump(tester);
    final chart = tester.widget<WeightTrendChart>(find.byType(WeightTrendChart));
    chart.onPhotoMarkerTap!(const WeightTrendMarker(
        x: 7, y: 78, dayIndex: 1, photoIds: ['older', 'p1']));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final viewer =
        tester.widget<PhotoTimelineViewer>(find.byType(PhotoTimelineViewer));
    expect(viewer.initialPhotoId, 'p1');
    expect(viewer.group, ['older', 'p1']);
    // It shows the real index's photo (the bytes are not reachable here).
    expect(find.text('8 Dec 2026'), findsOneWidget);
  });

  testWidgets('the photo lane: a real tap on the day\'s chip opens the viewer '
      'on that photo', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('weight_trend_lane_chip_0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final viewer =
        tester.widget<PhotoTimelineViewer>(find.byType(PhotoTimelineViewer));
    expect(viewer.initialPhotoId, 'p1');
    expect(viewer.group, ['p1']);
  });

  testWidgets('the photo lane: two photo days too near to draw apart share one '
      'chip; a tap opens the LATEST with both as the viewer\'s group',
      (tester) async {
    // A weigh-in 89 days back stretches the default range, so 7 and 8 Dec are
    // a few pixels apart.
    await tester.runAsync(() async {
      final hive = HiveService.instance;
      await hive.healthBox.put('weight_2026-09-10',
          {'type': 'weight_log', 'date': '2026-09-10', 'weight_kg': 84.0});
      await hive.userBox.put('progress_photo_index', [
        for (final (id, day) in [('p1', '08'), ('p0', '07')])
          {
            'id': id,
            'storage_path': '$kTestUserId/$id.jpg',
            'body_area': 'checkin',
            'taken_at': '2026-12-${day}T04:00:00.000Z',
            'weight_kg_at_time': 78.0,
            'created_at': '2026-12-${day}T04:00:00.000Z',
          }
      ]);
    });
    await pump(tester);
    expect(find.byKey(const Key('weight_trend_lane_chip_1')), findsNothing);
    final chip = find.byKey(const Key('weight_trend_lane_chip_0'));
    expect(find.descendant(of: chip, matching: find.text('2')), findsOneWidget);
    await tester.tap(chip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final viewer =
        tester.widget<PhotoTimelineViewer>(find.byType(PhotoTimelineViewer));
    expect(viewer.initialPhotoId, 'p1');
    expect(viewer.group, ['p0', 'p1']);
  });

  testWidgets('mounting with a stale index asks for one refresh',
      (tester) async {
    await pump(tester);
    expect(reads, 1);
    // Rebuilds do not ask again.
    await tester.pump();
    await tester.pump();
    expect(reads, 1);
  });

  testWidgets('a fresh mark: mounting asks for none', (tester) async {
    await tester.runAsync(() => HiveService.instance.userBox.put(
        'progress_photo_index_refreshed_ms', _now.millisecondsSinceEpoch));
    await pump(tester);
    expect(reads, 0);
  });

  testWidgets('the anonymous token asks for none, also on resume',
      (tester) async {
    await pump(tester, token: '<anon>');
    expect(reads, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(reads, 0);
  });

  testWidgets('a refresh that failed at launch is asked for again when the app '
      'comes back to the foreground', (tester) async {
    await pump(tester);
    expect(reads, 1);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(reads, 1, reason: 'only a resume asks');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(reads, 2);
  });

  testWidgets('a change to a signed-in token asks again', (tester) async {
    final container = await pump(tester, token: '<anon>');
    expect(reads, 0);
    container.read(_tokenForTest.notifier).state = kTestUserId;
    await tester.pump();
    expect(reads, 1);
  });

  // OI-638: the profile's goal decides which side of the target counts as
  // reached. The last weigh-in is 78.0; the target here is 80.
  group('the goal reaches the chart', () {
    const footer = "You've reached your goal weight!";

    testWidgets('a Cut 2 kg past its target draws the footer; a Build 2 kg '
        'short of the same target does not', (tester) async {
      await pump(tester, target: 80, profile: {'primary_goal': 'lose_fat'});
      expect(
          tester.widget<WeightTrendChart>(find.byType(WeightTrendChart)).goal,
          'lose_fat');
      expect(find.text(footer), findsOneWidget);

      await pump(tester, target: 80, profile: {'primary_goal': 'build_muscle'});
      expect(
          tester.widget<WeightTrendChart>(find.byType(WeightTrendChart)).goal,
          'build_muscle');
      expect(find.text(footer), findsNothing);
    });

    testWidgets('a goal change redraws the footer', (tester) async {
      final container = await pump(tester,
          target: 80, profile: {'primary_goal': 'build_muscle'});
      expect(find.text(footer), findsNothing);
      (container.read(userProfileProvider.notifier) as _Profile)
          .set({'primary_goal': 'lose_fat'});
      await tester.pump();
      expect(find.text(footer), findsOneWidget);
    });

    testWidgets('a goal that is not text is the no-direction arm', (tester) async {
      await pump(tester, target: 80, profile: {'primary_goal': 7});
      expect(
          tester.widget<WeightTrendChart>(find.byType(WeightTrendChart)).goal,
          '');
      expect(find.text(footer), findsNothing);
    });
  });
  });
}
