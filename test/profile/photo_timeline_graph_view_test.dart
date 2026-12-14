// The photo viewer's graph view (OI-645 A1): it reports a cursor move only
// when the nearest point CHANGES. The viewer rebuilds the photo, the stats and
// the read-out on every report, so a finger resting on one point must not
// report it again at every pointer event.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_graph.dart';
import 'package:icanbefitter/features/profile/widgets/photo_timeline_graph_view.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';

void main() {
  // Founder 2026-12-14: the viewer shows the way to the goal, so its graph
  // always keeps the goal on the axis (Home and Reports do not).
  for (final target in [0.0, 75.0]) {
    testWidgets('the viewer\'s graph keeps the goal in range (target $target)',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 334,
              child: PhotoTimelineGraphView(
                graph: photoTimelineGraph(const [
                  WeightEntryData(date: '2026-12-01', weight: 80),
                  WeightEntryData(date: '2026-12-10', weight: 78),
                ], const []),
                target: target,
                cursorIndex: 1,
                onCursor: (_) {},
                onRelease: () {},
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      final g = tester.widget<WeightTrendGraph>(find.byType(WeightTrendGraph));
      expect(g.goalInRange, isTrue);
      if (target > 0) {
        expect(g.target, target);
      }
    });
  }

  // Points at x = 0, 2 and 9 days.
  final graph = photoTimelineGraph(const [
    WeightEntryData(date: '2026-12-01', weight: 80),
    WeightEntryData(date: '2026-12-03', weight: 79),
    WeightEntryData(date: '2026-12-10', weight: 78),
  ], const []);

  testWidgets('a touch on the point the cursor is on reports nothing; a touch '
      'nearer another point reports that point, and not again once the '
      'cursor is on it', (tester) async {
    final reported = <int>[];
    var cursor = 1;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 334,
            // The host owns the cursor, as the viewer does.
            child: StatefulBuilder(
              builder: (context, setState) => PhotoTimelineGraphView(
                graph: graph,
                cursorIndex: cursor,
                onCursor: (i) => setState(() {
                  cursor = i;
                  reported.add(i);
                }),
                onRelease: () {},
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    final rect = tester.getRect(find.byKey(const Key('photo_viewer_graph')));
    final plotLeft = rect.left + kWeightTrendLeftReserved;
    final plotWidth = rect.width - kWeightTrendLeftReserved;
    Offset at(double dayX) =>
        Offset(plotLeft + dayX / 9 * plotWidth, rect.top + 40);

    await tester.tapAt(at(2));
    await tester.pump();
    expect(reported, isEmpty,
        reason: 'the cursor is already on the point of day 2');

    await tester.tapAt(at(8.5));
    await tester.pump();
    // One tap is several touch events inside one frame, all against the old
    // cursor; each names the new point.
    expect(reported, isNotEmpty);
    expect(reported.toSet(), {2});

    // The cursor is on that point now: the same touch reports nothing more.
    final soFar = reported.length;
    await tester.tapAt(at(8.5));
    await tester.pump();
    expect(reported.length, soFar);
  });
}
