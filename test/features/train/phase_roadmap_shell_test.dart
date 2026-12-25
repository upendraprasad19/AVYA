// The Roadmap screen as the user sees it, through the real writer-to-reader
// chain (plan docs/plans/roadmap-marker-follows-rank.md, section 5):
//   Hive `userBox['profile']['current_rank_code']`  (written by
//   RankService.evaluateAndPromote)  ->  RankService.getCurrentRank /
//   getNextRank  ->  PhaseRoadmapScreen.build  ->  RoadmapBody marker.
// The founder case: progress phase 6 (Deployment 02, Hypertrophy), rank LS, a
// 4-day streak. Program week 21 used to put "YOU ARE HERE" past Petty Officer.
// RoadmapBody's own legs live in phase_roadmap_deployment_test.dart.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/screens/phase_roadmap_screen.dart';

import '../../helpers/hive_test_setup.dart';
import '../../helpers/large_text.dart';
import 'log_exercise/card_harness.dart';

Future<void> _seed(
  WidgetTester tester, {
  required String rank,
  required int phase,
}) =>
    tester.runAsync(() async {
      final box = HiveService.instance.userBox;
      await box.put('profile', {'current_rank_code': rank});
      await box.put('progress', {'current_phase': phase});
    });

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 9000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
    ]),
    child: const MaterialApp(home: PhaseRoadmapScreen()),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('the Hive profile rank (LS) puts the marker under LS and above '
      'Petty Officer, with the next-rank tag on PO', (tester) async {
    await ensureHive(tester);
    RankService.debugDisplayStreakOverride = 4;
    addTearDown(() => RankService.debugDisplayStreakOverride = null);
    await _seed(tester, rank: 'LS', phase: 6);
    await _pump(tester);

    expect(find.text('YOU ARE HERE · LEADING SEAMAN'), findsOneWidget);
    final marker =
        tester.getTopLeft(find.byKey(const ValueKey('roadmap_you_are_here'))).dy;
    expect(marker,
        greaterThan(tester.getTopLeft(find.text('LEADING SEAMAN')).dy));
    expect(marker, lessThan(tester.getTopLeft(find.text('PETTY OFFICER')).dy));
    final tag = find.byKey(const ValueKey('roadmap_next_tag'));
    expect(tag, findsOneWidget);
    final next = RankService.instance.getNextRank();
    expect(next?.entry.code, 'PO');
    expect(tester.widget<Text>(tag).data,
        roadmapNextTag(next?.daysUntilEligible));
    expect(
        tester.getTopLeft(tag).dy,
        greaterThan(tester.getTopLeft(find.text('PETTY OFFICER')).dy));
    expect(find.textContaining('PROGRAM WEEK'), findsNothing);
  });

  testWidgets('getNextRank throws (a non-numeric deployments_complete): the '
      'screen still shows the marker at the rank held, no tag, no exception',
      (tester) async {
    await ensureHive(tester);
    await tester.runAsync(() async {
      final box = HiveService.instance.userBox;
      await box.put('profile', {'current_rank_code': 'LS'});
      // Only rankEvaluationInputs reads this key (`as int?` throws); the
      // screen and getCurrentRank never do.
      await box.put('progress', {
        'current_phase': 6,
        'deployments_complete': 'x',
      });
    });
    expect(() => RankService.instance.getNextRank(), throwsA(isA<TypeError>()),
        reason: 'the premise: getNextRank has no catch');
    await _pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('YOU ARE HERE · LEADING SEAMAN'), findsOneWidget);
    expect(find.byKey(const ValueKey('roadmap_next_tag')), findsNothing);
  });

  testWidgets('a lowercase code in the profile reads as Seaman 2nd Class',
      (tester) async {
    await ensureHive(tester);
    await _seed(tester, rank: 'ls', phase: 6);
    await _pump(tester);
    expect(find.text('YOU ARE HERE · SEAMAN 2ND CLASS'), findsOneWidget);
  });

  testWidgets('large text: the Roman number of a phase stays on one line inside '
      'its circle (OI-715, scale 2.0)', (tester) async {
    await ensureHive(tester);
    await _seed(tester, rank: 'LS', phase: 1);
    await _pump(tester);
    useLargeTextPhone(tester, textScale: 2.0, height: 12000);
    await collectOverflows(() => tester.pump());
    final number = find.text('III');
    expect(number, findsOneWidget);
    final circle = tester.getRect(
        find.ancestor(of: number, matching: find.byType(Container)).first);
    expect(circle.size, const Size(32, 32));
    final words = tester.renderObject<RenderParagraph>(
        find.descendant(of: number, matching: find.byType(RichText)));
    expect(words.size.width, words.getMaxIntrinsicWidth(double.infinity),
        reason: 'one line');
    expect(tester.getRect(number).width, lessThanOrEqualTo(30));
  });
}
