// OI-447 — the Roadmap screen printed `DEPLOYMENT 01` for everybody and had no
// "you are here" on the rank ladder. Roadmap marker follows rank (2026-12-11,
// plan docs/plans/roadmap-marker-follows-rank.md): the marker is placed by the
// RANK HELD (`RankService.getCurrentRank().entry.code`), not by the program
// week; the row after it carries `NEXT · N DAYS TO GO`.
//
// Writers: `user_progress.current_phase` (commitPhaseAdvance) and
// `profile.current_rank_code` (RankService.evaluateAndPromote), read by
// `PhaseRoadmapScreen.build` and handed to `RoadmapBody`. The pure helpers and
// the body are tested here; the screen shell is tested in
// test/features/train/phase_roadmap_shell_test.dart.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/features/train/screens/phase_roadmap_screen.dart';
import '../../helpers/large_text.dart';

Future<void> _pump(
  WidgetTester tester, {
  required int phase,
  required int weekInPhase,
  String rankCode = 'SD2',
  String? nextTag,
  int? holdOrdinal,
}) async {
  tester.view.physicalSize = const Size(800, 9000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final programWeek = ((phase - 1) % 3) * 4 + weekInPhase;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RoadmapBody(
          phase: phase,
          rankCode: rankCode,
          nextTag: nextTag,
          programWeek: programWeek,
          phaseName: const [
            'Foundation',
            'Strength',
            'Hypertrophy',
          ][(phase - 1) % 3],
          holdOrdinal: holdOrdinal,
          isPro: true,
        ),
      ),
    ),
  );
  await tester.pump();
}

