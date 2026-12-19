// AS1b2 (OI-306, device half; diagnose `6d2f9b`): with the flag OFF the app
// writes and reads exactly what it did before the goal-change stamp existed.
// Plan `docs/plans/athlete-state-as1b2.md` (T0; design principle 6: a
// prompt-visible change ships off, with the old path kept until the flip).
//
// Every expectation is a literal built the OLD way in this file (a copy of the
// caller's map for a full replace, `{...stored, ...patch}` for a merge), never
// the code under test.
//
// The coach tool's flag-off cases need its planner harness and live in
// `goal_target_weight_two_doors_behavioral_test.dart` (group "goal-change
// stamp, flag OFF"); the snapshot reader's are the three long-standing cases of
// `test/ai_coach/closeout_snapshot_keys_test.dart` plus the one here.
//
// The flip commit DELETES this file with the flag.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp_flag.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';

import '../helpers/hive_test_setup.dart';

const _k = kGoalChangedAtKey;
const _old = '2026-11-01T06:00:00.000Z';

void main() {
  test('no Hive at all (a pure unit test): the flag reads OFF', () {
    // Runs first, before any setUp of the groups below opens a box.
    expect(GoalChangeStampFlag.enabled, isFalse);
  });

  // Every stored value that must read OFF. `null` = the key is absent.
  const offValues = <Object?>[null, false, 'true', 1, 'yes'];

  for (final value in offValues) {
    group('flag stored as ${value == null ? 'absent' : '$value (${value.runtimeType})'}', () {
      late Directory tempDir;

      setUp(() async {
        tempDir = await setUpHiveForTests();
        if (value != null) {
          await HiveService.instance.configBox.put(kGoalChangeStampFlag, value);
        }
        // A fixed clock, so a stamp written by mistake would be recognisable.
        setTestClockTo(DateTime.utc(2026, 12, 19, 19));
        addTearDown(resetTestClock);
      });

      tearDown(() async {
        await tearDownHiveForTests(tempDir);
      });

      final svc = ProfileWriteService.instance;
      Map<String, dynamic> stored() =>
          Map<String, dynamic>.from(HiveService.instance.userBox.get('profile') as Map)..remove('updated_at');
      Future<void> seed(Map<String, dynamic> p) => HiveService.instance.userBox.put('profile', p);

      test('it reads OFF', () => expect(GoalChangeStampFlag.enabled, isFalse));

      test('a goal change through each door writes no stamp', () async {
        final before = <String, dynamic>{'primary_goal': 'lose_fat', 'current_weight_kg': 80.0};
        final after = <String, dynamic>{...before, 'primary_goal': 'build_muscle'};

        await seed(before);
        await svc.updateProfile({...before, 'primary_goal': 'build_muscle'});
        expect(stored(), after);

        await seed(before);
        await svc.patchProfile({'primary_goal': 'build_muscle'});
        expect(stored(), after);

        await seed(before);
        expect(await svc.patchProfileWith((_) => {'primary_goal': 'build_muscle'}, stillOwner: () => true), isTrue);
        expect(stored(), after);

        await seed(before);
        await svc.updateField('primary_goal', 'build_muscle');
        expect(stored(), after);
      });

      test('updateProfile is a plain full replace: a stored stamp the caller did not send is gone', () async {
        await seed({'primary_goal': 'lose_fat', _k: _old, 'local_only': 1});
        await svc.updateProfile({'primary_goal': 'lose_fat', 'height_cm': 178});
        expect(stored(), {'primary_goal': 'lose_fat', 'height_cm': 178});
      });

      test('whatever a caller sends under the key is stored as sent', () async {
        for (final sent in <Object?>[_old, null, '', 5]) {
          await seed({'primary_goal': 'lose_fat', _k: 'stored'});
          await svc.updateProfile({'primary_goal': 'build_muscle', _k: sent});
          expect(stored(), {'primary_goal': 'build_muscle', _k: sent}, reason: 'updateProfile $sent');

          await seed({'primary_goal': 'lose_fat', _k: 'stored'});
          await svc.patchProfile({'primary_goal': 'build_muscle', _k: sent});
          expect(stored(), {'primary_goal': 'build_muscle', _k: sent}, reason: 'patchProfile $sent');
        }
      });

      test('a merge keeps a stored stamp, as a merge always did', () async {
        await seed({'primary_goal': 'lose_fat', _k: _old});
        await svc.patchProfile({'primary_goal': 'build_muscle', 'current_weight_kg': 79.0});
        expect(stored(), {'primary_goal': 'build_muscle', _k: _old, 'current_weight_kg': 79.0});
      });

      test('the stored map keeps the caller\'s key order', () async {
        await svc.updateProfile({'b': 1, 'primary_goal': 'lose_fat', 'a': 2});
        expect(stored().keys.toList(), ['b', 'primary_goal', 'a']);
      });

      test('the coach snapshot hands over the raw stored string', () async {
        await seed({'primary_goal': 'lose_fat', _k: '2026-04-22T19:00:00.000Z'});
        expect(AiCoachRepository.instance.buildAiContext()['goal_changed_at'], '2026-04-22T19:00:00.000Z');
      });
    });
  }
}
