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

    // OI-663: a cloud-restored row's ref carries the outcome the cloud holds.
    test('a restored ref (no marker, no live intent) reads its recorded '
        'outcome; anything else is unrecorded', () {
      IntentFact restored(String? outcome,
              {ToolIntent? l, bool d = false, bool x = false}) =>
          intentFactOf(
              ref: ToolIntentRef(
                  id: 'i1', type: 'log_meal_by_text', outcome: outcome),
              live: l,
              hasDispatchedMarker: d,
              hasDismissedMarker: x);
      expect(restored('applied'), IntentFact.applied);
      expect(restored('applied_in_part'), IntentFact.partial);
      expect(restored('nothing_changed'), IntentFact.noChange);
      expect(restored('dismissed'), IntentFact.dismissed);
      expect(restored('unrecorded'), IntentFact.unrecorded);
      expect(restored('failed'), IntentFact.unrecorded);
      expect(restored(''), IntentFact.unrecorded);
      // A ref this device wrote has no outcome: unchanged.
      expect(restored(null), IntentFact.gone);
      // The device's own truth wins over the cloud's word.
      expect(restored('dismissed', d: true), IntentFact.applied);
      expect(restored('applied', x: true), IntentFact.dismissed);
      expect(restored('applied', l: live(ToolIntentStatus.pending)),
          IntentFact.live);
      expect(restored('unrecorded', l: live(ToolIntentStatus.rejected)),
          IntentFact.dismissed);
    });

    test('any unrecorded card keeps the sentence neutral, never '
        '"Not applied." and never "Applied."', () {
      for (final facts in [
        [IntentFact.unrecorded],
        [IntentFact.applied, IntentFact.unrecorded],
        [IntentFact.unrecorded, IntentFact.dismissed],
        [IntentFact.partial, IntentFact.unrecorded, IntentFact.noChange],
        [IntentFact.gone, IntentFact.unrecorded],
      ]) {
        expect(settleQueuedLines(line, state: _s(facts)),
            kQueuedSettledNoCard,
            reason: '$facts');
      }
      // A card still live keeps the sentence as it is, as before.
      expect(
          settleQueuedLines(line,
              state: _s([IntentFact.live, IntentFact.unrecorded])),
          line);
    });

    test('ToolIntentRef keeps the outcome through toMap / parseList, and '
        'writes none for a device ref', () {
      const r = ToolIntentRef(id: 'i1', type: 't', outcome: 'applied');
      expect(r.toMap(), {'id': 'i1', 'type': 't', 'outcome': 'applied'});
      expect(const ToolIntentRef(id: 'i1', type: 't').toMap(),
          {'id': 'i1', 'type': 't'});
      final back = ToolIntentRef.parseList([
        r.toMap(),
        {'id': 'i2', 'type': 't'},
        {'id': 'i3', 'type': 't', 'outcome': 5},
      ]);
      expect([for (final b in back) b.outcome], ['applied', null, null]);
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

  group('OI-654 B-pass: no-change, the action log, whitespace, pre-filter', () {
    const ref = ToolIntentRef(id: 'i1', type: 'apply_diet_plan');
    ToolIntent exec({bool nothing = false, String? note}) => ToolIntent(
          id: 'i1',
          type: 'apply_diet_plan',
          payload: const {},
          confirmationClass: ConfirmationClass.trivial,
          previewSummary: '',
          createdAt: DateTime(2026, 12, 7),
          status: ToolIntentStatus.executed,
          outcomeNote: note,
          nothingChanged: nothing,
        );
    IntentFact fact(ToolIntent? l, {bool d = false, String? logged}) =>
        intentFactOf(
            ref: ref,
            live: l,
            hasDispatchedMarker: d,
            hasDismissedMarker: false,
            loggedResult: logged);
    const line = 'Queued. Tap APPLY to log it.';

    test('an executed intent that changed nothing is noChange, worded so', () {
      expect(fact(exec(nothing: true)), IntentFact.noChange);
      expect(fact(exec(nothing: true), d: true), IntentFact.noChange);
      expect(
          settleQueuedLines(line,
              state: const QueuedLineState(
                  linked: true, facts: [IntentFact.noChange])),
          'No changes were made.');
      // A mix of changed and unchanged is a partial truth.
      expect(
          settleQueuedLines(line,
              state: const QueuedLineState(
                  linked: true,
                  facts: [IntentFact.noChange, IntentFact.applied])),
          'Applied in part.');
    });

    test('a pruned intent with a dispatched marker reads the action log', () {
      expect(fact(null, d: true), IntentFact.applied,
          reason: 'no record: a full success');
      expect(fact(null, d: true, logged: 'applied'), IntentFact.applied);
      expect(fact(null, d: true, logged: 'applied_in_part'), IntentFact.partial);
      expect(fact(null, d: true, logged: 'changed_not_finished'),
          IntentFact.partial);
      expect(fact(null, d: true, logged: 'nothing_changed'), IntentFact.noChange);
    });

    test('the live executed state wins over the log', () {
      expect(fact(exec(), d: true, logged: 'applied_in_part'),
          IntentFact.applied);
    });

    test('a space on each side of a stripped character is ONE space', () {
      const t = 'Queued. Tap ** APPLY to log it.';
      final spans = findQueuedSpans(t);
      expect(spans, hasLength(1));
      expect(settleQueuedLines(t, state: const QueuedLineState(
              linked: true, facts: [IntentFact.applied])),
          'Applied.');
    });

    test('a long text with no "apply" is left alone without a match', () {
      final t = 'Aye. ' * 400;
      expect(settledReplyText(text: t, refs: const [], liveIntents: const []), t);
      expect(
          settledReplyText(
              text: 'ok', refs: const [], liveIntents: const []),
          'ok');
    });
  });

  // Diagnose 9d2c7f: the model worded the queued sentence itself, so the
  // closed list missed it and the bubble kept "Queued. Tap APPLY ..." after the
  // card was applied. Mutants (each reddens a test here): the lead-in loop
  // removed; the sentence-start check removed; the end taken at the FIRST '.'
  // (a decimal ends it); the line break not ending it; the length bound
  // removed; the equal-start tie given to the longer span.
  group('a self-worded queued sentence (lead-ins, 9d2c7f)', () {
    final applied = _s([IntentFact.applied]);

    test('the two sentences read live are replaced whole', () {
      expect(
          settleQueuedLines(
              'Queued. Tap APPLY on the card to log the curd and whey.',
              state: applied),
          'Applied.');
      expect(
          settleQueuedLines(
              'Queued. Tap APPLY to confirm the goal switch to cutting.',
              state: _s([IntentFact.dismissed])),
          'Dismissed.');
    });

    test('a decimal inside the sentence does not end it', () {
      expect(
          settleQueuedLines(
              'Noted. Queued. Tap APPLY to log 1.5 scoops of whey. Carry on.',
              state: applied),
          'Noted. Applied. Carry on.');
    });

    test('a sentence that begins like a prescribed one is replaced whole', () {
      // "Queued. Tap APPLY to confirm." is NOT here: the text has no full stop
      // after "confirm". The lead-in span covers the whole sentence.
      expect(
          settleQueuedLines('Queued. Tap APPLY to confirm the swap! Good.',
              state: applied),
          'Applied. Good.');
    });

    test('"Tap APPLY below ..." in its own words, with markdown', () {
      expect(
          settleQueuedLines('Plan ready.\n**Tap APPLY below** to switch days.',
              state: applied),
          'Plan ready.\n**Applied.',
          reason: 'a marker before the sentence stays, as for a prescribed one');
    });

    test('a line break ends a sentence with no full stop, and is kept', () {
      expect(
          settleQueuedLines('Queued. Tap APPLY on the card\nThen rest.',
              state: applied),
          'Applied.\nThen rest.');
    });

    test('the end of the text ends it', () {
      expect(
          settleQueuedLines('Queued. Tap APPLY on the card', state: applied),
          'Applied.');
    });

    test('a lead-in in the MIDDLE of a sentence is prose, left alone', () {
      const prose = 'When a card shows, tap APPLY below it to save the meal.';
      expect(findQueuedSpans(prose), isEmpty);
      expect(settleQueuedLines(prose, state: QueuedLineState.unlinked), prose);
      const prose2 = 'It says queued. tap apply only when you are sure.';
      expect(findQueuedSpans(prose2), isEmpty);
      // After a sentence end, a colon or a line break it IS a sentence start.
      expect(findQueuedSpans('Aye: Tap APPLY below when ready.'), hasLength(1));
      expect(findQueuedSpans('Aye! Queued. Tap APPLY when ready.'),
          hasLength(1));
      expect(findQueuedSpans('Aye\nqueued. tap apply when ready'),
          hasLength(1));
      const prose3 = 'The card is not queued, tap APPLY below it first.';
      expect(findQueuedSpans(prose3), isEmpty);
    });

    test('a lead-in that is the start of a longer word is not one', () {
      expect(findQueuedSpans('Tap APPLY belowdecks is not a thing.'), isEmpty);
    });

    test('a run past the length bound is not one sentence: left alone', () {
      final long = 'Queued. Tap APPLY ${'and then some more words ' * 8}end.';
      expect(long.length, greaterThan(kQueuedVariantMaxLength));
      expect(findQueuedSpans(long), isEmpty);
      // The bound is on the sentence, not on the reply.
      final ok = 'Queued. Tap APPLY to log it now. ${'More words here. ' * 20}';
      expect(findQueuedSpans(ok), hasLength(1));
    });

    test('a live card keeps a self-worded sentence too', () {
      const t = 'Queued. Tap APPLY on the card to log the curd and whey.';
      expect(settleQueuedLines(t, state: _s([IntentFact.live])), t);
    });

    test('a prescribed sentence still gives the same span as before', () {
      for (final l in queuedApplyLines) {
        final spans = findQueuedSpans('Aye. $l Carry on.');
        expect(spans, hasLength(1), reason: l);
        expect('Aye. $l Carry on.'.substring(spans.single.start, spans.single.end),
            l,
            reason: l);
      }
    });

    test('a prescribed sentence is never widened by the lead-in rule', () {
      expect(
          settleQueuedLines('Queued. Tap APPLY to log it.Then go. Bye.',
              state: applied),
          'Applied.Then go. Bye.');
    });

    test('a prescribed sentence inside another sentence still matches', () {
      expect(
          settleQueuedLines('Done, tap APPLY below to swap them.',
              state: applied),
          'Done, Applied.');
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
