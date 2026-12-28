// OI-538 Landing 4e-i-b2a-i (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b2a-i", v4 + v5 + v5.1): every device reader of a row's PR state reads
// the app's ONE PR rule through `devicePrFlagsProvider`. Since 4e-i-b3-ii-a
// the stored `is_pr` is never read: a key the provider has not seen, a row
// written at or after the provider's build, or an unavailable rule reads "not
// a PR" (no PR line) until the next rebuild. This file pins the provider, the reader rule (`isPrOf`) and the
// receipt's PR lines over a real Hive box whose stored flags CONTRADICT the
// rule; the widget readers (Train rows, preview sheet, the receipt's callers)
// are in device_pr_rule_widget_readers_behavioral_test.dart.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/device_pr_flags_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import '../sync/sync_domain_skip_harness.dart';

const _d1 = '2026-10-01';
const _d2 = '2026-10-02';

/// One exlog row with an OLD write stamp (so a built provider decides it).
Map<String, dynamic> _row(String name, String date, double kg,
        {required bool storedPr, int stamp = 1, String? wid}) =>
    {
      'exercise_name': name,
      'date': date,
      'logging_type': 'weight_reps',
      'weight_kg': kg,
      'reps_completed': 5,
      'set_number': 1,
      'is_pr': storedPr,
      'updated_at_ms': stamp,
      'workout_log_id': ?wid,
      'sets': [
        {'weight_kg': kg, 'reps': 5},
      ],
    };

Future<void> _put(String key, Map<String, dynamic> row) async {
  final box = HiveService.instance.workoutBox;
  await box.put(key, row);
  final date = row['date'] as String;
  final indexKey = 'exercise_log_index_$date';
  final index = List<String>.from((box.get(indexKey) as List?) ?? const []);
  if (!index.contains(key)) index.add(key);
  await box.put(indexKey, index);
}

