// push-lands: under the coach's line about a promotion stand the next rank and
// one question, until the user says something. The whole coach screen.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/widgets/promotion_next_step.dart';
import 'package:icanbefitter/features/train/providers/finish_rank_provider.dart';
import 'package:icanbefitter/features/train/widgets/rank_streak_row.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

NextRankReady _next(String code,
        {List<String> other = const [], bool notReady = false}) =>
    NextRankReady(
      entry: kRankLadder.firstWhere((e) => e.code == code),
      daysUntilEligible: 3,
      daysCapped: false,
      otherGatesOpen: other,
      weeks: 60,
      walkWeeks: 60,
      streak: 1,
      totalWorkouts: 9,
      deployments: 0,
      bindingConstraint: null,
      inputsNotReady: notReady,
      inputsNotReadyReason: null,
    );

NextRankView? _view;
final _asked = <String>[];

class _Send extends SendMessageNotifier {
  @override
  Future<void> send(String message, {String? existingCoachKey, String? opening}) async =>
      _asked.add(message);
}

void main() {
  final rig = RealScreenBoot('promotion_next_step_');
  rig.install();

  testWidgets('the next rank and one question stand under the promotion',
      (tester) async {
    useLargeTextPhone(tester, textScale: 2.0);
    final over = await collectOverflows(() async {
      _view = _next('LS');
      await rig.boot(tester,
          home: const AiCoachScreen(),
          profile: kPlanOnlyState.profile,
          size: const Size(360, 640),
          overrides: [
            nextRankViewProvider.overrideWith((_) => _view),
            sendMessageProvider.overrideWith(_Send.new),
          ]);
      final c =
          ProviderScope.containerOf(tester.element(find.byType(AiCoachScreen)));
      Future<void> read() async {
        c.invalidate(nextRankViewProvider);
        c.read(chatHistoryProvider.notifier).refreshFromHive();
        await rig.settle(tester);
      }

      final card = find.byType(PromotionNextStep);
      Finder ask() => find.descendant(
          of: card, matching: find.byType(WardButton));

      // Another notification has none.
      await tester.runAsync(() => CoachInteractionRepository.instance
          .addPushNote(id: 'n0', text: 'Want a dinner suggestion?'));
      await read();
      expect(card, findsNothing);

      await tester.runAsync(() => CoachInteractionRepository.instance
          .addPushNote(id: 'n1', text: 'Well earned.', rank: 'SD1'));
      await read();
      expect(find.byType(RankStreakRow), findsOneWidget);
      expect(ask(), findsOneWidget);

      // Another gate is open too: the rank and the question, no promise.
      _view = _next('LS', other: ['completion']);
      await read();
      expect(find.byType(RankStreakRow), findsNothing);
      expect(find.text('LEADING SEAMAN'), findsOneWidget);
      expect(ask(), findsOneWidget);

      // Top rank, no numbers yet, unreadable, or promoted again since.
      for (final v in <NextRankView?>[
        const NextRankTop(),
        null,
        const NextRankFailed(),
        _next('LS', notReady: true),
        _next('PO'),
        _next('SD1'),
      ]) {
        _view = v;
        await read();
        expect(ask(), findsNothing, reason: '$v');
      }

      _view = _next('LS');
      await read();
      await tester.ensureVisible(ask());
      await tester.pump(); // the list lays out at its new place
      await tester.tap(ask());
      await rig.settle(tester);
      expect(_asked, [WardroomCopy.nextRankAsk]);

      // Something was said since: the card has done its work.
      await tester.runAsync(() => CoachInteractionRepository.instance
          .saveInteraction(
              userMessage: 'q', aiResponse: 'a', modelUsed: 'm', mode: 'quick'));
      await read();
      expect(card, findsNothing);
    });
    // The screen's own header at this text size is OI-631.
    expect(over.where((o) => !o.contains('compact_header.dart')), isEmpty);
  });
}
