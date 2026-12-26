@Timeout(Duration(minutes: 5))
library;

// test/contracts/community_pull_own_rows_behavioral_test.dart
//
// OI-568 (diagnose ac8d4a, docs/plans/community-pull-own-rows.md): the community
// pull no longer copies the signed-in user's own approved food and exercise into
// the device-wide foodBox / exerciseBox. Own-only access rules mean the pull only
// ever reads the caller's own approved rows, so it fetched nothing the user did
// not already hold in customBox, and the copy was visible to the next account on
// the device.
//
// The REAL SyncService runs against the stub server of the legacy-restore tests
// (`SyncStubServer.pagedTables`, which models the `approved` filters). Every
// assertion on a box reads the RAW keys: step 3's read filter hides a pulled
// FOOD at `FoodRepository`, so a repository-level assertion could not see the food
// half of "remove the early return".
//
// Mutants (each reddens a test below; the diagnose records the run): remove the
// early return; invert the polarity; read another key; the SyncFlags getter's
// catch returns false.
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _switch = 'disable_community_pull_removal';
const _at = '2026-09-01T10:00:00+00:00';

Map<String, dynamic> _approvedFood(String id) => {
      'id': id,
      'user_id': kTestUserId,
      'name': 'Pulled Food $id',
      'calories_per_100g': 120,
      'approved': true,
      'created_at': _at,
    };

Map<String, dynamic> _approvedExercise(String id) => {
      'id': id,
      'user_id': kTestUserId,
      'name': 'Pulled Move $id',
      'logging_type': 'weight_reps',
      'equipment_needed': ['Cable Machine'],
      'approved_for_library': true,
      'created_at': _at,
    };

const _foodId = '00000000-0000-4000-8000-0000000000f1';
const _exerciseId = '00000000-0000-4000-8000-0000000000e1';

void main() {
  late SyncHarness h;
  setUp(() async {
    h = SyncHarness();
    await h.setUp();
    // The account's own approved rows, exactly what own-only RLS lets it read.
    h.server.pagedTables['user_custom_foods'] = [_approvedFood(_foodId)];
    h.server.pagedTables['user_custom_exercises'] = [_approvedExercise(_exerciseId)];
    // Bundled rows that must be untouched by the pull.
    await HiveService.instance.foodBox
        .put('F1', {'id': 'F1', 'name': 'Bundled F1', 'source': 'icanbefitter_seed'});
    await HiveService.instance.exerciseBox
        .put('E1', {'id': 'E1', 'name': 'Bundled E1', 'source': 'free-exercise-db'});
  });
  tearDown(() async {
    final unmodelled = List<String>.of(h.server.pagedErrors);
    await h.tearDown();
    expect(unmodelled, isEmpty);
  });

  List<StubRequest> gets(String table) => h.server.requests
      .where((r) => r.method == 'GET' && r.table == table)
      .toList();

  Set<dynamic> foodKeys() => HiveService.instance.foodBox.keys.toSet();
  Set<dynamic> exerciseKeys() => HiveService.instance.exerciseBox.keys.toSet();

  test('DEFAULT: the pull makes no request, writes neither box and stamps nothing',
      () async {
    await SyncService.instance.syncCommunityItems();

    expect(gets('user_custom_foods'), isEmpty);
    expect(gets('user_custom_exercises'), isEmpty);
    expect(foodKeys(), {'F1'}, reason: 'no pulled food in the shared box');
    expect(exerciseKeys(), {'E1'}, reason: 'no pulled exercise in the shared box');
    expect(HiveService.instance.syncBox.get('last_community_sync'), isNull);
  });

  test('the shared pool holds no row of the account after the pull, which is all '
      'another account on the device could read (no real sign-out in this '
      'harness)', () async {
    // The pull is account-agnostic and the boxes are shared, so the whole
    // two-account claim is "after the pull the shared pool holds none of the
    // account's rows" (the harness has no real sign-out).
    await SyncService.instance.syncCommunityItems();

    final exercises = ExerciseRepository.instance.getAll();
    expect(exercises.map((e) => e['id']), ['E1']);
    expect(exercises.where((e) => e['user_id'] != null), isEmpty);
    expect(ExerciseRepository.instance.getById(_exerciseId), isNull);
    expect(
        HiveService.instance.foodBox.values
            .whereType<Map>()
            .where(FoodRepository.isAccountOwnedRow),
        isEmpty,
        reason: 'raw foodBox, not the repository: its filter would hide a leak');
  });

  test('an explicit false (or any non-true) value keeps the removal ON', () async {
    await HiveService.instance.configBox.put(_switch, false);
    expect(SyncFlags.communityPullRemovedEnabled, isTrue);

    await SyncService.instance.syncCommunityItems();

    expect(gets('user_custom_foods'), isEmpty);
    expect(exerciseKeys(), {'E1'});
  });

  test('an unreadable configBox keeps the removal ON (zero requests)', () async {
    await Hive.box('configBox').close();
    try {
      expect(SyncFlags.communityPullRemovedEnabled, isTrue);
      await SyncService.instance.syncCommunityItems();
    } finally {
      await Hive.openBox('configBox');
    }

    expect(gets('user_custom_foods'), isEmpty);
    expect(gets('user_custom_exercises'), isEmpty);
    expect(foodKeys(), {'F1'});
    expect(exerciseKeys(), {'E1'});
  });

  test('SOURCE PIN: the getter\'s catch returns true (a release build has no debug-only '
      'direction: tests run in debug, so a kDebugMode-style catch would pass them)', () {
    final src = File('lib/core/services/sync_flags.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
        .replaceAll(RegExp(r'//.*'), '');
    final start = src.indexOf('static bool get communityPullRemovedEnabled');
    expect(start, greaterThan(-1));
    final body = src.substring(start, src.indexOf('static bool get', start + 10));
    expect(body, contains("disable_community_pull_removal"));
    expect(RegExp(r'catch \(_\) \{\s*return true;\s*\}').hasMatch(body), isTrue);
    expect(RegExp(r"get\('disable_community_pull_removal'\)\s*!=\s*true").hasMatch(body),
        isTrue,
        reason: 'opt-out polarity, like every sibling switch');
  });

  test('KILL SWITCH ON: the old pull runs verbatim; the food stays hidden by the '
      'read filter, the exercise leak is back (pinned so it cannot change '
      'silently)', () async {
    await HiveService.instance.configBox.put(_switch, true);

    await SyncService.instance.syncCommunityItems();

    expect(gets('user_custom_foods'), isNotEmpty);
    expect(gets('user_custom_exercises'), isNotEmpty);
    expect(foodKeys(), containsAll(['F1', _foodId]));
    expect(exerciseKeys(), containsAll(['E1', _exerciseId]));
    expect(HiveService.instance.syncBox.get('last_community_sync'), isNotNull);

    final pulledExercise = HiveService.instance.exerciseBox.get(_exerciseId) as Map;
    expect(pulledExercise['source'], 'community');
    expect(pulledExercise['equipment_needed'], ['cables'],
        reason: 'the old body still normalises equipment at its write seam');

    expect(FoodRepository.instance.getAll().map((f) => f['id']), ['F1'],
        reason: 'step 3: every food reader ignores an account-owned row');
    expect(ExerciseRepository.instance.getById(_exerciseId), isNotNull,
        reason: 'exercises have no read filter: this is the rollback-only leak');
  });
}
