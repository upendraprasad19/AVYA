// The coach's questions in the chat (docs/plans/coach-answer-buttons.md):
// the words of every card, the names of the buttons inside the coach's own
// sentences, and each card on the real coach screen with both answers.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_ask.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_tag_live.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_ask_bubble.dart';
import 'package:icanbefitter/features/ai_coach/widgets/log_confirm_card.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_sheet.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

final _confirmed = <String>[];

class _Intents extends PendingToolIntentsNotifier {
  @override
  Future<ToolExecutionResult> confirm(String intentId) async {
    _confirmed.add(intentId);
    state = [
      for (final i in state)
        i.id == intentId
            ? i.copyWith(
                status: ToolIntentStatus.executed,
                executedLine: 'Swapped',
              )
            : i,
    ];
    return const ToolExecutionResult.success();
  }

  void show(List<ToolIntent> cards) => state = cards;
}

class _Actions extends PendingLogActionsNotifier {
  void show(List<PendingLogAction> cards) => state = cards;
}

ToolIntent _card(
  String id,
  String type, {
  ConfirmationClass kind = ConfirmationClass.destructive,
  ToolIntentStatus status = ToolIntentStatus.pending,
  DateTime? at,
  Map<String, dynamic> payload = const {},
}) => ToolIntent(
  id: id,
  type: type,
  payload: payload,
  confirmationClass: kind,
  previewSummary: 'Cut the goal to fat loss',
  createdAt: at ?? DateTime.now(),
  status: status,
);

/// The card types the app carries out: the cases of `switch (intent.type)` in
/// `ToolDispatcher.execute`, without the auto-run one (it is never a card).
Set<String> _cardTypes() {
  final src = File(
    'lib/features/ai_coach/services/tool_dispatcher.dart',
  ).readAsStringSync();
  final from = src.indexOf('switch (intent.type) {');
  final body = src.substring(from, src.indexOf('default:', from));
  return {
    for (final m in RegExp("case '([a-z_]+)':").allMatches(body)) m[1]!,
  }.difference(kAutoRunIntentTypes);
}

/// The class of each intent type, as the server's tools declare it.
Map<String, String> _serverClasses() {
  final out = <String, String>{};
  for (final f in Directory(
    'supabase/functions/_shared/tools',
  ).listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.ts') || f.path.contains('__tests__')) continue;
    final src = f.readAsStringSync();
    final kind = RegExp(
      r'^  confirmationClass: "(\w+)"',
      multiLine: true,
    ).firstMatch(src)?[1];
    if (kind == null) continue;
    for (final m in RegExp(
      r'^ {4,6}type: "([a-z_]+)"',
      multiLine: true,
    ).allMatches(src)) {
      out[m[1]!] = kind;
    }
  }
  return out;
}

