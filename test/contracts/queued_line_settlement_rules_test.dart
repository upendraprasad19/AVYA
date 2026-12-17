// OI-654: the pure rules that word a "Queued. Tap APPLY ..." sentence once the
// card it points at has been dealt with (`queued_line_settlement.dart`).
//
// Mutants (each reddens a test below): `settleQueuedLines` returning the text;
// the `live` check dropped (always replace); the normaliser removed (a `**`
// wrapped or double-spaced sentence stops matching); the span mapped back by
// normalised offsets (a `**` before the sentence shifts it); the unlinked word
// replaced by `Applied.`; a mix of applied and not worded `Applied.`.
library;

import 'dart:math';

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
        // OI-664: the CONFIRM / SKIP sentences are the tag family now; their
        // cases live in queued_line_families_rules_test.dart.
        'Skip the confirm step and retile the floor.',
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
          'Applied.',
          reason: 'the opening ** goes with its closing one (9d2c7f round 1)');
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
          'Done: Applied. Bye.');
      final spans = findQueuedSpans('xx **Queued. Tap** APPLY to log it. yy');
      expect(spans, hasLength(1));
      expect('xx **Queued. Tap** APPLY to log it. yy'
              .substring(spans.single.start, spans.single.end),
          '**Queued. Tap** APPLY to log it.');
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
  // card was applied. The mutants run against this group are listed in the
  // diagnose doc. The END rule is deliberately the FIRST sentence end: a stale
  // tail is better than a lost sentence (B-pass finding 1).
  group('a self-worded queued sentence (lead-ins, 9d2c7f)', () {
    final applied = _s([IntentFact.applied]);
    String settle(String t) => settleQueuedLines(t, state: applied);

    test('the two sentences read live are replaced whole', () {
      expect(settle('Queued. Tap APPLY on the card to log the curd and whey.'),
          'Applied.');
      expect(
          settleQueuedLines(
              'Queued. Tap APPLY to confirm the goal switch to cutting.',
              state: _s([IntentFact.dismissed])),
          'Dismissed.');
    });

    test('"Queued!" and "Queued," lead-ins', () {
      expect(settle('Queued! Tap APPLY on the card.'), 'Applied.');
      expect(settle('Queued, tap APPLY on the card.'), 'Applied.');
    });

    test('a decimal inside the sentence does not end it', () {
      expect(
          settle('Noted. Queued. Tap APPLY to log 1.5 scoops of whey. Carry on.'),
          'Noted. Applied. Carry on.');
    });

    test('! and ? end it; a comma may follow the lead-in', () {
      expect(settle('Queued. Tap APPLY to confirm the swap! Good.'),
          'Applied. Good.');
      expect(settle('Queued. Tap APPLY, will you? Good.'), 'Applied. Good.');
    });

    test('a closing quote or bracket after the full stop ends it there', () {
      expect(settle('Queued. Tap APPLY on the "curd." Then eat well.'),
          'Applied. Then eat well.');
      expect(settle('Queued. Tap APPLY on the card (200 g.) Then eat well.'),
          'Applied. Then eat well.');
      expect(settle('Queued. Tap APPLY on the “curd.” Then rest.'),
          'Applied. Then rest.');
    });

    test('a line break ends a sentence with no full stop, and is kept', () {
      expect(settle('Queued. Tap APPLY on the card\nThen rest.'),
          'Applied.\nThen rest.');
    });

    test('a lead-in that itself spans a line break', () {
      expect(settle('Queued.\n\nTap APPLY on the card. Then rest.'),
          'Applied. Then rest.');
    });

    test('the end of the text ends it; trailing whitespace is not taken', () {
      expect(settle('Queued. Tap APPLY on the card'), 'Applied.');
      expect(settle('Queued. Tap APPLY on the card \n'), 'Applied. \n');
      expect(settle('Queued. Tap APPLY'), 'Applied.');
      expect(settle('Queued. Tap APPLY on the card  '), 'Applied.  ');
    });

    test('sentence starts: after an ender, a colon, a bullet, an emoji, a '
        'dash, a quote, a line break, leading spaces', () {
      for (final lead in [
        'Aye. ',
        'Aye! ',
        'Sure? ',
        'Aye: ',
        '- ',
        '• ',
        '✅ ',
        'Done \u{1F389} ',
        'Copy — ',
        '"',
        '(',
        'Aye\n',
        '  ',
      ]) {
        expect(settle('${lead}Queued. Tap APPLY on the card. Bye'),
            '${lead}Applied. Bye',
            reason: 'lead "$lead"');
      }
    });

    test('a lead-in in the MIDDLE of a sentence is prose, left alone', () {
      for (final prose in [
        'It says queued. tap apply only when you are sure.',
        'Once it is queued, tap APPLY on the card.',
        'Meal 2 queued. Tap APPLY when ready.',
        'Not yet; queued. Tap APPLY later.',
        'Hold on, Queued. Tap APPLY later.',
        // "Tap APPLY below" is not a lead-in: the prompt uses those words for a
        // reply with no card of its own (plan review round 1).
        'Not in my data yet. Tap APPLY below if its card is up.',
        'Plan ready.\nTap APPLY below to switch days.',
      ]) {
        expect(findQueuedSpans(prose), isEmpty, reason: prose);
        expect(settleQueuedLines(prose, state: QueuedLineState.unlinked), prose);
      }
    });

    test('a lead-in that is the start of a longer word is not one', () {
      expect(findQueuedSpans('Queued. Tap APPLYING pressure works.'), isEmpty);
    });

    test('the length bound is on the sentence, counted from the lead-in', () {
      String sentence(int n) => 'Queued. Tap APPLY ${'x' * (n - 19)}.';
      expect(sentence(160).length, 160);
      expect(findQueuedSpans(sentence(160)), hasLength(1));
      expect(findQueuedSpans(sentence(161)), isEmpty);
      expect(findQueuedSpans('${'Words here. ' * 30}${sentence(160)}'),
          hasLength(1));
    });

    test('a live card keeps a self-worded sentence too', () {
      const t = 'Queued. Tap APPLY on the card to log the curd and whey.';
      expect(settleQueuedLines(t, state: _s([IntentFact.live])), t);
    });

    test('a prescribed sentence still gives the same span as before', () {
      for (final l in queuedApplyLines) {
        final spans = findQueuedSpans('Aye. $l Carry on.');
        expect(spans, hasLength(1), reason: l);
        expect(
            'Aye. $l Carry on.'.substring(spans.single.start, spans.single.end),
            l,
            reason: l);
      }
    });

    test('the first sentence end, whatever follows it (B-pass F1): the next '
        'sentence is never taken', () {
      expect(
          settle('Queued. Tap APPLY to log the curd.\u{1F44D} Your protein '
              'is at 80 g today.'),
          'Applied.\u{1F44D} Your protein is at 80 g today.');
      expect(settle('Queued. Tap APPLY to log the curd.:) Protein is 80 g.'),
          'Applied.:) Protein is 80 g.');
      expect(settle('Queued. Tap APPLY. Ok'), 'Applied. Ok');
      expect(settle('Queued. Tap APPLY! Ok'), 'Applied. Ok');
    });

    test('the first end is taken even where a smarter rule would read on: the '
        'tail stays, the next sentence is never lost (3 review rounds)', () {
      // No abbreviation list and no look at the next word: each let a span run
      // into the next sentence. The cost is a stale tail.
      expect(
          settle('Queued. Tap APPLY on the card to log approx. 200 g curd. Ok'),
          'Applied. 200 g curd. Ok');
      expect(settle('Queued. Tap APPLY to log curd, e.g. paneer. Done.'),
          'Applied.g. paneer. Done.');
      // A decimal point is not an end.
      expect(settle('Queued. Tap APPLY at 7.30 today. Next.'),
          'Applied. Next.');
    });

    test('a run of enders is ONE end, and what follows it stays (round 3)', () {
      expect(settle('Queued. Tap APPLY to log the curd!! Your protein is 80 g.'),
          'Applied. Your protein is 80 g.');
      expect(settle('Queued. Tap APPLY to log the curd?? Next.'),
          'Applied. Next.');
      expect(settle('Queued. Tap APPLY to log the curd... Your protein is 80 g.'),
          'Applied. Your protein is 80 g.');
      expect(settle('Queued. Tap APPLY to log the curd… Next.'),
          'Applied. Next.');
      expect(settle('Queued. Tap APPLY to log the curd。Next.'),
          'Applied.Next.');
      expect(settle('Queued. Tap APPLY to log the curd। Next.'),
          'Applied. Next.');
      expect(settle('Queued. Tap APPLY to log the curd.**Next bold** rest'),
          'Applied.**Next bold** rest');
      expect(
          settle('Queued. Tap APPLY to log the curd (approx. 200 g). Next.'),
          'Applied. 200 g). Next.');
    });

    test('a quote or bracket opened BEFORE the lead-in keeps its closer', () {
      expect(settle('He said "Queued. Tap APPLY to go." Then left.'),
          'He said "Applied." Then left.');
      expect(settle('Hmm (Queued. Tap APPLY on the card.) Then eat.'),
          'Hmm (Applied.) Then eat.');
      expect(settle('(queued. tap apply on it) Ok. Next.'),
          '(Applied.) Ok. Next.');
      expect(settle('[Queued. Tap APPLY on it] Ok'), '[Applied.] Ok');
      // Opened INSIDE the span: the closer goes with it.
      expect(settle('Queued. Tap APPLY on [the {card.}] Then rest.'),
          'Applied. Then rest.');
    });

    test('a self-worded sentence that runs into a prescribed one is ONE '
        'stretch (B-pass F2)', () {
      expect(
          settle("Queued. Tap APPLY to see it, I've queued that below. Review "
              'the details and tap APPLY to confirm.'),
          'Applied.');
    });

    test('a question mark ends the sentence too', () {
      expect(settle('Queued. Tap APPLY now? Then eat.'), 'Applied. Then eat.');
      expect(settle('Queued. Tap APPLY now?! Then eat.'), 'Applied. Then eat.');
      expect(settle('Queued. Tap APPLY now!? Then eat.'), 'Applied. Then eat.');
    });

    test('a decomposed accent before the lead-in is a letter: prose', () {
      expect(findQueuedSpans('café Queued. Tap APPLY now.'), isEmpty);
    });

    test('the `!!` that opens a token is not an end; one glued to a word, or '
        'before a space, is', () {
      expect(settle('Queued. Tap APPLY on !!the card!! now. Ok'),
          'Applied. now. Ok');
      // Glued to a word (no space before): an end, the rest stays.
      expect(settle('Queued. Tap APPLY now!!the end. Next.'),
          'Applied.the end. Next.');
      // A space after it: an end too.
      expect(settle('Queued. Tap APPLY on !! the card. Next.'),
          'Applied. the card. Next.');
    });

    test('an emoji, a symbol or a spaced dash stands in for the full stop '
        '(round 4): the next sentence is never taken', () {
      expect(settle('Queued. Tap APPLY to log it \u{1F44D} Next sentence here.'),
          'Applied. Next sentence here.');
      expect(settle('Queued. Tap APPLY to log it ✅ Next one.'),
          'Applied. Next one.');
      expect(settle('Queued. Tap APPLY to log it – Next sentence here.'),
          'Applied. – Next sentence here.');
      expect(settle('Queued. Tap APPLY to log it — Next sentence here.'),
          'Applied. — Next sentence here.');
      // A dash with no space before it is part of a word or a range.
      expect(settle('Queued. Tap APPLY for 5–6 eggs. Next.'),
          'Applied. Next.');
    });

    test('a whole emoji is taken: modifier, flag, variation selector, joiner '
        '(round 5), a lone surrogate takes only itself', () {
      for (final e in [
        '\u{1F44D}',
        '\u{1F44D}\u{1F3FD}',
        '\u{1F1EE}\u{1F1F3}',
        '✔️',
        '❤️',
        '\u2764\uFE0E',
        '\u{1F468}‍\u{1F469}‍\u{1F467}',
        '☀',
        '➿',
      ]) {
        expect(settle('Queued. Tap APPLY to log it $e Next one.'),
            'Applied. Next one.',
            reason: 'emoji ${e.codeUnits}');
        expect(settle('Queued. Tap APPLY on the card **$e** to log'),
            'Applied. to log',
            reason: 'in a token ${e.codeUnits}');
        expect(settle('Queued. Tap APPLY to log it $e'), 'Applied.',
            reason: 'at the end ${e.codeUnits}');
      }
      // A lone high surrogate takes itself only: the space after it stays.
      expect(settle('Queued. Tap APPLY on the card \uD83D next'),
          'Applied. next');
      // A keycap (digit, variation selector, U+20E3) is taken whole.
      expect(settle('Queued. Tap APPLY on the card 1\uFE0F\u20E3 Next one.'),
          'Applied. Next one.');
      expect(settle('Queued. Tap APPLY on the card **1\uFE0F\u20E3** x'),
          'Applied. x');
      // U+27C0 (just above the range), U+25FF and U+2800 are not an end.
      expect(settle('Queued. Tap APPLY on the card \u27C0 next. Ok'),
          'Applied. Ok');
      // U+25FF and U+2800 are outside the range: not an end.
      expect(settle('Queued. Tap APPLY on the card ◿ next. Ok'),
          'Applied. Ok');
      expect(settle('Queued. Tap APPLY on the card ⠀ next. Ok'),
          'Applied. Ok');
      // A hyphen-minus with spaces is not a dash end.
      expect(settle('Queued. Tap APPLY on the card - 200 g curd - now. Ok'),
          'Applied. Ok');
    });

    test('every line-break character ends a sentence with no full stop', () {
      // (U+0085 is not whitespace to the normaliser's `\s`: not a break here.)
      for (final br in ['\n', '\r', '\r\n', '\u2028', '\u2029']) {
        expect(settle('Queued. Tap APPLY to log it${br}Next line here. More'),
            'Applied.${br}Next line here. More',
            reason: 'break ${br.codeUnits}');
      }
    });

    test('a number then a full stop at the end of the text, and a closer with '
        'no opener after a space', () {
      expect(settle('Queued. Tap APPLY to log 7.'), 'Applied.');
      expect(settle('Queued. Tap APPLY to log 5.5.5 now. Next.'),
          'Applied. Next.');
      expect(settle('Queued. Tap APPLY to log it ) Next.'),
          'Applied. ) Next.');
    });

    test('a lone full stop after a digit and before a space IS an end', () {
      expect(settle('Queued. Tap APPLY for meal 7. Then eat.'),
          'Applied. Then eat.');
    });

    test('a prescribed span is never widened by a longer self-worded span from '
        'the same start', () {
      expect(settle('Queued. Tap APPLY to log it... Bye.'),
          'Applied... Bye.');
    });

    test('a prescribed sentence is never widened by the lead-in rule', () {
      expect(settle('Queued. Tap APPLY to log it.Then go. Bye.'),
          'Applied.Then go. Bye.');
    });

    test('a prescribed sentence inside another sentence still matches', () {
      expect(settle('Done, tap APPLY below to swap them.'), 'Done, Applied.');
    });

    test('emphasis: an unpaired run inside the span takes its partner along; '
        'a wrapped sentence and a pair inside stay as they are', () {
      // The model bolds "Queued." (one closing run inside the span).
      expect(settle('**Queued.** Tap APPLY on the card. Bye'), 'Applied. Bye');
      // One opening run inside: its closing run after the span goes.
      expect(settle('Queued. **Tap APPLY on the card.** Bye'), 'Applied. Bye');
      // No run inside: the sentence is wrapped as a whole and stays bold.
      expect(settle('**Queued. Tap APPLY on the card.** Bye'),
          '**Applied.** Bye');
      expect(settle('**Queued. Tap APPLY on the card. Then eat.**'),
          '**Applied. Then eat.**');
      // Two runs inside pair with each other: nothing outside is touched.
      expect(settle('**Aye.** Queued. Tap **APPLY** on the card. Bye'),
          '**Aye.** Applied. Bye');
      // A run before the span that is not next to it is another word's.
      expect(settle('**Aye.** Queued. **Tap APPLY on the card.** Bye'),
          '**Aye.** Applied. Bye');
      // Two runs inside, with a run on EACH side next to the span: still a
      // wrapped sentence, both outer runs stay.
      expect(settle('**Queued. Tap **APPLY** on the card.** Bye'),
          '**Applied.** Bye');
      // The first span takes the token after it; the second must not take the
      // same one back (the floor).
      expect(
          settle('Queued. Tap APPLY **to log it.**Queued.** Tap APPLY on it. Ok'),
          'Applied.Applied. Ok');
      // Only the tokens the bubble renders count: `_`, a backtick and a lone
      // `*` inside a wrapped sentence leave the wrapper alone (round 2 F1).
      expect(settle('**Queued. Tap APPLY to log_meal.**'), '**Applied.**');
      expect(settle('**Queued. Tap APPLY to log 2 * 3 eggs.**'),
          '**Applied.**');
      expect(settle('- **Queued. Tap APPLY on the `log_meal` card.** Then eat.'),
          '- **Applied.** Then eat.');
      // The `!!` and `++` tokens (round 2 F2).
      expect(settle('!!Queued. Tap APPLY on the card.!!'), '!!Applied.!!');
      expect(settle('++Queued. Tap APPLY on the card.++ Ok'), '++Applied.++ Ok');
      expect(settle('Queued. Tap APPLY on !!the card.!! Ok'), 'Applied. Ok');
      // `!!` and `++` INSIDE the lead-in are not stripped (the server's
      // normaliser strips only * _ and the backtick): not matched, a limit.
      expect(findQueuedSpans('!!Queued.!! Tap APPLY on the card. Ok'), isEmpty);
      expect(settle('Queued. Tap APPLY on !!the card!! now. Ok'),
          'Applied. now. Ok');
      // The token after the span belongs to the NEXT span: not taken.
      expect(settle('Queued. **Tap APPLY on it.\n**Queued.** Tap APPLY. Ok'),
          'Applied.\nApplied. Ok');
      // Two sentences: the second never widens back into the first.
      expect(
          settle('Queued. Tap APPLY to log it.**Queued.** Tap APPLY on it. Ok'),
          'Applied.Applied. Ok');
    });
  });

  // The settle runs inside `build` for every coach bubble: it must never throw
  // and its spans must be ordered, apart and inside the text, whatever the
  // model wrote. A fixed seed, so a failure is reproducible.
  test('fuzz: spans are ordered, apart and in range; the settle never throws',
      () {
    const pieces = [
      'Queued. Tap APPLY',
      'queued! tap apply',
      'Queued, tap APPLY',
      ' to log it.',
      ' to confirm.',
      ' on each card.',
      'Tap APPLY below to swap them.',
      "I've queued that below. Review the details and tap APPLY to confirm.",
      '**', '*', '_', '`', '!!', '++', '.', '..', '!', '?', ',', ';', ':',
      ' ', '  ', '\n', '"', '“', '”', "'", '(', ')', '[', ']', '{',
      '}', 'a', 'Z', '7', 'e.g. ', 'approx. ', ' p.m. ', '\u{1F44D}', '\u2026', '\u3002', '\u0964', '!!', '??', '...', '?!', '1.5',
      '\u0939\u093F', '\uD83D', 'Queued. Tap APPLY Queued. Tap APPLY', 'é',
      ' the card', ' Then eat.',
    ];
    final rnd = Random(9);
    for (var i = 0; i < 60000; i++) {
      final b = StringBuffer();
      final n = 1 + rnd.nextInt(12);
      for (var k = 0; k < n; k++) {
        b.write(pieces[rnd.nextInt(pieces.length)]);
      }
      final text = b.toString();
      final spans = findQueuedSpans(text);
      var at = 0;
      for (final sp in spans) {
        expect(sp.start >= at && sp.end > sp.start && sp.end <= text.length,
            isTrue,
            reason: 'span ${sp.start}-${sp.end} of "$text"');
        at = sp.end;
      }
      settleQueuedLines(text, state: _s([IntentFact.applied]));
      settleQueuedLines(text, state: QueuedLineState.unlinked);
    }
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
