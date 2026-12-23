// AS4a-3: a burn correction from the tap to the other phone and back, on real
// Hive, the real push and the real restore. Plan
// docs/plans/athlete-state-as4a3-burn-correction-input.md, D3, D4.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/burn_correction.dart';
import 'package:icanbefitter/features/profile/services/goal_change_patch.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';

import '../helpers/hive_test_setup.dart';
import '../sync/sync_domain_skip_harness.dart';

const _basis = 'desk_job|light|mifflin';

/// 26 years old on every day of the year the test runs in. Formula: 2,126.
Map<String, dynamic> _answers([Map<String, dynamic> more = const {}]) => {
      'current_weight_kg': 70.0,
      'height_cm': 175.0,
      'date_of_birth': '${DateTime.now().year - 26}-01-01',
      'gender': 'male',
      'primary_goal': 'general_fitness',
      'lifestyle_activity': 'desk_job',
      'days_per_week': 3,
      'pace_preference': 'balanced',
      ...more,
    };

void main() {
  final h = SyncHarness();
  setUp(h.setUp);
  tearDown(h.tearDown);

  Map<String, dynamic> stored() => Map<String, dynamic>.from(
      HiveService.instance.userBox.get('profile') as Map? ?? const {});
  Future<void> store(Map<String, dynamic> p) =>
      HiveService.instance.userBox.put('profile', p);

  /// The answers with their targets, as Edit Profile leaves them.
  Future<void> seed([Map<String, dynamic> more = const {}]) {
    final p = _answers(more);
    return store({...p, ...recomputeDerivedTargets(p, now: DateTime.now())!});
  }

  ProviderContainer container() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  Future<BurnCorrectionWrite> accept(int pct,
          {String? basis, int? expected, ProviderContainer? on}) async =>
      (await (on ?? container()).read(userProfileProvider.notifier)
              .setBurnCorrection(pct,
                  basis: basis, expected: expected, stillOwner: () => true))
          .outcome;

  /// The profile row as the cloud holds it after a push of the stored profile.
  Future<Map<String, dynamic>> pushed() async {
    h.server.clear();
    await SyncService.instance.syncProfileNow(kTestUserId);
    return h.server.writesTo('user_profile').single.rows.single;
  }

  Future<void> restore(Map<String, dynamic> cloud) =>
      SyncService.instance.restoreUserProfileForTest(kTestUserId,
          preFetched: [cloud], preFetchedUsers: const []);

  List<Object?> pack() => [
        for (final k in [
          'burn_correction_pct', 'tdee', 'daily_calories', 'protein_grams', //
          'carb_grams', 'carbs_grams', 'fat_grams',
        ])
          stored()[k],
      ];

  test('accept, push, a new phone, back to the formula, and that phone again',
      () async {
    await seed();
    final formula = pack().skip(1).toList();
    expect(formula, [2126, 2126, 112, 287, 287, 59]);
    final c = container();
    expect(await accept(-8, on: c), BurnCorrectionWrite.written);
    expect(pack(), [-8, 1956, 1956, 112, 256, 256, 54]);
    expect(stored()['burn_correction_basis'], _basis);
    expect(stored()[kTargetsBasisWeightKey], 70.0);
    // What the screens watch holds the same.
    expect(c.read(userProfileProvider)['daily_calories'], 1956);

    final row = await pushed();
    expect((row['burn_correction_pct'], row['burn_correction_basis']),
        (-8, _basis));
    expect((row['tdee'], row['daily_calories']), (1956, 1956));

    // A new phone.
    await store({});
    await restore(row);
    expect(pack(), [-8, 1956, 1956, 112, 256, 256, 54]);

    expect(await accept(0, expected: -8), BurnCorrectionWrite.written);
    expect(pack(), [0, ...formula]);
    final zero = await pushed();
    expect(zero['burn_correction_pct'], 0,
        reason: 'a null would leave the -8 in the cloud');
    // The first phone still has the -8.
    await store({..._answers(), ...await _corrected(-8)});
    await restore({...row, ...zero});
    expect(pack(), [0, ...formula]);
  });

  test('without a correction the push and the profile are what they were',
      () async {
    await seed();
    final before = stored();
    final row = await pushed();
    expect(row.keys.where((k) => k.startsWith('burn_')), isEmpty);
    await restore(row);
    expect(stored()..remove('updated_at'),
        {...before, 'id': kTestUserId}..remove('updated_at'));
    // A cloud 0 on a phone that never had the key: kept, nothing recomputed.
    await store({...stored(), 'daily_calories': 2222}); // the healer's lock
    await restore({...row, 'burn_correction_pct': 0, 'daily_calories': 2222});
    expect(stored()['burn_correction_pct'], 0);
    expect(stored()['daily_calories'], 2222);
  });

  group('the cloud has the pair and other calories', () {
    // A device that does not know the correction worked out the formula's.
    Future<Map<String, dynamic>> mixed() async {
      await seed();
      await accept(-8);
      return {
        ...await pushed(),
        'tdee': 2126, 'daily_calories': 2126, 'protein_grams': 112, //
        'carbs_grams': 287, 'fat_grams': 59,
      };
    }

    test('the phone keeps its numbers, on every start', () async {
      final cloud = await mixed();
      final before = pack();
      for (var start = 0; start < 2; start++) {
        await restore(cloud);
        expect(pack(), before);
      }
      expect((await pushed())['daily_calories'], 1956,
          reason: 'its next write brings the cloud right');
    });

    test('not with the recompute switched off', () async {
      final cloud = await mixed();
      await HiveService.instance.configBox
          // ignore: invalid_use_of_visible_for_testing_member
          .put(SyncService.kDisableProfileTargetRecomputeKey, true);
      await restore(cloud);
      expect(stored()['daily_calories'], 2126);
      await restore({...cloud, 'current_weight_kg': 60.0});
      expect(stored()['daily_calories'], 2126, reason: 'an answer changed');
    });

    test('an answer changed there too: worked out anew, with the correction',
        () async {
      final cloud = await mixed();
      await restore({...cloud, 'current_weight_kg': 60.0});
      expect(stored()['tdee'], 1830); // (1519 * 1.375 - 100) * 0.92 = 1829.535
    });

    test('the server wrote another job answer: the formula for it, and the '
        'pair waits', () async {
      final cloud = await mixed();
      await restore({...cloud, 'lifestyle_activity': 'lightly_active'});
      expect(pack().take(3), [-8, 2409, 2409]);
      await restore({...cloud, 'daily_calories': 2409});
      expect(pack().take(3), [-8, 1956, 1956]);
    });
  });

  test('an accept the cloud never got: it stays unless the cloud has a pair of '
      'its own', () async {
    Future<Map<String, dynamic>> offline() async {
      await seed();
      final old = await pushed(); // the calories of the formula
      expect(await accept(-8), BurnCorrectionWrite.written);
      return old;
    }

    final row = await offline();
    await restore({...row, 'burn_correction_pct': null});
    expect(pack().take(3), [-8, 1956, 1956]);
    await restore({...await offline(), 'burn_correction_pct': 0});
    expect(pack().take(3), [0, 2126, 2126]);
    await restore({
      ...await offline(),
      'burn_correction_pct': 8,
      'burn_correction_basis': _basis,
    });
    expect(pack().take(3), [8, 2296, 2296]);
  });

  test('every other writer of the targets keeps it', () async {
    await seed();
    await accept(-8);
    final c = container();
    final n = c.read(userProfileProvider.notifier);
    // Edit Profile: the goal, then the days.
    await n.updateProfile({'primary_goal': 'build_muscle'});
    await n.recalculateTargets();
    expect(pack().take(3), [-8, 1956, 2341]); // + 70 * 0.005 * 1100
    await n.updateProfile({'days_per_week': 4});
    await n.recalculateTargets();
    expect(pack().take(3), [-8, 1956, 2341]);
    // The coach's goal switch: the patch it writes under the profile lock.
    expect(
        await ProfileWriteService.instance.patchProfileWith(
            (now) => goalChange(now,
                    newGoal: 'general_fitness',
                    now: DateTime.now(),
                    bodyFatCalcDisabled: false)
                .patch,
            stillOwner: () => true),
        isTrue);
    expect(pack().take(3), [-8, 1956, 1956]);
    // A weigh-in past the band: 70 to 66 kg, the formula's burn and 8% less.
    final r = await c.read(weightLogNotifierProvider.notifier).logWeight(66);
    expect((r.wrote, r.targetsMoved), (true, true));
    expect(stored()[kTargetsBasisWeightKey], isNot(70.0));
    // Learned at 3 days: 8% under the formula of that level.
    final at3 = {...stored(), 'burn_correction_pct': 0, 'days_per_week': 3};
    final formula = recomputeDerivedTargets(at3, now: DateTime.now())!['tdee'];
    expect(stored()['burn_correction_pct'], -8);
    expect(stored()['tdee'], lessThan(1956));
    expect((stored()['tdee'] as num) / (formula as num), closeTo(0.92, 0.001));
  });

  test('a pair handed back is stored word for word', () async {
    await seed();
    const other = 'desk_job|moderate|mifflin';
    expect(await accept(-8, basis: other), BurnCorrectionWrite.written);
    expect(stored()['burn_correction_basis'], other);
    expect(stored()['tdee'], 2217); // 2409.45 * 0.92 = 2216.694
  });

  test('expected, twice in one stretch, and another user', () async {
    await seed();
    final n = container().read(userProfileProvider.notifier);
    final both = await Future.wait([
      n.setBurnCorrection(-8, expected: 0, stillOwner: () => true),
      n.setBurnCorrection(5, expected: 0, stillOwner: () => true),
    ]);
    expect([for (final r in both) r.outcome],
        [BurnCorrectionWrite.written, BurnCorrectionWrite.changedSince]);
    expect(stored()['burn_correction_pct'], -8);
    expect(await accept(-8, expected: 0), BurnCorrectionWrite.unchanged,
        reason: 'the state the caller wants');
    expect(await accept(21), BurnCorrectionWrite.refused);
    final before = stored();
    final gone =
        await n.setBurnCorrection(5, stillOwner: () => false);
    expect(gone, (outcome: BurnCorrectionWrite.otherUser, change: null));
    expect(stored(), before);
    // A pair that rests is still the stored one.
    await store({...stored(), 'lifestyle_activity': 'lightly_active'});
    expect(await accept(3, expected: 0), BurnCorrectionWrite.changedSince);
    expect(await accept(3, expected: -8), BurnCorrectionWrite.written);
  });

  test('a target of that day in the history, one entry for a day', () async {
    await seed();
    await ProfileWriteService.instance.updateField('city', 'Pune');
    List<Object?> days() => [
          for (final e in HiveService.instance.userBox.get('target_history')
              as List)
            (e as Map)['calories'],
        ];
    expect(days(), [2126]);
    await accept(-8);
    expect(days(), [1956]);
    await accept(0);
    expect(days(), [2126]);
  });

  test('the coach is not told of it', () async {
    await seed();
    await accept(-8);
    final snapshot = AiSnapshotBuilder.instance.buildAiContext();
    expect('$snapshot', contains('1956'));
    expect('$snapshot', isNot(contains('burn_correction')));
  });
}

/// The targets of [_answers] with [pct] accepted.
Future<Map<String, dynamic>> _corrected(int pct) async {
  final p = _answers();
  final at = {...p, ...recomputeDerivedTargets(p, now: DateTime.now())!};
  return {
    ...at,
    ...burnCorrectionPatch(at, pct,
            now: DateTime.now(), bodyFatCalcDisabled: false)!
        .patch,
  };
}
