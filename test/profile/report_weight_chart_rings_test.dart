// Weight photo timeline, slice 3c (docs/plans/weight-photo-report-rings.md):
// the Reports chart's ring wiring, by behaviour, and the screen's call site
// (presence pins on the comment-stripped source).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/services/report_photo_rings.dart';
import 'package:icanbefitter/features/profile/widgets/report_weight_chart_rings.dart';

class _Photos extends PhotoTimelineNotifier {
  _Photos(this._initial);
  final List<PhotoTimelineEntry> _initial;
  @override
  List<PhotoTimelineEntry> build() => _initial;
  void set(List<PhotoTimelineEntry> next) => state = next;
}

PhotoTimelineEntry _photo(String id, int y, int m, int d) =>
    PhotoTimelineEntry(
      id: id,
      storagePath: 'u/$id.jpg',
      day: DateTime.utc(y, m, d),
      takenAt: DateTime.utc(y, m, d, 4, 30),
      weightKg: null,
    );

Map<String, dynamic> _e(String date) => {'date': date, 'weight_kg': 80.0};

class _Host {
  final List<Set<int>> rings = [];
  int refreshes = 0;
  late ProviderContainer container;
  _Photos get photos => container.read(photoTimelineProvider.notifier) as _Photos;
}

Future<_Host> _pump(
  WidgetTester tester, {
  required List<Map<String, dynamic>> entries,
  required List<PhotoTimelineEntry> photos,
  Future<void> Function()? refresh,
}) async {
  final h = _Host();
  h.container = ProviderContainer(overrides: [
    photoTimelineProvider.overrideWith(() => _Photos(photos)),
  ]);
  addTearDown(h.container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: MaterialApp(
      home: Scaffold(
        body: ReportWeightChartWithRings(
          entries: entries,
          refresh: refresh ??
              () async {
                h.refreshes++;
              },
          chart: (r) {
            h.rings.add(r);
            return const SizedBox.expand(key: Key('chart'));
          },
        ),
      ),
    ),
  ));
  return h;
}

final _caption = find.byKey(const Key('reports_photo_ring_caption'));

/// Comment-free source (line and block comments; the screen has no `//`
/// inside a string on the lines pinned here).
String _stripped(String path) => File(path)
    .readAsStringSync()
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((l) {
      final i = l.indexOf('//');
      return i < 0 ? l : l.substring(0, i);
    })
    .join('\n');

void main() {
  testWidgets('the chart gets the indexes of ITS entries whose day has a photo',
      (tester) async {
    // A filtered list (the screen hands over only the range's entries).
    final h = await _pump(tester,
        entries: [_e('2026-12-01'), _e('2026-12-03'), _e('2026-12-05')],
        photos: [_photo('old', 2026, 10, 1), _photo('a', 2026, 12, 3)]);
    expect(h.rings.last, {1});
    expect(_caption, findsOneWidget);
    expect(tester.widget<Text>(_caption).data, kReportPhotoRingCaption);
    expect(tester.getSize(find.byKey(const Key('chart'))).height, 180);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no photo on a drawn day: an empty set and no caption',
      (tester) async {
    final h = await _pump(tester,
        entries: [_e('2026-12-01')], photos: [_photo('a', 2026, 12, 2)]);
    expect(h.rings.last, isEmpty);
    expect(_caption, findsNothing);
  });

  testWidgets('a new photo list redraws the rings', (tester) async {
    final h = await _pump(tester,
        entries: [_e('2026-12-01'), _e('2026-12-03')], photos: const []);
    expect(h.rings.last, isEmpty);
    expect(_caption, findsNothing);
    h.photos.set([_photo('a', 2026, 12, 1)]);
    await tester.pump();
    expect(h.rings.last, {0});
    expect(_caption, findsOneWidget);
    h.photos.set(const []);
    await tester.pump();
    expect(h.rings.last, isEmpty);
    expect(_caption, findsNothing);
  });

  testWidgets('one refresh per mount, none after it is removed',
      (tester) async {
    final h = await _pump(tester, entries: [_e('2026-12-01')], photos: const []);
    expect(h.refreshes, 1);
    await tester.pump();
    h.photos.set([_photo('a', 2026, 12, 1)]);
    await tester.pump();
    expect(h.refreshes, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(h.refreshes, 1);
  });

  testWidgets('a refresh that throws at once is swallowed', (tester) async {
    await _pump(tester,
        entries: [_e('2026-12-01')],
        photos: const [],
        refresh: () => throw StateError('box closed'));
    await tester.pump();
    expect(find.byKey(const Key('chart')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refresh that fails later is swallowed', (tester) async {
    await _pump(tester,
        entries: [_e('2026-12-01')],
        photos: const [],
        refresh: () async => throw StateError('offline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(tester.takeException(), isNull);
  });

  group('the Reports screen call site (presence only)', () {
    final src = _stripped('lib/features/profile/screens/reports_screen.dart');

    test('the chart is hosted by the rings widget, over the FILTERED list', () {
      expect(
          RegExp(r'ReportWeightChartWithRings\(\s*entries:\s*filtered,\s*chart:\s*\(rings\)\s*=>\s*_buildLineChart\(\s*filtered,\s*targetWeight,\s*photoRings:\s*rings\s*\)')
              .hasMatch(src),
          isTrue);
    });

    test('the dots are the one pure value; no dot literal is left', () {
      expect(
          RegExp(r'dotData:\s*reportWeightDotData\(\s*entries\.length,\s*photoRings\s*,?\s*\)')
              .allMatches(src)
              .length,
          1);
      expect(src.contains('FlDotData('), isFalse);
      expect(src.contains('required Set<int> photoRings'), isTrue);
    });

    test('the screen itself names no photo provider and no token', () {
      expect(src.contains('photoTimelineProvider'), isFalse);
      expect(src.contains('authUserIdTokenProvider'), isFalse);
    });
  });
}
