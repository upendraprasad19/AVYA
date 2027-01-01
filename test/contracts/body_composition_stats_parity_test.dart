// OI-614 (rule 25, coach and app use one rule) — the stats the AI body-composition estimate is prompted with are the
// profile's own, the age by the app's one age rule (`ageYearsOn`), and nothing is invented for a profile that lacks
// one. `bodyCompositionStatsOf` builds the request fields; the server's `bodyStatsLine`
// (`supabase/functions/_shared/body_stats_line.ts`) prints them, checked against the same fixture by
// `supabase/functions/_shared/body_stats_line_test.ts`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/body_composition_stats.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/body_composition_stats_fixture.json';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final today = DateTime.parse(fixture['today'] as String);
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture has cases', () => expect(cases.length, greaterThan(5)));

  for (final c in cases) {
    test('bodyCompositionStatsOf: ${c['name']}', () {
      final got = bodyCompositionStatsOf(
          Map<String, dynamic>.from(c['profile'] as Map), today);
      expect(got, c['expected_body']);
      // what goes over the wire decodes to the same request
      expect(jsonDecode(jsonEncode(got)), c['expected_body']);
    });
  }

  test('the request holds no invented stat for an empty profile', () {
    expect(bodyCompositionStatsOf(const {}, today), isEmpty);
  });

  test('the screen and the repository send these stats and no default', () {
    final screen = File('lib/features/profile/screens/edit_profile_screen.dart')
        .readAsStringSync();
    expect(screen, contains('bodyCompositionStatsOf(profile, DateTime.now())'));
    expect(screen, isNot(contains('?? 70.0')));
    expect(screen, isNot(contains('?? 170.0')));
    // (the form's own gender field still starts at a default; the REQUEST does
    // not: no `gender:` / `age:` argument is passed any more)
    expect(screen, isNot(contains('gender: gender,')));
    expect(screen, isNot(contains('age: age,')));
    expect(screen, isNot(contains('DateTime.now().year - dob.year')));
    final repo =
        File('lib/shared/repositories/user_repository.dart').readAsStringSync();
    expect(repo, contains('...stats,'));
  });
}
