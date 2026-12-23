// Plan docs/plans/restore-honest-result.md 2.5: what Home says about a reload that was not complete.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/restore_copy.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/features/home/widgets/restore_issue_banner.dart';

const _uid = 'user-a';
const _part = RestoreIssue(uid: _uid, failedOps: {'restore_freezes'}, whole: false);
const _whole = RestoreIssue(uid: _uid, failedOps: {}, whole: true);

class _Health extends RestoreHealth {
  int taps = 0;
  @override
  Future<void> retryNow() async => taps++;
}

void main() {
  final now = DateTime.utc(2026, 12, 23, 6); // 11:30 AM IST
  String? line(RestoreStatus s) => RestoreCopy.line(s, now: now);

  group('the words', () {
    test('nothing to say', () => expect(line(const RestoreStatus()), isNull));
    test('each state', () {
      final at = DateTime.utc(2026, 12, 23, 5, 2);
      expect(line(const RestoreStatus(issue: _whole)), "Couldn't refresh your data.");
      expect(line(RestoreStatus(issue: _whole, lastOkAt: at)),
          "Couldn't refresh your data. Last refreshed today 10:32\u00A0AM.");
      expect(line(RestoreStatus(issue: _part, lastOkAt: at)),
          "Couldn't refresh some of your data. Last refreshed today 10:32\u00A0AM.");
      expect(line(const RestoreStatus(issue: _part, retrying: true, note: RestoreRetryNote.unreachable)),
          'Refreshing your data…');
      expect(line(const RestoreStatus(issue: _part, note: RestoreRetryNote.unreachable)),
          "Still can't reach the server. Try again in a minute.");
      expect(line(const RestoreStatus(issue: _part, note: RestoreRetryNote.tooSoon)),
          'That was just tried. Give it a minute, then try again.');
    });
    test('the other answers to a tap', () {
      expect(line(const RestoreStatus(issue: _part, note: RestoreRetryNote.running)), 'A refresh is already running.');
      expect(line(const RestoreStatus(issue: _part, note: RestoreRetryNote.inWorkout)),
          'Finish your workout first, then tap Retry.');
    });
    test('a time after today (the phone clock is behind) is not named', () {
      expect(line(RestoreStatus(issue: _whole, lastOkAt: DateTime.utc(2026, 12, 24, 6))), "Couldn't refresh your data.");
      expect(line(RestoreStatus(issue: _whole, lastOkAt: DateTime.utc(2026, 12, 23, 9))), contains('today'));
    });
    test('the time is IST, whatever the phone says', () {
      String when(DateTime at) => RestoreCopy.when(at, now: now);
      expect(when(DateTime.utc(2026, 12, 22, 18, 30)), 'today 12:00\u00A0AM');
      expect(when(DateTime.utc(2026, 12, 22, 18, 29)), 'yesterday 11:59\u00A0PM');
      expect(when(DateTime.utc(2026, 12, 23, 6, 30)), 'today 12:00\u00A0PM');
      expect(when(DateTime.utc(2026, 12, 18, 6)), '18 Dec');
      expect(RestoreCopy.when(DateTime.utc(2026, 12, 31, 6), now: DateTime.utc(2027, 1, 1, 6)), 'yesterday 11:30\u00A0AM');
    });
  });

  Future<_Health> pump(WidgetTester tester, RestoreStatus status,
      {double width = 320, double scale = 1, String? owner = _uid}) async {
    tester.view
      ..physicalSize = Size(width, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final health = _Health()..status.value = status;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 700), textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: ListView(children: [RestoreIssueBanner(health: health, ownerUid: () => owner)]),
        ),
      ),
    ));
    return health;
  }

  testWidgets('hidden without an issue, and for another account', (tester) async {
    await pump(tester, const RestoreStatus());
    expect(find.text('Retry'), findsNothing);
    await pump(tester, const RestoreStatus(issue: _whole), owner: 'user-b');
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('one tap, one retry; it goes when the issue goes', (tester) async {
    final health = await pump(tester, const RestoreStatus(issue: _whole));
    expect(tester.getSize(find.byType(TextButton)).height, greaterThanOrEqualTo(44));
    await tester.tap(find.text('Retry'));
    expect(health.taps, 1);
    health.status.value = const RestoreStatus(issue: _whole, retrying: true);
    await tester.pump();
    expect(find.text('Refreshing your data…'), findsOneWidget);
    expect(
        tester.widget<Semantics>(find.ancestor(of: find.text('Refreshing your data…'), matching: find.byType(Semantics)).first)
            .properties.liveRegion,
        isTrue);
    expect(find.text('Retry'), findsNothing);
    health.status.value = const RestoreStatus();
    await tester.pump();
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('every text fits at 320 px and text size 1.5', (tester) async {
    final at = DateTime.now().toUtc().subtract(const Duration(days: 1));
    for (final s in [
      RestoreStatus(issue: _whole, lastOkAt: at),
      RestoreStatus(issue: _part, lastOkAt: at),
      const RestoreStatus(issue: _part, retrying: true),
      const RestoreStatus(issue: _part, note: RestoreRetryNote.unreachable),
      const RestoreStatus(issue: _part, note: RestoreRetryNote.tooSoon),
      const RestoreStatus(issue: _part, note: RestoreRetryNote.inWorkout),
    ]) {
      await pump(tester, s, scale: 1.5);
      expect(tester.takeException(), isNull);
    }
  });
}
