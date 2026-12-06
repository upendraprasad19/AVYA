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
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_view.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';
import 'package:icanbefitter/features/profile/widgets/photo_timeline_graph_view.dart';

import '../helpers/image_fixture.dart';

const _user = 'user-a';

PhotoTimelineEntry _photo(String id, DateTime takenAt, {double? kg}) {
  final ist = takenAt.add(const Duration(hours: 5, minutes: 30));
  return PhotoTimelineEntry(
    id: id,
    storagePath: '$_user/$id.jpg',
    day: DateTime.utc(ist.year, ist.month, ist.day),
    takenAt: takenAt,
    weightKg: kg,
  );
}

// Oldest first, as the provider gives them.
final _p1 = _photo('p1', DateTime.utc(2026, 11, 24, 4));
final _p2 = _photo('p2', DateTime.utc(2026, 12, 1, 4), kg: 79.2);
final _p3 = _photo('p3', DateTime.utc(2026, 12, 2, 4), kg: 78.9);
final _p4 = _photo('p4', DateTime.utc(2026, 12, 8, 4), kg: 78.0);

class _Photos extends PhotoTimelineNotifier {
  _Photos(this._initial);
  final List<PhotoTimelineEntry> _initial;
  @override
  List<PhotoTimelineEntry> build() => _initial;
  void set(List<PhotoTimelineEntry> next) => state = next;
}

class _WeighIns extends WeightHistoryNotifier {
  _WeighIns(this._entries);
  final List<WeightEntryData> _entries;
  @override
  List<WeightEntryData> build() => _entries;
  void set(List<WeightEntryData> next) => state = next;
}

class _Profile extends UserProfileNotifier {
  _Profile(this._initial);
  final Map<String, dynamic> _initial;
  @override
  Map<String, dynamic> build() => _initial;
  void set(Map<String, dynamic> next) => state = next;
}

/// A bytes source whose answers the test controls per path.
class _Source implements ProgressPhotoBytesSource {
  final Map<String, Completer<Uint8List?>> pending = {};
  final List<String> asked = [];
  final List<String> evicted = [];
  Uint8List? Function(String path)? answer;

  /// Paths that stay pending even when [answer] is set.
  final Set<String> hold = {};

  @override
  void evict(String storagePath) => evicted.add(storagePath);

  @override
  Future<Uint8List?> load(String ownerAtStart, String storagePath) {
    asked.add(storagePath);
    final a = answer;
    if (a != null && !hold.contains(storagePath)) {
      return Future.value(a(storagePath));
    }
    return (pending[storagePath] = Completer<Uint8List?>()).future;
  }
}

class _Pops extends NavigatorObserver {
  int pops = 0;
  int removes = 0;
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => pops++;
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      removes++;
}

final _token = StateProvider<String>((_) => _user);

class _Harness {
  _Harness(this.container, this.source, this.pops);
  final ProviderContainer container;
  final _Source source;
  final _Pops pops;
  _Photos get photos =>
      container.read(photoTimelineProvider.notifier) as _Photos;
  _Profile get profile =>
      container.read(userProfileProvider.notifier) as _Profile;
  _WeighIns get weighIns =>
      container.read(weightHistoryProvider.notifier) as _WeighIns;
}