double _dy(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

Finder get _marker => find.byKey(const ValueKey('roadmap_you_are_here'));
Finder get _tag => find.byKey(const ValueKey('roadmap_next_tag'));
Finder _row(String displayName) => find.text(displayName.toUpperCase());

void main() {
  group('pure position helpers', () {
    test('deployment number follows the phase, 3 phases each', () {
      expect([1, 2, 3, 4, 5, 6, 7, 12].map(roadmapDeploymentNumber).toList(), [
        1,
        1,
        1,
        2,
        2,
        2,
        3,
        4,
      ]);
      expect(roadmapDeploymentNumber(0), 1);
      expect(roadmapDeploymentNumber(-3), 1);
    });

    test('eyebrow is two-digit and upper-case', () {
      expect(
        roadmapDeploymentEyebrow(5, 'Strength'),
        'DEPLOYMENT 02 · STRENGTH',
      );
      expect(
        roadmapDeploymentEyebrow(1, 'Foundation'),
        'DEPLOYMENT 01 · FOUNDATION',
      );
    });

    test('the marker slot follows the rank held, one slot per code', () {
      // SD2 has no row: the marker goes before the first row (null).
      expect(roadmapMarkerAfterRow('SD2'), isNull);
      for (final r in kRankLadder.where((r) => r.code != 'SD2')) {
        expect(roadmapMarkerAfterRow(r.code), r.code, reason: r.code);
      }
    });

    test('an unknown, empty or wrongly cased code reads as SD2', () {
      for (final bad in ['ls', '', 'XX', 'Ls', ' LS']) {
        expect(roadmapMarkerAfterRow(bad), isNull, reason: "'$bad'");
        expect(roadmapNextRowCode(bad), 'SD1', reason: "'$bad'");
      }
    });

    test('the next row is the ordinal above for EVERY rank, none at the top',
        () {
      for (var i = 0; i < kRankLadder.length; i++) {
        final code = kRankLadder[i].code;
        expect(roadmapNextRowCode(code),
            i + 1 < kRankLadder.length ? kRankLadder[i + 1].code : isNull,
            reason: code);
      }
      expect(roadmapNextRowCode('Capt'), isNull);
    });

    test('caption names the rank, the tag names the days or the next rank',
        () {
      expect(
        roadmapYouAreHereLabel('Leading Seaman'),
        'YOU ARE HERE · LEADING SEAMAN',
      );
      expect(roadmapNextTag(46), 'NEXT · 46 DAYS TO GO');
      expect(roadmapNextTag(null), 'NEXT RANK');
    });

    test('a next-rank read that throws drops the tag and does not throw', () {
      RankInfo next(int? days) =>
          RankInfo(entry: rankByCode('PO')!, daysUntilEligible: days);
      expect(roadmapSafeNextTag(() => next(46)), 'NEXT · 46 DAYS TO GO');
      expect(roadmapSafeNextTag(() => next(null)), 'NEXT RANK');
      // No next rank (the top rank) is no tag, not NEXT RANK.
      expect(roadmapSafeNextTag(() => null), isNull);
      expect(roadmapSafeNextTag(() => throw StateError('hive closed')), isNull);
    });
  });

  group('RoadmapBody', () {
    testWidgets('phase 1: Deployment 01, nothing complete, marker above SD1', (
      tester,
    ) async {
      await _pump(tester, phase: 1, weekInPhase: 2, nextTag: 'NEXT RANK');
      expect(find.text('DEPLOYMENT 01 · FOUNDATION'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('roadmap_deployment_complete_1')),
        findsNothing,
      );
      expect(find.textContaining('WK 2 / 12'), findsOneWidget);
      expect(_marker, findsOneWidget);
      expect(find.text('YOU ARE HERE · SEAMAN 2ND CLASS'), findsOneWidget);
      expect(_dy(tester, _marker), lessThan(_dy(tester, _row('Seaman 1st Class'))));
      // The tag sits on the row after the rank held (SD1).
      expect(_tag, findsOneWidget);
      expect(find.text('NEXT RANK'), findsOneWidget);
    });

    testWidgets('the founder case: phase 6 week 9, Leading Seaman, 4-day '
        'streak: marker under LS, above PO, tag on PO', (tester) async {
      await _pump(
        tester,
        phase: 6,
        weekInPhase: 1,
        rankCode: 'LS',
        nextTag: 'NEXT · 46 DAYS TO GO',
      );
      expect(find.text('DEPLOYMENT 02 · HYPERTROPHY'), findsOneWidget);
      expect(find.text('DEPLOYMENT 01 · COMPLETE'), findsOneWidget);
      expect(find.textContaining('WK 9 / 12'), findsOneWidget);
      expect(_marker, findsOneWidget);
      expect(find.text('YOU ARE HERE · LEADING SEAMAN'), findsOneWidget);
      final marker = _dy(tester, _marker);
      expect(marker, greaterThan(_dy(tester, _row('Leading Seaman'))));
      expect(marker, lessThan(_dy(tester, _row('Petty Officer'))),
          reason: 'program week 21 must NOT put the marker past Petty Officer');
      // The tag belongs to the PO row (between its name and the CPO name).
      expect(_tag, findsOneWidget);
      final tag = _dy(tester, _tag);
      expect(tag, greaterThan(_dy(tester, _row('Petty Officer'))));
      expect(tag, lessThan(_dy(tester, _row('Chief Petty Officer'))));
      expect(find.textContaining('PROGRAM WEEK'), findsNothing);
      expect(find.textContaining('HOLDING AFTER'), findsNothing);
    });

    testWidgets('a Petty Officer: marker after PO, tag on CPO', (tester) async {
      await _pump(
        tester,
        phase: 5,
        weekInPhase: 3,
        rankCode: 'PO',
        nextTag: 'NEXT · 90 DAYS TO GO',
      );
      expect(find.text('DEPLOYMENT 02 · STRENGTH'), findsOneWidget);
      expect(find.text('YOU ARE HERE · PETTY OFFICER'), findsOneWidget);
      final marker = _dy(tester, _marker);
      expect(marker, greaterThan(_dy(tester, _row('Petty Officer'))));
      expect(marker, lessThan(_dy(tester, _row('Chief Petty Officer'))));
      final tag = _dy(tester, _tag);
      expect(tag, greaterThan(_dy(tester, _row('Chief Petty Officer'))));
      expect(tag, lessThan(_dy(tester, _row('Master Chief Petty Officer'))));
    });

    testWidgets('a Chief: marker between CPO and MCPO', (tester) async {
      await _pump(tester, phase: 12, weekInPhase: 4, rankCode: 'CPO');
      expect(find.text('DEPLOYMENT 04 · HYPERTROPHY'), findsOneWidget);
      for (final n in [1, 2, 3]) {
        expect(
          find.byKey(ValueKey('roadmap_deployment_complete_$n')),
          findsOneWidget,
        );
      }
      expect(
        find.byKey(const ValueKey('roadmap_deployment_complete_4')),
        findsNothing,
      );
      final marker = _dy(tester, _marker);
      expect(marker, greaterThan(_dy(tester, _row('Chief Petty Officer'))));
      expect(marker, lessThan(_dy(tester, _row('Master Chief Petty Officer'))));
      expect(_tag, findsNothing, reason: 'no tag when none was passed');
    });

    testWidgets('the Captain: marker after the last row, no tag', (tester) async {
      await _pump(tester, phase: 12, weekInPhase: 4, rankCode: 'Capt');
      expect(find.text('YOU ARE HERE · CAPTAIN'), findsOneWidget);
      expect(_dy(tester, _marker), greaterThan(_dy(tester, _row('Captain'))));
      expect(_tag, findsNothing);
    });

    testWidgets('an unreadable rank code reads as Seaman 2nd Class', (
      tester,
    ) async {
      await _pump(tester, phase: 4, weekInPhase: 1, rankCode: 'ls');
      expect(find.text('YOU ARE HERE · SEAMAN 2ND CLASS'), findsOneWidget);
      expect(_dy(tester, _marker), lessThan(_dy(tester, _row('Seaman 1st Class'))));
    });

    testWidgets('every rank renders exactly one marker, and the tag sits on '
        'the next rank row', (tester) async {
      for (final r in kRankLadder) {
        final next = roadmapNextRowCode(r.code);
        await _pump(
          tester,
          phase: 6,
          weekInPhase: 1,
          rankCode: r.code,
          nextTag: next == null ? null : 'NEXT · 9 DAYS TO GO',
        );
        expect(_marker, findsOneWidget, reason: r.code);
        expect(find.text('YOU ARE HERE · ${r.displayName.toUpperCase()}'),
            findsOneWidget,
            reason: r.code);
        expect(_tag, next == null ? findsNothing : findsOneWidget,
            reason: r.code);
        if (next != null) {
          final i = kRankLadder.indexWhere((e) => e.code == next);
          final tagY = _dy(tester, _tag);
          // The tag is the second line of the NEXT row: under its name and,
          // when another row follows, above that row's name.
          expect(tagY,
              greaterThan(_dy(tester, _row(kRankLadder[i].displayName))),
              reason: r.code);
          if (i + 1 < kRankLadder.length) {
            expect(tagY,
                lessThan(_dy(tester, _row(kRankLadder[i + 1].displayName))),
                reason: r.code);
          }
        }
      }
    });

    testWidgets('hold arm: counter suppressed, the marker does not move', (
      tester,
    ) async {
      await _pump(tester, phase: 4, weekInPhase: 4, rankCode: 'LS');
      final before = _dy(tester, _marker);
      await _pump(
        tester,
        phase: 4,
        weekInPhase: 4,
        rankCode: 'LS',
        holdOrdinal: 1,
      );
      expect(find.textContaining('HOLDING · '), findsWidgets);
      expect(find.textContaining('WK 4 / 12'), findsNothing);
      expect(find.text('YOU ARE HERE · LEADING SEAMAN'), findsOneWidget);
      expect(_dy(tester, _marker), before);
      expect(find.textContaining('HOLDING AFTER'), findsNothing);
    });
  });

  // The current phase card used a green check_circle, which reads as
  // "finished" while the finished cards above it carried nothing.
  group('current phase card', () {
    testWidgets('says NOW on the running phase only, with no tick', (
      tester,
    ) async {
      const names = ['FOUNDATION', 'STRENGTH', 'HYPERTROPHY'];
      for (var i = 0; i < names.length; i++) {
        await _pump(tester, phase: i + 1, weekInPhase: 1, rankCode: 'LS');
        final now = find.text('NOW');
        expect(now, findsOneWidget, reason: names[i]);
        final card = find.ancestor(of: now, matching: find.byType(Row)).first;
        expect(
          find.descendant(of: card, matching: find.text(names[i])),
          findsOneWidget,
          reason: names[i],
        );
        expect(find.byIcon(Icons.check_circle), findsNothing);
      }
    });
  });

  testWidgets(
      'large text on a 320-wide phone: the roadmap deployment rows stay inside the screen (scale 1.3)',
      (tester) async {
    await _pump(tester,
        phase: 5, weekInPhase: 2, nextTag: 'NEXT · 3 DAYS TO GO');
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pump();
    });
    final ours = reportsIn(reports, ['phase_roadmap_screen.dart']);
    expect(ours, isEmpty, reason: ours.join('\n'));
    final complete = find.textContaining('· COMPLETE');
    expect(complete, findsWidgets);
    for (final e in complete.evaluate()) {
      final r = tester.getRect(find.byElementPredicate((x) => x == e));
      expect(r.right, lessThanOrEqualTo(320));
    }
    expect(find.byKey(const ValueKey('roadmap_you_are_here')), findsOneWidget);
    expect(textsPastTheEdge(tester), isEmpty);
    // at the largest size the line takes a second one and is not cut
    useLargeTextPhone(tester, textScale: 2.0);
    await collectOverflows(() => tester.pump());
    expectWhole(tester, find.textContaining('· COMPLETE'));
  });
}
