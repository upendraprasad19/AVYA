// Press and hold an answer of the coach on the REAL coach screen
// (docs/plans/coach-helpful.md): copy, helpful, not helpful; by finger, mouse,
// keyboard and screen reader.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/widgets/chat_bubble.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_answer_hold.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('coach_answer_hold_');
  rig.install();

  test('the words without their colour marks', () {
    expect(
      coachPlainText('Eat **62 g**. !!Less oil!! ++Good++ 2 ** 3, wow!!'),
      'Eat 62 g. Less oil Good 2 ** 3, wow!!',
    );
  });

  testWidgets('hold an answer', (tester) async {
    await rig.boot(
      tester,
      home: const AiCoachScreen(),
      profile: kPlanOnlyState.profile,
      size: const Size(412, 915),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(AiCoachScreen)),
    );
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final now = DateTime.now().toUtc();
    String key(int minutes) =>
        'coach_${now.subtract(Duration(minutes: minutes)).millisecondsSinceEpoch}';
    void put(int minutes, String ask, Map<String, dynamic> more) => unawaited(
      HiveService.instance.coachBox.put(key(minutes), {
        'id': key(minutes),
        'user_message': ask,
        'model_used': 'gemini',
        'mode': 'quick',
        'created_at': now
            .subtract(Duration(minutes: minutes))
            .toIso8601String(),
        ...more,
      }),
    );
    // The greeting of an empty thread is nobody's answer.
    expect(find.byType(CoachAnswerHold), findsNothing);
    put(9, 'first', {
      'ai_response': 'No answer came.',
      'had_hard_failure': true,
    });
    put(8, 'second', {'ai_response': '', 'failed': true});
    put(7, 'third', {'ai_response': 'Eat **62 g** more.'});
    c.read(chatHistoryProvider.notifier).refreshFromHive();
    await rig.settle(tester);
    bool? mark() =>
        (HiveService.instance.coachBox.get(key(7)) as Map)['helpful'] as bool?;
    final answer = find.textContaining('62 g', findRichText: true).first;

    // The user's own words and an error are no answers.
    expect(find.byType(CoachAnswerHold), findsNWidgets(2));
    await tester.longPress(find.textContaining('third', findRichText: true));
    await rig.settle(tester);
    expect(find.text('Copy'), findsNothing);

    await tester.longPress(answer);
    await rig.settle(tester);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Helpful'), findsOneWidget);
    await tester.tap(find.text('Not helpful'));
    await rig.settle(tester);
    expect(mark(), isFalse);
    expect(find.bySemanticsLabel(RegExp('Marked not helpful')), findsOneWidget);
    expect(find.text(kCoachNotHelpfulLine).hitTestable(), findsOneWidget);

    // The other one replaces it; the same one again takes it away.
    await tester.longPress(answer);
    await rig.settle(tester);
    await tester.tap(find.text('Helpful'));
    await rig.settle(tester);
    expect(mark(), isTrue);
    expect(find.byIcon(Icons.thumb_up), findsOneWidget);
    expect(find.byIcon(Icons.thumb_down), findsNothing);
    expect(find.text(kCoachNotHelpfulLine), findsNothing);
    await tester.tap(answer, buttons: kSecondaryButton);
    await rig.settle(tester);
    await tester.tap(find.text('Helpful'));
    await rig.settle(tester);
    expect(mark(), isNull);
    expect(find.byIcon(Icons.thumb_up), findsNothing);

    // As it reads; the keyboard is put away.
    await tester.tap(find.byType(TextField));
    await rig.settle(tester);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.longPress(answer);
    await rig.settle(tester);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.text('Copy'));
    await rig.settle(tester);
    expect(copied, 'Eat 62 g more.');

    // An apology can be copied, not judged.
    await tester.longPress(
      find.textContaining('No answer came', findRichText: true),
    );
    await rig.settle(tester);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Helpful'), findsNothing);
    await tester.tapAt(const Offset(5, 300));
    await rig.settle(tester);

    // Without a finger.
    Focus.of(tester.element(find.byType(ChatBubble).last)).requestFocus();
    await rig.settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await rig.settle(tester);
    expect(find.text('Helpful'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await rig.settle(tester);
    expect(
      Focus.of(tester.element(find.byType(ChatBubble).last)).hasPrimaryFocus,
      isTrue,
      reason: 'back on the answer',
    );
    final node = tester.getSemantics(find.byType(CoachAnswerHold).last);
    expect(node.getSemanticsData().customSemanticsActionIds, hasLength(3));
    expect(node.label, contains('62 g'), reason: 'one node with the words');
    final spoken = tester
        .widgetList<Semantics>(
          find.descendant(
            of: find.byType(CoachAnswerHold).last,
            matching: find.byType(Semantics),
          ),
        )
        .map((s) => s.properties.customSemanticsActions)
        .nonNulls
        .first;
    expect(
      [for (final a in spoken.keys) a.label],
      ['Copy', 'Helpful', 'Not helpful'],
    );
    spoken[const CustomSemanticsAction(label: 'Helpful')]!();
    await rig.settle(tester);
    expect(mark(), isTrue);

    // A row comes in above while the menu is open: still the answer held.
    await tester.longPress(answer);
    await rig.settle(tester);
    put(6, 'fourth', {'ai_response': 'Newer.'});
    put(20, 'older', {'ai_response': 'Older.'});
    c.read(chatHistoryProvider.notifier).refreshFromHive();
    await rig.settle(tester);
    await tester.tap(find.text('Not helpful'));
    await rig.settle(tester);
    expect(mark(), isFalse);
    for (final other in [6, 20]) {
      expect(
        (HiveService.instance.coachBox.get(key(other)) as Map)['helpful'],
        isNull,
      );
    }

    // A small phone with large words: nothing cut.
    useLargeTextPhone(tester, textScale: 2);
    final over = await collectOverflows(() async {
      await rig.settle(tester);
      await tester.ensureVisible(answer);
      await tester.longPress(answer);
      await rig.settle(tester);
    });
    expect(find.text('Not helpful').hitTestable(), findsOneWidget);
    expect(
      reportsIn(over, ['coach_answer_hold.dart', 'chat_bubble.dart']),
      isEmpty,
    );
  });
}
