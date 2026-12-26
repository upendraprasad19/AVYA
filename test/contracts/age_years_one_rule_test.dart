// OI-692 (root CLAUDE.md rule 25: coach and app use one rule). The app
// computed an age in nine places with three different parsers: the coach
// snapshot sent 0 for a missing date of birth and any number for a bad one,
// the stat snapshot kept its own copy, and six BMR / target sites each
// repeated the year arithmetic. They all call the one rule now
// (lib/core/utils/age_years.dart `ageYearsOn`) and keep only their own
// answer to "no usable age".
//
// Three proofs:
//   1. source: no file under lib/ except age_years.dart subtracts a birth
//      year (the date-picker bounds, which build a date FROM an age, are
//      listed by name);
//   2. behaviour, the coach: the built snapshot's `profile.age` equals
//      ageYearsOn for a table of dates and is ABSENT when the rule answers
//      null (never 0);
//   3. behaviour, the targets: the two pure target functions give the same
//      numbers for the two shapes the app stores, and take their own
//      "no usable age" path for a date the rule refuses.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/age_years.dart';
import 'package:icanbefitter/core/utils/diet_supplements_rule.dart' as rule_file;
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';

import '../helpers/hive_test_setup.dart';

String _codeOnly(String src) => src
    .split('\n')
    .map((l) {
      final i = l.indexOf('//');
      return i < 0 ? l : l.substring(0, i);
    })
    .join('\n');

