// Landing 2a (diagnose b3d5f8, OI-536): where a partly applied coach action
// shows. The six list-applying coach tools are all `destructive`, so their
// result never reaches the inline card: it shows as a snackbar when
// `ToolConfirmSheet` closes and as the pill the tile collapses to. Before,
// the sheet closed without a word and the pill read `Applied: <preview>`.
//
// Two widgets, one source (`tool_outcome.dart`):
//   - `ToolConfirmSheet` announces it once, with the days left out;
//   - `IntentTerminalPill` reads `Applied in part: <what was left out>`.
// The intent that carries the outcome between them is pinned in
// pending_intent_outcome_note_test.dart (a separate file on purpose: that one
// opens Hive, and a file that mocks path_provider makes GoogleFonts fail the
// first widget test that renders a font family).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_ask.dart';
import 'package:icanbefitter/features/ai_coach/widgets/intent_terminal_pill.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_sheet.dart';

ToolIntent _intent(String id, String type,
        {ToolIntentStatus status = ToolIntentStatus.pending,
        String? outcomeLabel,
        String? outcomeNote,
        Map<String, dynamic> payload = const <String, dynamic>{}}) =>
    ToolIntent(
      id: id,
      type: type,
      payload: payload,
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: '3-day hotel plan',
      createdAt: DateTime.now(),
      status: status,
      outcomeLabel: outcomeLabel,
      outcomeNote: outcomeNote,
    );

