import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

import '../helpers/dart_source_scan.dart';

/// Source-of-truth contract: writer/reader pairs for `exercise_personal_records`
/// from docs/sot_registry.yaml.
///
/// DERIVED, no stored flag (OI-538 4e-i-b3-ii-b): the rows logExercise and
/// editLog write; a row's PR state is the app's ONE PR rule (`prFlagsOf`,
/// exercise_pr_flags.dart) over them. The rescans that stored `is_pr` are gone.
/// Readers: home_provider.allExercisePRsProvider,
///          home/widgets/pr_snapshot.PrSnapshot (Home AND Train, 83e031),
///          ai_coach_repository._getPersonalRecords
///
/// PR comparison MUST be strict > (not >=): pinned by BEHAVIOUR on the rule
/// below (a repeat of the best on a later day is not a PR; two rows at one
/// day's best flag only the first). allExercisePRsProvider is the ONLY read
/// path for UI PR display.
void main() {
  late String wwsSrc;
  late String editLogSrc;
  late String homeProvSrc;
  late String aiRepoSrc;

  setUpAll(() {
    final wf = File('lib/core/services/workout_write_service.dart');
    expect(wf.existsSync(), isTrue,
        reason: 'workout_write_service.dart must exist (PR rescan writer)');
    wwsSrc = wf.readAsStringSync();

    final ef =
        File('lib/features/train/widgets/edit_workout_log_sheet.dart');
    expect(ef.existsSync(), isTrue,
        reason:
            'edit_workout_log_sheet.dart must exist (PR rescan on edit writer)');
    editLogSrc = ef.readAsStringSync();

    final hf = File('lib/features/home/providers/home_provider.dart');
    expect(hf.existsSync(), isTrue, reason: 'home_provider.dart must exist');
    homeProvSrc = hf.readAsStringSync();

    // The coach's personal_records reader lives in the snapshot builder
    // (extracted from ai_coach_repository, audit 2026-05-20 / A10).
    final af =
        File('lib/features/ai_coach/services/ai_snapshot_builder.dart');
    expect(af.existsSync(), isTrue, reason: 'ai_snapshot_builder.dart must exist');
    aiRepoSrc = stripDartComments(af.readAsStringSync());
  });

  group('exercise_personal_records writer↔reader source contract', () {
    test('no writer stores is_pr: the rescans are gone (4e-i-b3-ii-b)', () {
      expect(wwsSrc.contains('_rescanPrFor'), isFalse);
      expect(wwsSrc.contains('_rescanAllPrsFor'), isFalse);
      expect(RegExp(r"""['"]is_pr['"]""").hasMatch(stripDartComments(wwsSrc)), isFalse,
          reason: 'workout_write_service writes no is_pr literal');
      expect(editLogSrc.contains('_recomputePrFlagsForExercise'), isFalse,
          reason: 'the edit sheet delegates to WorkoutWriteService.editLog');
    });

    Map<String, dynamic> row(String date, double w) => {
          'exercise_name': 'Bench Press',
          'date': date,
          'logging_type': 'weight_reps',
          'sets': [
            {'weight_kg': w, 'reps': 5},
          ],
        };

    test('strict > across days: a later day repeating the best is not a PR; '
        'a heavier one is', () {
      final f = prFlagsOf([
        MapEntry('a', row('2026-04-01', 100)),
        MapEntry('b', row('2026-04-02', 100)),
        MapEntry('c', row('2026-04-03', 105)),
      ]);
      expect(f['a'], isTrue);
      expect(f['b'], isFalse, reason: 'a repeat of the best is not a PR');
      expect(f['c'], isTrue);
    });

    test('strict > inside a day: two rows at the day\'s best flag only the '
        'first walked', () {
      final f = prFlagsOf([
        MapEntry('a', row('2026-04-01', 100)),
        MapEntry('b', row('2026-04-01', 100)),
      ]);
      expect(f['a'], isTrue);
      expect(f['b'], isFalse);
    });

    test('reader allExercisePRsProvider exists in home_provider', () {
      expect(homeProvSrc.contains('allExercisePRsProvider'), isTrue,
          reason:
              'home_provider must define allExercisePRsProvider — ONLY read path '
              'for UI PR display per sot_registry.class_constraints');
    });

    // B-pass 31-F3: was an OR of three substrings (true of almost any file).
    test('reader _getPersonalRecords feeds the snapshot personal_records', () {
      expect(aiRepoSrc, contains("'personal_records': _getPersonalRecords(),"),
          reason: 'the coach snapshot must read personal records for AI '
              'context (coach can congratulate user on new PRs)');
      expect(
          RegExp(r'List<Map<String, dynamic>>\s+_getPersonalRecords\(\)')
              .hasMatch(aiRepoSrc),
          isTrue);
    });

    test('Home and Train render the ONE PR card, read from allExercisePRsProvider (83e031)', () {
      final card =
          File('lib/features/home/widgets/pr_snapshot.dart').readAsStringSync();
      expect(card, contains('ref.watch(allExercisePRsProvider)'));
      final train = File('lib/features/train/screens/train/screen.dart')
          .readAsStringSync();
      expect(train, contains('PrSnapshot(seeAll: PrSeeAll.button)'));
      expect(File('lib/features/train/widgets/stats_grid.dart').existsSync(),
          isFalse,
          reason: "Train's own PR grid (a second PR reader) is gone");
    });
  });
}