void main() {
  group('source: one age computation', () {
    // Lines that build a date FROM an age (a picker bound or a legacy
    // fallback), not an age from a date. Each is named, with what it is.
    const allowed = <String, List<String>>{
      'lib/core/utils/age_floor.dart': ['final year = now.year - kMinAgeYears;'],
      'lib/features/onboarding/screens/identity_screen.dart': [
        'final seed = _dob ?? DateTime(now.year - 25, 1, 1);',
        'firstDate: DateTime(now.year - 100, 1, 1),',
      ],
      'lib/features/profile/screens/edit_profile_screen.dart': [
        'final min = DateTime(now.year - 100, now.month, now.day);',
        'final initial = _dateOfBirth ?? DateTime(now.year - 25, now.month, now.day);',
      ],
      'lib/features/onboarding/screens/plan_screen.dart': [
        'dob = DateTime(now.year - age, now.month, now.day);',
      ],
    };
    final yearMinus = RegExp(r'\.year\s*-(?!-)');

    test('no file but age_years.dart subtracts from a year, except the named date builders', () {
      final hits = <String>[];
      var files = 0;
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        files++;
        final path = f.path.replaceAll('\\', '/');
        if (path == 'lib/core/utils/age_years.dart') continue;
        for (final line in _codeOnly(f.readAsStringSync()).split('\n')) {
          if (!yearMinus.hasMatch(line)) continue;
          final t = line.trim();
          if ((allowed[path] ?? const []).contains(t)) continue;
          hits.add('$path: $t');
        }
      }
      expect(files, greaterThan(300), reason: 'the scan must read the whole tree');
      expect(hits, isEmpty,
          reason: 'an age is computed only by ageYearsOn (age_years.dart)');
    });

    test('the scan sees the arithmetic it bans (a positive control)', () {
      expect(yearMinus.hasMatch('age = now.year - dob.year;'), isTrue);
      expect(yearMinus.hasMatch('var age = today.year-birthDate.year;'), isTrue);
      expect(
          yearMinus.hasMatch(
              _codeOnly('// was DateTime.now().year - dob.year')),
          isFalse);
      final rule = File('lib/core/utils/age_years.dart').readAsStringSync();
      expect(_codeOnly(rule).contains('var age = now.year - y;'), isTrue);
    });

    test('every site calls the rule and keeps its own no-usable-age answer', () {
      String code(String p) => _codeOnly(File(p).readAsStringSync());
      final snapshot = code('lib/features/ai_coach/services/ai_snapshot_builder.dart');
      expect(
          RegExp(r"'age': \?ageYearsOn\(\s*profile\['date_of_birth'\],\s*DateTime\.parse\(istDateStr\(nowWall\(\)\)\),\s*\),")
              .hasMatch(snapshot),
          isTrue);
      expect(snapshot.contains('_calculateAge'), isFalse);
      final stat = code('lib/core/services/stat_snapshot_service.dart');
      expect('ageYearsOn('.allMatches(stat).length, 3);
      expect(stat.contains('_ageFromDob'), isFalse);
      // OI-702: the two profile-based target sites keep their own
      // no-usable-age answers, now as the two policies of target_inputs.dart
      // (the dead third copy in UserRepository went with its function).
      final inputs = code('lib/core/utils/target_inputs.dart');
      // B-pass 297678e87 finding 2: the screen fallback's own answer is 25.
      expect(RegExp(r'int age = 25;\s*final ruleAge = ageYearsOn\(dob, now\);')
          .hasMatch(inputs), isTrue);
      expect(inputs.contains('if (ruleAge != null && ruleAge > 0) age = ruleAge;'), isTrue);
      // The shared recompute's own answer is no result.
      expect(inputs.contains('final age = ageYearsOn(dob, now);'), isTrue);
      expect(inputs.contains('if (age == null || age <= 0) return null;'), isTrue);
      expect('ageYearsOn('.allMatches(inputs).length, 2);
      // The default clock stays where it was, at the resolver's call.
      final resolver = code('lib/core/utils/nutrition_targets_resolver.dart');
      expect(resolver.contains('now: now ?? DateTime.now(),'), isTrue);
      expect(resolver.contains('policy: ProfileTargetPolicy.screenFallback,'), isTrue);
      final recompute = code('lib/features/profile/services/profile_target_recompute.dart');
      expect(recompute.contains('policy: ProfileTargetPolicy.derivation,'), isTrue);
      final plan = code('lib/features/onboarding/screens/plan_screen.dart');
      expect(plan.contains('dobRaw is DateTime ? dobRaw.toIso8601String() : dobRaw,'), isTrue);
      final onboarding = code('lib/features/onboarding/providers/onboarding_provider.dart');
      expect('?? 25;'.allMatches(onboarding.split('\n').where((l) => l.contains('ageYearsOn(')).join('\n')).length, 2);
    });

    test('the old home still exports the rule', () {
      expect(rule_file.ageYearsOn('2000-01-01', DateTime(2026, 6, 1)), 26);
      expect(rule_file.kImplausibleAgeYears, kImplausibleAgeYears);
    });
  });

  group('the rule', () {
    final now = DateTime(2026, 12, 17);
    test('the shapes the app stores read the same; refusals are null', () {
      expect(ageYearsOn('1994-03-01', now), 32);
      expect(ageYearsOn('1994-03-01T00:00:00.000', now), 32);
      expect(ageYearsOn('1994-03-01T00:00:00.000Z', now), 32);
      expect(ageYearsOn('1994-12-17', now), 32);
      expect(ageYearsOn('1994-12-18', now), 31);
      expect(ageYearsOn('2026-06-01', now), 0);
      expect(ageYearsOn(null, now), isNull);
      expect(ageYearsOn('', now), isNull);
      expect(ageYearsOn('not a date', now), isNull);
      expect(ageYearsOn('19940301', now), isNull);
      expect(ageYearsOn('2027-01-01', now), isNull);
      expect(ageYearsOn('1890-01-01', now), isNull);
      expect(ageYearsOn(DateTime(1994, 3, 1), now), isNull);
      // B-pass 297678e87 finding 2: the plausibility edge itself.
      String born(int yearsAgo) =>
          '${now.year - yearsAgo}-01-01';
      expect(ageYearsOn(born(kImplausibleAgeYears - 1), now),
          kImplausibleAgeYears - 1);
      expect(ageYearsOn(born(kImplausibleAgeYears), now), isNull);
      expect(kImplausibleAgeYears, 120);
    });
  });

  group('the coach snapshot', () {
    late Directory tempDir;
    setUpAll(() async => tempDir = await setUpHiveForTests());
    tearDownAll(() async => tearDownHiveForTests(tempDir));
    tearDown(resetTestClock);

    Future<Map> profileFor(Object? dob) async {
      await HiveService.instance.userBox.put('profile', {
        'full_name': 'T',
        'date_of_birth': ?dob,
      });
      final ctx = AiCoachRepository.instance.buildAiContext();
      return ctx['profile'] as Map;
    }

    test('profile.age is the rule; absent, never 0, when the rule has no answer', () async {
      for (final dob in ['1994-03-01', '1994-03-01T00:00:00.000', '2001-12-31', '2026-01-01']) {
        final p = await profileFor(dob);
        expect(p['age'], ageYearsOn(dob, DateTime.parse(istDateStr(nowWall()))),
            reason: dob);
        expect(p['age'], isNotNull, reason: dob);
      }
      for (final dob in <Object?>[null, '', 'garbage', '1890-01-01', '2999-01-01', '19940301']) {
        final p = await profileFor(dob);
        expect(p.containsKey('age'), isFalse, reason: '$dob');
      }
    });

    test('the day is IST: a birthday is counted from 00:00 IST', () async {
      // 2026-03-01 00:10 IST = 2026-02-28 18:40 UTC.
      setTestClockTo(DateTime.utc(2026, 2, 28, 18, 40));
      expect((await profileFor('2000-03-01'))['age'], 26);
      setTestClockTo(DateTime.utc(2026, 2, 28, 18, 20)); // 23:50 IST, 28 Feb
      expect((await profileFor('2000-03-01'))['age'], 25);
    });
  });

  group('the targets', () {
    final now = DateTime(2026, 12, 17);
    Map<String, dynamic> profile(Object? dob) => {
          'current_weight_kg': 78.0,
          'height_cm': 175.0,
          'gender': 'male',
          'primary_goal': 'lose_fat',
          'activity_level': 'moderate',
          'date_of_birth': ?dob,
        };

    test('recomputeDerivedTargets: both stored shapes agree; an age moves the numbers; a refused date skips', () {
      final a = recomputeDerivedTargets(profile('1994-03-01'), now: now);
      final b = recomputeDerivedTargets(profile('1994-03-01T00:00:00.000'), now: now);
      expect(a, isNotNull);
      expect(b, a);
      final older = recomputeDerivedTargets(profile('1964-03-01'), now: now);
      expect(older!['daily_calories'], isNot(a!['daily_calories']));
      for (final dob in ['garbage', '1890-01-01', '2999-01-01', '2026-06-01']) {
        expect(recomputeDerivedTargets(profile(dob), now: now), isNull, reason: dob);
      }
    });

    test('resolveBaseMacroTargets: a refused date reads as 25 years, the site fallback', () {
      Map<String, num>? base(Object? dob) =>
          resolveBaseMacroTargets(profile(dob), now: now);
      final at25 = base('2001-06-01'); // 25 on the test day
      expect(ageYearsOn('2001-06-01', now), 25);
      expect(at25, isNotNull);
      for (final dob in <Object?>[null, 'garbage', '1890-01-01', '2999-01-01', '2026-06-01']) {
        expect(base(dob), at25, reason: '$dob');
      }
      expect(base('1964-03-01'), isNot(at25));
      expect(base('1994-03-01T00:00:00.000'), base('1994-03-01'));
    });
  });
}
