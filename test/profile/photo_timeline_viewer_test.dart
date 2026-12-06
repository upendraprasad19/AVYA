// Weight photo timeline, slice 2b-i PR b (docs/plans/weight-photo-markers.md,
// section 6): the photo viewer. The list, the weigh-ins and the bytes source
// are overridden; the list provider itself over real Hive is
// test/contracts/photo_timeline_provider_behavioral_test.dart.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/screens/photo_then_vs_now_screen.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_view.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';
import 'package:icanbefitter/features/profile/widgets/photo_timeline_graph_view.dart';

import '../helpers/image_fixture.dart';
import '../helpers/photo_timeline_harness.dart';

void main() {
  group('pure rules', () {
    test('date label', () {
      expect(photoTimelineDateLabel(DateTime.utc(2026, 12, 7)), '7 Dec 2026');
    });

    test('the weight: the weigh-in of the photo day beats the saved weight',
        () {
      const weighIns = [
        WeightEntryData(date: '2026-12-01', weight: 80.0),
        WeightEntryData(date: '2026-12-02', weight: 79.5),
        WeightEntryData(date: '2026-12-02', weight: 79.4), // the later row
      ];
      expect(photoTimelineWeightFor(ptP3, weighIns), 79.4);
      expect(photoTimelineWeightFor(ptP4, weighIns), 78.0,
          reason: 'no weigh-in that day: the weight saved with the photo');
      expect(photoTimelineWeightFor(ptP1, weighIns), isNull);
    });

    test('the photo day is the IST day: 18:45 UTC belongs to the next day', () {
      final late = ptPhoto('late', DateTime.utc(2026, 12, 6, 18, 45));
      expect(late.day, DateTime.utc(2026, 12, 7));
      const weighIns = [
        WeightEntryData(date: '2026-12-06', weight: 81.0),
        WeightEntryData(date: '2026-12-07', weight: 80.2),
      ];
      expect(photoTimelineWeightFor(late, weighIns), 80.2);
      expect(photoTimelineDateLabel(late.day), '7 Dec 2026');
    });

    test('the counter: 1 is the latest of the ring; none outside it or for a '
        'ring of one', () {
      expect(photoTimelineCounter('p4', const ['p2', 'p3', 'p4']),
          (k: 1, n: 3));
      expect(photoTimelineCounter('p2', const ['p2', 'p3', 'p4']),
          (k: 3, n: 3));
      expect(photoTimelineCounter('p1', const ['p2', 'p3', 'p4']), isNull);
      expect(photoTimelineCounter('p4', const ['p4']), isNull);
      expect(photoTimelineCounter('p4', const []), isNull);
    });

    test('which photo to show when the selected one is gone', () {
      final list = [ptP1, ptP2, ptP4];
      expect(photoTimelineIndexOf(list, 'p2', null), 1);
      // p3 (2 Dec) was showing and is gone: p2 (1 Dec) is nearer than p4.
      expect(photoTimelineIndexOf(list, 'p3', ptP3.takenAt), 1);
      expect(photoTimelineIndexOf(list, 'gone', null), 2, reason: 'the latest');
      expect(photoTimelineIndexOf(const [], 'p2', null), -1);
    });
  });

  group('the viewer', () {
    final all = [ptP1, ptP2, ptP3, ptP4];

    testWidgets('opens on the given photo with its date, weight and counter',
        (tester) async {
      final h = await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p2', 'p3', 'p4'],
          weighIns: const [WeightEntryData(date: '2026-12-08', weight: 77.6)],
          answer: ptPng);
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');
      expect(ptText(tester, 'photo_viewer_weight'), '77.6 kg',
          reason: "the day's weigh-in, not the 78.0 saved with the photo");
      expect(ptText(tester, 'photo_viewer_counter'), '1 of 3');
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
      expect(h.source.asked, ['$ptUser/p4.jpg']);
    });

    testWidgets('back and next walk every photo in date order; the counter '
        'shows only inside the tapped ring', (tester) async {
      await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p2', 'p3', 'p4'],
          answer: ptPng);
      IconButton button(String key) =>
          tester.widget<IconButton>(find.byKey(Key(key)));
      expect(button('photo_viewer_next').onPressed, isNull,
          reason: 'p4 is the newest');

      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(ptText(tester, 'photo_viewer_counter'), '2 of 3');
      expect(ptText(tester, 'photo_viewer_weight'), '78.9 kg');

      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'photo_viewer_counter'), '3 of 3');

      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'photo_viewer_date'), '24 Nov 2026');
      expect(find.byKey(const Key('photo_viewer_counter')), findsNothing,
          reason: 'p1 is outside the tapped ring');
      expect(find.byKey(const Key('photo_viewer_weight')), findsNothing,
          reason: 'no weigh-in that day and no weight saved with it');
      expect(button('photo_viewer_back').onPressed, isNull,
          reason: 'p1 is the oldest');

      await tester.tap(find.byKey(const Key('photo_viewer_next')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'photo_viewer_date'), '1 Dec 2026');
    });

    testWidgets('a ring of one photo shows no counter', (tester) async {
      await ptOpen(tester,
          photos: all, initial: 'p1', group: const ['p1'], answer: ptPng);
      expect(find.byKey(const Key('photo_viewer_counter')), findsNothing);
    });

    testWidgets('loading, then failed with RETRY, then the photo; the date '
        'shows throughout', (tester) async {
      final h = await ptOpenPending(tester, all);
      expect(find.byKey(const Key('photo_viewer_loading')), findsOneWidget);
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');

      h.source.pending['$ptUser/p4.jpg']!.complete(null);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('photo_viewer_failed')), findsOneWidget);
      expect(find.text(ProgressPhotoCopy.viewerLoadFailed), findsOneWidget);
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');

      h.source.answer = ptPng;
      await tester.tap(find.byKey(const Key('photo_viewer_retry')));
      await tester.pump();
      await tester.pump();
      expect(h.source.asked, ['$ptUser/p4.jpg', '$ptUser/p4.jpg']);
      expect(h.source.evicted, ['$ptUser/p4.jpg'],
          reason: 'RETRY forgets held bytes first (they may not decode)');
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
    });

    testWidgets('a ring photo deleted while the viewer is open is no longer '
        'counted', (tester) async {
      final h = await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p2', 'p3', 'p4'],
          answer: ptPng);
      expect(ptText(tester, 'photo_viewer_counter'), '1 of 3');
      h.photos.set([ptP1, ptP2, ptP4]);
      await tester.pumpAndSettle();
      expect(ptText(tester, 'photo_viewer_counter'), '1 of 2');
      h.photos.set([ptP1, ptP4]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo_viewer_counter')), findsNothing,
          reason: 'a ring of one shows no counter');
    });

    testWidgets('an account change while ANOTHER route is on top still takes '
        'the viewer away, and leaves that route alone', (tester) async {
      final h = await ptOpen(tester,
          photos: all, initial: 'p4', group: const ['p4'], answer: ptPng);
      final context = tester.element(find.byType(PhotoTimelineViewer));
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('on top')))));
      await tester.pumpAndSettle();
      expect(find.text('on top'), findsOneWidget);

      h.container.read(ptToken.notifier).state = '<anon>';
      await tester.pumpAndSettle();
      expect(h.pops.removes, 1, reason: 'the viewer, from under the top route');
      expect(h.pops.pops, 0);
      expect(find.text('on top'), findsOneWidget);

      // Back from the top route: Home's page, not a stuck viewer.
      Navigator.of(tester.element(find.text('on top'))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer, skipOffstage: false),
          findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('two reasons to close while another route is on top remove '
        'the viewer once', (tester) async {
      final h = await ptOpen(tester,
          photos: [ptP4], initial: 'p4', group: const ['p4'], answer: ptPng);
      final context = tester.element(find.byType(PhotoTimelineViewer));
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('on top')))));
      await tester.pumpAndSettle();
      h.container.read(ptToken.notifier).state = 'user-b';
      await tester.pump();
      h.container.read(ptToken.notifier).state = 'user-c';
      await tester.pumpAndSettle();
      expect(h.pops.removes, 1);
      expect(h.pops.pops, 0);
      expect(find.text('on top'), findsOneWidget);
    });

    testWidgets('close pops once', (tester) async {
      final h = await ptOpen(tester,
          photos: all, initial: 'p4', group: const ['p4'], answer: ptPng);
      await tester.tap(find.byKey(const Key('photo_viewer_close')));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(h.pops.pops, 1);
    });

    testWidgets('an account change closes it', (tester) async {
      final h = await ptOpen(tester,
          photos: all, initial: 'p4', group: const ['p4'], answer: ptPng);
      h.container.read(ptToken.notifier).state = '<anon>';
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(h.pops.pops, 1);
    });

    testWidgets('the shown photo is deleted: the nearest one shows',
        (tester) async {
      final h = await ptOpen(tester,
          photos: all,
          initial: 'p3',
          group: const ['p2', 'p3'],
          answer: ptPng);
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      h.photos.set([ptP1, ptP2, ptP4]);
      await tester.pumpAndSettle();
      expect(ptText(tester, 'photo_viewer_date'), '1 Dec 2026');
      expect(h.pops.pops, 0);
    });

    testWidgets('the last photo is deleted: it closes', (tester) async {
      final h = await ptOpen(tester,
          photos: [ptP4], initial: 'p4', group: const ['p4'], answer: ptPng);
      h.photos.set(const []);
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(h.pops.pops, 1);
    });

    testWidgets('the account changes AND the list empties in one frame: one '
        'pop, the page underneath stays', (tester) async {
      final h = await ptOpen(tester,
          photos: [ptP4], initial: 'p4', group: const ['p4'], answer: ptPng);
      h.photos.set(const []);
      h.container.read(ptToken.notifier).state = '<anon>';
      await tester.pumpAndSettle();
      expect(h.pops.pops, 1);
      expect(find.text('open'), findsOneWidget);
    });
  });

  // Slice 2b-ii PR A (docs/plans/weight-photo-viewer-graph.md, sections 3 and
  // 10): the graph at the bottom and its cursor.
  group('the graph and the cursor', () {
    // Daily graph, x in days since 1 Dec: 0 (p2), 1 (p3), 4 (no photo),
    // 7 (p4 and p4b). p1 (24 Nov) lies before the first point: no point.
    const weighIns = [
      WeightEntryData(date: '2026-12-01', weight: 80.0),
      WeightEntryData(date: '2026-12-02', weight: 79.5),
      WeightEntryData(date: '2026-12-05', weight: 79.0),
      WeightEntryData(date: '2026-12-08', weight: 78.0),
    ];
    final p4b = ptPhoto('p4b', DateTime.utc(2026, 12, 8, 9));
    final all = [ptP1, ptP2, ptP3, ptP4];
    final graph = find.byKey(const Key('photo_viewer_graph'));

    LineChartData data(WidgetTester tester) =>
        tester.widget<LineChart>(graph).data;
    double? cursorX(WidgetTester tester) {
      final lines = data(tester).extraLinesData.verticalLines;
      return lines.isEmpty ? null : lines.single.x;
    }

    /// The screen position of data-x [x] on the graph's mid height.
    Offset at(WidgetTester tester, double x) {
      final r = tester.getRect(graph);
      final plotW = r.width - 34;
      // One pixel inside the right edge: the edge itself is outside the chart.
      final dx = (r.left + 34 + x / data(tester).maxX * plotW)
          .clamp(r.left, r.right - 1);
      return Offset(dx, r.top + (r.height - 20) / 2);
    }

    Future<PtHarness> open(WidgetTester tester,
            {String initial = 'p4',
            List<PhotoTimelineEntry>? photos,
            List<WeightEntryData> w = weighIns,
            Size size = const Size(360, 800)}) =>
        ptOpen(tester,
            photos: photos ?? all,
            initial: initial,
            group: [initial],
            weighIns: w,
            answer: ptPng,
            size: size);

    testWidgets('drawn with two or more points; not with one weigh-in; not '
        'on a short screen', (tester) async {
      await open(tester);
      expect(graph, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('one weigh-in: the viewer without a graph', (tester) async {
      await open(tester,
          w: const [WeightEntryData(date: '2026-12-08', weight: 78.0)]);
      expect(graph, findsNothing);
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
    });
    testWidgets('a 400 px high screen: no graph, no overflow', (tester) async {
      await open(tester, size: const Size(700, 400));
      expect(graph, findsNothing);
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the cursor starts on the opened photo\'s point; a photo with '
        'no point has no cursor', (tester) async {
      await open(tester);
      expect(cursorX(tester), 7);
      // Back three times: p3, p2, then p1 (before the first drawn point).
      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pump();
      expect(cursorX(tester), 1);
      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pump();
      expect(cursorX(tester), 0);
      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '24 Nov 2026');
      expect(cursorX(tester), isNull);
      expect(data(tester).lineBarsData, hasLength(2),
          reason: 'the line and the rings; no cursor dot');
    });

    testWidgets('a slide across a 100-day gap: the nearest point at every '
        'finger position', (tester) async {
      // Only p4, so no photo ring sits inside the gap.
      await open(tester, photos: [ptP4], w: const [
        WeightEntryData(date: '2026-09-01', weight: 84.0),
        WeightEntryData(date: '2026-09-02', weight: 83.8),
        WeightEntryData(date: '2026-12-08', weight: 78.0),
        WeightEntryData(date: '2026-12-09', weight: 77.9),
      ]); // x 0, 1, 98, 99; p4 sits on x 98
      expect(cursorX(tester), 98);
      final g = await tester.startGesture(at(tester, 1));
      await tester.pump();
      expect(cursorX(tester), 1);
      for (final (x, want) in [(20.0, 1.0), (45.0, 1.0), (55.0, 98.0), (80.0, 98.0)]) {
        await g.moveTo(at(tester, x));
        await tester.pump();
        expect(cursorX(tester), want, reason: 'finger at day $x');
      }
      // Past the right edge of the plot: still the last point.
      await g.moveTo(at(tester, 99) + const Offset(60, 0));
      await tester.pump();
      expect(cursorX(tester), 99);
      await g.up();
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('the photo follows a finger that RESTS on a photo point; a '
        'point crossed in passing is never downloaded; a plain point keeps '
        'the photo', (tester) async {
      final h = await open(tester);
      expect(h.source.asked, ['$ptUser/p4.jpg']);
      final g = await tester.startGesture(at(tester, 7));
      await tester.pump();
      // Onto p3's point, and on to the plain point before 120 ms are over.
      await g.moveTo(at(tester, 1));
      await tester.pump(const Duration(milliseconds: 60));
      expect(cursorX(tester), 1);
      await g.moveTo(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 130));
      expect(cursorX(tester), 4);
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026',
          reason: 'resting on a point with no photo keeps the photo');
      expect(h.source.asked, ['$ptUser/p4.jpg'],
          reason: 'p3 was only crossed');
      // Rest on p2's point.
      await g.moveTo(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026',
          reason: 'not yet 120 ms');
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '1 Dec 2026');
      expect(cursorX(tester), 0);
      expect(h.source.asked, ['$ptUser/p4.jpg', '$ptUser/p2.jpg']);
      await g.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(ptText(tester, 'photo_viewer_date'), '1 Dec 2026');
    });

    testWidgets('lifting the finger on a photo point shows its photo at once',
        (tester) async {
      await open(tester);
      await tester.tapAt(at(tester, 1));
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(cursorX(tester), 1);
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('a tap on a plain point moves the cursor and keeps the photo; '
        'next / back bring the cursor back to the photo', (tester) async {
      await open(tester, initial: 'p3');
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(cursorX(tester), 4);
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      await tester.tap(find.byKey(const Key('photo_viewer_next')));
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');
      expect(cursorX(tester), 7, reason: 'the scrub is over');
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(cursorX(tester), 4);
      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pump();
      expect(cursorX(tester), 1);
    });

    testWidgets('a tap on the shown photo\'s own point changes nothing: an '
        'older photo of a ring is not swapped for the latest', (tester) async {
      await open(tester, initial: 'p4b', photos: [...all, p4b]);
      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pump();
      await tester.pump();
      expect(cursorX(tester), 7);
      final shown = find.byKey(const ValueKey('photo_viewer_zoom_p4'));
      expect(shown, findsOneWidget);
      await tester.tapAt(at(tester, 7));
      await tester.pump(const Duration(milliseconds: 200));
      expect(shown, findsOneWidget, reason: 'still p4, not p4b');
      // A scrub away and back does choose the point's latest photo.
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tapAt(at(tester, 7));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byKey(const ValueKey('photo_viewer_zoom_p4b')),
          findsOneWidget);
    });

    testWidgets('a mouse moving over the graph does nothing', (tester) async {
      await open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: at(tester, 4));
      await tester.pump();
      await mouse.moveTo(at(tester, 1));
      await tester.pump(const Duration(milliseconds: 200));
      await mouse.moveTo(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(cursorX(tester), 7);
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');
      await mouse.removePointer();
    });

    test('which chart events move the cursor and which end a touch', () {
      ({bool moves, bool releases}) k(FlTouchEvent e) =>
          photoTimelineTouchKind(e);
      final hover = PointerHoverEvent(position: Offset.zero);
      expect(k(FlPointerHoverEvent(hover)), (moves: false, releases: false));
      expect(k(FlPointerEnterEvent(const PointerEnterEvent())),
          (moves: false, releases: false));
      expect(k(FlPointerExitEvent(const PointerExitEvent())),
          (moves: false, releases: false));
      expect(k(FlPanDownEvent(DragDownDetails())),
          (moves: true, releases: false));
      expect(k(FlPanUpdateEvent(DragUpdateDetails(globalPosition: Offset.zero))),
          (moves: true, releases: false));
      expect(k(FlTapUpEvent(TapUpDetails(kind: PointerDeviceKind.touch))),
          (moves: true, releases: true));
      expect(k(FlPanEndEvent(DragEndDetails())),
          (moves: false, releases: true));
      expect(k(const FlPanCancelEvent()), (moves: false, releases: true));
      expect(k(const FlTapCancelEvent()), (moves: false, releases: false));
    });

    testWidgets('while the next photo loads the last one stays, under its own '
        'key; a failed load clears it', (tester) async {
      final h = await open(tester);
      h.source.hold.addAll(['$ptUser/p3.jpg', '$ptUser/p2.jpg']);
      await tester.tapAt(at(tester, 1));
      await tester.pump();
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(find.byKey(const Key('photo_viewer_loading')), findsNothing);
      expect(find.byKey(const ValueKey('photo_viewer_zoom_p4')),
          findsOneWidget, reason: 'the old image, still keyed as p4');
      h.source.pending['$ptUser/p3.jpg']!.complete(Uint8List.fromList(kTinyPng));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('photo_viewer_zoom_p3')),
          findsOneWidget, reason: 'a new key: the zoom starts afresh');
      expect(find.byKey(const ValueKey('photo_viewer_zoom_p4')), findsNothing);

      // p2 fails to load: no stale image under the failed state, and none
      // while the photo after it loads.
      await tester.tapAt(at(tester, 0));
      await tester.pump();
      h.source.pending['$ptUser/p2.jpg']!.complete(null);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('photo_viewer_failed')), findsOneWidget);
      h.source.hold.add('$ptUser/p4.jpg');
      h.container.invalidate(progressPhotoBytesProvider('$ptUser/p4.jpg'));
      await tester.tapAt(at(tester, 7));
      await tester.pump();
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');
      expect(find.byKey(const Key('photo_viewer_loading')), findsOneWidget);
      expect(find.byKey(const Key('photo_viewer_image')), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('an account change never leaves the old account\'s photo on '
        'screen while the viewer closes', (tester) async {
      final h = await open(tester);
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
      h.source.hold.add('$ptUser/p4.jpg');
      h.container.read(ptToken.notifier).state = 'user-b';
      await tester.pump();
      await tester.pump();
      expect(find.byType(PhotoTimelineViewer), findsOneWidget,
          reason: 'still on screen for the closing animation');
      expect(find.byKey(const Key('photo_viewer_image')), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
    });

    testWidgets('the account changes while a finger rests on a photo point: '
        'the photo is not changed afterwards', (tester) async {
      final h = await open(tester);
      final g = await tester.startGesture(at(tester, 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(cursorX(tester), 1);
      h.container.read(ptToken.notifier).state = 'user-b';
      await tester.pump();
      // More finger movement while it closes starts nothing either.
      await g.moveTo(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 150));
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');
      expect(h.source.asked.where((p) => p != '$ptUser/p4.jpg'), isEmpty);
      await g.up();
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
    });

    testWidgets('a weigh-in added mid-scrub that turns the graph weekly: the '
        'cursor stays on the chosen day', (tester) async {
      const w = [
        WeightEntryData(date: '2026-11-02', weight: 82.0),
        WeightEntryData(date: '2026-11-09', weight: 81.5),
        WeightEntryData(date: '2026-11-16', weight: 81.0),
        WeightEntryData(date: '2026-11-23', weight: 80.5),
        WeightEntryData(date: '2026-12-01', weight: 80.0),
      ]; // 29 days: daily, x 0, 7, 14, 21, 29
      final h = await open(tester, w: w, initial: 'p2');
      expect(cursorX(tester), 29);
      await tester.tapAt(at(tester, 14)); // 16 Nov, no photo
      await tester.pump(const Duration(milliseconds: 200));
      expect(cursorX(tester), 14);
      // A back-dated weigh-in: 36 days now, so weekly, and every index shifts.
      h.weighIns.set(
          [const WeightEntryData(date: '2026-10-26', weight: 82.4), ...w]);
      await tester.pump();
      expect(data(tester).lineBarsData.first.spots, hasLength(6));
      expect(cursorX(tester), 21, reason: '16 Nov is 21 days after 26 Oct');
      expect(ptText(tester, 'photo_viewer_date'), '1 Dec 2026');
    });

    testWidgets('the shown photo is deleted while the cursor is on a plain '
        'point: the nearest photo shows, the cursor stays', (tester) async {
      final h = await open(tester);
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(cursorX(tester), 4);
      expect(data(tester).lineBarsData[1].spots, hasLength(3));
      h.photos.set([ptP1, ptP2, ptP3]);
      await tester.pump();
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(cursorX(tester), 4);
      expect(data(tester).lineBarsData[1].spots, hasLength(2),
          reason: "the deleted photo's ring is gone from the graph");
    });
  });

  // Slice 2b-ii PR C (docs/plans/weight-photo-viewer-graph.md, sections 5 and
  // 10): the stats line and the cursor read-out under the photo.
  group('the stats line and the read-out', () {
    // Daily graph, x 0 (p2), 1 (p3), 4 (no photo), 7 (p4). Cut from 80 to 74.
    const weighIns = [
      WeightEntryData(date: '2026-12-01', weight: 80.0),
      WeightEntryData(date: '2026-12-02', weight: 79.5),
      WeightEntryData(date: '2026-12-05', weight: 79.0),
      WeightEntryData(date: '2026-12-08', weight: 78.0),
    ];
    const cut = {'primary_goal': 'lose_fat', 'target_weight_kg': 74.0};
    final all = [ptP1, ptP2, ptP3, ptP4];
    final graph = find.byKey(const Key('photo_viewer_graph'));
    final stats = find.byKey(const Key('photo_viewer_stats'));
    final readout = find.byKey(const Key('photo_viewer_cursor_readout'));

    Offset at(WidgetTester tester, double x) {
      final r = tester.getRect(graph);
      final maxX = tester.widget<LineChart>(graph).data.maxX;
      final dx = (r.left + 34 + x / maxX * (r.width - 34))
          .clamp(r.left, r.right - 1);
      return Offset(dx, r.top + (r.height - 20) / 2);
    }

    testWidgets('the photo\'s own day: X of Y from the first real weigh-in, '
        'no read-out', (tester) async {
      await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: ptPng);
      expect(ptText(tester, 'photo_viewer_stats'), '2.0 of 6.0 kg done');
      expect(readout, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plain point: the read-out names its day and weigh-in, the '
        'stats describe it, the photo stays; on a photo point the read-out '
        'goes; the first day has no stats', (tester) async {
      await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: ptPng);
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(ptText(tester, 'photo_viewer_cursor_readout'),
          '5 Dec 2026 · 79.0 kg');
      expect(ptText(tester, 'photo_viewer_stats'), '1.0 of 6.0 kg done');
      expect(ptText(tester, 'photo_viewer_date'), '8 Dec 2026');

      await tester.tapAt(at(tester, 1));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(readout, findsNothing, reason: 'the cursor is on the photo');
      expect(ptText(tester, 'photo_viewer_stats'), '0.5 of 6.0 kg done');

      await tester.tapAt(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '1 Dec 2026');
      expect(stats, findsNothing, reason: 'the first weigh-in is the start');
      expect(readout, findsNothing);
    });

    testWidgets('the stats follow the finger at every step of a slide',
        (tester) async {
      await ptOpen(tester,
          photos: [ptP4],
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: ptPng);
      final g = await tester.startGesture(at(tester, 7));
      await tester.pump();
      for (final (x, want) in [
        (4.0, '1.0 of 6.0 kg done'),
        (1.0, '0.5 of 6.0 kg done'),
        (5.8, '2.0 of 6.0 kg done'),
      ]) {
        await g.moveTo(at(tester, x));
        await tester.pump();
        expect(ptText(tester, 'photo_viewer_stats'), want, reason: 'day $x');
      }
      await g.moveTo(at(tester, 0));
      await tester.pump();
      expect(stats, findsNothing);
      expect(ptText(tester, 'photo_viewer_cursor_readout'),
          '1 Dec 2026 · 80.0 kg');
      await g.up();
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('no goal and no target (D11): the change since the first '
        'weigh-in; a goal set later turns it into X of Y', (tester) async {
      final h = await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          answer: ptPng);
      expect(ptText(tester, 'photo_viewer_stats'),
          '−2.0 kg since 1 Dec 2026');
      h.profile.set(cut);
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_stats'), '2.0 of 6.0 kg done');
      h.profile.set(const {'primary_goal': 'lose_fat'});
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_stats'),
          '−2.0 kg since 1 Dec 2026', reason: 'a missing target is 0');
      h.profile.set(const {'target_weight_kg': 74.0});
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_stats'),
          '−2.0 kg since 1 Dec 2026',
          reason: 'a target with no goal is not a Cut');
      // Wrongly typed stored values read as "none"; nothing throws.
      h.profile.set(const {'primary_goal': 7, 'target_weight_kg': '74'});
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(ptText(tester, 'photo_viewer_stats'),
          '\u22122.0 kg since 1 Dec 2026');
    });

    testWidgets('a weekly graph: the numbers are real weigh-ins, not the '
        'averaged points, and a photo is described on ITS day', (tester) async {
      const weekly = [
        WeightEntryData(date: '2026-10-05', weight: 90.0), // week mean 89.5
        WeightEntryData(date: '2026-10-07', weight: 89.0),
        WeightEntryData(date: '2026-10-14', weight: 88.5),
        WeightEntryData(date: '2026-10-20', weight: 88.0),
        WeightEntryData(date: '2026-10-28', weight: 87.0),
        WeightEntryData(date: '2026-11-03', weight: 87.4), // Tuesday
        WeightEntryData(date: '2026-11-08', weight: 86.8), // Sunday, same week
        WeightEntryData(date: '2026-11-12', weight: 86.0),
      ]; // weekly points at x 0, 7, 13, 21, 32, 36
      final tue = ptPhoto('tue', DateTime.utc(2026, 11, 3, 4));
      await ptOpen(tester,
          photos: [tue],
          initial: 'tue',
          group: const ['tue'],
          weighIns: weekly,
          profile: const {'primary_goal': 'lose_fat', 'target_weight_kg': 82.0},
          answer: ptPng);
      expect(tester.widget<LineChart>(graph).data.lineBarsData.first.spots,
          hasLength(6));
      // The photo's week is drawn at Sun 8 Nov (86.8); the photo is Tue 3 Nov.
      expect(ptText(tester, 'photo_viewer_date'), '3 Nov 2026');
      expect(ptText(tester, 'photo_viewer_weight'), '87.4 kg');
      expect(ptText(tester, 'photo_viewer_stats'), '2.6 of 8.0 kg done',
          reason: '90.0 - 87.4, the same day and weight as the header');
      expect(readout, findsNothing);

      // A plain weekly point: its last weigh-in day and that real weigh-in.
      await tester.tapAt(at(tester, 21));
      await tester.pump(const Duration(milliseconds: 200));
      expect(ptText(tester, 'photo_viewer_cursor_readout'),
          '28 Oct 2026 · 87.0 kg');
      expect(ptText(tester, 'photo_viewer_stats'), '3.0 of 8.0 kg done');

      // The first weekly point is two days after the first weigh-in: 90 -> 89.
      await tester.tapAt(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(ptText(tester, 'photo_viewer_cursor_readout'),
          '7 Oct 2026 · 89.0 kg');
      expect(ptText(tester, 'photo_viewer_stats'), '1.0 of 8.0 kg done');

      // Back onto the photo's week: the photo's own day again.
      await tester.tapAt(at(tester, 32));
      await tester.pump(const Duration(milliseconds: 200));
      expect(ptText(tester, 'photo_viewer_stats'), '2.6 of 8.0 kg done');
      expect(readout, findsNothing);
    });

    testWidgets('a new weigh-in while the viewer is open changes the stats',
        (tester) async {
      final h = await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: ptPng);
      expect(ptText(tester, 'photo_viewer_stats'), '2.0 of 6.0 kg done');
      h.weighIns.set([
        ...weighIns.take(3),
        const WeightEntryData(date: '2026-12-08', weight: 77.0),
      ]);
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_stats'), '3.0 of 6.0 kg done');
      expect(ptText(tester, 'photo_viewer_weight'), '77.0 kg');
    });

    testWidgets('the prediction is the Journey card\'s sentence from the whole '
        'history\'s first and last weigh-in; it does not follow the cursor',
        (tester) async {
      // 80.0 on 1 Dec -> 78.0 on 8 Dec: 2 kg a week, 4 kg to the target.
      final h = await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: ptPng);
      const key = 'photo_viewer_prediction';
      expect(ptText(tester, key), 'At this rate: ~2 weeks to goal');
      await tester.tapAt(at(tester, 1));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(ptText(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(ptText(tester, key), 'At this rate: ~2 weeks to goal');
      // On the first day there is no stats line; the prediction still shows.
      await tester.tapAt(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(stats, findsNothing);
      expect(ptText(tester, key), 'At this rate: ~2 weeks to goal');
      // No goal, or a goal the trend moves away from: no prediction.
      h.profile.set(const {});
      await tester.pump();
      expect(find.byKey(const Key(key)), findsNothing);
      h.profile.set(
          const {'primary_goal': 'build_muscle', 'target_weight_kg': 85.0});
      await tester.pump();
      expect(find.byKey(const Key(key)), findsNothing);
      expect(stats, findsNothing);
    });

    testWidgets('on a weekly graph the prediction uses the real first and '
        'last weigh-in, not the averaged end points', (tester) async {
      const weekly = [
        WeightEntryData(date: '2026-10-05', weight: 90.0), // week mean 89.5
        WeightEntryData(date: '2026-10-07', weight: 89.0),
        WeightEntryData(date: '2026-10-14', weight: 88.5),
        WeightEntryData(date: '2026-10-20', weight: 88.0),
        WeightEntryData(date: '2026-10-28', weight: 87.0),
        WeightEntryData(date: '2026-11-03', weight: 87.4),
        WeightEntryData(date: '2026-11-08', weight: 86.8),
        WeightEntryData(date: '2026-11-12', weight: 86.0),
      ];
      final last = ptPhoto('last', DateTime.utc(2026, 11, 12, 4));
      await ptOpen(tester,
          photos: [last],
          initial: 'last',
          group: const ['last'],
          weighIns: weekly,
          profile: const {'primary_goal': 'lose_fat', 'target_weight_kg': 79.0},
          answer: ptPng);
      // 90.0 -> 86.0 in 38 days = 0.737 kg a week; 7 kg to go = 9.5 -> 10.
      // (From the drawn points, 89.5 -> 86.0 in 36 days, it would be 11.)
      expect(ptText(tester, 'photo_viewer_prediction'),
          'At this rate: ~10 weeks to goal');
      expect(ptText(tester, 'photo_viewer_stats'), '4.0 of 11.0 kg done');
    });

    testWidgets('a short screen draws neither the graph nor the lines',
        (tester) async {
      await ptOpen(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: ptPng,
          size: const Size(700, 400));
      expect(graph, findsNothing);
      expect(stats, findsNothing);
      expect(find.byKey(const Key('photo_viewer_prediction')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the then-vs-now door (slice 3a)', () {
    final compare = find.byKey(const Key('photo_viewer_compare'));

    testWidgets('absent with one photo, present with two', (tester) async {
      final h = await ptOpen(tester,
          photos: [ptP4], initial: 'p4', group: const ['p4'], answer: ptPng);
      expect(compare, findsNothing);
      h.photos.set([ptP3, ptP4]);
      await tester.pumpAndSettle();
      expect(compare, findsOneWidget);
      expect(tester.widget<Text>(find.descendant(
              of: compare, matching: find.byType(Text))).data,
          ProgressPhotoCopy.thenVsNowOpen);
    });

    testWidgets('it opens the screen above the viewer; two taps in one frame '
        'open one', (tester) async {
      final h = await ptOpen(tester,
          photos: [ptP3, ptP4],
          initial: 'p4',
          group: const ['p4'],
          answer: ptPng);
      final before = h.pops.pushes;
      // Two presses before any frame (the button is still the one on screen).
      final press = tester.widget<TextButton>(compare).onPressed!;
      press();
      press();
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsOneWidget);
      expect(h.pops.pushes - before, 1);
      // Closed again: the door opens again.
      await tester.tap(find.byKey(const Key('then_vs_now_close')));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsNothing);
      expect(find.byType(PhotoTimelineViewer), findsOneWidget);
      await tester.tap(compare);
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsOneWidget);
      expect(h.pops.pushes - before, 2);
    });

    testWidgets('beside the counter at 360 px and text scale 2.0: no overflow',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await ptOpen(tester,
          photos: [ptP3, ptP4],
          initial: 'p4',
          group: const ['p3', 'p4'],
          answer: ptPng);
      expect(compare, findsOneWidget);
      expect(find.byKey(const Key('photo_viewer_counter')), findsOneWidget);
      expect(tester.takeException(), isNull);
      // 12 px between the button and the counter.
      expect(
          tester.getTopLeft(find.byKey(const Key('photo_viewer_counter'))).dx -
              tester.getTopRight(compare).dx,
          12);
    });

    testWidgets('with no counter the button keeps 16 px from the edge',
        (tester) async {
      await ptOpen(tester,
          photos: [ptP3, ptP4],
          initial: 'p4',
          group: const ['p4'],
          answer: ptPng);
      expect(find.byKey(const Key('photo_viewer_counter')), findsNothing);
      expect(360 - tester.getTopRight(compare).dx, 16);
    });
  });
}
