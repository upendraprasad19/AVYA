// AS1c session changes (OI-717) T4 and T5.
// Plan: docs/plans/athlete-state-as1c-session-changes.md (T4, T5).
//
// T4: the two whole-box walks of `workoutBox` (the Profile daily-completion
// rule and the data export) over a value BUILT BY THE RULE FILE.
// T5: scans that keep the store's boundaries: the rule file is pure, only the
// writer and the save touch the store, only `startWorkout` and the swap set a
// planned slot, and the save loop still reads the live session.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/session_changes_walks_and_scans_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/workout_box_walks.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';

import '../helpers/dart_source_scan.dart';

const _train = 'lib/features/train/providers/train_provider.dart';
const _swapSheets = 'lib/features/train/screens/active_workout/swap_sheets.dart';
const _codec = 'lib/features/train/services/unfinished_workout_codec.dart';
const _rule = 'lib/features/train/services/session_changes.dart';
const _writer = 'lib/core/services/workout_write_service.dart';

Map<String, dynamic> _storedValue() => withSession(
      null,
      buildSession(
        id: 'a',
        startedAt: '2026-12-20T04:00:00.000Z',
        completedAt: '2026-12-20T05:00:00.000Z',
        readiness: 'red',
        planned: [
          plannedEntry(slot: 0, name: 'Squat', exerciseId: null, setsText: '3'),
        ],
        readinessDrop: readinessDropEntry(slot: 0, from: 3, to: 2),
        finals: const [],
      ),
    );

/// The source of the method that starts at [signature], up to its closing
/// brace (comments stripped).
String _method(String src, String signature) {
  final start = src.indexOf(signature);
  expect(start, greaterThanOrEqualTo(0), reason: 'missing: $signature');
  // The body's brace: the first `) {` or `) async {` after the signature.
  final body =
      RegExp(r'\)\s*(async\s*)?\{').firstMatch(src.substring(start))!;
  final open = start + body.end - 1;
  var depth = 0;
  for (var i = open; i < src.length; i++) {
    if (src[i] == '{') depth++;
    if (src[i] == '}') {
      depth--;
      if (depth == 0) return src.substring(start, i + 1);
    }
  }
  fail('unbalanced: $signature');
}

/// The argument text of every `ExerciseData(` constructor call in [src]
/// (word boundary: `SwapExerciseData(` is not one), with its line.
List<({int line, String args})> _constructorCalls(String src) {
  final out = <({int line, String args})>[];
  for (final m in RegExp(r'(?<![A-Za-z0-9_])ExerciseData\(').allMatches(src)) {
    // The declaration `const ExerciseData({` is not a call.
    if (src.substring(m.end).startsWith('{')) continue;
    var depth = 0;
    var i = m.end - 1;
    for (; i < src.length; i++) {
      if (src[i] == '(') depth++;
      if (src[i] == ')') {
        depth--;
        if (depth == 0) break;
      }
    }
    out.add((
      line: '\n'.allMatches(src.substring(0, m.start)).length + 1,
      args: src.substring(m.end, i),
    ));
  }
  return out;
}

