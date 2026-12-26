@Timeout(Duration(minutes: 5))
library;

// OI-538 Landing 4e-i-b1: the PR flag the cloud receives follows the app's
// ONE PR rule. Oracle: over generated histories in a real Hive box, `prFlagsOf`
// agrees with `WorkoutRepository.loadAllExercisePRs()` for every name:
//   (i)  when the app's PR has a resolved day, the flagged row with the latest
//        day has the PR's value and day;
//   (ii) when it has none, or the name has no PR, no row is flagged.
// and per name no day has more than one flagged row. The app's PR row is
// recomputed BY KEY with the app's own walk (`exercisePrRowReplaces` over
// `exlogRows` order), checked against `loadAllExercisePRs()` on value and day,
// so the flagged row must be that exact key. The "resolved day" comes from
// `exercisePrDayOfRow`, never from `ExercisePR.date` (whose DateTime(2020)
// fallback cannot tell an undated PR from a real 2020 day).
// Plan docs/plans/2026-12-01-coach-parity-l4.md "4e-i-b1" B1.1 / B1.6.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_series.dart';

import '../workout_write_service/helpers/wws_test_setup.dart';

const _histories = 300;

// Spellings of three exercises that share a name key, plus one empty name.
const _names = [
  'Bench Press', ' bench press', 'BENCH PRESS ',
  'Push Up', 'push up',
  'Running', 'running ',
  '   ',
];
const _types = [
  'weight_reps', 'weighted_bodyweight', 'bodyweight_reps', 'timed', 'cardio',
  'distance', null,
];

String _p(int n) => n.toString().padLeft(2, '0');

Map<String, dynamic> _row(Random r) {
  final type = _types[r.nextInt(_types.length)];
  final row = <String, dynamic>{
    'exercise_name': _names[r.nextInt(_names.length)],
    if (type != null) 'logging_type': type,
  };
  // Small value ranges so ties are common.
  final sets = <Map<String, dynamic>>[];
  final n = r.nextInt(3); // 0 sets: a no-value row is possible
  for (var i = 0; i < n; i++) {
    sets.add({
      'weight_kg': (r.nextInt(4) * 5).toDouble(),
      'reps': r.nextInt(4),
      'duration_sec': r.nextInt(3) * 30,
      if (r.nextBool()) 'distance_km': r.nextInt(3).toDouble(),
    });
  }
  if (sets.isNotEmpty) row['sets'] = sets;
  if (r.nextInt(5) == 0) row['weight_kg'] = (r.nextInt(4) * 5).toDouble();
  if (r.nextInt(6) == 0) row['distance_km'] = r.nextInt(3).toDouble();
  // Day: a `date` (8 days, so same-day pairs and back-dated rows occur), else
  // only `created_at`, else a malformed `date`, else none (undated).
  final dayPick = r.nextInt(12);
  if (dayPick < 7) {
    row['date'] = '2026-10-${_p(10 + r.nextInt(8))}';
  } else if (dayPick < 9) {
    row['created_at'] = '2026-10-${_p(10 + r.nextInt(8))}T06:00:00.000Z';
  } else if (dayPick < 10) {
    row['date'] = 'garbage';
  }
  return row;
}

