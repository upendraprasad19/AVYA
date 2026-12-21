// OI-725 (diagnose 8c1f5e): the Reports readiness line says "last 30 days" and
// counted the newest 30 check-ins, however old.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/features/profile/widgets/readiness_trend_card.dart';

const _today = '2026-12-21';

ReadinessCheckin _on(String date, {int bad = 0}) => ReadinessCheckin(
    date: date,
    sleep: bad > 0 ? 2 : 0,
    soreness: bad > 1 ? 2 : 0,
    energy: bad > 2 ? 2 : 0);

/// The check-in [ago] days before 21 December 2026.
ReadinessCheckin _ago(int ago, {int bad = 0}) => _on(
    DateTime.utc(2026, 12, 21 - ago).toIso8601String().substring(0, 10),
    bad: bad);

void main() {
  test('the window is the days, both ends included', () {
    final history = [
      _on('2026-12-22'), // a wrong clock
      _on(''), // no date
      _on('2026-12-99'),
      for (final n in [0, 1, 29, 30, 200]) _ago(n),
    ];
    expect([
      for (final c in readinessOfLastDays(history, _today, days: 30)) c.date
    ], ['2026-12-21', '2026-12-20', '2026-11-22']);
    expect(readinessOfLastDays(history, 'no day', days: 30), isEmpty);
  });

  Future<void> pump(WidgetTester tester, List<ReadinessCheckin> history) =>
      tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ReadinessTrendCard(history: history, todayKey: _today))));

  /// The squares' colours, in reading order.
  List<Color?> squares(WidgetTester tester) => [
        for (final c in tester.widgetList<Container>(find.descendant(
            of: find.byType(Wrap), matching: find.byType(Container))))
          (c.decoration! as BoxDecoration).color,
      ];

  testWidgets('forty check-ins on every second day: the line counts 15',
      (tester) async {
    await pump(tester, [
      for (var n = 0; n < 40; n++) _ago(2 * n, bad: n == 0 ? 3 : (n == 1 ? 1 : 0)),
    ]);
    expect(find.text('15 check-ins · 13 green · 1 red (last 30 days)'),
        findsOneWidget);
    // The newest 14, oldest first.
    expect(squares(tester), [
      for (var n = 0; n < 12; n++) AppColors.ok,
      AppColors.warn,
      AppColors.bad,
    ]);
  });

  testWidgets('one check-in; and only old ones draw nothing', (tester) async {
    await pump(tester, [_ago(3), _ago(60)]);
    expect(find.text('1 check-in · 1 green · 0 red (last 30 days)'),
        findsOneWidget);
    expect(squares(tester), [AppColors.ok]);
    // Two rows with one date are two check-ins, not a crash.
    await pump(tester, [_ago(3), _ago(3)]);
    expect(squares(tester), hasLength(2));
    await pump(tester, [_ago(30), _ago(60)]);
    expect(find.text('Readiness'), findsNothing);
  });

  test('Reports draws this card from the whole history and the IST today', () {
    final src = File('lib/features/profile/screens/reports_screen.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s+'), ' ');
    expect(
        src,
        contains('ReadinessTrendCard( history: '
            'HealthReadService.instance.readinessHistory(), '
            'todayKey: istTodayStr()),'));
    expect(src, isNot(contains('take(30)')));
  });
}
