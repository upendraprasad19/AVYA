// OI-654: the pure rules that word a "Queued. Tap APPLY ..." sentence once the
// card it points at has been dealt with (`queued_line_settlement.dart`).
//
// Mutants (each reddens a test below): `settleQueuedLines` returning the text;
// the `live` check dropped (always replace); the normaliser removed (a `**`
// wrapped or double-spaced sentence stops matching); the span mapped back by
// normalised offsets (a `**` before the sentence shifts it); the unlinked word
// replaced by `Applied.`; a mix of applied and not worded `Applied.`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';

QueuedLineState _s(List<IntentFact> f) =>
    QueuedLineState(linked: true, facts: f);

void main() {
  const line = 'Queued. Tap APPLY to log it.';

  group('settleQueuedLines: the words', () {
    test('all applied -> Applied.', () {
      expect(settleQueuedLines(line, state: _s([IntentFact.applied])),
          'Applied.');
      expect(
          settleQueuedLines(line,
              state: _s([IntentFact.applied, IntentFact.applied])),
          'Applied.');
    });

    test('a partial, or a mix of applied and not -> Applied in part.', () {
      expect(settleQueuedLines(line, state: _s([IntentFact.partial])),
          'Applied in part.');
      expect(
          settleQueuedLines(line,
              state: _s([IntentFact.applied, IntentFact.dismissed])),
          'Applied in part.');
      expect(
          settleQueuedLines(line,
              state: _s([IntentFact.applied, IntentFact.gone])),
          'Applied in part.');
    });

    test('none applied: all dismissed -> Dismissed., otherwise Not applied.',
        () {
      expect(settleQueuedLines(line, state: _s([IntentFact.dismissed])),
          'Dismissed.');
      expect(
          settleQueuedLines(line,
              state: _s([IntentFact.dismissed, IntentFact.dismissed])),
          'Dismissed.');
      expect(settleQueuedLines(line, state: _s([IntentFact.gone])),
          'Not applied.');
      expect(
          settleQueuedLines(line,
              state: _s([IntentFact.dismissed, IntentFact.gone])),
          'Not applied.');
    });

    test('ANY live card keeps the sentence: it is still true', () {
      for (final other in IntentFact.values) {
        expect(
            settleQueuedLines(line, state: _s([IntentFact.live, other])), line,
            reason: 'live + $other');
      }
    });

    test('a reply with no link never has a live card', () {
      expect(settleQueuedLines(line, state: QueuedLineState.unlinked),
          'That card is no longer open.');
      expect(settleQueuedLines(line, state: const QueuedLineState(linked: true)),
          'That card is no longer open.',
          reason: 'linked but no fact is the same as no card');
    });
  });

  group('settleQueuedLines: the text', () {
    test('a reply with no prescribed sentence is returned byte for byte', () {
      for (final t in const [
        '',
        'Logged your set.',
        'Not in my data yet. If its card is still up, tap APPLY or CONFIRM on it.',
        'Queued. Tap CONFIRM to log it.',
        'Queued. It logs in 5 seconds unless you tap SKIP.',
      ]) {
        expect(settleQueuedLines(t, state: _s([IntentFact.applied])), t,
            reason: t);
        expect(settleQueuedLines(t, state: QueuedLineState.unlinked), t,
            reason: t);
      }
    });

    test('a sentence inside a longer reply is replaced in place', () {
      expect(
          settleQueuedLines('Aye, Recruit. Two eggs, 140 kcal. $line Shout if '
              'you want it changed.', state: _s([IntentFact.applied])),
          'Aye, Recruit. Two eggs, 140 kcal. Applied. Shout if you want it '
          'changed.');
    });

    test('every prescribed sentence is matched', () {
      for (final l in queuedApplyLines) {
        expect(settleQueuedLines('Ok. $l', state: _s([IntentFact.dismissed])),
            'Ok. Dismissed.',
            reason: l);
      }
    });

    test('two queued sentences are both replaced', () {
      expect(
          settleQueuedLines(
              'Queued. Tap APPLY to log it. And: Queued. Tap APPLY to save it.',
              state: _s([IntentFact.applied])),
          'Applied. And: Applied.');
    });

    test('markdown emphasis, a double space, a newline, a curly apostrophe and '
        'case still match, and only the sentence is replaced', () {
      expect(
          settleQueuedLines('**Queued.** Tap APPLY  to log it.',
              state: _s([IntentFact.applied])),
          '**Applied.');
      expect(
          settleQueuedLines('**Queued. Tap APPLY to log it.**',
              state: _s([IntentFact.applied])),
          '**Applied.**',
          reason: 'the bold markers around the sentence are kept');
      expect(
          settleQueuedLines('Queued.\nTap   APPLY\tto log it.',
              state: _s([IntentFact.applied])),
          'Applied.');
      expect(
          settleQueuedLines('queued. tap apply to log it.',
              state: _s([IntentFact.applied])),
          'Applied.');
      expect(
          settleQueuedLines(
              'I’ve queued that below. Review the details and tap APPLY to '
              'confirm.',
              state: _s([IntentFact.applied])),
          'Applied.');
    });

    test('a ** in the MIDDLE of the span and before it map back correctly', () {
      expect(
          settleQueuedLines('Done: **Queued. Tap** APPLY to log it. Bye.',
              state: _s([IntentFact.applied])),
          'Done: **Applied. Bye.');
      final spans = findQueuedSpans('xx **Queued. Tap** APPLY to log it. yy');
      expect(spans, hasLength(1));
      expect('xx **Queued. Tap** APPLY to log it. yy'
              .substring(spans.single.start, spans.single.end),
          'Queued. Tap** APPLY to log it.');
    });

    test('the server fallback keeps its lead-in and settles the sentence', () {
      expect(
          settleQueuedLines(
              "Copy that, Recruit — I've queued that below. Review the "
              'details and tap APPLY to confirm.',
              state: _s([IntentFact.applied])),
          'Copy that, Recruit — Applied.');
    });
  });

  group('intentFactOf', () {
    ToolIntent live(ToolIntentStatus s, {String? note}) => ToolIntent(
          id: 'i1',
          type: 'log_meal_by_text',
          payload: const {},
          confirmationClass: ConfirmationClass.trivial,
          previewSummary: '',
          createdAt: DateTime(2026, 12, 7),
          status: s,
          outcomeNote: note,
        );
    const ref = ToolIntentRef(id: 'i1', type: 'log_meal_by_text');
    IntentFact fact(ToolIntent? l, {bool d = false, bool x = false}) =>
        intentFactOf(
            ref: ref, live: l, hasDispatchedMarker: d, hasDismissedMarker: x);

    test('the dispatched marker wins, and a live note makes it partial', () {
      expect(fact(null, d: true), IntentFact.applied);
      expect(fact(live(ToolIntentStatus.executed), d: true), IntentFact.applied);
      expect(fact(live(ToolIntentStatus.executed, note: 'Tue'), d: true),
          IntentFact.partial);
    });

    test('the dismissed marker, a rejected intent', () {
      expect(fact(null, x: true), IntentFact.dismissed);
      expect(fact(live(ToolIntentStatus.rejected)), IntentFact.dismissed);
    });

    test('pending, confirming, executing and failed are live; expired and '
        'absent are gone', () {
      for (final s in [
        ToolIntentStatus.pending,
        ToolIntentStatus.confirming,
        ToolIntentStatus.executing,
        ToolIntentStatus.failed,
      ]) {
        expect(fact(live(s)), IntentFact.live, reason: '$s');
      }
      expect(fact(live(ToolIntentStatus.expired)), IntentFact.gone);
      expect(fact(null), IntentFact.gone);
    });

    test('a pending intent PAST the ttl is still live (its card is shown)', () {
      final old = ToolIntent(
        id: 'i1',
        type: 'log_meal_by_text',
        payload: const {},
        confirmationClass: ConfirmationClass.trivial,
        previewSummary: '',
        createdAt: DateTime.now().subtract(kToolIntentTtl * 2),
      );
      expect(fact(old), IntentFact.live);
    });
  });

  group('ToolIntentRef.parseList', () {
    test('reads what Hive returns (maps with dynamic keys) and skips junk', () {
      final refs = ToolIntentRef.parseList(<dynamic>[
        <dynamic, dynamic>{'id': 'a', 'type': 't'},
        <dynamic, dynamic>{'id': '', 'type': 't'},
        <dynamic, dynamic>{'type': 't'},
        'junk',
        <dynamic, dynamic>{'id': 'b'},
      ]);
      expect(refs.map((r) => r.id), ['a', 'b']);
      expect(ToolIntentRef.parseList(null), isEmpty);
      expect(ToolIntentRef.parseList('x'), isEmpty);
    });
  });
}
