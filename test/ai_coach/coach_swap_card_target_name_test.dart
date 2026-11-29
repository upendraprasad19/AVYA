// A coach swap is written only after the user taps APPLY (founder 2026-11-28: it can be
// any exercise), so the card must name the row the swap WRITES. Both cards resolve the
// target through `SwapService.targetRow`, the swap write's own lookup.
//
// GoogleFonts harness note: the first test renders the card's text styles before any
// path_provider mock exists (see test/widgets/tool_confirm_card_day_swap_test.dart).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/swap_exercise_diff.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart';

import '../helpers/hive_test_setup.dart';

const _sharedId = '0f0e0d0c-1111-4222-8333-444455556666';

ToolIntent _intent(String toId) => ToolIntent(
      id: 'i1',
      type: 'swap_exercise',
      payload: {'exerciseId': 'Z8', 'newExerciseId': toId},
      confirmationClass: ConfirmationClass.reviewable,
      previewSummary: 'Swap',
      createdAt: DateTime.now(),
    );

/// [communitySource] null makes the exerciseBox row a built-in.
Future<Directory> _seed({String? communitySource = 'community'}) async {
  final dir = await setUpHiveForTests();
  await HiveService.instance.exerciseBox.put(_sharedId, <String, dynamic>{
    'id': _sharedId,
    'name': 'Copy Name',
    'source': ?communitySource,
  });
  await HiveService.instance.customBox.put('custom_exercise_77', {
    'id': _sharedId,
    'type': 'exercise',
    'name': 'Own Name',
  });
  return dir;
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
      ProviderScope(child: MaterialApp(home: Scaffold(body: child))));
  await tester.pump();
}

void main() {
  testWidgets('typography warmup before any Hive mock', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('a', style: AppTypography.body),
          Text('b', style: AppTypography.bodyM),
          Text('c', style: AppTypography.titleS),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('both cards name the own row the swap writes, not its community copy',
      (tester) async {
    final dir = (await tester.runAsync(_seed))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent(_sharedId)));
    expect(find.text('Own Name'), findsOneWidget);
    expect(find.text('Copy Name'), findsNothing);

    await _pump(tester, ToolConfirmCard(intent: _intent(_sharedId)));
    expect(find.textContaining('Own Name'), findsOneWidget);
    expect(find.textContaining('Copy Name'), findsNothing);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  testWidgets('mirror: a built-in with that id keeps its own name on both cards',
      (tester) async {
    final dir =
        (await tester.runAsync(() => _seed(communitySource: null)))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent(_sharedId)));
    expect(find.text('Copy Name'), findsOneWidget);
    expect(find.text('Own Name'), findsNothing);

    await _pump(tester, ToolConfirmCard(intent: _intent(_sharedId)));
    expect(find.textContaining('Copy Name'), findsOneWidget);
    expect(find.textContaining('Own Name'), findsNothing);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });
}
