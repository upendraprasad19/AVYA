// Landing 2a (diagnoses 7c2e91 / b3d5f8, OI-536): `tool_outcome.dart` is the
// one reader of a coach action's `not_applied` result key and the one place
// that turns it into words. These tests pin the counting (a change is in
// exactly one of the two lists), the wording, and that a result with nothing
// left out still reads exactly as before.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_outcome.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart'
    show executedMessageFor;

ToolIntent _intent(String type) => ToolIntent(
      id: 'i_$type',
      type: type,
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: 'preview',
      createdAt: DateTime(2026, 11, 30),
    );

Map<String, dynamic> _gap(String date, String reason, {String? to}) =>
    <String, dynamic>{'date': date, 'reason': reason, 'to': ?to};

const _done = <String, String>{
  'reschedule_week': 'moves',
  'generate_hotel_workout': 'schedules',
  'regenerate_plan_block': 'schedules',
  'switch_goal': 'schedules',
  'schedule_template': 'scheduled',
  'modify_workout_for_injury': 'swaps',
};

const _base = <String, String>{
  'reschedule_week': 'Week reshuffled',
  'generate_hotel_workout': 'Hotel plan generated',
  'regenerate_plan_block': 'Plan regenerated',
  'switch_goal': 'Goal switched',
  'schedule_template': 'Template scheduled',
  'modify_workout_for_injury': 'Workouts updated',
};