void main() {
  group('T4 the two whole-box walks', () {
    test('the daily-completion rule never counts a stored session-changes '
        'value; it still counts a completed row', () {
      final v = _storedValue();
      expect(isCompletedWorkoutRowFor(v, '2026-12-20'), isFalse);
      expect(isCompletedWorkoutRowFor({...v, 'date': '2026-12-20'}, '2026-12-20'),
          isFalse);
      expect(
          isCompletedWorkoutRowFor(
              {'date': '2026-12-20', 'status': 'completed'}, '2026-12-20'),
          isTrue);
      expect(
          isCompletedWorkoutRowFor(
              {'date': '2026-12-20', 'status': 'planned'}, '2026-12-20'),
          isFalse);
      expect(
          isCompletedWorkoutRowFor(
              {'date': '2026-12-19', 'status': 'completed'}, '2026-12-20'),
          isFalse);
      expect(isCompletedWorkoutRowFor('x', '2026-12-20'), isFalse);
    });

    test('the data export contains the stored value (the user\'s data)', () {
      final v = _storedValue();
      final rows = exportedWorkoutRows([v, 'not a map', 3]);
      expect(rows, [v]);
    });

    test('the screen and the export call the extracted walks', () {
      final daily = stripDartComments(File(
              'lib/features/profile/screens/profile/daily_completion.dart')
          .readAsStringSync());
      expect(daily.contains('isCompletedWorkoutRowFor(raw, todayStr)'), isTrue);
      final export = stripDartComments(
          File('lib/features/profile/services/user_data_export.dart')
              .readAsStringSync());
      expect(export.contains('exportedWorkoutRows(workoutBox.values)'), isTrue);
      final screen = stripDartComments(
          File('lib/features/profile/screens/profile/export_data.dart')
              .readAsStringSync());
      expect(screen.contains('userDataExport('), isTrue);
      expect(screen.contains('workoutBox: hive.workoutBox,'), isTrue);
    });
  });

  group('T5 scans', () {
    test('the rule file is pure: it imports dart:convert only', () {
      final src = File(_rule).readAsStringSync();
      expect(
          RegExp(r'^\s*import .*$', multiLine: true)
              .allMatches(src)
              .map((m) => m.group(0)!.trim()),
          ["import 'dart:convert';"]);
    });

    // Limit: a key assembled from pieces is not seen by a text scan.
    // OI-718 split the scan: the store's own functions and prefix, and the
    // words `session_changes` (the cloud copy's table, switch, marker and
    // reset prefix), each with its own file list.
    test('only the writer, the save, the sync and four cards touch the '
        'store', () {
      const sync = 'lib/core/services/sync/sync_workout.dart';
      // AS5 and R1: the readers outside the save (lifts swapped away, sets not
      // done, workouts planned too long, when the workouts begin).
      const reader = 'lib/features/train/services/swapped_away_reader.dart';
      const steps = 'lib/features/train/services/volume_step_reader.dart';
      const length = 'lib/features/train/services/session_length_reader.dart';
      const begin = 'lib/features/train/services/usual_start_reader.dart';
      const names = {
        'lib/core/services/sync/sync_skip_index.dart', // the skip domain
        'lib/core/services/sync_flags.dart', // the kill switch
        'lib/core/services/sync_service.dart', // the import, two op labels
        'lib/core/services/telemetry/telemetry_event_kinds.dart', // event names
        'lib/features/dev/simulation_service.dart', // the reset prefix
        // The import of the marker: the cards wait for the restore.
        'lib/features/profile/providers/own_logs_back.dart',
        // The rules of two cards: the import of the count they share.
        'lib/features/train/services/volume_step.dart',
        'lib/features/train/services/session_length.dart',
        // OI-793: the sets of a log, by the same count.
        'lib/features/train/services/muscle_week_sets.dart',
      };
      final allowed = {
        _rule, _writer, _train, sync, reader, steps, length, begin, //
      };
      final hits = <String>[];
      final nameHits = <String>{};
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final path = f.path.replaceAll('\\', '/');
        final src = stripDartComments(f.readAsStringSync());
        if (src.contains('session_changes')) nameHits.add(path);
        if (src.contains('kSessionChangesPrefix') ||
            src.contains('sessionChangesKey(') ||
            src.contains('withSession(') ||
            src.contains('readSessions(') ||
            src.contains('recordSessionChanges(') ||
            src.contains('mergeRestoredSessionChanges(') ||
            src.contains('withRestoredSessions(') ||
            src.contains('restoredSessionOf(') ||
            src.contains('sessionChangesRow(')) {
          hits.add(path);
        }
      }
      expect(hits.toSet().difference(allowed), isEmpty,
          reason: 'a reader of the store needs a plan step');
      expect(hits.toSet(), allowed);
      expect(nameHits, {...allowed, ...names});
    });

    // A phone in IST cannot show this by behaviour: a parsed date is the day
    // before only on a device ahead of IST (Pacific/Kiritimati).
    test('the restored day stays a string: no DateTime on its path', () {
      final writer = stripDartComments(File(_writer).readAsStringSync());
      final merge = _method(writer, 'mergeRestoredSessionChanges(');
      final sync = stripDartComments(
          File('lib/core/services/sync/sync_workout.dart').readAsStringSync());
      final restore = _method(sync, 'Future<bool> _restoreSessionChanges(');
      expect(merge.contains('sessionChangesKey(istDate)'), isTrue);
      expect(restore.contains('istDate: day.key'), isTrue);
      for (final body in [merge, restore]) {
        expect(RegExp(r'DateTime|istDateStr|istMidnight').hasMatch(body), isFalse);
      }
    });

    // Outside the rule and its writers the words may appear only this often:
    // one more is a new use of the store.
    test('the named files mention the store a fixed number of times', () {
      int count(String path) => 'session_changes'
          .allMatches(stripDartComments(File(path).readAsStringSync()))
          .length;
      expect({
        for (final f in [
          'lib/core/services/sync/sync_skip_index.dart',
          'lib/core/services/sync_flags.dart',
          'lib/core/services/sync_service.dart',
          'lib/features/dev/simulation_service.dart',
          'lib/core/services/sync/sync_workout.dart',
        ])
          f.split('/').last: count(f),
      }, {
        'sync_skip_index.dart': 3,
        'sync_flags.dart': 1,
        'sync_service.dart': 3,
        'simulation_service.dart': 1,
        'sync_workout.dart': 8,
      });
    });

    test('the matcher sees a reader', () {
      expect('final s = readSessions(box.get(k));'.contains('readSessions('),
          isTrue);
    });

    test('every ExerciseData constructor call outside copyWith leaves '
        'plannedSlot null, and the stored workout gives back its own', () {
      final train = stripDartComments(File(_train).readAsStringSync());
      final copyWith = _method(train, 'ExerciseData copyWith({');
      // Every file of lib/, so a call in a new file is seen too.
      final calls = <String, List<({int line, String args})>>{};
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final found = _constructorCalls(stripDartComments(f.readAsStringSync()));
        if (found.isNotEmpty) calls[f.path.replaceAll('\\', '/')] = found;
      }
      expect(calls.keys.toSet(), {_train, _swapSheets, _codec});
      // A resumed workout keeps the slots START gave it.
      expect(calls.remove(_codec)!.single.args,
          contains("plannedSlot: _int(m['plannedSlot'])"));
      var count = 0;
      for (final e in calls.entries) {
        for (final c in e.value) {
          if (e.key == _train && copyWith.contains('ExerciseData(${c.args})')) {
            expect(c.args.contains('plannedSlot: plannedSlot != null'), isTrue,
                reason: 'copyWith forwards the field');
            continue;
          }
          count++;
          expect(c.args.contains('plannedSlot'), isFalse,
              reason: '${e.key}:${c.line} sets a planned slot');
        }
      }
      // train_provider: two builders of plan rows and the swap branch;
      // swap_sheets: three pickers.
      expect(count, 6);
    });

    test('the matcher: a constructor with a slot is seen, SwapExerciseData '
        'is not a call', () {
      final calls = _constructorCalls(
          'final a = ExerciseData(name: "x", plannedSlot: 1);\n'
          'final b = SwapExerciseData(name: "y");\n'
          'const ExerciseData({required this.name});');
      expect(calls, hasLength(1));
      expect(calls.single.args.contains('plannedSlot'), isTrue);
    });

    test('startWorkout sets the slot through copyWith; the swap sets it once '
        'on the final value; add clears it', () {
      final train = stripDartComments(File(_train).readAsStringSync());
      final start = _method(train, 'void startWorkout(');
      expect(start.contains('distinct[i].copyWith(plannedSlot: () => i)'),
          isTrue);
      final swap = _method(train, 'SessionExerciseChange swapExercise(');
      expect(
          RegExp(r'\.copyWith\(plannedSlot: \(\) => outgoing\.plannedSlot\)')
              .allMatches(swap)
              .length,
          1);
      final add = _method(train, 'SessionExerciseChange addExercise(');
      expect(add.contains('picked.copyWith(plannedSlot: () => null)'), isTrue);
    });

    test('the order of the save: the mark, then the record, then the '
        'bookkeeping', () {
      final train = stripDartComments(File(_train).readAsStringSync());
      final save = _method(train, 'Future<void> _persistCompletionWrites(');
      final mark = save.indexOf('WorkoutWriteService.instance.markCompleted(');
      final success = save.indexOf('if (mark.success) {');
      final record = save.indexOf('.recordSessionChanges(');
      final book = save.indexOf('.afterCompletion(');
      expect([mark, success, record, book].every((i) => i > 0), isTrue);
      expect(mark < success && success < record && record < book, isTrue);
    });

    test('the save loop still reads the live session (no snapshot)', () {
      final train = stripDartComments(File(_train).readAsStringSync());
      final save = _method(train, 'Future<void> _persistCompletionWrites(');
      expect(
          save.contains(
              'for (int exIdx = 0; exIdx < state.exercises.length; exIdx++)'),
          isTrue);
      expect(save.contains('final exercise = state.exercises[exIdx];'), isTrue);
    });
  });
}
