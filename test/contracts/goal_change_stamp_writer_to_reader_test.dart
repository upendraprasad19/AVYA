// AS1b2 (OI-306, device half; diagnose `6d2f9b`): the goal-change stamp,
// written in one place. SoT concept `goal_change_stamp`. Plan
// `docs/plans/athlete-state-as1b2.md` (T1, T2, T3, T6).
//
// Every group here runs with the flag ON (`enable_goal_change_stamp`); the
// flag-off path is `goal_change_stamp_flag_off_identity_test.dart`.
//
//   rule    - the pure table of `storedGoalOf`, `isGoalChange` and
//             `withGoalChangeStamp`.
//   service - the REAL `ProfileWriteService` on a real Hive box under a fixed
//             clock: each of its four write methods; the stored map is today's
//             map plus at most the one key.
//   reader  - writer to reader through the box (a UTC stamp read as an IST
//             day), a stamp with no zone, the refused shapes.
//   names   - source scans, PRESENCE only (a scan cannot see a writer that
//             spreads a map built elsewhere; the behavioural guard for that is
//             the whole-map comparison in the service group).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show utcInstantStamp;
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp_flag.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/read_screen_source.dart';

const _k = kGoalChangedAtKey;

/// 2026-12-19 19:00 UTC = 2026-12-20 00:30 IST.
final _now = DateTime.utc(2026, 12, 19, 19);
const _nowStamp = '2026-12-19T19:00:00.000Z';
const _old = '2026-11-01T06:00:00.000Z';

Map<String, dynamic> _p(Object? goal, {Object? stamp, bool withStamp = false}) => {
      if (goal != _absent) 'primary_goal': goal,
      'current_weight_kg': 80.0,
      if (withStamp || stamp != null) _k: stamp,
    };

const _absent = Object();

