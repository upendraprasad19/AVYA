// OI-715: the Reports screen with large system text on a 320-wide phone. One
// boot per file (test/helpers/real_screen_boot.dart): first with no report
// (the header with the seal, the three numbers of This Week, the four bars, the
// report card's title), then, in the same boot, with a cached report (the
// Workout Summary numbers).
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/screens/reports_screen.dart';
import 'package:icanbefitter/features/profile/services/weekly_report_refresh_policy.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('reports_large_text_');
  rig.install();

  setUp(() => setTestClockTo(kOneForecastNow));
  tearDown(resetTestClock);

  void inside(WidgetTester tester, String words, List<String> past) {
    final f = find.text(words);
    expect(f, findsWidgets, reason: '$words is still there');
    for (var i = 0; i < f.evaluate().length; i++) {
      final r = tester.getRect(f.at(i));
      if (r.right > 320 || r.left < 0) past.add('$words ($r)');
    }
  }

  testWidgets(
      'large text on a 320-wide phone: the Reports header, This Week numbers, bars, report title and Workout Summary stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = <String>[];
    final past = <String>[];
    reports.addAll(await collectOverflows(() async {
      await rig.boot(
        tester,
        home: const ReportsScreen(),
        profile: kPlanOnlyState.profile,
        size: const Size(320, 2400),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }));

    // header: BACK stays whole and the seal / title are inside
    inside(tester, '\u2190 BACK', past);
    inside(tester, 'WEEKLY DISPATCH', past);
    // This Week: the three numbers and their labels
    for (final w in ['This Week', 'Workouts', 'Streak', 'Weight']) {
      inside(tester, w, past);
    }
    // the four bars: two lines each, their labels end on one line
    final labels = [
      for (final l in ['This\nWeek', 'Last\nWeek', '2w\nago', '3w\nago'])
        find.text(l)
    ];
    for (final l in labels) {
      expect(l, findsOneWidget, reason: 'a bar label with two lines');
    }
    final bottoms = [for (final l in labels) tester.getBottomRight(l).dy];
    for (final b in bottoms) {
      expect(b, closeTo(bottoms.first, 0.5),
          reason: 'the bars stand on one line: $bottoms');
    }
    for (final l in labels) {
      expect(tester.getBottomRight(l).dx, lessThanOrEqualTo(320));
    }
    // the report card (no report yet)
    await tester.scrollUntilVisible(find.text(WardroomCopy.reportCardTitle), 300,
        scrollable: find.byType(Scrollable).last);
    inside(tester, WardroomCopy.reportCardTitle, past);

    // a cached report: the Workout Summary numbers
    final now = DateTime.now();
    await tester.runAsync(() async {
      final box = HiveService.instance.configBox;
      await box.put(
          'weekly_report_cache',
          jsonEncode({
            'summary': 'A steady week.',
            'top_wins': ['Four sessions'],
            'period_start': '2026-06-15',
            'period_end': '2026-06-21',
            'workout_summary': {
              'days_trained': 4,
              'total_sets': 18123,
              'prs_hit': 2,
              'avg_rpe': 7.5,
            },
          }));
      await box.put('weekly_report_cache_date', now.toIso8601String());
    });
    reports.addAll(await collectOverflows(() async {
      WeeklyReportCallGate.inFlight.value = true;
      WeeklyReportCallGate.inFlight.value = false;
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(find.text('Workout Summary'), 300,
          scrollable: find.byType(Scrollable).last);
      await tester.pump();
    }));
    for (final w in ['Workout Summary', 'Days', 'Sets', 'PRs', 'RPE', '18123']) {
      inside(tester, w, past);
    }

    // the header box too: it grows with the text
    final mine = reportsIn(reports, ['reports_screen.dart', 'ward_glyphs.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    expect(past, isEmpty, reason: 'past the screen: ${past.join(', ')}');
  });
}
