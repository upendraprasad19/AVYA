// Landing 2b: the (date, template) pairs of a `schedule_template` intent, read
// by ONE pure function for the preview and (through the planner's cache) for
// APPLY. Two payload shapes; entries that cannot be used are left out and
// counted, never guessed at.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/services/schedule_template_planner.dart';

void main() {
  List<(String, String)> pairs(Map<String, dynamic> payload) => [
        for (final p in scheduleTemplatePairsOf(payload).pairs)
          (p.date, p.templateId),
      ];
  int dropped(Map<String, dynamic> payload) =>
      scheduleTemplatePairsOf(payload).dropped;

  test('the new shape: each date names its own template, order kept', () {
    final payload = {
      'assignments': [
        {'template_id': 'tmpl_push', 'date': '2026-12-07'},
        {'template_id': 'tmpl_pull', 'date': '2026-12-09'},
        {'template_id': 'tmpl_push', 'date': '2026-12-11'},
      ],
    };
    expect(pairs(payload), [
      ('2026-12-07', 'tmpl_push'),
      ('2026-12-09', 'tmpl_pull'),
      ('2026-12-11', 'tmpl_push'),
    ]);
    expect(dropped(payload), 0);
  });

  test('the older shape: one template on each of its dates', () {
    final payload = {
      'template_id': 'tmpl_a',
      'dates': ['2026-12-07', '2026-12-09'],
    };
    expect(pairs(payload),
        [('2026-12-07', 'tmpl_a'), ('2026-12-09', 'tmpl_a')]);
    expect(dropped(payload), 0);
  });

  test('when both shapes are present the new one is read', () {
    expect(
      pairs({
        'assignments': [
          {'template_id': 'tmpl_new', 'date': '2026-12-07'},
        ],
        'template_id': 'tmpl_old',
        'dates': ['2026-12-08'],
      }),
      [('2026-12-07', 'tmpl_new')],
    );
  });

  // B-pass seat A finding 3: the three branches nobody had pinned. Each is a
  // decision: the new key wins whenever it is a List (even an empty one); a
  // non-List value under it falls back to the older shape; an entry spells
  // its id `template_id` only (the server never sends `templateId`).
  test('an EMPTY new list wins over the older keys: nothing to schedule', () {
    final payload = {
      'assignments': <dynamic>[],
      'template_id': 'tmpl_old',
      'dates': ['2026-12-08'],
    };
    expect(pairs(payload), isEmpty);
    expect(dropped(payload), 0);
  });

  test('a non-List under the new key falls back to the older shape', () {
    expect(
      pairs({
        'assignments': 'nope',
        'template_id': 'tmpl_old',
        'dates': ['2026-12-08', '2026-12-09'],
      }),
      [('2026-12-08', 'tmpl_old'), ('2026-12-09', 'tmpl_old')],
    );
  });

  test('an entry spelling its id templateId is left out and counted', () {
    final payload = {
      'assignments': [
        {'templateId': 'tmpl_camel', 'date': '2026-12-07'},
        {'template_id': 'tmpl_ok', 'date': '2026-12-08'},
      ],
    };
    expect(pairs(payload), [('2026-12-08', 'tmpl_ok')]);
    expect(dropped(payload), 1);
  });

  test('a date listed twice keeps its FIRST template', () {
    final payload = {
      'assignments': [
        {'template_id': 'tmpl_first', 'date': '2026-12-07'},
        {'template_id': 'tmpl_second', 'date': '2026-12-07'},
        {'template_id': 'tmpl_other', 'date': '2026-12-08'},
      ],
    };
    expect(pairs(payload),
        [('2026-12-07', 'tmpl_first'), ('2026-12-08', 'tmpl_other')]);
    expect(dropped(payload), 1);
  });

  test('an entry that cannot be used is left out and counted', () {
    final payload = {
      'assignments': [
        {'template_id': 'tmpl_ok', 'date': '2026-12-07'},
        {'template_id': 'tmpl_a', 'date': '07-12-2026'}, // not YYYY-MM-DD
        {'template_id': 'tmpl_b', 'date': '2026-02-30'}, // not a real day
        {'template_id': 'tmpl_c', 'date': '2026-12-08T00:00:00'}, // not a day
        {'template_id': '', 'date': '2026-12-09'},
        {'template_id': '   ', 'date': '2026-12-10'},
        {'template_id': 7, 'date': '2026-12-11'},
        {'template_id': 'tmpl_d'}, // no date
        {'date': '2026-12-12'}, // no template
        'not a map',
        null,
      ],
    };
    expect(pairs(payload), [('2026-12-07', 'tmpl_ok')]);
    expect(dropped(payload), 10);
  });

  test('nothing readable: an empty list, never a throw', () {
    for (final payload in <Map<String, dynamic>>[
      {},
      {'assignments': <dynamic>[]},
      {'assignments': 'nope', 'template_id': 'tmpl_a'},
      {'template_id': 'tmpl_a'},
      {'template_id': 'tmpl_a', 'dates': 'nope'},
      {'dates': <String>['2026-12-07']},
    ]) {
      expect(scheduleTemplatePairsOf(payload).pairs, isEmpty, reason: '$payload');
    }
    expect(dropped({'dates': <String>['2026-12-07']}), 1,
        reason: 'a date with no template is an entry that was left out');
  });

  group('nothingToScheduleText', () {
    ScheduleTemplateResult result({
      int rows = 1,
      int completed = 0,
      int missing = 0,
      int past = 0,
    }) =>
        ScheduleTemplateResult(
          assignments: [
            for (var i = 0; i < rows; i++)
              const ScheduleTemplateAssignment(
                date: '2026-12-07',
                templateId: 'tmpl_a',
                templateName: 'A',
                willReplace: false,
                willSkip: true,
                skipReason: ScheduleTemplateSkip.completed,
              ),
          ],
          title: 'A',
          templateCount: 1,
          willScheduleCount: 0,
          skipCompletedCount: completed,
          skipMissingCount: missing,
          skipPastCount: past,
        );

    test('no readable entry', () {
      expect(result(rows: 0).nothingToScheduleText,
          'This schedule request is not readable. Ask the coach again.');
    });

    test('only completed days: the sentence it always was', () {
      expect(result(completed: 2).nothingToScheduleText,
          'All target dates were already completed — nothing to schedule.');
    });

    test('each other reason is named, with its count', () {
      expect(result(missing: 1).nothingToScheduleText,
          'Nothing to schedule: 1 day with a template that is no longer in your library.');
      expect(result(past: 2).nothingToScheduleText,
          'Nothing to schedule: 2 days already passed.');
      expect(
          result(completed: 1, missing: 2, past: 1).nothingToScheduleText,
          'Nothing to schedule: 1 day already completed, 2 days with a '
          'template that is no longer in your library, 1 day already passed.');
    });
  });
}
