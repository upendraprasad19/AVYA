// The coach's first line on the REAL coach screen: drawn last, in place of the
// fixed greeting, under its day, gone while a turn is on its way, and nothing
// cut on a small phone.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/coach_opening_provider.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/widgets/chat_bubble.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_opening_bubble.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/own_logs_back.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

class _Send extends SendMessageNotifier {
  void busy(bool value) => state = value;
}

void main() {
  final rig = RealScreenBoot('coach_opening_');
  rig.install();

  testWidgets('the coach speaks first on the real screen', (tester) async {
    await rig.boot(
      tester,
      home: const AiCoachScreen(),
      profile: kPlanOnlyState.profile,
      size: const Size(412, 915),
      overrides: [
        sendMessageProvider.overrideWith(_Send.new),
        ownLogsBackProvider.overrideWith((ref) => true),
      ],
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(AiCoachScreen)),
    );
    final opening = find.byType(CoachOpeningBubble);
    final today = istTodayStr();
    unawaited(
      HiveService.instance.workoutBox.put('schedule_$today', {
        'date': today,
        'type': 'workout',
        'status': 'planned',
        'workout_name': 'Push day',
        'exercises': [
          {'exercise_name': 'Row', 'sets': 3},
        ],
      }),
    );
    c.invalidate(todayWorkoutProvider);
    await rig.settle(tester);
    expect(opening, findsOneWidget);
    expect(
      find.textContaining("Push day is on today's orders"),
      findsOneWidget,
    );
    expect(find.textContaining('Bridge here'), findsNothing);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Start workout'), findsOneWidget);

    // Under an older thread: last, with its own day.
    final at = DateTime.now().toUtc().subtract(const Duration(days: 1));
    unawaited(
      HiveService.instance.coachBox.put('coach_${at.millisecondsSinceEpoch}', {
        'id': 'r',
        'user_message': 'hi',
        'ai_response': 'Hello.',
        'mode': 'quick',
        'model_used': 't',
        'created_at': at.toIso8601String(),
      }),
    );
    c.read(chatHistoryProvider.notifier).refreshFromHive();
    await rig.settle(tester);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(
      tester.getTopLeft(opening).dy,
      greaterThan(tester.getBottomLeft(find.byType(ChatBubble).last).dy),
    );

    // Never into a turn under way.
    final send = c.read(sendMessageProvider.notifier) as _Send;
    send.busy(true);
    await rig.settle(tester);
    expect(opening, findsNothing);
    send.busy(false);
    await rig.settle(tester);
    expect(opening, findsOneWidget);

    useLargeTextPhone(tester, textScale: 2);
    final over = await collectOverflows(() => rig.settle(tester));
    expect(
      reportsIn(over, ['coach_opening_bubble.dart', 'coach_ask_bubble.dart']),
      isEmpty,
    );

    // Somebody speaks: it goes.
    c
        .read(chatHistoryProvider.notifier)
        .addMessage(
          ChatMessage(text: 'hey', isUser: true, timestamp: DateTime.now()),
        );
    await rig.settle(tester);
    expect(opening, findsNothing);

    // A long thread from before, open when there is something to say again:
    // the line comes into view.
    unawaited(HiveService.instance.coachBox.clear());
    for (var i = 1; i <= 20; i++) {
      final t = at.subtract(Duration(hours: i));
      unawaited(
        HiveService.instance.coachBox.put('coach_${t.millisecondsSinceEpoch}', {
          'id': 'r$i',
          'user_message': 'hi',
          'ai_response': 'Hello.',
          'mode': 'quick',
          'model_used': 't',
          'created_at': t.toIso8601String(),
        }),
      );
    }
    unawaited(HiveService.instance.workoutBox.delete('schedule_$today'));
    unawaited(HiveService.instance.userBox.put('coach_opening_left_on', today));
    c.invalidate(todayWorkoutProvider);
    c.invalidate(coachOpeningProvider);
    c.read(chatHistoryProvider.notifier).refreshFromHive();
    ScrollPosition list() =>
        Scrollable.of(tester.element(find.byType(ChatBubble).last)).position;
    // The scroll the new thread itself brings has come to its end.
    for (var i = 0; i < 4; i++) {
      await rig.settle(tester);
    }
    expect(list().maxScrollExtent, greaterThan(500));
    expect(list().pixels, list().maxScrollExtent);
    expect(c.read(coachOpeningProvider), isNull);
    expect(opening, findsNothing);
    unawaited(HiveService.instance.userBox.delete('coach_opening_left_on'));
    c.invalidate(coachOpeningProvider);
    await rig.settle(tester);
    await rig.settle(tester);
    expect(opening, findsOneWidget);
    expect(list().pixels, list().maxScrollExtent);
  });
}
