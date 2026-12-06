// Weight photo timeline, slice 2b-i PR b (docs/plans/weight-photo-markers.md,
// section 6): the photo viewer. The list, the weigh-ins and the bytes source
// are overridden; the list provider itself over real Hive is
// test/contracts/photo_timeline_provider_behavioral_test.dart.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_view.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';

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
}

/// A bytes source whose answers the test controls per path.
class _Source implements ProgressPhotoBytesSource {
  final Map<String, Completer<Uint8List?>> pending = {};
  final List<String> asked = [];
  final List<String> evicted = [];
  Uint8List? Function(String path)? answer;

  @override
  void evict(String storagePath) => evicted.add(storagePath);

  @override
  Future<Uint8List?> load(String ownerAtStart, String storagePath) {
    asked.add(storagePath);
    final a = answer;
    if (a != null) return Future.value(a(storagePath));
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
}

Future<_Harness> _open(
  WidgetTester tester, {
  required List<PhotoTimelineEntry> photos,
  required String initial,
  required List<String> group,
  List<WeightEntryData> weighIns = const [],
  Uint8List? Function(String path)? answer,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final source = _Source()..answer = answer;
  final pops = _Pops();
  final container = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWith((ref) => ref.watch(_token)),
    photoTimelineProvider.overrideWith(() => _Photos(photos)),
    weightHistoryProvider.overrideWith(() => _WeighIns(weighIns)),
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
