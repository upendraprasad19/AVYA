// The real WEIGHT TREND card and its photo days (weight photo timeline slice
// 2b-i; the dots are OI-645, founder decisions W1 and W3 of 2026-12-07): a
// weigh-in is a gold dot, a weigh-in with a photo a green dot, a photo on a day
// with no weigh-in a green dot of its own; no ring anywhere; a quick tap near
// a green dot (and only there) reports it.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

String _d(DateTime t) => '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

WeightTrendPhoto _photo(String id, DateTime day, {double? kg}) =>
    WeightTrendPhoto(
        id: id,
        day: day,
        takenAt: day.add(const Duration(hours: 6, minutes: 30)),
        weightKg: kg);

final _start = DateTime.utc(2026, 11, 23); // a Monday

/// Weigh-ins on [days] (offsets from [_start]), all [kg] unless [kgOf] says.
List<WeightTrendPoint> _entries(Iterable<int> days,
        {double kg = 80, double Function(int day)? kgOf}) =>
    [
      for (final i in days)
        WeightTrendPoint(
            date: _d(_start.add(Duration(days: i))),
            weight: kgOf == null ? kg : kgOf(i)),
    ];

Future<List<WeightTrendMarker>> _pump(
  WidgetTester tester,
  List<WeightTrendPoint> entries, {
  List<WeightTrendPhoto> photos = const [],
  double target = 0,
  bool withCallback = true,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final taps = <WeightTrendMarker>[];
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: WeightTrendChart(
            entries: entries,
            targetWeight: target,
            photos: photos,
            onPhotoMarkerTap: withCallback ? taps.add : null,
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return taps;
}

LineChartData _data(WidgetTester tester) =>
    tester.widget<LineChart>(find.byType(LineChart)).data;

/// The painter bar 0 uses for its spot [i].
FlDotCirclePainter _dot(LineChartData data, int i) {
  final bar = data.lineBarsData[0];
  return bar.dotData.getDotPainter(bar.spots[i], 0, bar, i)
      as FlDotCirclePainter;
}

final _legend = find.byKey(const Key('weight_trend_legend'));

/// The legend's photo entry, whatever its wording (with or without a tap).
final _photoLegend =
    find.descendant(of: _legend, matching: find.textContaining('PHOTO'));

Finder _chip(int i) => find.byKey(Key('weight_trend_lane_chip_$i'));
final _anyChip = find.byWidgetPredicate((w) =>
    w.key is ValueKey<String> &&
    (w.key! as ValueKey<String>).value.startsWith('weight_trend_lane_chip_'));

double _graphHeight(WidgetTester tester) =>
    tester.getSize(find.byType(WeightTrendGraph)).height;

void main() {
  // 13 weigh-ins over 14 days, none on day 5 (x = 0..13 without 5).
  final gapAtFive = _entries([0, 1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13]);

  testWidgets('no photos: one straight bar of gold dots, no touch callback, '
      'the axis fitted to the data', (tester) async {
    await _pump(tester, gapAtFive);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(1));
    final bar = data.lineBarsData.single;
    expect(bar.spots, hasLength(13));
    expect(bar.isCurved, isFalse);
    expect(data.minX, 0);
    expect(data.maxX, 13);
    // 80 flat: drawn across the 2 kg minimum span (founder 2026-12-14).
    expect(data.minY, closeTo(79, 1e-9));
    expect(data.maxY, closeTo(81, 1e-9));
    expect(data.lineTouchData.touchCallback, isNull);
    for (var i = 0; i < 13; i++) {
      expect(_dot(data, i).color, AppColors.accent);
      expect(_dot(data, i).radius, 3);
    }
    expect(find.descendant(of: _legend, matching: find.text('WEIGH-IN')),
        findsOneWidget);
    expect(_photoLegend, findsNothing);
    expect(_anyChip, findsNothing);
  });

  testWidgets('photos that yield no dot: still one bar, no callback, no green '
      'legend entry', (tester) async {
    await _pump(tester, gapAtFive,
        photos: [_photo('old', _start.subtract(const Duration(days: 3)))]);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(1));
    expect(data.lineTouchData.touchCallback, isNull);
    expect(_photoLegend, findsNothing);
    expect(_anyChip, findsNothing);
  });

  testWidgets('a photo on a weigh-in day turns THAT dot green; a photo on a '
      'day with no weigh-in is a green dot of its own; nothing is a ring',
      (tester) async {
    await _pump(tester, gapAtFive, photos: [
      _photo('on-point', _start.add(const Duration(days: 2))),
      _photo('free', _start.add(const Duration(days: 5)), kg: 80.4),
    ]);
    final data = _data(tester);
    expect(data.lineBarsData, hasLength(2));
    expect(data.lineBarsData[0].spots, hasLength(13));
    // Bar 0: index 2 (day 2) is green and larger, its neighbours gold.
    expect(_dot(data, 2).color, AppColors.ok);
    expect(_dot(data, 2).radius, kWeightTrendPhotoDotRadius);
    expect(_dot(data, 1).color, AppColors.accent);
    expect(_dot(data, 3).color, AppColors.accent);
    // The photo-only day: a bar that draws one green dot and no line.
    final free = data.lineBarsData[1];
    expect(free.spots, [const FlSpot(5, 80.4)]);
    expect(free.barWidth, 0);
    final freeDot = free.dotData.getDotPainter(free.spots[0], 0, free, 0)
        as FlDotCirclePainter;
    expect(freeDot.color, AppColors.ok);
    expect(freeDot.radius, kWeightTrendPhotoDotRadius);
    // No ring: no dot is a background-filled circle with a coloured stroke.
    for (var i = 0; i < 13; i++) {
      expect(_dot(data, i).color, isNot(AppColors.bg));
      expect(_dot(data, i).strokeColor, AppColors.bg);
    }
    expect(freeDot.strokeColor, AppColors.bg);
    expect(data.lineTouchData.touchCallback, isNotNull);
    expect(_photoLegend, findsOneWidget);
    expect(tester.widget<Text>(_photoLegend).data, 'PHOTO · TAP TO VIEW');
  });

  testWidgets('green dots draw with no callback given, and then no touch '
      'callback is installed', (tester) async {
    await _pump(tester, gapAtFive,
        photos: [_photo('p', _start.add(const Duration(days: 2)))],
        withCallback: false);
    final data = _data(tester);
    expect(_dot(data, 2).color, AppColors.ok);
    expect(data.lineTouchData.touchCallback, isNull);
  });

  testWidgets('above 120 drawn days the gold dots are not drawn, the green '
      'ones are, and the legend drops WEIGH-IN', (tester) async {
    // 61 days: gold at radius 2.
    await _pump(tester, _entries(List.generate(61, (i) => i)));
    expect(_dot(_data(tester), 0).radius, 2);

    await _pump(tester, _entries(List.generate(130, (i) => i)),
        photos: [_photo('p', _start.add(const Duration(days: 100)))]);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    final data = _data(tester);
    final bar = data.lineBarsData[0];
    expect(bar.spots, hasLength(130));
    expect(bar.dotData.show, isTrue);
    expect(bar.dotData.checkToShowDot(bar.spots[99], bar), isFalse);
    expect(bar.dotData.checkToShowDot(bar.spots[100], bar), isTrue);
    expect(bar.dotData.checkToShowDot(bar.spots[101], bar), isFalse);
    expect(_dot(data, 100).color, AppColors.ok);
    expect(find.text('WEIGH-IN'), findsNothing);
    expect(_photoLegend, findsOneWidget);

    // The same series with no photo: no dots at all, an empty legend line.
    await _pump(tester, _entries(List.generate(130, (i) => i)));
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(_data(tester).lineBarsData[0].dotData.show, isFalse);
    expect(_legend, findsNothing);
  });

  testWidgets('the axes widen for a photo after the last point and for a '
      'saved weight off the line; a goal under the data does not widen them '
      '(founder 2026-12-14)', (tester) async {
    final photos = [
      _photo('after', _start.add(const Duration(days: 16)), kg: 84),
    ];
    await _pump(tester, gapAtFive, photos: photos);
    var data = _data(tester);
    expect(data.maxX, 16);
    final a = weightTrendYAxis(80, 84);
    expect(data.minY, a.min);
    expect(data.maxY, a.max);
    expect(data.maxY > 84, isTrue);

    await _pump(tester, gapAtFive, photos: photos, target: 75);
    await tester.pump(const Duration(milliseconds: 300));
    data = _data(tester);
    expect(data.minY, closeTo(a.min, 1e-9));
    expect(data.maxY, closeTo(a.max, 1e-9));
    expect(data.minY > 75, isTrue);
    // No goal line on the plot: the legend row names it.
    expect(data.extraLinesData.horizontalLines, hasLength(1));
    expect(find.text('GOAL 75 KG ↓'), findsOneWidget);
  });

  testWidgets('the tooltip is the real weight and date of the touched point; '
      'a photo-only dot has none and draws no touch indicator; the touched '
      'point is a small dot, not the library default', (tester) async {
    await _pump(tester, gapAtFive, photos: [
      _photo('on', _start.add(const Duration(days: 2))),
      _photo('free', _start.add(const Duration(days: 5))),
    ]);
    final data = _data(tester);
    final line = data.lineBarsData[0];
    final free = data.lineBarsData[1];
    final items = data.lineTouchData.touchTooltipData.getTooltipItems([
      LineBarSpot(free, 1, free.spots[0]),
      LineBarSpot(line, 0, line.spots[3]),
    ]);
    expect(items, hasLength(2));
    expect(items[0], isNull);
    expect(items[1]!.text, '80.0 kg\n26 Nov 2026');
    expect(items[1]!.text.contains('avg'), isFalse);

    final indicator = data.lineTouchData.getTouchedSpotIndicator;
    expect(indicator(free, [0]), [null]);
    final touched = indicator(line, [2, 3]);
    expect(touched, hasLength(2));
    FlDotCirclePainter painterOf(TouchedSpotIndicatorData d, int i) =>
        d.touchedSpotDotData.getDotPainter(line.spots[i], 0, line, i)
            as FlDotCirclePainter;
    expect(touched[0]!.indicatorBelowLine.strokeWidth, 1);
    expect(painterOf(touched[0]!, 2).radius, 5);
    expect(painterOf(touched[0]!, 2).color, AppColors.ok);
    expect(painterOf(touched[1]!, 3).color, AppColors.accent);
  });

  group('tap', () {
    // Two weigh-ins 10 days apart, both 80. The photo is on the last weigh-in
    // day, so its dot is at x = maxX and y = the middle of the axis (the axis
    // is symmetric around a flat series): the RIGHT edge of the plot, at half
    // the plot's height. That position needs none of the hit rule's own
    // arithmetic.
    final entries = _entries([0, 10]);
    final photos = [
      _photo('older', _start.add(const Duration(days: 10))),
      WeightTrendPhoto(
          id: 'latest',
          day: _start.add(const Duration(days: 10)),
          takenAt: _start.add(const Duration(days: 10, hours: 12))),
    ];

    Offset dotCentre(WidgetTester tester) {
      final r = tester.getRect(find.byType(LineChart));
      return Offset(
          r.right, r.top + (r.height - kWeightTrendBottomReserved) / 2);
    }

    testWidgets('a real tap on the green dot reports it', (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      await tester.tapAt(dotCentre(tester) + const Offset(-1, 0));
      await tester.pump();
      expect(taps, hasLength(1));
      expect(taps.single.photoIds, ['older', 'latest']);
      expect(taps.single.dayIndex, 1);
    });

    testWidgets('10 px above the dot still opens it; 20 px above does not',
        (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      await tester.tapAt(dotCentre(tester) + const Offset(-1, -10));
      await tester.pump();
      expect(taps, hasLength(1));
      await tester.tapAt(dotCentre(tester) + const Offset(-1, -20));
      await tester.pump();
      expect(taps, hasLength(1), reason: '20 px away is outside the dot');
    });

    testWidgets('a real tap on the plain point at the other end does nothing',
        (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      final r = tester.getRect(find.byType(LineChart));
      // The first weigh-in: x = 0 is the plot's left edge.
      await tester.tapAt(Offset(r.left + kWeightTrendLeftReserved + 1,
          r.top + (r.height - kWeightTrendBottomReserved) / 2));
      await tester.pump();
      expect(taps, isEmpty);
    });

    testWidgets('a dense daily series: a real tap 4 px from the green dot '
        'opens it although a plain point is nearer', (tester) async {
      // 91 daily weigh-ins, all 80; the photo on the last day (the right
      // edge, mid height). Days are under 3 px apart at this width.
      final taps = await _pump(tester, _entries(List.generate(91, (i) => i)),
          photos: [_photo('p', _start.add(const Duration(days: 90)))]);
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tapAt(dotCentre(tester) + const Offset(-4, 0));
      await tester.pump();
      expect(taps, hasLength(1));
      expect(taps.single.photoIds, ['p']);
    });

    testWidgets('only a tap-up counts: a tap-down on the dot reports nothing',
        (tester) async {
      final taps = await _pump(tester, entries, photos: photos);
      final data = _data(tester);
      final size = tester.getSize(find.byType(LineChart));
      // Plot coordinates: the right edge, mid height.
      final onDot = Offset(size.width - kWeightTrendLeftReserved,
          (size.height - kWeightTrendBottomReserved) / 2);
      data.lineTouchData.touchCallback!(
          FlTapDownEvent(TapDownDetails(localPosition: onDot)), null);
      expect(taps, isEmpty);
      data.lineTouchData.touchCallback!(
          FlTapUpEvent(TapUpDetails(
              localPosition: onDot, kind: PointerDeviceKind.touch)),
          null);
      expect(taps, hasLength(1));
    });
  });

  group('the photo lane (OI-648)', () {
    // Two weigh-ins 10 days apart (23 Nov and 3 Dec 2026), both 80: day 0 is
    // the plot's LEFT edge, day 10 its RIGHT edge. Those two places need none
    // of the lane's own arithmetic.
    final entries = _entries([0, 10]);
    final onFirst = _photo('first', _start);
    final onLast = _photo('last', _start.add(const Duration(days: 10)));

    testWidgets('no photo at all: no lane row; the first photo adds exactly '
        'the lane\'s height, and a range change keeps it', (tester) async {
      await _pump(tester, entries);
      final bare = _graphHeight(tester);
      expect(_anyChip, findsNothing);

      // The photo list arrives after the first frame (the index refresh).
      await _pump(tester, entries, photos: [onLast]);
      expect(kWeightTrendLaneHeight, 26);
      expect(_graphHeight(tester), bare + 26);
      expect(_chip(0), findsOneWidget);

      await tester.tap(find.text('1M'));
      await tester.pumpAndSettle();
      expect(_graphHeight(tester), bare + 26);
    });

    testWidgets('a photo that gives no dot in this range still reserves the '
        'row (the height must not follow the range): no chip, no legend entry',
        (tester) async {
      await _pump(tester, entries);
      final bare = _graphHeight(tester);
      await _pump(tester, entries,
          photos: [_photo('old', _start.subtract(const Duration(days: 3)))]);
      expect(_graphHeight(tester), bare + 26);
      expect(_anyChip, findsNothing);
      expect(_photoLegend, findsNothing);
      // The plot itself kept its height: the row is added, not carved out.
      expect(tester.getSize(find.byType(LineChart)).height, bare);
    });

    testWidgets('one chip per photo day, over its day: the first day\'s chip '
        'over the plot\'s left edge, the last day\'s pulled fully inside the '
        'right edge; the lane sits directly on the chart', (tester) async {
      await _pump(tester, entries, photos: [onFirst, onLast]);
      final chart = tester.getRect(find.byType(LineChart));
      final first = tester.getRect(_chip(0));
      final last = tester.getRect(_chip(1));
      expect(first.center.dx,
          moreOrLessEquals(chart.left + kWeightTrendLeftReserved));
      // The dot is at chart.right; a 16 px chip centred there would be half
      // outside, so its centre is 8 px in.
      expect(last.center.dx, moreOrLessEquals(chart.right - 8));
      expect(first.bottom, moreOrLessEquals(chart.top));
      expect(first.height, 26);
      expect(first.width, 26);
      expect(find.descendant(of: _chip(0), matching: find.byIcon(Icons.photo_camera)),
          findsOneWidget);
    });

    testWidgets('a dashed line per photo day, under the chart, at the day\'s x',
        (tester) async {
      await _pump(tester, entries, photos: [onFirst, onLast]);
      final paint = tester.widget<CustomPaint>(find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is WeightTrendUnderlayPainter));
      final lines = (paint.painter! as WeightTrendUnderlayPainter).lines;
      final chart = tester.getRect(find.byType(LineChart));
      final plotHeight = chart.height - kWeightTrendBottomReserved;
      expect(lines, hasLength(2));
      expect(lines[0].from, const Offset(0, 0));
      expect(lines[1].from.dx,
          moreOrLessEquals(chart.width - kWeightTrendLeftReserved));
      // Both days are 80 kg, mid height on the symmetric axis.
      for (final l in lines) {
        expect(l.to.dy, moreOrLessEquals(plotHeight / 2 - 6));
        expect(l.to.dx, l.from.dx);
      }
      // Under the chart: the painter comes before the chart in its Stack.
      final stack = tester.widget<Stack>(find
          .ancestor(of: find.byType(LineChart), matching: find.byType(Stack))
          .first);
      expect(stack.children.last, isA<LineChart>());
    });

    testWidgets('a real tap on the last day\'s chip, at its centre, reports '
        'that day (the chip at the right edge is tappable)', (tester) async {
      final taps = await _pump(tester, entries, photos: [onFirst, onLast]);
      await tester.tapAt(tester.getRect(_chip(1)).center);
      await tester.pump();
      expect(taps, hasLength(1));
      expect(taps.single.photoIds, ['last']);
      expect(taps.single.dayIndex, 1);

      await tester.tapAt(tester.getRect(_chip(0)).center);
      await tester.pump();
      expect(taps, hasLength(2));
      expect(taps.last.photoIds, ['first']);
    });

    testWidgets('photo days too near to draw apart share ONE chip with the '
        'photo count; a tap reports every id, the latest last, at the latest '
        'day', (tester) async {
      // Days 0, 89, 90: the last two are under 3 px apart at this width.
      final taps = await _pump(tester, _entries([0, 89, 90]), photos: [
        _photo('a', _start.add(const Duration(days: 89))),
        _photo('b1', _start.add(const Duration(days: 90))),
        WeightTrendPhoto(
            id: 'b2',
            day: _start.add(const Duration(days: 90)),
            takenAt: _start.add(const Duration(days: 90, hours: 12))),
      ]);
      expect(_anyChip, findsOneWidget);
      expect(find.descendant(of: _chip(0), matching: find.text('3')),
          findsOneWidget);
      await tester.tap(_chip(0));
      await tester.pump();
      expect(taps.single.photoIds, ['a', 'b1', 'b2']);
      expect(taps.single.dayIndex, 2);
      expect(taps.single.x, 90);
    });

    testWidgets('with no tap handler: the chip is drawn, is no button, a tap '
        'does nothing, and the legend says PHOTO', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, entries, photos: [onLast], withCallback: false);
      expect(_chip(0), findsOneWidget);
      expect(tester.widget<Text>(_photoLegend).data, 'PHOTO');
      expect(
          tester.getSemantics(_chip(0)),
          matchesSemantics(label: 'Progress photo, 3 Dec 2026'));
      await tester.tap(_chip(0));
      await tester.pump();
      handle.dispose();
    });

    testWidgets('with a tap handler: a labelled button; a merged chip says '
        'how many', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, entries, photos: [onLast]);
      expect(
          tester.getSemantics(_chip(0)),
          matchesSemantics(
              label: 'Progress photo, 3 Dec 2026',
              isButton: true,
              hasTapAction: true));
      await _pump(tester, _entries([0, 89, 90]), photos: [
        _photo('a', _start.add(const Duration(days: 89))),
        _photo('b', _start.add(const Duration(days: 90))),
      ]);
      expect(
          tester.getSemantics(_chip(0)),
          matchesSemantics(
              label: '2 progress photos, latest 21 Feb 2027',
              isButton: true,
              hasTapAction: true));
      handle.dispose();
    });

    testWidgets('a large system font: the legend line and the chip count do '
        'not overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester, _entries([0, 89, 90]), photos: [
        _photo('a', _start.add(const Duration(days: 89))),
        _photo('b', _start.add(const Duration(days: 90))),
      ]);
      expect(tester.takeException(), isNull);
      expect(_photoLegend, findsOneWidget);
    });
  });

  // Founder 2026-12-14 (plan docs/plans/weight-graph-fit-axis.md): the axis
  // is fitted to the weigh-ins; a goal off it is named in the legend row.
  group('the goal note', () {
    final _note = find.byKey(const Key('weight_trend_goal_note'));
    final legendRow = find.ancestor(
        of: find.byType(FittedBox).first, matching: find.byType(SizedBox));

    List<WeightTrendPoint> falling() =>
        _entries(List.generate(14, (i) => i), kgOf: (d) => 80 - d * 0.5);

    testWidgets('a goal under the data: the note, the short photo entry, no '
        'goal line, and the note agrees with the graph', (tester) async {
      await _pump(tester, falling(), target: 70, photos: [
        _photo('a', _start.add(const Duration(days: 5))),
      ]);
      expect(find.text('GOAL 70 KG ↓'), findsOneWidget);
      expect(
          find.descendant(of: _legend, matching: find.text('PHOTO')),
          findsOneWidget);
      expect(find.textContaining('TAP TO VIEW'), findsNothing);
      final data = _data(tester);
      expect(data.extraLinesData.horizontalLines, hasLength(1));
      expect(70 < data.minY, isTrue);
      // What a screen reader says.
      expect(tester.getSemantics(_note).label,
          'Goal 70 kilograms, below this range');
    });

    testWidgets('a goal above the data: ↑, and the semantics say above',
        (tester) async {
      await _pump(tester, falling(), target: 90);
      expect(find.text('GOAL 90 KG ↑'), findsOneWidget);
      expect(tester.getSemantics(_note).label,
          'Goal 90 kilograms, above this range');
    });

    testWidgets('a goal on the axis: the dashed line, no note, the full '
        'photo legend', (tester) async {
      await _pump(tester, falling(), target: 75, photos: [
        _photo('a', _start.add(const Duration(days: 5))),
      ]);
      expect(_note, findsNothing);
      expect(find.textContaining('TAP TO VIEW'), findsOneWidget);
      final lines = _data(tester).extraLinesData.horizontalLines;
      expect(lines, hasLength(2));
      expect(lines.last.y, 75);
    });

    testWidgets('a photo dot off the line widens the axis for the note too: '
        'card and graph read the same range', (tester) async {
      // Weigh-ins 80 .. 76.5 with none on day 6; a photo that day saved at
      // 74 kg draws its own dot there and stretches the axis below 74.
      final days = [for (var i = 0; i < 14; i++) if (i != 6) i];
      await _pump(tester, _entries(days, kgOf: (d) => 80 - d * 0.25),
          target: 73.6,
          photos: [_photo('p', _start.add(const Duration(days: 6)), kg: 74)]);
      final data = _data(tester);
      expect(data.minY < 73.6, isTrue, reason: '${data.minY}');
      expect(_note, findsNothing);
      expect(data.extraLinesData.horizontalLines.last.y, 73.6);
    });

    testWidgets('no goal: no note, no line', (tester) async {
      await _pump(tester, falling());
      expect(_note, findsNothing);
      expect(_data(tester).extraLinesData.horizontalLines, hasLength(1));
    });

    testWidgets('one weigh-in draws no graph and no note', (tester) async {
      await _pump(tester, _entries([0]), target: 70);
      expect(find.byType(LineChart), findsNothing);
      expect(_note, findsNothing);
    });

    testWidgets('more than 120 days and no photo: the note alone, no legend',
        (tester) async {
      await _pump(tester, _entries(List.generate(130, (i) => i)), target: 70);
      // The All chip draws every day: gold dots are off above 120.
      await tester.ensureVisible(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(_legend, findsNothing);
      expect(_note, findsOneWidget);
    });

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('a 320 px screen at text scale $scale: the legend row '
          'never overflows and stays 18 px', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: WeightTrendChart(
                  entries: falling(),
                  targetWeight: 300,
                  photos: [_photo('a', _start.add(const Duration(days: 5)))],
                  onPhotoMarkerTap: (_) {},
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_note, findsOneWidget);
        final row = tester.getSize(legendRow);
        expect(row.height, 18);
        expect(row.width <= 320 - 44, isTrue);
      });
    }

    testWidgets('a range chip that brings the goal onto the axis swaps the '
        'note for the line', (tester) async {
      // 60 days falling 0.1 kg a day: 85 .. 79.1. Goal 81.
      await _pump(tester,
          _entries(List.generate(60, (i) => i), kgOf: (d) => 85 - d * 0.1),
          target: 81);
      await tester.ensureVisible(find.text('1W'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1W'));
      await tester.pumpAndSettle();
      // The last week (with the weigh-in carried in before it) is about
      // 79.8 .. 79.1, drawn up to about 80.1: the goal is above it.
      expect(find.text('GOAL 81 KG ↑'), findsOneWidget,
          reason: '${_data(tester).minY}..${_data(tester).maxY}');
      await tester.ensureVisible(find.text('All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(_note, findsNothing);
      expect(_data(tester).extraLinesData.horizontalLines.last.y, 81);
    });
  });

  testWidgets('the goal reached line wraps at a large font instead of '
      'overflowing the card', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, _entries([0, 1, 2]), target: 80);
    expect(tester.takeException(), isNull);
    expect(find.text("You've reached your goal weight!"), findsOneWidget);
  });
}