String _key(Random r, int i) => r.nextBool()
    ? 'exlog_2026-10-${_p(10 + r.nextInt(8))}_${i.toRadixString(16).padLeft(8, '0')}'
    : 'exlog_${1760000000000 + r.nextInt(1000000)}_$i';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(wwsTestSetup);
  tearDown(wwsTestTeardown);

  test('the flag rule agrees with the app PR on 300 generated histories',
      () async {
    final rnd = Random(4021);
    final box = HiveService.instance.workoutBox;
    var datedPrs = 0, undatedPrs = 0, flaggedRows = 0, mixedNames = 0;
    for (var h = 0; h < _histories; h++) {
      await box.clear();
      final rows = 4 + rnd.nextInt(18);
      for (var i = 0; i < rows; i++) {
        await box.put(_key(rnd, i), _row(rnd));
      }

      final entries = WorkoutReadService.keyedExlogRows(box).toList();
      final flags = prFlagsOf(entries);
      // The push's yielding form (cost fold) is the same rule.
      expect(await prFlagsOfYielding(entries, yieldNow: () async {}), flags,
          reason: 'history $h: the yielding form agrees');
      expect(flags.keys.toSet(), entries.map((e) => e.key).toSet(),
          reason: 'history $h: one answer per key');
      // OI-538 4e-i-b2a-i: the device readers' details are the same walk.
      final details = prFlagDetailsOf(entries);
      expect({for (final e in details.entries) e.key: e.value.isPr}, flags,
          reason: 'history $h: the details agree with the bool map');
      final cardioWithKm = cardioExercisesWithKm(entries.map((e) => e.value));

      final prs = WorkoutRepository.instance.loadAllExercisePRs();
      final prByName = {
        for (final pr in prs) exercisePrNameKey(pr.exerciseName): pr,
      };
      final names = {
        for (final e in entries)
          exercisePrNameKey(e.value['exercise_name'] as String? ?? ''),
      }..remove('');

      for (final name in names) {
        String nk(MapEntry<String, Map<String, dynamic>> e) =>
            exercisePrNameKey(e.value['exercise_name'] as String? ?? '');
        final group = [for (final e in entries) if (nk(e) == name) e];
        final cardioHasKm = cardioWithKm.contains(name);

        // The app's PR row, BY KEY, with the app's own walk.
        // OI-761: the name's one unit, worked out here by sorting: the latest
        // day, then the unit's name.
        final unitRows = [
          for (final e in group)
            if (exercisePrValueOfRow(e.value, cardioHasKm: cardioHasKm)
                case final v?)
              (day: exercisePrDayOfRow(e.value) ?? '', unit: v.unit),
        ]..sort((a, b) {
            final c = b.day.compareTo(a.day);
            return c != 0 ? c : a.unit.compareTo(b.unit);
          });
        final unit = unitRows.isEmpty ? null : unitRows.first.unit;
        if (unitRows.any((r) => r.unit != unit)) mixedNames++;
        for (final e in group) {
          final v = exercisePrValueOfRow(e.value, cardioHasKm: cardioHasKm);
          expect(details[e.key]!.value?.value, v?.unit == unit ? v?.value : null,
              reason: 'history $h, "$name": only rows in its unit have a value');
        }
        MapEntry<String, Map<String, dynamic>>? appRow;
        double? appValue;
        String? appDay;
        for (final e in group) {
          final v = exercisePrValueOfRow(e.value, cardioHasKm: cardioHasKm);
          if (v == null || v.unit != unit) continue;
          final day = exercisePrDayOfRow(e.value);
          if (appRow == null ||
              exercisePrRowReplaces(
                  value: v.value,
                  day: day,
                  bestValue: appValue!,
                  bestDay: appDay)) {
            appRow = e;
            appValue = v.value;
            appDay = day;
          }
        }
        final pr = prByName[name];
        expect(pr?.bestValue, appValue,
            reason: 'history $h, "$name": the recomputed app PR value');
        if (pr != null && appDay != null) {
          final d = pr.date;
          expect('${d.year}-${_p(d.month)}-${_p(d.day)}', appDay,
              reason: 'history $h, "$name": the recomputed app PR day');
        }

        final flagged = [for (final e in group) if (flags[e.key]!) e];
        flaggedRows += flagged.length;
        final perDay = <String, int>{};
        for (final e in flagged) {
          final day = exercisePrDayOfRow(e.value);
          expect(day, isNotNull,
              reason: 'history $h, "$name": an undated row is never a PR');
          perDay[day!] = (perDay[day] ?? 0) + 1;
        }
        expect(perDay.values.every((n) => n == 1), isTrue,
            reason: 'history $h, "$name": at most one PR row per day $perDay');

        if (appDay == null) {
          if (appRow != null) undatedPrs++;
          expect(flagged, isEmpty,
              reason: 'history $h, "$name": the app PR has no day, '
                  'so no row is a PR');
          continue;
        }
        datedPrs++;
        flagged.sort((a, b) => exercisePrDayOfRow(a.value)!
            .compareTo(exercisePrDayOfRow(b.value)!));
        expect(flagged, isNotEmpty,
            reason: 'history $h, "$name": the app PR is dated');
        expect(flagged.last.key, appRow!.key,
            reason: 'history $h, "$name": the newest PR row IS the app PR row');
        // 4e-i-b2a-i: what a device reader prints for that row is what the
        // PR list prints (one formatter, one value).
        expect(details[flagged.last.key]!.text, pr!.formattedValue,
            reason: 'history $h, "$name": the newest PR row text = the PR list');
        expect(details[flagged.last.key]!.value!.value, pr.bestValue,
            reason: 'history $h, "$name": the newest PR row value = the PR list');
      }
    }
    // The generator must actually reach both branches.
    expect(mixedNames, greaterThan(200));
    expect(datedPrs, greaterThan(200));
    expect(undatedPrs, greaterThan(5));
    expect(flaggedRows, greaterThan(datedPrs));
  });
}