void main() {
  // ── the sheet says it once ──────────────────────────────────────────────
  group('ToolConfirmSheet', () {
    Future<void> confirmWith(WidgetTester tester, ToolIntent intent,
        ToolExecutionResult result) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          pendingToolIntentsProvider
              .overrideWith(() => _FakeIntents(intent, result)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ToolConfirmSheet.show(context,
                    intent: intent, diffPreview: const SizedBox()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(coachSheetYes(intent.type)));
      await tester.pumpAndSettle();
    }

    const gapData = <String, Object>{
      'schedules': <Object>[
        <String, String>{'date': '2026-12-02'},
      ],
      'not_applied': <Object>[
        <String, String>{'date': '2026-12-01', 'reason': 'write_failed'},
      ],
    };

    testWidgets('a result with gaps is announced, with the day left out',
        (tester) async {
      final intent = _intent('s_gap', 'generate_hotel_workout');
      await confirmWith(
          tester, intent, const ToolExecutionResult.success(data: gapData));

      expect(find.byType(ToolConfirmSheet), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Hotel plan generated in part · 1 of 2 changes had a '
            'problem\nTue 1 Dec (could not be saved)'),
        findsOneWidget,
      );
      expect(tester.widget<SnackBar>(find.byType(SnackBar)).duration,
          kPartialResultSnackBarDuration);
    });

    testWidgets('a plain success still says nothing', (tester) async {
      final intent = _intent('s_full', 'generate_hotel_workout');
      await confirmWith(
          tester,
          intent,
          const ToolExecutionResult.success(data: {
            'schedules': <Object>[
              <String, String>{'date': '2026-12-02'},
            ],
          }));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('injury with gaps AND a saved injury: one snackbar, both said',
        (tester) async {
      final intent = _intent('s_inj', 'modify_workout_for_injury',
          payload: const {'bodyPart': 'knee', 'severity': 'mild'});
      await confirmWith(
          tester,
          intent,
          const ToolExecutionResult.success(data: {
            'swaps': <Object>[
              <String, String>{'date': '2026-12-02', 'from': 'A', 'to': 'B'},
            ],
            'not_applied': <Object>[
              <String, String>{'date': '2026-12-01', 'reason': 'swap_failed'},
            ],
            'profile_injury_added': 'knee',
          }));

      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Workouts updated in part · 1 of 2 changes had a problem · '
            'Knee added to your injuries\nTue 1 Dec (could not be changed)'),
        findsOneWidget,
      );
    });

    test('announcesResult: gaps, a saved injury, or an empty injury change',
        () {
      final hotel = _intent('a', 'generate_hotel_workout');
      final injury = _intent('b', 'modify_workout_for_injury');
      expect(
          announcesResult(
              hotel, const ToolExecutionResult.success(data: gapData)),
          isTrue);
      expect(
          announcesResult(
              hotel,
              const ToolExecutionResult.success(
                  data: {'schedules': <Object>[]})),
          isFalse);
      expect(
          announcesResult(injury,
              const ToolExecutionResult.success(data: {'swaps': <Object>[]})),
          isTrue);
      expect(
          announcesResult(
              injury,
              const ToolExecutionResult.success(data: {
                'swaps': <Object>[
                  <String, String>{'date': '2026-12-02'},
                ],
                'profile_injury_added': 'knee',
              })),
          isTrue);
    });
  });

  // ── the pill keeps it ───────────────────────────────────────────────────
  group('IntentTerminalPill', () {
    Future<Text> pump(WidgetTester tester, ToolIntent intent) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: IntentTerminalPill(intent: intent)),
      ));
      return tester.widget<Text>(find.byType(Text));
    }

    testWidgets('a plain executed intent: what was done, ok colour',
        (tester) async {
      final intent = _intent('p_ok', 'generate_hotel_workout',
          status: ToolIntentStatus.executed);
      final text = await pump(tester, intent);
      expect(text.data, 'Hotel plan generated');
      expect(IntentTerminalPill.colorFor(intent), AppColors.ok);
      expect(tester.widget<Icon>(find.byType(Icon)).color, AppColors.ok);
    });

    testWidgets(
        'an executed intent with an outcome: its label, what was left out, '
        'warning colour', (tester) async {
      final intent = _intent('p_gap', 'generate_hotel_workout',
          status: ToolIntentStatus.executed,
          outcomeLabel: 'Applied in part',
          outcomeNote: 'Tue 1 Dec (could not be saved)');
      final text = await pump(tester, intent);
      expect(text.data, 'Applied in part: Tue 1 Dec (could not be saved)');
      expect(text.maxLines, isNull, reason: 'nothing left out is cut');
      expect(IntentTerminalPill.colorFor(intent), AppColors.warn);
      expect(tester.widget<Icon>(find.byType(Icon)).color, AppColors.warn);
    });

    testWidgets('the zero-applied label is shown as stored', (tester) async {
      final intent = _intent('p_zero', 'regenerate_plan_block',
          status: ToolIntentStatus.executed,
          outcomeLabel: 'Changed, not finished',
          outcomeNote: 'Tue 1 Dec (could not be saved)');
      final text = await pump(tester, intent);
      expect(text.data,
          'Changed, not finished: Tue 1 Dec (could not be saved)');
    });

    testWidgets('not now and too old, in one line each', (tester) async {
      var text = await pump(
          tester,
          _intent('p_rej', 'generate_hotel_workout',
              status: ToolIntentStatus.rejected));
      expect(text.data, 'Left as it was.');
      expect(find.byType(Icon), findsNothing);
      text = await pump(
          tester,
          _intent('p_exp', 'generate_hotel_workout',
              status: ToolIntentStatus.expired));
      expect(text.data, 'Too old now. Ask me again.');
    });

    test('a note on a dismissed intent does not make it a partial pill', () {
      final intent = _intent('p_x', 'generate_hotel_workout',
          status: ToolIntentStatus.rejected, outcomeNote: 'x');
      expect(IntentTerminalPill.isPartial(intent), isFalse);
      expect(IntentTerminalPill.lineFor(intent), 'Left as it was.');
      expect(IntentTerminalPill.colorFor(intent), AppColors.textDim);
    });

    test('shows() is the three settled statuses', () {
      expect(IntentTerminalPill.shows(ToolIntentStatus.executed), isTrue);
      expect(IntentTerminalPill.shows(ToolIntentStatus.rejected), isTrue);
      expect(IntentTerminalPill.shows(ToolIntentStatus.expired), isTrue);
      expect(IntentTerminalPill.shows(ToolIntentStatus.pending), isFalse);
      expect(IntentTerminalPill.shows(ToolIntentStatus.executing), isFalse);
      expect(IntentTerminalPill.shows(ToolIntentStatus.failed), isFalse);
    });

    test('the destructive tile builds this widget (presence only)', () {
      final src = File(
              'lib/features/ai_coach/screens/ai_coach/destructive_intent.dart')
          .readAsStringSync();
      expect(src.contains('IntentTerminalPill(intent: intent)'), isTrue);
      expect(src.contains('_buildIntentTerminalPill'), isFalse,
          reason: 'the private, untestable copy must not come back');
    });
  });
}

/// Returns [result] from `confirm` without touching the dispatcher.
class _FakeIntents extends PendingToolIntentsNotifier {
  _FakeIntents(this.intent, this.result);
  final ToolIntent intent;
  final ToolExecutionResult result;

  @override
  List<ToolIntent> build() => [intent];

  @override
  Future<ToolExecutionResult> confirm(String intentId) async => result;
}