/// The contradicting box: by the rule, d1 bench (100) is a PR and d2 bench
/// (90) is not; the STORED flags say the opposite. d2 squat 82.5 is a first
/// log (a PR) stored false.
Future<void> _seedContradiction() async {
  await _put('exlog_${_d1}_bench', _row('Bench Press', _d1, 100, storedPr: false));
  await _put('exlog_${_d2}_bench', _row('Bench Press', _d2, 90, storedPr: true));
  await _put('exlog_${_d2}_squat', _row('Squat', _d2, 82.5, storedPr: false));
}

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    h.server.clear();
  });
  tearDown(() => h.tearDown());

  group('the provider', () {
    test('builds the rule for every exlog key, with a build instant', () async {
      await _seedContradiction();
      final before = DateTime.now().millisecondsSinceEpoch;
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      expect(f.ruleOn, isTrue);
      expect(f.builtAtMs, greaterThanOrEqualTo(before));
      expect(f.byKey.keys.toSet(),
          {'exlog_${_d1}_bench', 'exlog_${_d2}_bench', 'exlog_${_d2}_squat'});
      expect(f.byKey['exlog_${_d1}_bench']!.isPr, isTrue);
      expect(f.byKey['exlog_${_d2}_bench']!.isPr, isFalse);
      expect(f.byKey['exlog_${_d2}_squat']!.text, '82.5 kg');
    });

    test("'<anon>' gives unavailable", () async {
      await _seedContradiction();
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue('<anon>'),
      ]);
      addTearDown(c.dispose);
      expect(c.read(devicePrFlagsProvider), same(DevicePrFlags.unavailable));
    });

    test('4e-i-b3-ii-a: a stored disable_device_pr_rule is ignored (the '
        'switch is gone)', () async {
      await _seedContradiction();
      await HiveService.instance.configBox.put('disable_device_pr_rule', true);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      expect(f.ruleOn, isTrue);
      expect(f.byKey['exlog_${_d1}_bench']!.isPr, isTrue);
    });

    test('a closed config box leaves the rule ON (B-pass N46)', () async {
      await _seedContradiction();
      await HiveService.instance.configBox.close();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      expect(f.ruleOn, isTrue);
      expect(f.byKey['exlog_${_d1}_bench']!.isPr, isTrue);
    });

    test('a closed workout box gives unavailable, never a throw', () async {
      await _seedContradiction();
      await HiveService.instance.workoutBox.close();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(devicePrFlagsProvider).ruleOn, isFalse);
    });

    test('every PR-list invalidation rebuilds it and notifies a watcher, even '
        'when no flag changed (identity equality, round 5 seat 9 F1)', () async {
      await _seedContradiction();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final seen = <DevicePrFlags>[];
      c.listen(devicePrFlagsProvider, (_, next) => seen.add(next));
      final first = c.read(devicePrFlagsProvider);
      c.invalidate(allExercisePRsProvider);
      final second = c.read(devicePrFlagsProvider);
      expect(identical(first, second), isFalse);
      expect(seen, hasLength(1));
      expect(seen.single, same(second));
    });

    test('a session wipe in progress gives unavailable (B-pass N2)', () async {
      await _seedContradiction();
      final paused = Completer<void>();
      final release = Completer<void>();
      HiveUserSession.debugTeardownStepHookForTests = (_) async {
        if (!paused.isCompleted) paused.complete();
        await release.future;
      };
      addTearDown(() => HiveUserSession.debugTeardownStepHookForTests = null);
      // The auth session is still live during the wipe (as on a device): the
      // guarded box then serves an EMPTY box instead of throwing, so without
      // the wipe check the build would succeed on no rows.
      debugAuthUidResolverForTests = () => kTestUserId;
      addTearDown(() => debugAuthUidResolverForTests = null);
      final wipe = HiveUserSession.deleteAllFilesForCurrentUser();
      await paused.future;
      expect(HiveUserSession.isSessionWipeRunning, isTrue);
      // The token still names the user (the auth sign-out comes later): only
      // the wipe flag can stop the read.
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue('u'),
      ]);
      addTearDown(c.dispose);
      expect(c.read(devicePrFlagsProvider), same(DevicePrFlags.unavailable));
      release.complete();
      await wipe;
    });

    test('a same-isPr edit shows the new text after the invalidation', () async {
      await _seedContradiction();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(devicePrFlagsProvider).byKey['exlog_${_d2}_squat']!.text,
          '82.5 kg');
      await _put('exlog_${_d2}_squat', _row('Squat', _d2, 105, storedPr: true));
      c.invalidate(allExercisePRsProvider);
      expect(c.read(devicePrFlagsProvider).byKey['exlog_${_d2}_squat']!.text,
          '105 kg');
    });
  });

  test('cost: one build over 2,000 rows stays inside an absolute budget',
      () async {
    final box = HiveService.instance.workoutBox;
    final rows = <String, Map<String, dynamic>>{};
    for (var n = 0; n < 20; n++) {
      for (var d = 0; d < 100; d++) {
        final day = DateTime.utc(2026, 1, 1).add(Duration(days: d));
        final ds = day.toIso8601String().substring(0, 10);
        rows['exlog_${ds}_n$n'] =
            _row('Lift $n', ds, 40.0 + (d * 7 + n) % 50, storedPr: false);
      }
    }
    await box.putAll(rows);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final sw = Stopwatch()..start();
    final f = c.read(devicePrFlagsProvider);
    sw.stop();
    expect(f.byKey, hasLength(2000));
    // Measured on the 4-core VPS: printed below. The budget is absolute and
    // wide (CI runners are slower), a regression guard, not a benchmark.
    // ignore: avoid_print
    print('devicePrFlagsProvider build over 2000 rows: ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });

  group('isPrOf', () {
    final flag = DevicePrFlags(
      ruleOn: true,
      builtAtMs: 1000,
      byKey: {'k': const PrFlag(isPr: true)},
    );

    test('a decided key reads the rule', () {
      expect(flag.isPrOf('k', {'is_pr': false, 'updated_at_ms': 999}), isTrue);
      expect(flag.isPrOf('k', {'is_pr': false}), isTrue,
          reason: 'no stamp (a restored row): the rule decides');
      expect(flag.isPrOf('k', {'is_pr': false, 'updated_at_ms': 'x'}), isTrue,
          reason: 'a non-numeric stamp is no stamp');
      expect(flag.isPrOf('k', {'is_pr': false, 'updated_at_ms': 999.9}),
          isTrue, reason: 'a double stamp is read as a number');
    });

    test('a row written at or after the build is not decided: not a PR, '
        'whatever it stores (4e-i-b3-ii-a)', () {
      expect(flag.isPrOf('k', {'is_pr': true, 'updated_at_ms': 1000}),
          isFalse);
      expect(flag.isPrOf('k', {'is_pr': true, 'updated_at_ms': 5000}),
          isFalse);
      // A double stamp (a JSON restore) is a stamp, not "no stamp" (N4).
      expect(flag.isPrOf('k', {'is_pr': true, 'updated_at_ms': 5000.0}),
          isFalse);
    });

    test('an unseen key is not a PR, whatever it stores (4e-i-b3-ii-a)', () {
      expect(flag.isPrOf('other', {'is_pr': true}), isFalse);
      expect(flag.isPrOf('other', {'is_pr': false}), isFalse);
    });

    test('unavailable or off: not a PR, whatever the row or the map holds '
        '(4e-i-b3-ii-a)', () {
      final off = DevicePrFlags(
          ruleOn: false, builtAtMs: 0, byKey: {'k': const PrFlag(isPr: true)});
      expect(off.isPrOf('k', {'is_pr': true}), isFalse);
      expect(DevicePrFlags.unavailable.isPrOf('k', {'is_pr': true}), isFalse);
    });
  });

  group('freshness end to end', () {
    test('a row written after the build reads not a PR (never its stored '
        'flag) until the next invalidation, then the rule', () async {
      await _seedContradiction();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final built = c.read(devicePrFlagsProvider);
      // A later write to a KNOWN key: d1 bench lowered to 80 and stored as no
      // PR at write time (its writer's stamp is now).
      // The writer's stamp is the real clock at write time (>= the build).
      final now = DateTime.now().millisecondsSinceEpoch;
      expect(now, greaterThanOrEqualTo(built.builtAtMs));
      final rewritten = _row('Bench Press', _d1, 80,
          storedPr: true, stamp: now);
      await _put('exlog_${_d1}_bench', rewritten);
      expect(built.isPrOf('exlog_${_d1}_bench', rewritten), isFalse,
          reason: 'not decided until the rebuild: neither the stored flag '
              '(true) nor the old rule answer (true)');
      // The next build must be strictly later than the write (a fast runner
      // can rebuild inside the same millisecond: then the row still reads its
      // stored flag, which is the rule working, not this case).
      await Future<void>.delayed(const Duration(milliseconds: 5));
      c.invalidate(allExercisePRsProvider);
      final rebuilt = c.read(devicePrFlagsProvider);
      final row = Map<String, dynamic>.from(
          HiveService.instance.workoutBox.get('exlog_${_d1}_bench') as Map);
      // A first dated log is a PR by the rule (80 is the earliest day's best).
      expect(rebuilt.isPrOf('exlog_${_d1}_bench', row), isTrue);
    });

    test('a logExercise write to a new key reads not a PR (an unseen key), '
        'then the rule after the PR list is invalidated', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final built = c.read(devicePrFlagsProvider);
      final res = await WorkoutWriteService.instance.logExercise(
        date: DateTime.utc(2026, 10, 3),
        exerciseName: 'Deadlift',
        sets: const [ExerciseSet(weightKg: 120, reps: 5)],
        source: WriteSource.activeWorkout,
      );
      expect(res.success, isTrue);
      final key = res.logKey!;
      final row = Map<String, dynamic>.from(
          HiveService.instance.workoutBox.get(key) as Map);
      expect(built.byKey.containsKey(key), isFalse);
      expect(built.isPrOf(key, row), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      c.invalidate(allExercisePRsProvider);
      // A first-ever Deadlift is a PR by the rule.
      expect(c.read(devicePrFlagsProvider).isPrOf(key, row), isTrue);
    });
  });

  group('the receipt', () {
    // The card lists records RAISED (founder 2026-12-28): every name below
    // has an earlier, lower record on _d1, so "no line" is never just "a
    // first-ever log".
    setUp(() async {
      await _put('exlog_${_d1}_squat0', _row('Squat', _d1, 60, storedPr: false));
      await _put('exlog_${_d1}_lunge0', _row('Lunge', _d1, 30, storedPr: false));
      await _put('exlog_${_d1}_row0', _row('Row', _d1, 50, storedPr: false));
      await _put('exlog_${_d1}_curl0', _row('Curl', _d1, 10, storedPr: false));
      await _put('exlog_${_d1}_press0', _row('Press', _d1, 20, storedPr: false));
      await _put('exlog_${_d1}_sled0', _row('Sled', _d1, 100, storedPr: false));
      for (final (name, type, sec) in [
        ('Plank', 'timed', 90),
        ('Bike', 'cardio', 600),
      ]) {
        await _put('exlog_${_d1}_${name.toLowerCase()}0', {
          'exercise_name': name, 'date': _d1, 'logging_type': type,
          'is_pr': false, 'updated_at_ms': 1,
          'sets': [
            {'duration_sec': sec},
          ],
        });
      }
    });

    List<String> prs(DevicePrFlags? f, {String? wid}) =>
        WorkoutReceiptData.fromExerciseLogs(DateTime.parse(_d2),
                workoutLogId: wid, prFlags: f)!
            .prs;

    test('null and unavailable: no PR line, never the stored flag '
        '(4e-i-b3-ii-a)', () async {
      await _seedContradiction();
      expect(prs(null), isEmpty);
      expect(prs(DevicePrFlags.unavailable), isEmpty);
    });

    test('null and unavailable: stored reps, name-only and twin flags print '
        'nothing (4e-i-b3-ii-a; was B-pass N14, N15, N17)', () async {
      await _put('exlog_${_d2}_pushup', {
        'exercise_name': 'Push Up', 'date': _d2,
        'logging_type': 'bodyweight_reps', 'weight_kg': 0,
        'reps_completed': 12, 'is_pr': true, 'updated_at_ms': 1,
        'sets': [
          {'reps': 12},
        ],
      });
      await _put('exlog_${_d2}_plank', {
        'exercise_name': 'Plank', 'date': _d2, 'logging_type': 'timed',
        'weight_kg': 0, 'is_pr': true, 'updated_at_ms': 1,
        'sets': [
          {'duration_sec': 60},
        ],
      });
      await _put('exlog_${_d2}_a', _row('Lunge', _d2, 40, storedPr: true));
      await _put('exlog_${_d2}_b', _row(' lunge', _d2, 50, storedPr: true));
      expect(prs(null), isEmpty);
      expect(prs(DevicePrFlags.unavailable), isEmpty);
      // A flags object that is OFF but still holds answers changes nothing.
      final offWithAnswers = DevicePrFlags(
          ruleOn: false,
          builtAtMs: 1 << 50,
          byKey: {'exlog_${_d2}_a': const PrFlag(isPr: false)});
      expect(prs(offWithAnswers), isEmpty);
    });

    test('ON, flagged twins the rule has not seen: no line, whatever they '
        'store (4e-i-b3-ii-a; was B-pass N10, N11)', () async {
      await _seedContradiction();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      await _put('exlog_${_d2}_r1', _row('Row', _d2, 70, storedPr: true));
      await _put('exlog_${_d2}_r2', _row('ROW', _d2, 60, storedPr: true));
      await _put('exlog_${_d2}_r3', _row(' row ', _d2, 65, storedPr: true));
      expect(prs(f), ['Squat — 82.5 kg']);
    });

    test('ON, a rule PR with no printable value (+Infinity): the bare name, '
        'and the receipt builds (B-pass N13; the tagline seed)',
        () async {
      await _put('exlog_${_d2}_sled',
          _row('Sled', _d2, double.infinity, storedPr: false));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      expect(f.byKey['exlog_${_d2}_sled']!.isPr, isTrue);
      expect(f.byKey['exlog_${_d2}_sled']!.text, '');
      expect(prs(f), ['Sled']);
    });

    test('ON: the rule, with the PR list text', () async {
      await _seedContradiction();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(prs(c.read(devicePrFlagsProvider)), ['Squat — 82.5 kg']);
    });

    test('ON, an unseen key: no line, whatever it stores (4e-i-b3-ii-a)',
        () async {
      await _seedContradiction();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      await _put('exlog_${_d2}_row',
          _row('Row', _d2, 70, storedPr: true, stamp: 1));
      expect(prs(f), ['Squat — 82.5 kg']);
    });

    test('ON, twins: one line per name, from the first PR row', () async {
      await _put('exlog_${_d2}_a', _row('Lunge', _d2, 40, storedPr: false));
      await _put('exlog_${_d2}_b', _row(' lunge', _d2, 50, storedPr: false));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      // By the rule the day's best (50) is the PR row; the receipt names it
      // with its own stored name, trimmed.
      expect(prs(f), ['lunge — 50 kg']);
      // Two stored-true twins and no flags print nothing (4e-i-b3-ii-a; they
      // printed two lines before).
      await _put('exlog_${_d2}_a', _row('Lunge', _d2, 40, storedPr: true));
      await _put('exlog_${_d2}_b', _row(' lunge', _d2, 50, storedPr: true));
      expect(prs(null), isEmpty);
    });

    test('ON, a workoutLogId-scoped receipt drops the other session\'s line',
        () async {
      await _put('exlog_${_d2}_s1',
          _row('Curl', _d2, 20, storedPr: false, wid: 'wlog_a'));
      await _put('exlog_${_d2}_s2',
          _row('Press', _d2, 30, storedPr: false, wid: 'wlog_b'));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final f = c.read(devicePrFlagsProvider);
      expect(prs(f, wid: 'wlog_a'), ['Curl — 20 kg']);
      expect(prs(f, wid: 'wlog_b'), ['Press — 30 kg']);
    });

    test('ON, a timed and a cardio PR print the PR list text', () async {
      await _put('exlog_${_d2}_plank', {
        'exercise_name': 'Plank', 'date': _d2, 'logging_type': 'timed',
        'is_pr': false, 'updated_at_ms': 1,
        'sets': [
          {'duration_sec': 150},
        ],
      });
      await _put('exlog_${_d2}_bike', {
        'exercise_name': 'Bike', 'date': _d2, 'logging_type': 'cardio',
        'is_pr': false, 'updated_at_ms': 1,
        'sets': [
          {'duration_sec': 1200},
        ],
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final lines = prs(c.read(devicePrFlagsProvider));
      expect(lines, ['Plank — 2m 30s', 'Bike — 20 min']);
    });
  });

  group('the keyed day read (B-pass N21, N23, N24, N25)', () {
    List<MapEntry<String, Map<String, dynamic>>> entries() =>
        WorkoutReadService.instance.exerciseLogEntriesForIstDate(_d2);

    test('the index order is kept, and the plain list is the same rows in '
        'the same order', () async {
      // Index order c, a, b: neither the key order nor its reverse.
      await _put('exlog_${_d2}_c', _row('Curl', _d2, 20, storedPr: false));
      await _put('exlog_${_d2}_a', _row('Bench Press', _d2, 90, storedPr: false));
      await _put('exlog_${_d2}_b', _row('Row', _d2, 70, storedPr: false));
      final e = entries();
      expect([for (final x in e) x.key],
          ['exlog_${_d2}_c', 'exlog_${_d2}_a', 'exlog_${_d2}_b']);
      expect(
          [
            for (final r in WorkoutReadService.instance
                .exerciseLogsForIstDate(_d2))
              r['exercise_name']
          ],
          ['Curl', 'Bench Press', 'Row']);
    });

    test('a returned row is a copy: changing it leaves the box alone',
        () async {
      await _put('exlog_${_d2}_a', _row('Bench Press', _d2, 90, storedPr: false));
      entries().single.value['is_pr'] = true;
      final stored = HiveService.instance.workoutBox.get('exlog_${_d2}_a') as Map;
      expect(stored['is_pr'], isFalse);
    });

    test('with no index, the scan keys every row by its Hive key, never by '
        'a stored id', () async {
      final box = HiveService.instance.workoutBox;
      await box.put('exlog_${_d2}_a', {
        ..._row('Bench Press', _d2, 90, storedPr: false),
        'id': 'some-cloud-id',
      });
      expect(box.get('exercise_log_index_$_d2'), isNull);
      final e = entries();
      expect([for (final x in e) x.key], ['exlog_${_d2}_a']);
    });
  });
}