void main() {
  group('rule', () {
    test('the stamp helper gives one UTC instant for a local and a UTC now', () {
      expect(utcInstantStamp(_now), _nowStamp);
      expect(utcInstantStamp(_now.toLocal()), _nowStamp);
    });

    test('storedGoalOf: a selectable token, a legacy token as its goal, anything else no goal', () {
      expect(storedGoalOf(_p('lose_fat')), 'lose_fat');
      expect(storedGoalOf(_p('build_muscle')), 'build_muscle');
      expect(storedGoalOf(_p('general_fitness')), 'general_fitness');
      expect(storedGoalOf(_p('strength')), 'build_muscle');
      expect(storedGoalOf(_p('recompose')), 'lose_fat');
      for (final junk in <Object?>[null, '', ' ', 'junk', 'Lose_Fat', 5, true, <String>['lose_fat']]) {
        expect(storedGoalOf(_p(junk)), isNull, reason: '$junk');
      }
      expect(storedGoalOf(_p(_absent)), isNull);
      expect(storedGoalOf(null), isNull);
      expect(storedGoalOf(<dynamic, dynamic>{}), isNull);
    });

    test('isGoalChange: both sides hold a goal and the goals differ', () {
      const goals = <Object?>[
        _absent, '', 'lose_fat', 'build_muscle', 'general_fitness', 'strength', 'recompose', 'junk', 7,
      ];
      // Hand-written: the goal each value stands for (null = no goal).
      const stands = <String?>[
        null, null, 'lose_fat', 'build_muscle', 'general_fitness', 'build_muscle', 'lose_fat', null, null,
      ];
      var changes = 0;
      for (var i = 0; i < goals.length; i++) {
        for (var j = 0; j < goals.length; j++) {
          final want = stands[i] != null && stands[j] != null && stands[i] != stands[j];
          expect(isGoalChange(_p(goals[i]), _p(goals[j])), want, reason: '${goals[i]} -> ${goals[j]}');
          if (want) changes++;
        }
      }
      expect(changes, 16, reason: '5 goal-holding values: 25 pairs, 9 of them the same goal');
      expect(isGoalChange(null, _p('lose_fat')), isFalse, reason: 'a first goal');
    });

    test('a legacy token and its goal are one goal both ways; the other direction is a change', () {
      expect(isGoalChange(_p('strength'), _p('build_muscle')), isFalse);
      expect(isGoalChange(_p('build_muscle'), _p('strength')), isFalse);
      expect(isGoalChange(_p('recompose'), _p('lose_fat')), isFalse);
      expect(isGoalChange(_p('lose_fat'), _p('recompose')), isFalse);
      expect(isGoalChange(_p('strength'), _p('lose_fat')), isTrue);
      expect(isGoalChange(_p('lose_fat'), _p('strength')), isTrue);
      expect(isGoalChange(_p('recompose'), _p('build_muscle')), isTrue);
      expect(isGoalChange(_p('recompose'), _p('general_fitness')), isTrue);
    });

    test('a change stamps now in UTC and replaces a value the caller sent', () {
      final out = withGoalChangeStamp(_p('lose_fat', stamp: _old), _p('build_muscle'), _now);
      expect(out[_k], _nowStamp);
      expect((out[_k] as String).endsWith('Z'), isTrue);
      expect(withGoalChangeStamp(_p('lose_fat'), _p('build_muscle', stamp: 'caller'), _now)[_k], _nowStamp);
      expect(withGoalChangeStamp(_p('lose_fat'), _p('build_muscle'), _now.toLocal())[_k], _nowStamp);
    });

    test('no change: the stored stamp is kept, also over an older or unreadable one the caller sent', () {
      expect(withGoalChangeStamp(_p('lose_fat', stamp: _old), _p('lose_fat'), _now)[_k], _old);
      for (final sent in <Object?>['2026-10-31T23:59:59Z', _old, '2026-11-01T06:00:00+00:00', '2026-11-01T11:30:00+05:30', 'junk', 5]) {
        expect(withGoalChangeStamp(_p('lose_fat', stamp: _old), _p('lose_fat', stamp: sent), _now)[_k], _old, reason: '$sent');
      }
      expect(withGoalChangeStamp(_p('lose_fat', stamp: _old), {'current_weight_kg': 81.0}, _now)[_k], _old,
          reason: 'a map without the goal');
      expect(withGoalChangeStamp(_p('lose_fat', stamp: _old), _p('lose_fat', withStamp: true), _now)[_k], _old,
          reason: 'a null under the key in the caller\'s map');
      expect(withGoalChangeStamp(_p('strength', stamp: _old), _p('build_muscle'), _now)[_k], _old,
          reason: 'the legacy rename');
    });

    // AS6d-2 (OI-306): only a cloud row brings a later one.
    test('a later stamp in the new map is taken, with a goal change or without, in our own form', () {
      for (final to in ['lose_fat', 'build_muscle']) {
        String? after(Object? stored, Object? sent) =>
            withGoalChangeStamp(_p('lose_fat', stamp: stored), _p(to, stamp: sent), _now)[_k] as String?;
        expect(after(_old, '2026-11-01T06:00:00.000001+00:00'), '2026-11-01T06:00:00.000001Z', reason: to);
        // The texts sort the other way round than the instants.
        expect(after('2026-11-02T00:00:00.000Z', '2026-11-02T05:31:00+05:30'), '2026-11-02T00:01:00.000Z', reason: to);
        expect(after('junk', _old), _old, reason: 'the stored one cannot be read');
        expect(after('2027-12-19T00:00:00.000Z', _old), _old, reason: 'the stored one is a wrong clock\'s');
        // A day ahead at most: a phone whose clock runs a little fast.
        expect(after(_old, '2026-12-20T19:00:00Z'), '2026-12-20T19:00:00.000Z', reason: to);
        expect(after(_old, '2026-12-20T19:00:01Z'), to == 'lose_fat' ? _old : _nowStamp, reason: to);
      }
    });

    test('a goal change with an older stamp, the same one or none is stamped now', () {
      for (final sent in <Object?>[null, '2026-10-01T00:00:00Z', _old, '2026-11-01T06:00:00+00:00']) {
        expect(withGoalChangeStamp(_p('lose_fat', stamp: _old), _p('build_muscle', stamp: sent), _now)[_k], _nowStamp, reason: '$sent');
      }
    });

    test('no change and no stored stamp: the caller\'s non-empty string is kept, anything else removed', () {
      expect(withGoalChangeStamp(_p('lose_fat'), _p('lose_fat', stamp: _old), _now)[_k], _old);
      expect(withGoalChangeStamp(null, _p('lose_fat', stamp: _old), _now)[_k], _old, reason: 'a first goal');
      for (final bad in <Object?>[null, '', 5]) {
        final out = withGoalChangeStamp(_p('lose_fat'), _p('lose_fat', stamp: bad, withStamp: true), _now);
        expect(out.containsKey(_k), isFalse, reason: '$bad');
      }
      expect(withGoalChangeStamp(_p('lose_fat'), _p('lose_fat'), _now).containsKey(_k), isFalse);
      expect(withGoalChangeStamp(null, _p('lose_fat'), _now).containsKey(_k), isFalse);
    });

    test('a stored stamp that is not a non-empty string is not carried', () {
      for (final bad in <Object?>[null, '', 5]) {
        final stored = _p('lose_fat', stamp: bad, withStamp: true);
        // A merge carries the stored value into `next`; the rule removes it.
        final out = withGoalChangeStamp(stored, {...stored, 'current_weight_kg': 79.0}, _now);
        expect(out.containsKey(_k), isFalse, reason: '$bad');
      }
    });

    test('the stated edges: erased then set again; a garbage stamp carried, then replaced by a change', () {
      // (i) erased, then set again: a first goal each time, the earlier stamp stays.
      final erased = withGoalChangeStamp(_p('lose_fat', stamp: _old), _p(''), _now);
      expect(erased[_k], _old);
      expect(withGoalChangeStamp(erased, _p('build_muscle'), _now)[_k], _old);
      // (iii) garbage is carried on no change and replaced by a real change.
      expect(withGoalChangeStamp(_p('lose_fat', stamp: 'garbage'), _p('lose_fat'), _now)[_k], 'garbage');
      expect(withGoalChangeStamp(_p('lose_fat', stamp: 'garbage'), {'primary_goal': 'build_muscle'}, _now)[_k],
          _nowStamp);
    });

    test('it changes only the one key and modifies neither input', () {
      final stored = _p('lose_fat', stamp: _old);
      final next = <String, dynamic>{'primary_goal': 'build_muscle', 'current_weight_kg': 79.0, 'x': 1};
      final storedCopy = Map<String, dynamic>.from(stored);
      final nextCopy = Map<String, dynamic>.from(next);
      final out = withGoalChangeStamp(stored, next, _now);
      expect(stored, storedCopy);
      expect(next, nextCopy);
      expect(out, {...next, _k: _nowStamp});
      expect(identical(out, next), isFalse);
    });
  });

  group('service (real Hive, flag ON)', () {
    late Directory tempDir;
    final reports = <String>[];

    setUp(() async {
      tempDir = await setUpHiveForTests();
      await HiveService.instance.configBox.put(kGoalChangeStampFlag, true);
      addTearDown(() => HiveService.instance.configBox.delete(kGoalChangeStampFlag));
      setTestClockTo(_now);
      addTearDown(resetTestClock);
      reports.clear();
      ErrorTelemetry.debugOnRecordNonFatalForTests = (e, st, {required reason, extra}) => reports.add(reason);
      addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
    });

    tearDown(() async {
      ProfileWriteService.instance.debugFailNextGoalStamp = null;
      await tearDownHiveForTests(tempDir);
    });

    final svc = ProfileWriteService.instance;
    Map<String, dynamic> stored() =>
        Map<String, dynamic>.from(HiveService.instance.userBox.get('profile') as Map)..remove('updated_at');
    Future<void> seed(Map<String, dynamic> p) => HiveService.instance.userBox.put('profile', p);

    // The four doors, each writing `goal` over whatever is stored.
    final doors = <String, Future<void> Function(String goal)>{
      'updateProfile': (g) => svc.updateProfile({...stored(), 'primary_goal': g}),
      'patchProfile': (g) => svc.patchProfile({'primary_goal': g}),
      'patchProfileWith': (g) async {
        expect(await svc.patchProfileWith((_) => {'primary_goal': g}, stillOwner: () => true), isTrue);
      },
      'updateField': (g) => svc.updateField('primary_goal', g),
    };

    test('the flag is on in this group', () => expect(GoalChangeStampFlag.enabled, isTrue));

    for (final door in doors.entries) {
      test('${door.key}: a different goal stamps now; the map is the old map plus the one key', () async {
        final before = _p('lose_fat');
        await seed(before);
        await door.value('build_muscle');
        expect(stored(), {...before, 'primary_goal': 'build_muscle', _k: _nowStamp});
        expect(goalChangeDayKey(stored()), '2026-12-20');
      });

      test('${door.key}: the same goal keeps the stored stamp and adds nothing', () async {
        final before = _p('lose_fat', stamp: _old);
        await seed(before);
        await door.value('lose_fat');
        expect(stored(), before);
      });

      test('${door.key}: the same goal with no stored stamp writes no stamp', () async {
        final before = _p('lose_fat');
        await seed(before);
        await door.value('lose_fat');
        expect(stored(), before);
      });

      test('${door.key}: a first goal writes no stamp', () async {
        final before = <String, dynamic>{'id': 'u', 'email': 'e@example.com'};
        await seed(before);
        await door.value('lose_fat');
        expect(stored(), {...before, 'primary_goal': 'lose_fat'});
      });

      test('${door.key}: the legacy rename keeps the stored stamp', () async {
        final before = _p('strength', stamp: _old);
        await seed(before);
        await door.value('build_muscle');
        expect(stored(), {...before, 'primary_goal': 'build_muscle'});
      });
    }

    test('updateProfile with NO stored profile writes the caller\'s map (a first goal)', () async {
      await svc.updateProfile(_p('lose_fat'));
      expect(stored(), _p('lose_fat'));
    });

    test('updateProfile is a full replace: a fresh map without the stamp keeps the stored one', () async {
      await seed({..._p('lose_fat', stamp: _old), 'local_only': 1});
      await svc.updateProfile({'primary_goal': 'lose_fat', 'height_cm': 178});
      expect(stored(), {'primary_goal': 'lose_fat', 'height_cm': 178, _k: _old},
          reason: 'still a full replace: local_only is gone, the stamp is carried');
    });

    test('updateProfile: an older stamp in the caller\'s map loses to the stored one', () async {
      await seed(_p('lose_fat', stamp: _nowStamp));
      await svc.updateProfile(_p('lose_fat', stamp: _old));
      expect(stored()[_k], _nowStamp);
    });

    test('a patch that does not name the goal keeps the stamp', () async {
      await seed(_p('lose_fat', stamp: _old));
      await svc.patchProfile({'current_weight_kg': 79.5});
      expect(stored(), {..._p('lose_fat', stamp: _old), 'current_weight_kg': 79.5});
      await svc.updateField('current_weight_kg', 79.0);
      expect(stored()[_k], _old);
      // With the flag off a merge takes the caller's value for the key, so
      // this is the step that makes the test one of the rule (B-pass, E).
      await svc.patchProfile({'current_weight_kg': 78.5, _k: '2020-01-01T00:00:00.000Z'});
      expect(stored()[_k], _old, reason: 'no change of goal: the stored stamp beats a patch\'s own');
    });

    test('a goal-only patch over a garbage stamp replaces it', () async {
      await seed(_p('lose_fat', stamp: 'garbage'));
      await svc.patchProfile({'primary_goal': 'build_muscle'});
      expect(stored()[_k], _nowStamp);
    });

    test('a null patch and a refused owner write nothing', () async {
      final before = _p('lose_fat', stamp: _old);
      await seed(before);
      expect(await svc.patchProfileWith((_) => null, stillOwner: () => true), isFalse);
      expect(await svc.patchProfileWith((_) => {'primary_goal': 'build_muscle'}, stillOwner: () => false), isFalse);
      expect(HiveService.instance.userBox.get('profile'), before, reason: 'not even updated_at');
    });

    test('the build function of patchProfileWith decides on the lock-time goal', () async {
      await seed(_p('lose_fat'));
      await svc.patchProfileWith((current) {
        expect(isGoalChange(current, {'primary_goal': 'build_muscle'}), isTrue);
        return {'primary_goal': 'build_muscle'};
      }, stillOwner: () => true);
      expect(stored()[_k], _nowStamp);
    });

    test('a failing read of the stored profile is outside the belt: the write fails, one report, the caller\'s', () async {
      // B-pass finding 5. Where the read of the stored profile throws, the put
      // would throw too: the write must fail as it did before the stamp, and
      // be reported once by the method's own catch, not also by the belt.
      // What this pins is the report COUNT (a read moved inside the belt gives
      // two). The throw itself is the same with the flag off, by design: the
      // put fails on the same closed box.
      await seed(_p('lose_fat'));
      await HiveService.instance.userBox.close();
      await expectLater(svc.updateProfile(_p('build_muscle')), throwsA(anything));
      expect(reports, ['profile_write_service_update_profile']);
    });

    test('the belt: a failing stamp rule never fails the write (the caller\'s map lands, one report)', () async {
      await seed(_p('lose_fat'));
      svc.debugFailNextGoalStamp = StateError('injected');
      await svc.patchProfile({'primary_goal': 'build_muscle'});
      expect(stored(), _p('build_muscle'), reason: 'written without a stamp');
      expect(reports, ['profile_write_service_goal_stamp']);
      expect(svc.debugFailNextGoalStamp, isNull, reason: 'the seam clears itself');
      // The next write is stamped again.
      await svc.patchProfile({'primary_goal': 'lose_fat'});
      expect(stored()[_k], _nowStamp);
    });

    test('the stamp uses the app clock (nowWall), not the machine clock', () async {
      await seed(_p('lose_fat'));
      setTestClockTo(DateTime.utc(2031, 3, 4, 5, 6, 7));
      await svc.patchProfile({'primary_goal': 'build_muscle'});
      expect(stored()[_k], '2031-03-04T05:06:07.000Z');
    });
  });

  group('reader', () {
    String? day(Object? stamp) => goalChangeDayKey({_k: stamp});

    test('a UTC stamp is read as its IST day, at the 18:30 UTC boundary', () {
      expect(day('2026-12-19T19:00:00.000Z'), '2026-12-20');
      expect(day('2026-12-19T18:30:00.000Z'), '2026-12-20');
      expect(day('2026-12-19T18:29:59.999Z'), '2026-12-19');
      expect(day('2026-12-31T18:30:00.000Z'), '2027-01-01');
    });

    test('an offset stamp is read by its instant', () {
      expect(day('2026-12-20T00:15:00.000+05:30'), '2026-12-20');
      expect(day('2026-12-19T11:00:00.000-08:00'), '2026-12-20', reason: '19:00 UTC');
    });

    test('a stamp with no zone is the reading phone\'s local time', () {
      // Hand-written, not the reader's arithmetic: 23:45 local is before
      // midnight IST only on a machine more than 5 h 15 min ahead of UTC.
      final offset = DateTime(2026, 12, 19, 23, 45).timeZoneOffset;
      final want = offset > const Duration(hours: 5, minutes: 15) ? '2026-12-19' : '2026-12-20';
      expect(day('2026-12-19T23:45:00.000'), want, reason: 'machine offset $offset');
    });

    test('a date and time separated by a space is read like the T form', () {
      // What the SDK does with the form, pinned so the rule does not rest on memory of it.
      expect(DateTime.tryParse('2026-12-19 19:00:00.000Z'), DateTime.utc(2026, 12, 19, 19));
      expect(day('2026-12-19 19:00:00.000Z'), '2026-12-20');
    });

    test('refused: missing, not a string, empty, garbage, a bare date', () {
      expect(goalChangeDayKey(null), isNull);
      expect(goalChangeDayKey(<dynamic, dynamic>{}), isNull);
      for (final bad in <Object?>[null, '', 5, true, 'garbage', 'not-a-timestamp', '2026-12-19', '20261219']) {
        expect(day(bad), isNull, reason: '$bad');
      }
      // The bare date DOES parse (as local midnight): it is refused by the rule, not by the parser.
      expect(DateTime.tryParse('2026-12-19'), isNotNull);
    });

    test('total: an instant outside the years 1 to 9998 is unreadable, never a throw or a five-digit year', () {
      // B-pass finding 6. What the SDK and the IST helper do without the
      // bound, pinned so the rule does not rest on memory of it.
      final limit = DateTime.tryParse('+275760-09-13T00:00:00.000Z');
      expect(limit, isNotNull, reason: 'the last instant a DateTime holds parses');
      expect(() => istDateStr(limit!), throwsA(anything));
      expect(istDateStr(DateTime.utc(9999, 12, 31, 18, 30)), '10000-01-01');

      expect(day('+275760-09-13T00:00:00.000Z'), isNull);
      expect(day('9999-12-31T18:30:00.000Z'), isNull);
      expect(day('9999-01-01T00:00:00.000Z'), isNull);
      expect(day('9998-12-31T23:59:59.000Z'), '9999-01-01', reason: 'the last readable year');
      expect(day('0001-01-01T00:00:00.000Z'), '0001-01-01', reason: 'the first readable year');
      expect(day('0000-12-31T12:00:00.000Z'), isNull);
      expect(day('-000001-06-01T00:00:00.000Z'), isNull);
    });

    test('the year bound is on the UTC instant, not on the reading phone\'s calendar', () {
      // A stamp with no zone, 02:00 local on 1 January 9999. By hand from the
      // machine's offset: more than 2 h ahead of UTC, the instant is still in
      // 9998 (readable; its IST day is 1 January 9999 up to 7 h 30 min ahead);
      // otherwise the instant is in 9999 and the stamp is unreadable.
      final offset = DateTime(9999, 1, 1, 2).timeZoneOffset;
      final String? want;
      if (offset <= const Duration(hours: 2)) {
        want = null;
      } else if (offset <= const Duration(hours: 7, minutes: 30)) {
        want = '9999-01-01';
      } else {
        want = '9998-12-31';
      }
      expect(day('9999-01-01T02:00:00.000'), want, reason: 'machine offset $offset');
    });

    test('a day after today is returned as it is (the caller decides)', () {
      expect(day('2031-01-01T00:00:00.000Z'), '2031-01-01');
    });
  });

  group('names (source scans, presence only)', () {
    Iterable<File> libDart() => Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    String rel(File f) => f.path.replaceAll('\\', '/');

    test('the files that name the stamp key are exactly the allow-list', () {
      final hits = <String>[
        for (final f in libDart())
          if (RegExp(r'''['"]goal_changed_at['"]|\bkGoalChangedAtKey\b''')
              .hasMatch(readSourceFileStripped(f.path)))
            rel(f),
      ]..sort();
      expect(hits, [
        'lib/features/ai_coach/repositories/ai_coach_repository.dart', // the snapshot's null placeholder
        'lib/features/ai_coach/services/ai_snapshot_builder.dart', // the snapshot reader (flag-off body)
        'lib/features/ai_coach/services/tool_dispatcher.dart', // the coach tool's flag-off branch
        'lib/features/profile/services/goal_change_stamp.dart', // the rule
      ]);
    });

    test('the flag is read by exactly these product files, plus the debug-only dev panel', () {
      const devPanel = 'lib/features/dev/dev_panel_screen.dart';
      final reads = <String, int>{};
      for (final f in libDart()) {
        final n = RegExp(r'\bGoalChangeStampFlag\.enabled\b').allMatches(readSourceFileStripped(f.path)).length;
        if (n > 0) reads[rel(f)] = n;
      }
      expect(reads.remove(devPanel), greaterThan(0), reason: 'the row, the button label and the toggle');
      expect(reads, {
        'lib/core/services/auth_session_bootstrapper.dart': 1, // AS6d-2: the first sign-in
        'lib/core/services/sync/sync_profile.dart': 2, // AS6d-2: the push and the reload
        'lib/features/ai_coach/services/ai_snapshot_builder.dart': 1,
        'lib/features/ai_coach/services/tool_dispatcher.dart': 1,
        // AS4a-4: the calorie card needs the day the goal last changed.
        'lib/features/profile/services/burn_correction_flag.dart': 1,
        'lib/features/profile/services/profile_write_service.dart': 1,
      });
    });

    // The two merges and the push take the flag as it is, on every path.
    test('AS6d-2: nothing else decides whether the stamp syncs', () {
      String src(String path) => readSourceFileStripped(path).replaceAll(RegExp(r'\s+'), ' ');
      expect(src('lib/core/services/auth_session_bootstrapper.dart'), contains('goalStampOn: GoalChangeStampFlag.enabled, );'));
      final sync = src('lib/core/services/sync/sync_profile.dart');
      expect(sync, contains('mergeGoalStamp(existingMap, merged, nowWall(), stampOn: GoalChangeStampFlag.enabled);'));
      expect(sync, contains('if (GoalChangeStampFlag.enabled) ...goalStampPushEntry(p, nowWall()),'));
    });

    test('the flag key literal lives in the rule file only', () {
      final hits = <String>[
        for (final f in libDart())
          if (readSourceFileStripped(f.path).contains("'enable_goal_change_stamp'")) rel(f),
      ];
      expect(hits, ['lib/features/profile/services/goal_change_stamp.dart']);
    });

    test('the rule file does not read the clock or the box itself', () {
      final src = readSourceFileStripped('lib/features/profile/services/goal_change_stamp.dart');
      for (final banned in ['DateTime.now', 'nowWall', 'istNow', 'HiveService', 'configBox']) {
        expect(src.contains(banned), isFalse, reason: banned);
      }
    });
  });
}
