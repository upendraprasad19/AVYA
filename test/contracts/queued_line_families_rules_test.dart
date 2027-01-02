// OI-664 (diagnose c3e664): the other prescribed lines settle too. The pure
// rules of the three sentence families in `queued_line_settlement.dart`:
// apply (the linked typed cards), tag (the legacy CONFIRM / SKIP cards) and
// tile (the completion tile), each settled from its OWN fact.
//
// Mutants (each reddens a case below): a family's fact inverted; a list
// emptied; the pre-filter back to "apply" only; the unbacked state applied to
// a tag sentence; `>=` to `>` in the tile rule; the widening across families.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';

QueuedLineState _s(List<IntentFact> f) =>
    QueuedLineState(linked: true, facts: f);

const _apply = 'Queued. Tap APPLY to log it.';
const _confirm = 'Queued. Tap CONFIRM to log it.';
const _skip = 'Queued. It logs in 5 seconds unless you tap SKIP.';
const _tile = 'Tap Complete workout on the tile below to finish today.';
const _tileAuto =
    "Copy that. If today's workout is part way through, tap Complete workout on the tile below.";
const _daySwap = "Confirm below and it's done.";

void main() {
  group('families are found', () {
    test('each list is matched with its family', () {
      QueuedFamily fam(String t) => findQueuedSpans('Aye. $t').single.family;
      expect(fam(_apply), QueuedFamily.apply);
      expect(fam(_daySwap), QueuedFamily.apply);
      expect(fam(_confirm), QueuedFamily.tag);
      expect(fam(_skip), QueuedFamily.tag);
      expect(fam(_tile), QueuedFamily.tile);
      expect(fam(_tileAuto), QueuedFamily.tile);
    });

    test('the lists are the sentences this file names', () {
      expect(tagLines, [_confirm, _skip]);
      expect(tileLines, [_tile, _tileAuto]);
      expect(applyExtraLines, [_daySwap]);
      expect(queuedApplyLines.length, 6);
    });

    test('markdown and spacing are normalised for the new families too', () {
      expect(findQueuedSpans('**Queued.** Tap  CONFIRM to log it.').single.family,
          QueuedFamily.tag);
      expect(
          findQueuedSpans('tap complete workout on the tile below to finish today.')
              .single
              .family,
          QueuedFamily.tile);
    });

    test('plain prose holding skip, confirm or tile is returned unchanged', () {
      for (final t in const [
        'Skip the last set if the shoulder complains.',
        'Can you confirm your weight this morning?',
        'The tile on Home shows your streak.',
        'Tap CONFIRM when you are ready.',
        'It logs your water in seconds.',
      ]) {
        expect(findQueuedSpans(t), isEmpty, reason: t);
        expect(settleQueuedLines(t, state: QueuedLineState.unlinked), t);
      }
    });
  });

  group('tag sentences', () {
    test('live: kept as written', () {
      for (final l in [_confirm, _skip]) {
        expect(
            settleQueuedLines('Water, 500 ml. $l',
                state: QueuedLineState.unlinked, tagLive: true),
            'Water, 500 ml. $l');
      }
    });

    test('not live: the neutral word, whatever the apply state says', () {
      for (final state in [
        QueuedLineState.unlinked,
        QueuedLineState.unbackedFresh,
        _s([IntentFact.applied]),
        _s([IntentFact.live]),
      ]) {
        expect(settleQueuedLines('Water, 500 ml. $_skip', state: state),
            'Water, 500 ml. $kQueuedSettledNoCard');
      }
    });

    test('a fresh unbacked reply never words a tag sentence as "couldn\'t queue"',
        () {
      final out = settleQueuedLines(_confirm,
          state: QueuedLineState.unbackedFresh, tagLive: true);
      expect(out, _confirm);
      expect(
          settleQueuedLines(_confirm, state: QueuedLineState.unbackedFresh)
              .contains(kQueuedSettledUnbacked),
          isFalse);
    });
  });

  group('tile sentences', () {
    test('live kept, not live reads the tile word', () {
      for (final l in [_tile, _tileAuto]) {
        expect(
            settleQueuedLines(l, state: QueuedLineState.unlinked, tileLive: true),
            l);
        expect(settleQueuedLines(l, state: QueuedLineState.unlinked),
            kQueuedSettledNoTile);
      }
    });
  });

  group('the day-swap sentence settles as an apply sentence', () {
    test('live / applied / dismissed / unlinked', () {
      final t = 'Friday and Saturday trade places. $_daySwap';
      expect(settleQueuedLines(t, state: _s([IntentFact.live])), t);
      expect(settleQueuedLines(t, state: _s([IntentFact.applied])),
          'Friday and Saturday trade places. $kQueuedSettledApplied');
      expect(settleQueuedLines(t, state: _s([IntentFact.dismissed])),
          'Friday and Saturday trade places. $kQueuedSettledDismissed');
      expect(settleQueuedLines(t, state: QueuedLineState.unlinked),
          'Friday and Saturday trade places. $kQueuedSettledNoCard');
    });
  });

  group('each span is settled by its own family', () {
    test('apply + tag: applied card, live tag card', () {
      expect(
          settleQueuedLines('$_apply Also: $_skip',
              state: _s([IntentFact.applied]), tagLive: true),
          '$kQueuedSettledApplied Also: $_skip');
    });

    test('apply + tag: live card, closed tag card', () {
      expect(
          settleQueuedLines('$_apply Also: $_skip',
              state: _s([IntentFact.live])),
          '$_apply Also: $kQueuedSettledNoCard');
    });

    test('tile + apply', () {
      expect(
          settleQueuedLines('$_apply $_tile',
              state: _s([IntentFact.dismissed]), tileLive: true),
          '$kQueuedSettledDismissed $_tile');
      expect(
          settleQueuedLines('$_apply $_tile', state: _s([IntentFact.live])),
          '$_apply $kQueuedSettledNoTile');
    });

    test('tag + tile', () {
      expect(
          settleQueuedLines('$_confirm $_tile',
              state: QueuedLineState.unlinked, tagLive: true),
          '$_confirm $kQueuedSettledNoTile');
      expect(
          settleQueuedLines('$_confirm $_tile',
              state: QueuedLineState.unlinked, tileLive: true),
          '$kQueuedSettledNoCard $_tile');
    });

    test('everything live: byte for byte', () {
      final t = '$_apply $_confirm $_tile';
      expect(
          settleQueuedLines(t,
              state: _s([IntentFact.live]), tagLive: true, tileLive: true),
          t);
    });
  });

  group('tileLiveOf', () {
    final replyAt = DateTime.utc(2026, 12, 17, 9, 0, 0);
    const today = '2026-12-17';
    Map<String, dynamic> row(DateTime created,
            {String date = today, String? resolved}) =>
        {
          'kind': 'completion_prompt',
          'date': date,
          'created_at': created.toIso8601String(),
          'resolved_at': resolved,
        };
    bool live(List<Map<String, dynamic>> rows, {Duration after = Duration.zero}) =>
        tileLiveOf(
            rows: rows,
            replyAt: replyAt,
            now: replyAt.add(after),
            todayIst: today);

    test('an open tile written after the reply is live, also hours later', () {
      final r = [row(replyAt.add(const Duration(seconds: 3)))];
      expect(live(r, after: const Duration(seconds: 4)), isTrue);
      expect(live(r, after: const Duration(hours: 5)), isTrue);
    });

    test('created_at equal to the reply time is the reply\'s own tile', () {
      expect(live([row(replyAt)], after: const Duration(hours: 1)), isTrue);
    });

    test('a resolved own tile is closed at once', () {
      expect(
          live([row(replyAt.add(const Duration(seconds: 3)), resolved: 'x')],
              after: const Duration(seconds: 10)),
          isFalse);
    });

    test('an OLD resolved row of the day does not close it inside the grace', () {
      final old = [
        row(replyAt.subtract(const Duration(hours: 2)), resolved: 'x')
      ];
      expect(live(old, after: const Duration(seconds: 30)), isTrue);
      expect(live(old, after: const Duration(minutes: 2)), isFalse);
      expect(live(old, after: const Duration(minutes: 3)), isFalse);
    });

    test('no row: the grace, then closed; a reply stamped in the future is not live',
        () {
      expect(live(const [], after: const Duration(seconds: 119)), isTrue);
      expect(live(const [], after: const Duration(seconds: 120)), isFalse);
      expect(
          tileLiveOf(
              rows: const [],
              replyAt: replyAt,
              now: replyAt.subtract(const Duration(seconds: 1)),
              todayIst: today),
          isFalse);
    });

    test('an older unresolved row is not this reply\'s tile', () {
      final older = [row(replyAt.subtract(const Duration(minutes: 30)))];
      expect(live(older, after: const Duration(minutes: 5)), isFalse);
    });

    test('an unresolved own row of a past day is closed', () {
      final r = [row(replyAt.add(const Duration(seconds: 3)))];
      expect(
          tileLiveOf(
              rows: r,
              replyAt: replyAt,
              now: replyAt.add(const Duration(days: 1)),
              todayIst: '2026-12-18'),
          isFalse);
    });

    test('the 23:59 case: the tile row is the next IST day\'s', () {
      // 23:59:58 IST on the 17th = 18:29:58 UTC; the tile lands after midnight.
      final late = DateTime.utc(2026, 12, 17, 18, 29, 58);
      final r = [
        row(late.add(const Duration(seconds: 5)), date: '2026-12-18'),
      ];
      expect(
          tileLiveOf(
              rows: r,
              replyAt: late,
              now: late.add(const Duration(seconds: 10)),
              todayIst: '2026-12-18'),
          isTrue);
    });

    test('a reshow restamp flips an old reply back to live', () {
      // The row was resolved-old; a reshow writes a fresh created_at.
      final reshown = [row(replyAt.add(const Duration(minutes: 10)))];
      expect(live(reshown, after: const Duration(minutes: 11)), isTrue);
    });

    test('a zoned local created_at compares by instant', () {
      final r = [
        {
          'date': today,
          'created_at': '2026-12-17T14:30:03+05:30',
          'resolved_at': null,
        }
      ];
      expect(live(r, after: const Duration(minutes: 30)), isTrue);
    });
  });
}
