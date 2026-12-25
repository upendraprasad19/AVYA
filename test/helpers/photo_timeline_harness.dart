// The photo timeline screens' shared widget-test harness (weight photo timeline,
// slice 3a): moved unchanged in behaviour from photo_timeline_viewer_test.dart,
// with public names, so the viewer test and the then-vs-now screen test drive
// the same overrides (the list, the weigh-ins, the profile, the bytes source,
// the token).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';

import 'image_fixture.dart';

const ptUser = 'user-a';

PhotoTimelineEntry ptPhoto(String id, DateTime takenAt, {double? kg}) {
  final ist = takenAt.add(const Duration(hours: 5, minutes: 30));
  return PhotoTimelineEntry(
    id: id,
    storagePath: '$ptUser/$id.jpg',
    day: DateTime.utc(ist.year, ist.month, ist.day),
    takenAt: takenAt,
    weightKg: kg,
  );
}

// Oldest first, as the provider gives them.
final ptP1 = ptPhoto('p1', DateTime.utc(2026, 11, 24, 4));
final ptP2 = ptPhoto('p2', DateTime.utc(2026, 12, 1, 4), kg: 79.2);
final ptP3 = ptPhoto('p3', DateTime.utc(2026, 12, 2, 4), kg: 78.9);
final ptP4 = ptPhoto('p4', DateTime.utc(2026, 12, 8, 4), kg: 78.0);

class PtPhotos extends PhotoTimelineNotifier {
  PtPhotos(this._initial);
  final List<PhotoTimelineEntry> _initial;
  @override
  List<PhotoTimelineEntry> build() => _initial;
  void set(List<PhotoTimelineEntry> next) => state = next;
}

class PtWeighIns extends WeightHistoryNotifier {
  PtWeighIns(this._entries);
  final List<WeightEntryData> _entries;
  @override
  List<WeightEntryData> build() => _entries;
  void set(List<WeightEntryData> next) => state = next;
}

class PtProfile extends UserProfileNotifier {
  PtProfile(this._initial);
  final Map<String, dynamic> _initial;
  @override
  Map<String, dynamic> build() => _initial;
  void set(Map<String, dynamic> next) => state = next;
}

/// A bytes source whose answers the test controls per path.
class PtSource implements ProgressPhotoBytesSource {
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

class PtPops extends NavigatorObserver {
  int pushes = 0;
  int pops = 0;
  int removes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pushes++;
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => pops++;
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      removes++;
}

final ptToken = StateProvider<String>((_) => ptUser);

class PtHarness {
  PtHarness(this.container, this.source, this.pops);
  final ProviderContainer container;
  final PtSource source;
  final PtPops pops;
  PtPhotos get photos =>
      container.read(photoTimelineProvider.notifier) as PtPhotos;
  PtProfile get profile =>
      container.read(userProfileProvider.notifier) as PtProfile;
  PtWeighIns get weighIns =>
      container.read(weightHistoryProvider.notifier) as PtWeighIns;
}

Future<PtHarness> ptOpen(
  WidgetTester tester, {
  required List<PhotoTimelineEntry> photos,
  required String initial,
  required List<String> group,
  List<WeightEntryData> weighIns = const [],
  Uint8List? Function(String path)? answer,
  Size size = const Size(360, 800),
  double textScale = 1,
  Map<String, dynamic> profile = const {},
  // Further overrides of the caller's own (AS1b3: the goal forecast, which
  // would be null here because the harness opens no Hive session).
  List<Override> extraOverrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final source = PtSource()..answer = answer;
  final pops = PtPops();
  final container = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWith((ref) => ref.watch(ptToken)),
    photoTimelineProvider.overrideWith(() => PtPhotos(photos)),
    weightHistoryProvider.overrideWith(() => PtWeighIns(weighIns)),
    userProfileProvider.overrideWith(() => PtProfile(profile)),
    progressPhotoBytesSourceProvider.overrideWithValue(source),
    ...extraOverrides,
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      navigatorObservers: [pops],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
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
  return PtHarness(container, source, pops);
}

String ptText(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

Uint8List ptPng(String _) => Uint8List.fromList(kTinyPng);

Future<PtHarness> ptOpenPending(
        WidgetTester tester, List<PhotoTimelineEntry> photos) =>
    ptOpenNoSettle(tester, photos);

/// Like [ptOpen] but the bytes stay pending (a skeleton would never settle).
Future<PtHarness> ptOpenNoSettle(
    WidgetTester tester, List<PhotoTimelineEntry> photos) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final source = PtSource();
  final pops = PtPops();
  final container = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWith((ref) => ref.watch(ptToken)),
    photoTimelineProvider.overrideWith(() => PtPhotos(photos)),
    weightHistoryProvider.overrideWith(() => PtWeighIns(const [])),
    userProfileProvider.overrideWith(() => PtProfile(const {})),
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
  return PtHarness(container, source, pops);
}
