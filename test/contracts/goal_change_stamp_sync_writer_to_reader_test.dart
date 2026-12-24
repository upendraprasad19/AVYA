// AS6d-2 (OI-306, the sync half): the day the goal last changed goes from the
// phone that changed it to the cloud and to another phone, on real Hive, the
// real push and the real reload. SoT concept `goal_change_stamp`. Plan
// docs/plans/athlete-state-as6d2-goal-stamp-sync.md.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp_flag.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';

import '../helpers/hive_test_setup.dart';
import '../sync/sync_domain_skip_harness.dart';

const _k = kGoalChangedAtKey;
const _t0 = '2026-11-01T06:00:00.000Z';

/// What the cloud makes of a stored instant.
String _cloudForm(String z) => z
    .replaceFirst(RegExp(r'\.000Z$'), '+00:00')
    .replaceFirst(RegExp(r'Z$'), '+00:00');

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    await GoalChangeStampFlag.debugSet(true);
    setTestClockTo(DateTime.utc(2026, 12, 19, 19));
    addTearDown(resetTestClock);
  });
  tearDown(h.tearDown);

  Map<String, dynamic> stored() => Map<String, dynamic>.from(
      HiveService.instance.userBox.get('profile') as Map? ?? const {});
  Future<void> store(Map<String, dynamic> p) =>
      HiveService.instance.userBox.put('profile', p);
  Map<String, dynamic> profile(String goal, [Object? at]) => {
        'primary_goal': goal,
        'current_weight_kg': 80.0,
        if (at != null) _k: at,
      };

  Future<Map<String, dynamic>> pushed() async {
    h.server.clear();
    await SyncService.instance.syncProfileNow(kTestUserId);
    return h.server.writesTo('user_profile').single.rows.single;
  }

  /// Reloads [cloud] and returns how often the profile was written.
  Future<int> reload(Map<String, dynamic> cloud) async {
    var writes = 0;
    final sub = HiveService.instance.userBox
        .watch(key: 'profile')
        .listen((_) => writes++);
    await SyncService.instance.restoreUserProfileForTest(kTestUserId,
        preFetched: [cloud], preFetchedUsers: const <String, dynamic>{});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await sub.cancel();
    return writes;
  }

  test('changed on one phone, known on the next, and back: one instant',
      () async {
    await store(profile('lose_fat', _t0));
    await ProfileWriteService.instance
        .updateField('primary_goal', 'build_muscle');
    const changed = '2026-12-19T19:00:00.000Z';
    final row = await pushed();
    expect((row['primary_goal'], row[_k]), ('build_muscle', changed));

    final cloud = {...row, _k: _cloudForm(changed)};
    setTestClockTo(DateTime.utc(2026, 12, 25));
    // A new phone, and the other one that still has the old goal.
    for (final old in [
      <String, dynamic>{},
      profile('lose_fat'),
      profile('lose_fat', _t0),
      profile('build_muscle', _t0),
    ]) {
      await store(old);
      expect(await reload(cloud), 1, reason: '$old');
      expect((stored()['primary_goal'], stored()[_k]),
          ('build_muscle', changed),
          reason: 'the day of the change, not of the reload: $old');
      expect(goalChangeDayKey(stored()), '2026-12-20');
      expect(await reload(cloud), 0, reason: 'nothing new at the next start');
      expect((await pushed())[_k], changed);
    }
  });

  test('microseconds, as the cloud writes them', () async {
    await store(profile('lose_fat'));
    final cloud = {
      ...profile('lose_fat'),
      _k: '2026-12-01T10:00:00.123456+00:00',
    };
    expect(await reload(cloud), 1);
    expect(stored()[_k], '2026-12-01T10:00:00.123456Z');
    expect(await reload(cloud), 0);
  });

  test('a cloud with an older stamp, none, or one of a wrong clock: the '
      'phone keeps its own, and writes nothing', () async {
    for (final theirs in [
      '2026-10-01T00:00:00+00:00', null, '2027-12-19T00:00:00+00:00', //
    ]) {
      await store({...profile('lose_fat', _t0), 'id': kTestUserId});
      expect(await reload({...profile('lose_fat'), _k: theirs}), 0,
          reason: '$theirs');
      expect(stored()[_k], _t0);
    }
  });

  test('another goal in the cloud and no later stamp: the time of the reload '
      '(the app that changed it did not know the stamp)', () async {
    for (final theirs in [null, _cloudForm(_t0)]) {
      await store(profile('lose_fat', _t0));
      await reload({...profile('build_muscle'), _k: theirs});
      expect(stored()[_k], '2026-12-19T19:00:00.000Z', reason: '$theirs');
    }
  });

  test('what is sent: an instant with a zone, in UTC, not after tomorrow',
      () async {
    for (final (at, sent) in [
      (_t0, _t0),
      ('2026-12-01T01:00:00+05:30', '2026-11-30T19:30:00.000Z'),
      ('2026-12-20T19:00:00Z', '2026-12-20T19:00:00.000Z'),
      ('2026-12-20T19:00:01Z', null), // a wrong clock
      ('2027-12-01T00:00:00.000Z', null),
      ('2026-12-01T10:00:00.000', null), // the coach's old line
      ('2026-12-01', null),
      // Out of range: Dart counts on, Postgres would refuse the whole profile.
      ('2026-11-31T00:00:00Z', '2026-12-01T00:00:00.000Z'),
      ('20 days agoZ', null),
      ('9999-01-01T00:00:00Z', null),
      ('', null),
      (5, null),
      (null, null),
    ]) {
      await store(profile('lose_fat', at));
      final row = await pushed();
      expect(row[_k], sent, reason: '$at');
      expect(row.containsKey(_k), sent != null, reason: '$at');
      expect(row['primary_goal'], 'lose_fat', reason: 'the rest goes');
    }
  });

  test('the flag off: nothing sent, nothing taken, nothing for the coach',
      () async {
    await GoalChangeStampFlag.debugSet(false);
    await store(profile('lose_fat', _t0));
    expect((await pushed()).containsKey(_k), isFalse);

    for (final goal in ['lose_fat', 'build_muscle']) {
      await store({...profile('lose_fat'), 'id': kTestUserId});
      final cloud = {...profile(goal), _k: '2026-12-18T04:30:00+00:00'};
      expect(await reload(cloud), goal == 'lose_fat' ? 0 : 1);
      expect(stored()..remove('updated_at'),
          {...profile(goal), 'id': kTestUserId});
      expect(AiCoachRepository.instance.buildAiContext()[_k], isNull);
    }
    // The coach's old line wrote one without a zone: it stays.
    await store(profile('lose_fat', '2026-12-01T10:00:00.000'));
    await reload({...profile('lose_fat'), _k: '2026-12-18T04:30:00+00:00'});
    expect(stored()[_k], '2026-12-01T10:00:00.000');
  });
}
