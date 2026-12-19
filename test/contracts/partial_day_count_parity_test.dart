// OI-616 (rule 25, coach and app use one rule): the 8 pm / 9 pm reminders'
// "N exercises left" count, `supabase/functions/_shared/partial_day_count.ts`
// `countPartialDay`, was a hand copy of the app's rule with no shared
// fixture. This side runs the app's OWN code (`plannedExercisesOf`,
// `plannedExerciseLoggedName`, `decideCoachDay` in
// `lib/features/train/services/coach_day_completion.dart`) on
// `supabase/functions/_shared/testdata/partial_day_count_fixture.json`; the
// Deno test `_shared/partial_day_count_test.ts` runs the port on the same
// file. The app is "partial" when its decision is askToComplete and
// 0 < logged < planned. The server must answer with the app's counts exactly
// then (relation `equal`), or say nothing for a listed reason (`quieter:`);
// it is never louder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/coach_day_completion.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/partial_day_count_fixture.json';
const _today = '2026-12-16';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  final reasons = (fixture['quieter_reasons'] as List).cast<String>();

  for (final c in cases) {
    test("partial-day fixture: ${c['note']}", () {
      final row = Map<String, dynamic>.from(c['plan_row'] as Map);
      final logged = (c['logged_names'] as List)
          .cast<String>()
          .map((n) => n.toLowerCase().trim())
          .toSet();
      // `exlogKey` hashes the lower-cased, trimmed name, so two spellings
      // equal under that normalisation hit one Hive row.
      bool hasLog(String name) => logged.contains(name.toLowerCase().trim());

      final planned = plannedExercisesOf(row);
      final count = planned
          .where((ex) => plannedExerciseLoggedName(ex, hasLog) != null)
          .length;
      final decision = decideCoachDay(
        rawRow: row,
        loggedCount: count,
        hasWlog: false,
        dateStr: _today,
        istToday: _today,
      );

      final app = c['app'] as Map<String, dynamic>;
      expect(planned.length, app['planned']);
      expect(count, app['logged']);
      expect(decision.name, app['decision']);

      final appPartial = decision == CoachDayDecision.askToComplete &&
          count > 0 &&
          count < planned.length;
      final server = c['server'] as Map<String, dynamic>?;
      final relation = c['relation'] as String;
      if (relation == 'equal') {
        if (appPartial) {
          expect(server, isNotNull, reason: 'the server must not be quieter');
          expect(server!['planned'], planned.length);
          expect(server['logged'], count);
          expect(server['left'], planned.length - count);
        } else {
          expect(server, isNull, reason: 'the server must never be louder');
        }
      } else {
        expect(relation, startsWith('quieter:'));
        expect(reasons, contains(relation.substring('quieter:'.length)));
        expect(appPartial, isTrue,
            reason: 'quieter only where the app would speak');
        expect(server, isNull);
      }
    });
  }

  test('the accept path: a non-Map row under the key does not count when '
      'accept is set (chat snapshot semantics kept)', () {
    // Mirrors `loggedNameForPlannedExercise`'s closure: value is Map && accept.
    final values = <String, Object>{'bench press': 'not a map', 'rows': {'k': 1}};
    bool hasLogAccept(String name) {
      final v = values[name.toLowerCase().trim()];
      return v is Map && v.isNotEmpty;
    }

    expect(plannedExerciseLoggedName({'exercise_name': 'Bench Press'}, hasLogAccept),
        isNull);
    expect(plannedExerciseLoggedName({'exercise_name': 'Rows'}, hasLogAccept),
        'Rows');
  });
}
