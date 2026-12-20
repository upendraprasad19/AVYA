// AS1c1 (OI-704): the streak warning banner's "NH LEFT" reads the IST clock,
// the same clock the rule that decides to show it reads (`streakWarningDue`,
// lib/features/train/services/training_hour.dart). Before this landing the
// banner read the DEVICE clock, so a device outside IST showed the hours left
// in its own day.
//
// The test clock is an INSTANT (`setTestClockTo`), so `istHourNow()` gives its
// IST wall time whatever zone this process runs in: these cases do not need
// TZ=Asia/Kolkata. The banner is pumped alone: no Hive, no providers.
//
// The banner's Container has a 2 px corner radius and a border of two colours,
// which Flutter's debug paint assertion refuses (OI-720, older than this
// landing; a release build has no assertion). Each case records the reported
// errors and allows that one message only, so any other error still fails.
//
// Plan: docs/plans/athlete-state-as1c1.md (T2, the banner case).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/widgets/streak_warning_banner.dart';

import '../helpers/flutter_error_capture.dart';

/// OI-720: the one report these cases allow.
const kKnownPaintReport =
    'A borderRadius can only be given on borders with uniform colors';

final capture = FlutterErrorCapture();

Future<void> pumpBanner(
  WidgetTester tester, {
  int freezes = 0,
  int? hoursLeft,
}) async {
  capture.start();
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: StreakWarningBanner(
        streakDays: 5,
        workoutsRemaining: 1,
        freezesAvailable: freezes,
        hoursLeft: hoursLeft,
        onTrainNow: () {},
      ),
    ),
  ));
  capture.stop();
  expect(
      capture.messages.where((m) => !m.contains(kKnownPaintReport)).toList(),
      isEmpty,
      reason: 'only the OI-720 paint report is allowed');
}

/// The one meta line the banner shows (it holds `H LEFT`).
String metaLine(WidgetTester tester) {
  final lines = tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? '')
      .where((s) => s.contains('H LEFT'))
      .toList();
  expect(lines.length, 1, reason: 'meta lines found: $lines');
  return lines.single;
}

void main() {
  tearDown(() {
    capture.stop();
    capture.clear();
    resetTestClock();
  });

  testWidgets('22:00 IST (16:30 UTC): 1H LEFT', (tester) async {
    setTestClockTo(DateTime.utc(2026, 12, 20, 16, 30));
    await pumpBanner(tester);
    expect(metaLine(tester), startsWith('1H LEFT'));
  });

  testWidgets('12:00 IST (06:30 UTC): 11H LEFT', (tester) async {
    setTestClockTo(DateTime.utc(2026, 12, 20, 6, 30));
    await pumpBanner(tester);
    expect(metaLine(tester), startsWith('11H LEFT'));
  });

  testWidgets('the IST day, not the UTC day: 00:30 IST is 23H LEFT',
      (tester) async {
    // 19:00 UTC on the 20th is 00:30 IST on the 21st. A UTC-clock reader
    // would show 4H LEFT.
    setTestClockTo(DateTime.utc(2026, 12, 20, 19, 0));
    await pumpBanner(tester);
    expect(metaLine(tester), startsWith('23H LEFT'));
  });

  testWidgets('23:59 IST: 0H LEFT', (tester) async {
    setTestClockTo(DateTime.utc(2026, 12, 20, 18, 29));
    await pumpBanner(tester);
    expect(metaLine(tester), startsWith('0H LEFT'));
  });

  testWidgets('a passed hoursLeft wins over the clock', (tester) async {
    setTestClockTo(DateTime.utc(2026, 12, 20, 16, 30));
    await pumpBanner(tester, hoursLeft: 7);
    expect(metaLine(tester), startsWith('7H LEFT'));
  });

  testWidgets('the freeze half of the line is unchanged', (tester) async {
    setTestClockTo(DateTime.utc(2026, 12, 20, 16, 30));
    await pumpBanner(tester, freezes: 2);
    expect(metaLine(tester), '1H LEFT · 2 FREEZE AVAILABLE');
    await pumpBanner(tester);
    expect(metaLine(tester),
        '1H LEFT · NO FREEZES — DON\'T MISS TODAY');
  });
}