void main() {
  group('the words of a card', () {
    test('every type the app carries out has words of its own', () {
      final types = _cardTypes();
      expect(types, hasLength(greaterThan(10)));
      for (final t in types) {
        expect(coachAskOf(t), isNot(coachAskOf('no_such_type')), reason: t);
        expect(coachAskOf(t).yes, startsWith('$kCoachYes, '), reason: t);
      }
    });

    test(
      'a card that shows the change first is the server\'s destructive one',
      () {
        final classes = _serverClasses();
        for (final t in _cardTypes()) {
          expect(
            classes[t],
            isNotNull,
            reason: '$t has no class on the server',
          );
          final shows = coachAskOf(t) == kCoachAskShow;
          expect(shows, classes[t] == 'destructive', reason: t);
          if (!shows) continue;
          expect(coachSheetYes(t), startsWith('$kCoachYes, '), reason: t);
          expect(coachSheetYes(t), isNot(kCoachAskShow.yes), reason: t);
        }
      },
    );
  });

  group('the names of the buttons in a coach sentence', () {
    void same(String s) => expect(coachButtonWords(s), s);
    void now(String from, String to) {
      expect(coachButtonWords(from), to);
      expect(coachButtonWords(to), to, reason: 'twice: $from');
    }

    test('every sentence the server prescribes', () {
      const want = {
        'Queued. Tap APPLY to log it.': 'Tap Aye to log it.',
        'Queued. Tap APPLY to confirm.': 'Tap Aye to confirm.',
        'Queued. Tap APPLY on each card.': 'Tap Aye on each card.',
        'Queued. Tap APPLY to save it.': 'Tap Aye to save it.',
        'Tap APPLY below to swap them.': 'Tap Aye below to swap them.',
        "I've queued that below. Review the details and tap APPLY to confirm.":
            "I've queued that below. Review the details and tap Aye to confirm.",
        "Confirm below and it's done.": "Confirm below and it's done.",
        'Queued. Tap CONFIRM to log it.': 'Tap Aye to log it.',
        'Queued. It logs in 5 seconds unless you tap SKIP.':
            'It logs in 5 seconds unless you tap Not now.',
      };
      expect(want.keys.toSet(), {
        ...queuedApplyLines,
        ...applyExtraLines,
        ...tagLines,
      });
      want.forEach(now);
      tileLines.forEach(same);
    });

    test('the model\'s own forms', () {
      now(
        'Queued! Tap APPLY on the card to log the curd.',
        'Tap Aye on the card to log the curd.',
      );
      now('Queued, tap APPLY to swap.', 'Tap Aye to swap.');
      now(
        '**Queued.** Tap **APPLY** to log it.',
        '**Queued.** Tap **Aye** to log it.',
      );
      now('Tap "APPLY" now.', 'Tap "Aye" now.');
      now('Tap **APPLY to log it.', 'Tap **Aye to log it.');
      now('Press Apply to save.', 'Press Aye to save.');
      now(
        'Tapping on the DISMISS keeps it.',
        'Tapping on the Not now keeps it.',
      );
      now('just tap skip.', 'just tap Not now.');
      now('Tap APPLY or CONFIRM.', 'Tap Aye.');
      now('Tap apply or confirm.', 'Tap Aye.');
      now('tap APPLY / CONFIRM', 'tap Aye');
      now('Hit the APPLY button.', 'Hit the Aye button.');
      now('Tap APPLY or SKIP.', 'Tap Aye or Not now.');
      now(
        'Tap **APPLY** / **SKIP** below.',
        'Tap **Aye** / **Not now** below.',
      );
      now("Tap the card's APPLY.", "Tap the card's Aye.");
      now('APPLY पर टैप करें।', 'Aye पर टैप करें।');
      now('SKIP दबाएं।', 'Not now दबाएं।');
      now('The CONFIRM button logs it.', 'The Aye button logs it.');
      now('Card pe APPLY dabao.', 'Card pe Aye dabao.');
      now('APPLY par tap karo.', 'Aye par tap karo.');
      now('Tap DISCARD to drop it.', 'Tap Discard to drop it.');
      now(
        'Queued. Tap APPLY to log it. See a doctor if the chest pain is back.',
        'Tap Aye to log it. See a doctor if the chest pain is back.',
      );
    });

    test('advice and other names stay', () {
      [
        'Do NOT SKIP your warm-up, use a light weight.',
        'Never SKIP breakfast on a hit day.',
        'Choose a weight, then APPLY the same load next week.',
        'Use your food log to CONFIRM it.',
        'Do not skip cardio.',
        'Select skip rope or jumping.',
        'tap skip rope for a minute',
        'click apply sunscreen',
        'Please hit skip if you are tired',
        'I tap confirm on my doctor visit',
        'In Profile, tap APPLY CODE.',
        'Tap Aye or SKIP the warm-up.',
        'Tap CONFIRM SIGN OUT to leave.',
        'I have queued it.',
        kQueuedSettledApplied,
        kQueuedSettledNoCard,
        kQueuedSettledDismissed,
        kQueuedSettledNotApplied,
      ].forEach(same);
    });
  });

  group('what the bubble says', () {
    final at = DateTime.utc(2026, 12, 20, 6);
    ChatMessage said(String text, {bool isUser = false}) => ChatMessage(
      text: text,
      isUser: isUser,
      timestamp: at,
      replyKey: 'coach_1',
      toolIntents: const [ToolIntentRef(id: 'i1', type: 'log_meal_by_text')],
    );
    final typed = _card(
      'i1',
      'log_meal_by_text',
      kind: ConfirmationClass.trivial,
      at: DateTime.now(),
    );
    PendingLogAction water() => PendingLogAction(
      id: 'w',
      type: LogActionType.water,
      data: const {'ml': 500},
      displayText: '500ml water',
    )..replyKey = 'coach_1';
    String shown(
      ChatMessage m, {
      Set<String> covered = const {},
      List<PendingLogAction> actions = const [],
    }) => coachBubbleText(
      message: m,
      intents: [typed],
      expected: const {},
      covered: covered,
      actions: actions,
      draft: null,
      clock: () => at,
    );
    const fiveSeconds =
        'Poha. Queued. It logs in 5 seconds unless you tap SKIP.';

    test('a tag whose card waits for a tap does not promise 5 seconds', () {
      expect(
        shown(said(fiveSeconds), covered: {'coach_1'}),
        'Poha. Tap Aye to log it.',
      );
      // The same reply with a card that does log by itself: its promise holds.
      expect(
        shown(said(fiveSeconds), covered: {'coach_1'}, actions: [water()]),
        'Poha. It logs in 5 seconds unless you tap Not now.',
      );
      expect(
        shown(said(fiveSeconds), actions: [water()]),
        'Poha. It logs in 5 seconds unless you tap Not now.',
      );
    });

    test('a user\'s own words are never touched', () {
      expect(
        shown(said('Tap APPLY to log it.', isUser: true)),
        'Tap APPLY to log it.',
      );
    });
  });

  final rig = RealScreenBoot('coach_answers_');
  rig.install();

  testWidgets('each card on the real screen: asked, answered, one quiet line', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final (family, file) in [
        (AppTypography.dmSans, 'DMSans'),
        (AppTypography.fraunces, 'Fraunces'),
        (AppTypography.jetBrainsMono, 'JetBrainsMono'),
      ]) {
        final loader = FontLoader(family);
        for (final f
            in Directory('assets/fonts').listSync().whereType<File>().where(
              (f) => f.path.contains('$file-'),
            )) {
          loader.addFont(f.readAsBytes().then(ByteData.sublistView));
        }
        await loader.load();
      }
    });
    await rig.boot(
      tester,
      home: const AiCoachScreen(),
      profile: kPlanOnlyState.profile,
      size: const Size(412, 915),
      overrides: [
        pendingToolIntentsProvider.overrideWith(_Intents.new),
        pendingLogActionsProvider.overrideWith(_Actions.new),
      ],
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(AiCoachScreen)),
    );
    final cards = c.read(pendingToolIntentsProvider.notifier) as _Intents;
    final logs = c.read(pendingLogActionsProvider.notifier) as _Actions;
    final box = HiveService.instance.coachBox;
    ToolIntentStatus statusOf(String id) =>
        c.read(pendingToolIntentsProvider).firstWhere((i) => i.id == id).status;
    Future<void> tap(String words) async {
      await tester.ensureVisible(find.text(words));
      await tester.tap(find.text(words));
      await rig.settle(tester);
    }

    // A swap: yes, once.
    cards.show([
      _card(
        'swap',
        'swap_exercise',
        kind: ConfirmationClass.reviewable,
        payload: const {'exerciseId': 'A', 'newExerciseId': 'B'},
      ),
    ]);
    await rig.settle(tester);
    expect(find.text('Swap it?'), findsOneWidget);
    for (final b in find.byType(CoachAskButton).evaluate()) {
      expect(b.size!.height, greaterThanOrEqualTo(44));
      expect(b.size!.width, greaterThanOrEqualTo(44));
    }
    await tap('Aye, swap it');
    expect(_confirmed, ['swap']);
    expect(find.byType(CoachAskBubble), findsNothing);
    expect(find.text('Swapped'), findsOneWidget);
    _confirmed.clear();

    // No, from each of the three doors: one answer, one marker.
    cards.show([
      _card('no1', 'swap_exercise', kind: ConfirmationClass.reviewable),
    ]);
    await rig.settle(tester);
    await tap('Not now');
    expect(find.text('Left as it was.'), findsOneWidget);

    cards.show([_card('no2', 'switch_goal')]);
    await rig.settle(tester);
    expect(find.text(kCoachAskShow.question), findsOneWidget);
    await tap('Not now');
    expect(find.text('Left as it was.'), findsOneWidget);

    cards.show([_card('no3', 'switch_goal')]);
    await rig.settle(tester);
    // Two quick taps open it once (the navigator takes no tap meanwhile).
    await tester.tap(find.text('Aye, show me'));
    await tester.tap(find.text('Aye, show me'));
    await rig.settle(tester);
    await rig.settle(tester);
    expect(find.byType(ToolConfirmSheet), findsOneWidget);
    expect(find.text('Aye, change it'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ToolConfirmSheet),
        matching: find.text('Not now'),
      ),
    );
    await rig.settle(tester);
    await rig.settle(tester);
    expect(find.byType(ToolConfirmSheet), findsNothing);
    expect(find.text('Left as it was.'), findsOneWidget);
    for (final id in ['no1', 'no2', 'no3']) {
      expect(box.get(dismissedMarkerKey(id)), isNotNull, reason: id);
    }
    expect(statusOf('no3'), ToolIntentStatus.rejected);
    expect(_confirmed, isEmpty);

    // Not for a card that is running, nor for one already done.
    cards.show([
      _card('run', 'switch_goal', status: ToolIntentStatus.executing),
      _card('done', 'switch_goal', status: ToolIntentStatus.executed),
    ]);
    cards.reject('run');
    cards.reject('done');
    expect(box.get(dismissedMarkerKey('run')), isNull);
    expect(box.get(dismissedMarkerKey('done')), isNull);

    // Too old.
    cards.show([_card('old', 'switch_goal', status: ToolIntentStatus.expired)]);
    await rig.settle(tester);
    expect(find.text('Too old now. Ask me again.'), findsOneWidget);

    // Failed: why, and again.
    cards.show([
      _card(
        'bad',
        'swap_exercise',
        kind: ConfirmationClass.reviewable,
        status: ToolIntentStatus.failed,
      ).copyWith(errorMessage: 'That exercise is not in your plan.'),
    ]);
    await rig.settle(tester);
    expect(find.text('That exercise is not in your plan.'), findsOneWidget);
    await tap('Retry');
    expect(_confirmed, ['bad']);
    cards.show(const []);

    // Water logs by itself, and says so.
    final water = PendingLogAction(
      id: 'w',
      type: LogActionType.water,
      data: const {'ml': 500},
      displayText: '500ml water',
    );
    logs.show([water]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Logging this in 5 s.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('Logging this in 4 s.'), findsOneWidget);
    expect(find.text('Log it?'), findsNothing);
    expect(
      tester
          .state<LogConfirmCardState>(find.byType(LogConfirmCard))
          .debugCountdown
          .animationBehavior,
      AnimationBehavior.preserve,
      reason: 'reduce motion must not shorten the five seconds',
    );
    await tap('Not now');
    expect(water.isDismissed, isTrue);
    expect(water.isLogged, isFalse);
    expect(find.byType(LogConfirmCard), findsNothing);

    // Two that log by themselves: a no to the first leaves the second its own
    // five seconds (it used to take over the first one's stopped timer).
    PendingLogAction weight() => PendingLogAction(
      id: 'kg',
      type: LogActionType.weight,
      data: const {'weight_kg': 71.5},
      displayText: '71.5 kg',
    );
    logs.show([
      PendingLogAction(
        id: 'w2',
        type: LogActionType.water,
        data: const {'ml': 500},
        displayText: '500ml water',
      ),
      weight(),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Not now').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('500ml water'), findsNothing);
    expect(find.text('71.5 kg'), findsOneWidget);
    expect(find.textContaining('Logging this in'), findsOneWidget);
    expect(
      tester
          .state<LogConfirmCardState>(find.byType(LogConfirmCard))
          .debugCountdown
          .isAnimating,
      isTrue,
    );
    await tap('Not now');

    // Small phone, large words, a meal with its four columns: nothing cut.
    for (final scale in [1.0, 1.3, 2.0]) {
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final over = await collectOverflows(() async {
        logs.show([
          PendingLogAction(
            id: 'f$scale',
            type: LogActionType.food,
            data: const {
              'food_name': 'Chole bhature with onion and pickle',
              'calories_estimate': 820,
              'protein_estimate': 21,
              'meal_type': 'lunch',
            },
            displayText: 'Chole bhature, lunch',
          ),
        ]);
        cards.show([_card('big$scale', 'switch_goal')]);
        await rig.settle(tester);
      });
      final mine = reportsIn(over, [
        'coach_ask_bubble.dart',
        'log_confirm_card.dart',
        'tool_confirm_card.dart',
        'coach_meal_items_view.dart',
      ]);
      expect(mine, isEmpty, reason: '$scale: ${mine.join('\n')}');
      for (final b in find.byType(CoachAskButton).evaluate()) {
        final r = tester.getRect(find.byWidget(b.widget));
        expect(r.left >= 0 && r.right <= 320, isTrue, reason: '$scale $r');
      }
    }
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.resetPhysicalSize();
    logs.show(const []);
    cards.show(const []);
    await rig.settle(tester);
  });
}