void main() {
  group('toolOutcomeOf', () {
    test('the done-list key table is the six list-applying tools', () {
      expect(kToolDoneListKey, _done);
    });

    for (final type in _done.keys) {
      test('$type: nothing left out has no gaps', () {
        final o = toolOutcomeOf(type, {
          _done[type]!: [
            {'date': '2026-12-01'},
            {'date': '2026-12-02'},
          ],
        });
        expect(o.applied, 2);
        expect(o.hasGaps, isFalse);
        expect(o.offered, 2);
        expect(toolOutcomeNote(o), isNull);
      });

      test('$type: gaps are counted beside the done list, never inside it', () {
        final o = toolOutcomeOf(type, {
          _done[type]!: [
            {'date': '2026-12-01'},
          ],
          'not_applied': [
            _gap('2026-12-02', NotAppliedReason.writeFailed),
            _gap('2026-12-03', NotAppliedReason.completed),
          ],
        });
        expect(o.applied, 1);
        expect(o.notApplied.length, 2);
        expect(o.hasGaps, isTrue);
        expect(o.offered, 3);
      });
    }

    test('one clean move and one copied-not-cleared move read 1 of 2', () {
      final o = toolOutcomeOf('reschedule_week', {
        'moves': [
          {'from': '2026-12-01', 'to': '2026-12-02'},
        ],
        'not_applied': [
          _gap('2026-12-03', NotAppliedReason.sourceNotCleared,
              to: '2026-12-04'),
        ],
      });
      expect(o.offered, 2);
      expect(
        partialLine('reschedule_week', 'Week reshuffled', o),
        'Week reshuffled in part · 1 of 2 changes had a problem',
      );
    });

    test('malformed entries are dropped, never thrown on', () {
      final o = toolOutcomeOf('generate_hotel_workout', {
        'schedules': const <Object>[],
        'not_applied': [
          'a string',
          42,
          null,
          {'date': '2026-12-01'},
          {'reason': 'completed'},
          {'date': '', 'reason': 'completed'},
          {'date': '2026-12-01', 'reason': ''},
          _gap('2026-12-05', NotAppliedReason.completed),
        ],
      });
      expect(o.notApplied.length, 1);
      expect(o.notApplied.single.date, '2026-12-05');
    });

    test('data that is not a map, or a tool with no done list, has no gaps',
        () {
      expect(toolOutcomeOf('reschedule_week', null).hasGaps, isFalse);
      expect(toolOutcomeOf('reschedule_week', 'x').hasGaps, isFalse);
      expect(toolOutcomeOf('swap_exercise', {'x': 1}).applied, 0);
    });

    test('a non-list not_applied value has no gaps', () {
      expect(
        toolOutcomeOf('reschedule_week', {'moves': [], 'not_applied': 'x'})
            .hasGaps,
        isFalse,
      );
    });
  });

  group('words', () {
    test('dayLabel is built from the three numbers alone', () {
      expect(dayLabel('2026-12-01'), 'Tue 1 Dec');
      expect(dayLabel('2026-11-30'), 'Mon 30 Nov');
      expect(dayLabel('2027-01-03'), 'Sun 3 Jan');
      expect(dayLabel('2028-02-29'), 'Tue 29 Feb');
    });

    test('a string that is not a real date is returned unchanged', () {
      expect(dayLabel('not-a-date'), 'not-a-date');
      expect(dayLabel('2026-13-01'), '2026-13-01');
      expect(dayLabel('2026-02-30'), '2026-02-30');
      expect(dayLabel('2026-12'), '2026-12');
    });

    test('every reason code has its own words; an unknown one still reads',
        () {
      expect(reasonText(NotAppliedReason.completed), 'already completed');
      expect(reasonText(NotAppliedReason.rescheduledElsewhere),
          'that day was changed by an earlier reschedule');
      expect(reasonText(NotAppliedReason.sourceMissing),
          'no workout found on that day');
      expect(reasonText(NotAppliedReason.sourceNotCleared),
          'copied, but it still shows on the old day too');
      expect(reasonText(NotAppliedReason.writeFailed), 'could not be saved');
      expect(reasonText(NotAppliedReason.templateMissing),
          'the template no longer exists');
      expect(reasonText(NotAppliedReason.invalidDate), 'could not be changed');
      expect(reasonText(NotAppliedReason.swapFailed), 'could not be changed');
      expect(reasonText(NotAppliedReason.error), 'could not be changed');
      expect(reasonText('something_new'), 'could not be changed');
    });

    test('an entry reads day (reason); a move reads day to day (reason)', () {
      expect(
        notAppliedText(const ToolNotApplied(
            date: '2026-12-01', reason: NotAppliedReason.completed)),
        'Tue 1 Dec (already completed)',
      );
      expect(
        notAppliedText(const ToolNotApplied(
            date: '2026-12-01',
            reason: NotAppliedReason.writeFailed,
            to: '2026-12-03')),
        'Tue 1 Dec to Thu 3 Dec (could not be saved)',
      );
    });

    test('toMap round-trips through tryParse, with and without a target day',
        () {
      const a = ToolNotApplied(date: '2026-12-01', reason: 'completed');
      const b = ToolNotApplied(
          date: '2026-12-01', reason: 'write_failed', to: '2026-12-03');
      expect(a.toMap().containsKey('to'), isFalse);
      expect(ToolNotApplied.tryParse(a.toMap())!.to, isNull);
      expect(ToolNotApplied.tryParse(b.toMap())!.to, '2026-12-03');
    });

    test('the note spells out at most three entries, then counts the rest',
        () {
      List<Map<String, dynamic>> gaps(int n) => [
            for (var i = 1; i <= n; i++)
              _gap('2026-12-0$i', NotAppliedReason.writeFailed),
          ];
      String note(int n) => toolOutcomeNote(toolOutcomeOf(
          'generate_hotel_workout', {'schedules': [], 'not_applied': gaps(n)}))!;

      expect(note(1), 'Tue 1 Dec (could not be saved)');
      expect(
        note(3),
        'Tue 1 Dec (could not be saved), Wed 2 Dec (could not be saved), '
        'Thu 3 Dec (could not be saved)',
      );
      expect(
        note(5),
        'Tue 1 Dec (could not be saved), Wed 2 Dec (could not be saved), '
        'Thu 3 Dec (could not be saved), +2 more',
      );
      expect(kOutcomeNoteMaxEntries, 3);
    });

    test('a failure sentence carries the same words', () {
      expect(
        failureText('Could not move any workouts', const [
          ToolNotApplied(
              date: '2026-12-01',
              reason: NotAppliedReason.completed,
              to: '2026-12-02'),
        ]),
        'Could not move any workouts. Tue 1 Dec to Wed 2 Dec (already completed)',
      );
      expect(failureText('Could not move any workouts', const []),
          'Could not move any workouts.');
    });
  });

  group('partialLine / partialPillLabel', () {
    ToolOutcome o(int applied, int gaps) => ToolOutcome(
          applied: applied,
          notApplied: [
            for (var i = 0; i < gaps; i++)
              const ToolNotApplied(date: '2026-12-01', reason: 'write_failed'),
          ],
        );

    test('with something applied: base in part, N of M', () {
      expect(partialLine('regenerate_plan_block', 'Plan regenerated', o(3, 2)),
          'Plan regenerated in part · 2 of 5 changes had a problem');
      expect(partialPillLabel(o(3, 2)), 'Applied in part');
    });

    test('with nothing applied the line never reads as applied', () {
      expect(partialLine('regenerate_plan_block', 'Plan regenerated', o(0, 2)),
          'Old plan days cleared, no new days saved');
      expect(partialLine('switch_goal', 'Goal switched', o(0, 2)),
          'Goal switched, plan not rebuilt');
      expect(partialLine('reschedule_week', 'Week reshuffled', o(0, 1)),
          'Week not fully reshuffled');
      expect(
          partialLine('generate_hotel_workout', 'Hotel plan generated', o(0, 1)),
          'Hotel plan generated in part');
      expect(partialPillLabel(o(0, 2)), 'Changed, not finished');
    });
  });

  group('executedMessageFor', () {
    for (final type in _done.keys) {
      test('$type: nothing left out is the text it always was', () {
        expect(
          executedMessageFor(_intent(type), {
            _done[type]!: [
              {'date': '2026-12-01'},
            ],
          }),
          _base[type],
        );
        expect(executedMessageFor(_intent(type), null), _base[type]);
      });

      test('$type: gaps make it "in part", with the count', () {
        expect(
          executedMessageFor(_intent(type), {
            _done[type]!: [
              {'date': '2026-12-01'},
              {'date': '2026-12-02'},
            ],
            'not_applied': [_gap('2026-12-03', NotAppliedReason.writeFailed)],
          }),
          '${_base[type]} in part · 1 of 3 changes had a problem',
        );
      });
    }

    test('injury with gaps AND a saved injury says both', () {
      expect(
        executedMessageFor(_intent('modify_workout_for_injury'), {
          'swaps': [
            {'date': '2026-12-01', 'from': 'Squat', 'to': 'Leg Curl'},
          ],
          'not_applied': [_gap('2026-12-03', NotAppliedReason.swapFailed)],
          'profile_injury_added': 'knee',
        }),
        'Workouts updated in part · 1 of 2 changes had a problem · '
        'Knee added to your injuries',
      );
    });
  });
}