Future<_Harness> _open(
  WidgetTester tester, {
  required List<PhotoTimelineEntry> photos,
  required String initial,
  required List<String> group,
  List<WeightEntryData> weighIns = const [],
  Uint8List? Function(String path)? answer,
  Size size = const Size(360, 800),
  Map<String, dynamic> profile = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final source = _Source()..answer = answer;
  final pops = _Pops();
  final container = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWith((ref) => ref.watch(_token)),
    photoTimelineProvider.overrideWith(() => _Photos(photos)),
    weightHistoryProvider.overrideWith(() => _WeighIns(weighIns)),
    userProfileProvider.overrideWith(() => _Profile(profile)),
    progressPhotoBytesSourceProvider.overrideWithValue(source),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      navigatorObservers: [pops],
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  fullscreenDialog: true,
                  builder: (_) =>
                      PhotoTimelineViewer(initialPhotoId: initial, group: group),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return _Harness(container, source, pops);
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

Uint8List _png(String _) => Uint8List.fromList(kTinyPng);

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
      expect(photoTimelineWeightFor(_p3, weighIns), 79.4);
      expect(photoTimelineWeightFor(_p4, weighIns), 78.0,
          reason: 'no weigh-in that day: the weight saved with the photo');
      expect(photoTimelineWeightFor(_p1, weighIns), isNull);
    });

    test('the photo day is the IST day: 18:45 UTC belongs to the next day', () {
      final late = _photo('late', DateTime.utc(2026, 12, 6, 18, 45));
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
      final list = [_p1, _p2, _p4];
      expect(photoTimelineIndexOf(list, 'p2', null), 1);
      // p3 (2 Dec) was showing and is gone: p2 (1 Dec) is nearer than p4.
      expect(photoTimelineIndexOf(list, 'p3', _p3.takenAt), 1);
      expect(photoTimelineIndexOf(list, 'gone', null), 2, reason: 'the latest');
      expect(photoTimelineIndexOf(const [], 'p2', null), -1);
    });
  });

  group('the viewer', () {
    final all = [_p1, _p2, _p3, _p4];

    testWidgets('opens on the given photo with its date, weight and counter',
        (tester) async {
      final h = await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p2', 'p3', 'p4'],
          weighIns: const [WeightEntryData(date: '2026-12-08', weight: 77.6)],
          answer: _png);
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');
      expect(_text(tester, 'photo_viewer_weight'), '77.6 kg',
          reason: "the day's weigh-in, not the 78.0 saved with the photo");
      expect(_text(tester, 'photo_viewer_counter'), '1 of 3');
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
      expect(h.source.asked, ['$_user/p4.jpg']);
    });

    testWidgets('back and next walk every photo in date order; the counter '
        'shows only inside the tapped ring', (tester) async {
      await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p2', 'p3', 'p4'],
          answer: _png);
      IconButton button(String key) =>
          tester.widget<IconButton>(find.byKey(Key(key)));
      expect(button('photo_viewer_next').onPressed, isNull,
          reason: 'p4 is the newest');

      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(_text(tester, 'photo_viewer_counter'), '2 of 3');
      expect(_text(tester, 'photo_viewer_weight'), '78.9 kg');

      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'photo_viewer_counter'), '3 of 3');

      await tester.tap(find.byKey(const Key('photo_viewer_back')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'photo_viewer_date'), '24 Nov 2026');
      expect(find.byKey(const Key('photo_viewer_counter')), findsNothing,
          reason: 'p1 is outside the tapped ring');
      expect(find.byKey(const Key('photo_viewer_weight')), findsNothing,
          reason: 'no weigh-in that day and no weight saved with it');
      expect(button('photo_viewer_back').onPressed, isNull,
          reason: 'p1 is the oldest');

      await tester.tap(find.byKey(const Key('photo_viewer_next')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'photo_viewer_date'), '1 Dec 2026');
    });

    testWidgets('a ring of one photo shows no counter', (tester) async {
      await _open(tester,
          photos: all, initial: 'p1', group: const ['p1'], answer: _png);
      expect(find.byKey(const Key('photo_viewer_counter')), findsNothing);
    });

    testWidgets('loading, then failed with RETRY, then the photo; the date '
        'shows throughout', (tester) async {
      final h = await _openPending(tester, all);
      expect(find.byKey(const Key('photo_viewer_loading')), findsOneWidget);
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');

      h.source.pending['$_user/p4.jpg']!.complete(null);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('photo_viewer_failed')), findsOneWidget);
      expect(find.text(ProgressPhotoCopy.viewerLoadFailed), findsOneWidget);
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');

      h.source.answer = _png;
      await tester.tap(find.byKey(const Key('photo_viewer_retry')));
      await tester.pump();
      await tester.pump();
      expect(h.source.asked, ['$_user/p4.jpg', '$_user/p4.jpg']);
      expect(h.source.evicted, ['$_user/p4.jpg'],
          reason: 'RETRY forgets held bytes first (they may not decode)');
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
    });

    testWidgets('a ring photo deleted while the viewer is open is no longer '
        'counted', (tester) async {
      final h = await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p2', 'p3', 'p4'],
          answer: _png);
      expect(_text(tester, 'photo_viewer_counter'), '1 of 3');
      h.photos.set([_p1, _p2, _p4]);
      await tester.pumpAndSettle();
      expect(_text(tester, 'photo_viewer_counter'), '1 of 2');
      h.photos.set([_p1, _p4]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo_viewer_counter')), findsNothing,
          reason: 'a ring of one shows no counter');
    });

    testWidgets('an account change while ANOTHER route is on top still takes '
        'the viewer away, and leaves that route alone', (tester) async {
      final h = await _open(tester,
          photos: all, initial: 'p4', group: const ['p4'], answer: _png);
      final context = tester.element(find.byType(PhotoTimelineViewer));
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('on top')))));
      await tester.pumpAndSettle();
      expect(find.text('on top'), findsOneWidget);

      h.container.read(_token.notifier).state = '<anon>';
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
      final h = await _open(tester,
          photos: [_p4], initial: 'p4', group: const ['p4'], answer: _png);
      final context = tester.element(find.byType(PhotoTimelineViewer));
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('on top')))));
      await tester.pumpAndSettle();
      h.container.read(_token.notifier).state = 'user-b';
      await tester.pump();
      h.container.read(_token.notifier).state = 'user-c';
      await tester.pumpAndSettle();
      expect(h.pops.removes, 1);
      expect(h.pops.pops, 0);
      expect(find.text('on top'), findsOneWidget);
    });

    testWidgets('close pops once', (tester) async {
      final h = await _open(tester,
          photos: all, initial: 'p4', group: const ['p4'], answer: _png);
      await tester.tap(find.byKey(const Key('photo_viewer_close')));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(h.pops.pops, 1);
    });

    testWidgets('an account change closes it', (tester) async {
      final h = await _open(tester,
          photos: all, initial: 'p4', group: const ['p4'], answer: _png);
      h.container.read(_token.notifier).state = '<anon>';
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(h.pops.pops, 1);
    });

    testWidgets('the shown photo is deleted: the nearest one shows',
        (tester) async {
      final h = await _open(tester,
          photos: all,
          initial: 'p3',
          group: const ['p2', 'p3'],
          answer: _png);
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
      h.photos.set([_p1, _p2, _p4]);
      await tester.pumpAndSettle();
      expect(_text(tester, 'photo_viewer_date'), '1 Dec 2026');
      expect(h.pops.pops, 0);
    });

    testWidgets('the last photo is deleted: it closes', (tester) async {
      final h = await _open(tester,
          photos: [_p4], initial: 'p4', group: const ['p4'], answer: _png);
      h.photos.set(const []);
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(h.pops.pops, 1);
    });

    testWidgets('the account changes AND the list empties in one frame: one '
        'pop, the page underneath stays', (tester) async {
      final h = await _open(tester,
          photos: [_p4], initial: 'p4', group: const ['p4'], answer: _png);
      h.photos.set(const []);
      h.container.read(_token.notifier).state = '<anon>';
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
    final p4b = _photo('p4b', DateTime.utc(2026, 12, 8, 9));
    final all = [_p1, _p2, _p3, _p4];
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

    Future<_Harness> open(WidgetTester tester,
            {String initial = 'p4',
            List<PhotoTimelineEntry>? photos,
            List<WeightEntryData> w = weighIns,
            Size size = const Size(360, 800)}) =>
        _open(tester,
            photos: photos ?? all,
            initial: initial,
            group: [initial],
            weighIns: w,
            answer: _png,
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
      expect(_text(tester, 'photo_viewer_date'), '24 Nov 2026');
      expect(cursorX(tester), isNull);
      expect(data(tester).lineBarsData, hasLength(2),
          reason: 'the line and the rings; no cursor dot');
    });

    testWidgets('a slide across a 100-day gap: the nearest point at every '
        'finger position', (tester) async {
      // Only p4, so no photo ring sits inside the gap.
      await open(tester, photos: [_p4], w: const [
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
      expect(h.source.asked, ['$_user/p4.jpg']);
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
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026',
          reason: 'resting on a point with no photo keeps the photo');
      expect(h.source.asked, ['$_user/p4.jpg'],
          reason: 'p3 was only crossed');
      // Rest on p2's point.
      await g.moveTo(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026',
          reason: 'not yet 120 ms');
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '1 Dec 2026');
      expect(cursorX(tester), 0);
      expect(h.source.asked, ['$_user/p4.jpg', '$_user/p2.jpg']);
      await g.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_text(tester, 'photo_viewer_date'), '1 Dec 2026');
    });

    testWidgets('lifting the finger on a photo point shows its photo at once',
        (tester) async {
      await open(tester);
      await tester.tapAt(at(tester, 1));
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(cursorX(tester), 1);
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('a tap on a plain point moves the cursor and keeps the photo; '
        'next / back bring the cursor back to the photo', (tester) async {
      await open(tester, initial: 'p3');
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(cursorX(tester), 4);
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
      await tester.tap(find.byKey(const Key('photo_viewer_next')));
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');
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
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');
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
      h.source.hold.addAll(['$_user/p3.jpg', '$_user/p2.jpg']);
      await tester.tapAt(at(tester, 1));
      await tester.pump();
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(find.byKey(const Key('photo_viewer_loading')), findsNothing);
      expect(find.byKey(const ValueKey('photo_viewer_zoom_p4')),
          findsOneWidget, reason: 'the old image, still keyed as p4');
      h.source.pending['$_user/p3.jpg']!.complete(Uint8List.fromList(kTinyPng));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('photo_viewer_zoom_p3')),
          findsOneWidget, reason: 'a new key: the zoom starts afresh');
      expect(find.byKey(const ValueKey('photo_viewer_zoom_p4')), findsNothing);

      // p2 fails to load: no stale image under the failed state, and none
      // while the photo after it loads.
      await tester.tapAt(at(tester, 0));
      await tester.pump();
      h.source.pending['$_user/p2.jpg']!.complete(null);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('photo_viewer_failed')), findsOneWidget);
      h.source.hold.add('$_user/p4.jpg');
      h.container.invalidate(progressPhotoBytesProvider('$_user/p4.jpg'));
      await tester.tapAt(at(tester, 7));
      await tester.pump();
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');
      expect(find.byKey(const Key('photo_viewer_loading')), findsOneWidget);
      expect(find.byKey(const Key('photo_viewer_image')), findsNothing);
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('an account change never leaves the old account\'s photo on '
        'screen while the viewer closes', (tester) async {
      final h = await open(tester);
      expect(find.byKey(const Key('photo_viewer_image')), findsOneWidget);
      h.source.hold.add('$_user/p4.jpg');
      h.container.read(_token.notifier).state = 'user-b';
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
      h.container.read(_token.notifier).state = 'user-b';
      await tester.pump();
      // More finger movement while it closes starts nothing either.
      await g.moveTo(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 150));
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');
      expect(h.source.asked.where((p) => p != '$_user/p4.jpg'), isEmpty);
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
      expect(_text(tester, 'photo_viewer_date'), '1 Dec 2026');
    });

    testWidgets('the shown photo is deleted while the cursor is on a plain '
        'point: the nearest photo shows, the cursor stays', (tester) async {
      final h = await open(tester);
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(cursorX(tester), 4);
      expect(data(tester).lineBarsData[1].spots, hasLength(3));
      h.photos.set([_p1, _p2, _p3]);
      await tester.pump();
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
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
    final all = [_p1, _p2, _p3, _p4];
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
      await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: _png);
      expect(_text(tester, 'photo_viewer_stats'), '2.0 of 6.0 kg done');
      expect(readout, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plain point: the read-out names its day and weigh-in, the '
        'stats describe it, the photo stays; on a photo point the read-out '
        'goes; the first day has no stats', (tester) async {
      await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: _png);
      await tester.tapAt(at(tester, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_text(tester, 'photo_viewer_cursor_readout'),
          '5 Dec 2026 · 79.0 kg');
      expect(_text(tester, 'photo_viewer_stats'), '1.0 of 6.0 kg done');
      expect(_text(tester, 'photo_viewer_date'), '8 Dec 2026');

      await tester.tapAt(at(tester, 1));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(readout, findsNothing, reason: 'the cursor is on the photo');
      expect(_text(tester, 'photo_viewer_stats'), '0.5 of 6.0 kg done');

      await tester.tapAt(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '1 Dec 2026');
      expect(stats, findsNothing, reason: 'the first weigh-in is the start');
      expect(readout, findsNothing);
    });

    testWidgets('the stats follow the finger at every step of a slide',
        (tester) async {
      await _open(tester,
          photos: [_p4],
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: _png);
      final g = await tester.startGesture(at(tester, 7));
      await tester.pump();
      for (final (x, want) in [
        (4.0, '1.0 of 6.0 kg done'),
        (1.0, '0.5 of 6.0 kg done'),
        (5.8, '2.0 of 6.0 kg done'),
      ]) {
        await g.moveTo(at(tester, x));
        await tester.pump();
        expect(_text(tester, 'photo_viewer_stats'), want, reason: 'day $x');
      }
      await g.moveTo(at(tester, 0));
      await tester.pump();
      expect(stats, findsNothing);
      expect(_text(tester, 'photo_viewer_cursor_readout'),
          '1 Dec 2026 · 80.0 kg');
      await g.up();
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('no goal and no target (D11): the change since the first '
        'weigh-in; a goal set later turns it into X of Y', (tester) async {
      final h = await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          answer: _png);
      expect(_text(tester, 'photo_viewer_stats'),
          '−2.0 kg since 1 Dec 2026');
      h.profile.set(cut);
      await tester.pump();
      expect(_text(tester, 'photo_viewer_stats'), '2.0 of 6.0 kg done');
      h.profile.set(const {'primary_goal': 'lose_fat'});
      await tester.pump();
      expect(_text(tester, 'photo_viewer_stats'),
          '−2.0 kg since 1 Dec 2026', reason: 'a missing target is 0');
      h.profile.set(const {'target_weight_kg': 74.0});
      await tester.pump();
      expect(_text(tester, 'photo_viewer_stats'),
          '−2.0 kg since 1 Dec 2026',
          reason: 'a target with no goal is not a Cut');
      // Wrongly typed stored values read as "none"; nothing throws.
      h.profile.set(const {'primary_goal': 7, 'target_weight_kg': '74'});
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_text(tester, 'photo_viewer_stats'),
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
      final tue = _photo('tue', DateTime.utc(2026, 11, 3, 4));
      await _open(tester,
          photos: [tue],
          initial: 'tue',
          group: const ['tue'],
          weighIns: weekly,
          profile: const {'primary_goal': 'lose_fat', 'target_weight_kg': 82.0},
          answer: _png);
      expect(tester.widget<LineChart>(graph).data.lineBarsData.first.spots,
          hasLength(6));
      // The photo's week is drawn at Sun 8 Nov (86.8); the photo is Tue 3 Nov.
      expect(_text(tester, 'photo_viewer_date'), '3 Nov 2026');
      expect(_text(tester, 'photo_viewer_weight'), '87.4 kg');
      expect(_text(tester, 'photo_viewer_stats'), '2.6 of 8.0 kg done',
          reason: '90.0 - 87.4, the same day and weight as the header');
      expect(readout, findsNothing);

      // A plain weekly point: its last weigh-in day and that real weigh-in.
      await tester.tapAt(at(tester, 21));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_text(tester, 'photo_viewer_cursor_readout'),
          '28 Oct 2026 · 87.0 kg');
      expect(_text(tester, 'photo_viewer_stats'), '3.0 of 8.0 kg done');

      // The first weekly point is two days after the first weigh-in: 90 -> 89.
      await tester.tapAt(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_text(tester, 'photo_viewer_cursor_readout'),
          '7 Oct 2026 · 89.0 kg');
      expect(_text(tester, 'photo_viewer_stats'), '1.0 of 8.0 kg done');

      // Back onto the photo's week: the photo's own day again.
      await tester.tapAt(at(tester, 32));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_text(tester, 'photo_viewer_stats'), '2.6 of 8.0 kg done');
      expect(readout, findsNothing);
    });

    testWidgets('a new weigh-in while the viewer is open changes the stats',
        (tester) async {
      final h = await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: _png);
      expect(_text(tester, 'photo_viewer_stats'), '2.0 of 6.0 kg done');
      h.weighIns.set([
        ...weighIns.take(3),
        const WeightEntryData(date: '2026-12-08', weight: 77.0),
      ]);
      await tester.pump();
      expect(_text(tester, 'photo_viewer_stats'), '3.0 of 6.0 kg done');
      expect(_text(tester, 'photo_viewer_weight'), '77.0 kg');
    });

    testWidgets('the prediction is the Journey card\'s sentence from the whole '
        'history\'s first and last weigh-in; it does not follow the cursor',
        (tester) async {
      // 80.0 on 1 Dec -> 78.0 on 8 Dec: 2 kg a week, 4 kg to the target.
      final h = await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: _png);
      const key = 'photo_viewer_prediction';
      expect(_text(tester, key), 'At this rate: ~2 weeks to goal');
      await tester.tapAt(at(tester, 1));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(_text(tester, 'photo_viewer_date'), '2 Dec 2026');
      expect(_text(tester, key), 'At this rate: ~2 weeks to goal');
      // On the first day there is no stats line; the prediction still shows.
      await tester.tapAt(at(tester, 0));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(stats, findsNothing);
      expect(_text(tester, key), 'At this rate: ~2 weeks to goal');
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
      final last = _photo('last', DateTime.utc(2026, 11, 12, 4));
      await _open(tester,
          photos: [last],
          initial: 'last',
          group: const ['last'],
          weighIns: weekly,
          profile: const {'primary_goal': 'lose_fat', 'target_weight_kg': 79.0},
          answer: _png);
      // 90.0 -> 86.0 in 38 days = 0.737 kg a week; 7 kg to go = 9.5 -> 10.
      // (From the drawn points, 89.5 -> 86.0 in 36 days, it would be 11.)
      expect(_text(tester, 'photo_viewer_prediction'),
          'At this rate: ~10 weeks to goal');
      expect(_text(tester, 'photo_viewer_stats'), '4.0 of 11.0 kg done');
    });

    testWidgets('a short screen draws neither the graph nor the lines',
        (tester) async {
      await _open(tester,
          photos: all,
          initial: 'p4',
          group: const ['p4'],
          weighIns: weighIns,
          profile: cut,
          answer: _png,
          size: const Size(700, 400));
      expect(graph, findsNothing);
      expect(stats, findsNothing);
      expect(find.byKey(const Key('photo_viewer_prediction')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

Future<_Harness> _openPending(
        WidgetTester tester, List<PhotoTimelineEntry> photos) =>
    _openNoSettle(tester, photos);

/// Like [_open] but the bytes stay pending (a skeleton would never settle).
Future<_Harness> _openNoSettle(
    WidgetTester tester, List<PhotoTimelineEntry> photos) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final source = _Source();
  final pops = _Pops();
  final container = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWith((ref) => ref.watch(_token)),
    photoTimelineProvider.overrideWith(() => _Photos(photos)),
    weightHistoryProvider.overrideWith(() => _WeighIns(const [])),
    userProfileProvider.overrideWith(() => _Profile(const {})),
    progressPhotoBytesSourceProvider.overrideWithValue(source),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      navigatorObservers: [pops],
      home: const PhotoTimelineViewer(initialPhotoId: 'p4', group: ['p4']),
    ),
  ));
  await tester.pump();
  return _Harness(container, source, pops);
}
