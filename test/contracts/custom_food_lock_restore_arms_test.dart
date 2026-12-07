// test/contracts/custom_food_lock_restore_arms_test.dart
//
// Programme step 4c (OI-588): the cloud `approved` must reach a held food on BOTH
// restore arms. The production single-call restore (`_attemptSingleCallRestore`,
// sync_service.dart) passes `preFetched: row('user_custom_foods')` to
// `_restoreCustomFoods`; the legacy and sync-domain arms read the rows themselves.
// The behavioural sync tests drive only the second kind (`restoreCustomItemsForSyncDomain`
// passes no `preFetched`, and the stub server answers every function with `{}`), so
// a mutant that moved the collect-and-adopt INSIDE the read branch would pass all of
// them while the lock never reached a phone on its normal restore path.
//
// PRESENCE-ONLY (CLAUDE.md 4.4 rule 21; B-pass seat 1 P2-1): this is a source pin of
// the shape, not a Hive round trip. It pins that the adoption call comes AFTER the
// `rows` statement has ended (so it runs for the injected rows too) and before the
// restore loop, and that the single-call caller still passes `preFetched`.
//
// Mutants (each reddens a test below): the adoption call moved into the `rows`
// ternary or before it; the adoption call after the loop; the single-call caller no
// longer passing `preFetched`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _restoreBody() {
  final src = File('lib/core/services/sync/sync_community.dart').readAsStringSync();
  final start = src.indexOf('Future<void> _restoreCustomFoods(');
  expect(start, isNonNegative);
  final end = src.indexOf('// ── Sync: Community Items', start);
  expect(end, greaterThan(start));
  return src.substring(start, end);
}

void main() {
  test('the adoption runs after `rows` resolves (injected or read) and before '
      'the restore loop (presence-only)', () {
    final body = _restoreBody();
    final iRows = body.indexOf('final rows = identical(preFetched');
    final iRowsEnd = body.indexOf(';', iRows);
    final iItems = body.indexOf('final items = rows');
    final iAdopt = body.indexOf('.adoptCloudApprovedFoods(userId, cloudApproved)');
    final iLoop = body.indexOf('for (final item in items) {');
    expect(iRows, isNonNegative);
    expect(iAdopt, greaterThan(iRowsEnd),
        reason: 'M: the adoption inside or before the `rows` statement');
    expect(iAdopt, greaterThan(iItems));
    expect(iLoop, greaterThan(iAdopt),
        reason: 'M: the adoption after the restore loop');
    // OI-579: the approved adoption and the content adoption share ONE wrapper
    // (one `.timeout`); this pin was REPOINTED to that shape, not loosened.
    expect(
        RegExp(r'\};\s*(?://[^\n]*\s*)*await Future<void>\(\(\) async \{\s*await NutritionWriteService\.instance\s*\.adoptCloudApprovedFoods\(userId, cloudApproved\);\s*await NutritionWriteService\.instance\.adoptCloudFoodEdits\(')
            .hasMatch(body),
        isTrue,
        reason: 'M: the call wrapped in a branch (an if on preFetched) or detached from the map it hands over');
    expect(
        RegExp(r'\}\)\.timeout\(SyncService\.customItemRequestTimeout, onTimeout: \(\) \{\}\);')
            .hasMatch(body),
        isTrue,
        reason: 'M: no request bound on the adoptions');
    expect(body.split('.adoptCloudApprovedFoods(userId, cloudApproved)').length - 1, 1,
        reason: 'exactly one call, outside any arm-specific branch');
    expect(body.split('.adoptCloudFoodEdits(').length - 1, 1,
        reason: 'exactly one content-adoption call');
    // OI-579: both recordings are owner-guarded (presence-only; a mid-call
    // account swap cannot be driven from a test).
    expect(
        'ownerChangedNow: () => ownerChangedSince(userId)'
            .allMatches(body)
            .length,
        2,
        reason: 'M: the adoption record or the first-time record without its owner guard');
    // OI-579 decision 2: the baseline is read BEFORE the rows are fetched.
    final iBaseline = body.indexOf('final baseline = adoptBaseline ??');
    expect(iBaseline, isNonNegative);
    expect(iBaseline, lessThan(iRows),
        reason: 'M: the baseline read after the fetch (the race: a push '
            'confirmed between fetch and lock would be adopted over)');
  });

  test('the single-call caller still hands its pre-fetched user_custom_foods '
      'rows to the same method (presence-only)', () {
    final src = File('lib/core/services/sync_service.dart').readAsStringSync();
    expect(
        RegExp(r"_restoreCustomFoods\(userId,\s*preFetched:\s*row\('user_custom_foods'\),")
            .hasMatch(src),
        isTrue,
        reason: 'M: the single-call restore reads the rows another way');
  });

  test('OI-579: the single-call caller reads the adoption baseline BEFORE '
      '`callFunction` and passes it on (presence-only; the attempt cannot be '
      'driven end to end: it needs an authed session and the whole bundle)', () {
    final src = File('lib/core/services/sync_service.dart').readAsStringSync();
    final iBase = src.indexOf('final customFoodBaseline = _readAdoptBaseline();');
    final iCall = src.indexOf("callFunction('restore-user-snapshot'");
    expect(iBase, isNonNegative);
    expect(iCall, greaterThan(iBase),
        reason: 'M: the baseline read after the fetch');
    expect(
        RegExp(r'adoptBaseline:\s*customFoodBaseline').hasMatch(src), isTrue,
        reason: 'M: the baseline not handed to the restore (it then adopts nothing)');
  });
}
