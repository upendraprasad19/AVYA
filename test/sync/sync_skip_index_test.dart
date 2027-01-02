import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  late Box<dynamic> box;
  late List<String> reports;
  late List<MapEntry<String, Map<String, String>?>> telemetryCalls;
  var ownerChanged = false;

  SyncSkipIndex index({bool disabled = false}) => SyncSkipIndex(
        box: box,
        domain: SyncSkipDomain.water,
        disabled: disabled,
        ownerChangedNow: () => ownerChanged,
        reportFailure: (op, e, st) => reports.add(op),
      );

  setUp(() async {
    dir = await setUpHiveForTests();
    box = HiveService.instance.healthBox;
    reports = <String>[];
    ownerChanged = false;
    telemetryCalls = <MapEntry<String, Map<String, String>?>>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) {
      telemetryCalls.add(MapEntry(reason, extra));
    };
  });
  tearDown(() async {
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    await tearDownHiveForTests(dir);
  });

  Future<bool> ok() async => true;

  test('first push records; an unchanged second pass skips without calling push', () async {
    final a = index();
    expect(await a.pushIfChanged('2026-09-20', () => 'fp1', ok), isTrue);
    await a.commit(liveKeys: {'2026-09-20'});
    var calls = 0;
    final b = index();
    expect(
        await b.pushIfChanged('2026-09-20', () => 'fp1', () async {
          calls++;
          return true;
        }),
        isTrue);
    expect(calls, 0);
    expect(b.skipped, 1);
  });

  test('a changed fingerprint pushes again and records the new value', () async {
    final a = index();
    await a.pushIfChanged('d', () => 'fp1', ok);
    await a.commit(liveKeys: {'d'});
    final b = index();
    await b.pushIfChanged('d', () => 'fp2', ok);
    await b.commit(liveKeys: {'d'});
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), {'d': 'fp2'});
  });

  test('a thrown push is not recorded, DROPS the old fingerprint, and is reported once', () async {
    final a = index();
    await a.pushIfChanged('d', () => 'fp1', ok);
    await a.commit(liveKeys: {'d'});
    final b = index();
    expect(await b.pushIfChanged('d', () => 'fp2', () async => throw StateError('net')), isFalse);
    expect(await b.pushIfChanged('e', () => 'fp3', () async => throw StateError('net')), isFalse);
    await b.commit(liveKeys: {'d', 'e'});
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), isEmpty,
        reason: 'the edit-then-revert residue: fp1 must not survive a failed push of fp2');
    expect(reports, ['upsert_water_log'], reason: 'first failure of the pass only (D13)');
    expect(b.failed, 2);
  });

  test('push returning false (unconfirmed) records nothing and reports nothing', () async {
    final a = index();
    expect(await a.pushIfChanged('d', () => 'fp1', () async => false), isFalse);
    await a.commit(liveKeys: {'d'});
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), isEmpty);
    expect(reports, isEmpty);
    expect(a.unconfirmed, 1);
  });

  // B-pass R1-F2: the test above never seeds an earlier fingerprint, so it
  // cannot see the `_forget` on the unconfirmed branch. Without it the OLD
  // fingerprint survives; when the row later returns to that old content the
  // pass would skip a row the cloud never received in its new shape.
  test('unconfirmed push DROPS the previously confirmed fingerprint (no false skip later)',
      () async {
    final a = index();
    await a.pushIfChanged('d', () => 'fp1', ok);
    await a.commit(liveKeys: {'d'});
    final b = index();
    expect(await b.pushIfChanged('d', () => 'fp2', () async => false), isFalse);
    await b.commit(liveKeys: {'d'});
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), isEmpty,
        reason: 'fp1 no longer describes what the cloud holds');
    var calls = 0;
    final c = index();
    await c.pushIfChanged('d', () => 'fp1', () async {
      calls++;
      return true;
    });
    expect(calls, 1, reason: 'reverting to the old content must push again');
  });

  test('forcePushKeys pushes a fingerprint-matched row and records it; others still skip',
      () async {
    final a = index();
    await a.pushIfChanged('d1', () => 'fp1', ok);
    await a.pushIfChanged('d2', () => 'fp2', ok);
    await a.commit(liveKeys: {'d1', 'd2'});
    final pushedRows = <String>[];
    final b = SyncSkipIndex(
      box: box,
      domain: SyncSkipDomain.water,
      disabled: false,
      ownerChangedNow: () => ownerChanged,
      reportFailure: (op, e, st) => reports.add(op),
      forcePushKeys: const {'d1'},
    );
    for (final (k, fp) in [('d1', 'fp1'), ('d2', 'fp2')]) {
      await b.pushIfChanged(k, () => fp, () async {
        pushedRows.add(k);
        return true;
      });
    }
    await b.commit(liveKeys: {'d1', 'd2'});
    expect(pushedRows, ['d1']);
    expect(b.skipped, 1);
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey),
        {'d1': 'fp1', 'd2': 'fp2'},
        reason: 'a forced push keeps the index (unlike the kill switch)');
  });

  test('a throwing fingerprint fails OPEN: push runs, nothing recorded', () async {
    var calls = 0;
    final a = index();
    expect(
        await a.pushIfChanged('d', () => throw const FormatException('x'), () async {
          calls++;
          return true;
        }),
        isTrue);
    await a.commit(liveKeys: {'d'});
    expect(calls, 1);
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), isEmpty);
  });

  test('two fingerprint failures in one pass report ErrorTelemetry exactly once (H-42/D13)',
      () async {
    final a = index();
    expect(
        await a.pushIfChanged('d', () => throw const FormatException('x'), () async => true),
        isTrue);
    expect(
        await a.pushIfChanged('e', () => throw const FormatException('y'), () async => true),
        isTrue);
    final fpReports =
        telemetryCalls.where((c) => c.key == 'sync_skip_fingerprint_water').toList();
    expect(fpReports, hasLength(1),
        reason: 'first fingerprint failure of the pass only (D13)');
  });

  test('kill switch: every row pushes, nothing recorded, commit deletes the index', () async {
    await box.put(SyncSkipDomain.water.indexKey, {'d': 'fp1'});
    var calls = 0;
    final a = index(disabled: true);
    await a.pushIfChanged('d', () => 'fp1', () async {
      calls++;
      return true;
    });
    await a.commit(liveKeys: {'d'});
    expect(calls, 1, reason: 'a matching stored fingerprint must not skip while disabled');
    expect(box.containsKey(SyncSkipDomain.water.indexKey), isFalse);
  });

  test('owner changed before the push: nothing pushed, pass aborted, commit writes nothing', () async {
    ownerChanged = true;
    var calls = 0;
    final a = index();
    expect(
        await a.pushIfChanged('d', () => 'fp1', () async {
          calls++;
          return true;
        }),
        isFalse);
    await a.commit(liveKeys: {'d'});
    expect(calls, 0);
    expect(a.aborted, isTrue);
    expect(box.containsKey(SyncSkipDomain.water.indexKey), isFalse);
  });

  test('owner changes DURING the push: the push is not recorded', () async {
    final a = index();
    expect(
        await a.pushIfChanged('d', () => 'fp1', () async {
          ownerChanged = true;
          return true;
        }),
        isFalse);
    await a.commit(liveKeys: {'d'});
    expect(box.containsKey(SyncSkipDomain.water.indexKey), isFalse);
  });

  test('commit prunes dead rows and skips the Hive write when nothing changed', () async {
    await box.put(SyncSkipDomain.water.indexKey, {'d': 'fp1', 'gone': 'fp9'});
    final a = index();
    await a.pushIfChanged('d', () => 'fp1', ok);
    await a.commit(liveKeys: {'d'});
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), {'d': 'fp1'});

    final events = <BoxEvent>[];
    final sub = box.watch(key: SyncSkipDomain.water.indexKey).listen(events.add);
    final b = index();
    await b.pushIfChanged('d', () => 'fp1', ok);
    await b.commit(liveKeys: {'d'});
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(events, isEmpty, reason: 'an idle pass must not rewrite the index');
  });

  test('readIndex tolerates garbage', () async {
    await box.put(SyncSkipDomain.water.indexKey, 'not a map');
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), isEmpty);
    await box.put(SyncSkipDomain.water.indexKey, {'a': 1, 2: 'b', 'c': 'fp'});
    expect(SyncSkipIndex.readIndex(box, SyncSkipDomain.water.indexKey), {'c': 'fp'});
  });

  test('readIndex reports to ErrorTelemetry when the box throws (H-42)', () async {
    final scratch = await Hive.openBox<dynamic>('scratchIndexBox');
    await scratch.close();
    final result = SyncSkipIndex.readIndex(scratch, 'some_key');
    expect(result, isEmpty);
    final idxReports =
        telemetryCalls.where((c) => c.key == 'sync_skip_read_index').toList();
    expect(idxReports, hasLength(1));
    expect(idxReports.single.value, {'index_key': 'some_key'});
  });

  test('recordConfirmed writes one row; clearAll deletes every domain index', () async {
    final wb = HiveService.instance.workoutBox;
    await SyncSkipIndex.recordConfirmed(wb, SyncSkipDomain.template, 'tmpl_a', 'fpP');
    expect(SyncSkipIndex.readIndex(wb, SyncSkipDomain.template.indexKey), {'tmpl_a': 'fpP'});
    await box.put(SyncSkipDomain.water.indexKey, {'d': 'x'});
    final result = await SyncSkipIndex.clearAll((b) => switch (b) {
          SyncSkipBox.workout => HiveService.instance.workoutBox,
          SyncSkipBox.nutrition => HiveService.instance.nutritionBox,
          SyncSkipBox.health => HiveService.instance.healthBox,
          SyncSkipBox.custom => HiveService.instance.customBox,
        });
    // Repointed (day-swapper + sync-load Task 20 fix, diagnose a9d3f6):
    // clearAll now returns a ClearAllResult, not a bare cleared-count int,
    // so a caller can tell "nothing to clear" apart from "clearing failed".
    expect(result.cleared, 2);
    expect(result.failed, 0);
    expect(result.allSucceeded, isTrue);
    expect(wb.containsKey(SyncSkipDomain.template.indexKey), isFalse);
    expect(box.containsKey(SyncSkipDomain.water.indexKey), isFalse);
  });

  test('clearAll counts a per-domain failure separately from "nothing to '
      'clear" (diagnose a9d3f6)', () async {
    final wb = HiveService.instance.workoutBox;
    await SyncSkipIndex.recordConfirmed(
        wb, SyncSkipDomain.template, 'tmpl_a', 'fpP');
    await box.put(SyncSkipDomain.water.indexKey, {'d': 'x'});
    SyncSkipIndex.debugForceClearFailureForTests =
        (d) => d == SyncSkipDomain.water;
    addTearDown(() => SyncSkipIndex.debugForceClearFailureForTests = null);

    final result = await SyncSkipIndex.clearAll((b) => switch (b) {
          SyncSkipBox.workout => HiveService.instance.workoutBox,
          SyncSkipBox.nutrition => HiveService.instance.nutritionBox,
          SyncSkipBox.health => HiveService.instance.healthBox,
          SyncSkipBox.custom => HiveService.instance.customBox,
        });

    expect(result.cleared, 1, reason: 'template cleared; water was forced to fail');
    expect(result.failed, 1);
    expect(result.allSucceeded, isFalse);
    expect(wb.containsKey(SyncSkipDomain.template.indexKey), isFalse,
        reason: 'a failure in one domain must not abort the rest of the sweep');
    expect(box.containsKey(SyncSkipDomain.water.indexKey), isTrue,
        reason: 'the forced-failure domain is left untouched, not deleted');
  });

  // OI-530 Landing D: the retired plan-bundle index (kRetiredSkipIndexKeys).
  test('clearAll deletes a retired index an older build stored, without counting it in cleared', () async {
    final wb = HiveService.instance.workoutBox;
    expect(kRetiredSkipIndexKeys, ['sync_plan_payload_hash_index']);
    expect(SyncSkipDomain.values.map((d) => d.indexKey),
        isNot(contains('sync_plan_payload_hash_index')),
        reason: 'the plan domain is retired, not live');
    await wb.put('sync_plan_payload_hash_index', {'bundle': 'fp-old-build'});
    final result = await SyncSkipIndex.clearAll((b) => switch (b) {
          SyncSkipBox.workout => HiveService.instance.workoutBox,
          SyncSkipBox.nutrition => HiveService.instance.nutritionBox,
          SyncSkipBox.health => HiveService.instance.healthBox,
          SyncSkipBox.custom => HiveService.instance.customBox,
        });
    expect(wb.containsKey('sync_plan_payload_hash_index'), isFalse);
    expect(result.cleared, 0, reason: 'cleared counts live domain indexes only');
    expect(result.failed, 0);
    expect(result.allSucceeded, isTrue);
  });

  test('a failure while deleting the retired keys counts in failed (sync_epoch_seen must not advance)', () async {
    final wb = HiveService.instance.workoutBox;
    await wb.put('sync_plan_payload_hash_index', {'bundle': 'fp-old-build'});
    await box.put(SyncSkipDomain.water.indexKey, {'d': 'x'});
    SyncSkipIndex.debugForceRetiredClearFailureForTests = true;
    addTearDown(() => SyncSkipIndex.debugForceRetiredClearFailureForTests = false);
    final result = await SyncSkipIndex.clearAll((b) => switch (b) {
          SyncSkipBox.workout => HiveService.instance.workoutBox,
          SyncSkipBox.nutrition => HiveService.instance.nutritionBox,
          SyncSkipBox.health => HiveService.instance.healthBox,
          SyncSkipBox.custom => HiveService.instance.customBox,
        });
    expect(result.failed, 1);
    expect(result.allSucceeded, isFalse);
    expect(result.cleared, 1, reason: 'the live domains are still swept');
    expect(box.containsKey(SyncSkipDomain.water.indexKey), isFalse);
    expect(wb.containsKey('sync_plan_payload_hash_index'), isTrue,
        reason: 'the forced failure left the retired key in place');
  });

  group('SyncFingerprint', () {
    test('is independent of map key order, recursively', () {
      expect(SyncFingerprint.of({'b': 1, 'a': {'y': 2, 'x': 3}}),
          SyncFingerprint.of({'a': {'x': 3, 'y': 2}, 'b': 1}));
    });

    test('keeps list order', () {
      expect(SyncFingerprint.of([1, 2]), isNot(SyncFingerprint.of([2, 1])));
    });

    test('is the same primitive SyncService used for sched (no re-push burst)', () {
      final payload = <String, dynamic>{'status': 'planned', 'user_id': 'u', 'scheduled_date': '2026-09-26'};
      final sorted = <String, dynamic>{for (final k in payload.keys.toList()..sort()) k: payload[k]};
      expect(SyncFingerprint.ofCanonical(jsonEncode(sorted)),
          SyncService.schedPayloadFingerprint(payload));
    });
  });

  test('domain table: unique keys, the three shipped domains keep their names', () {
    final keys = SyncSkipDomain.values.map((d) => d.indexKey).toList();
    expect(keys.toSet(), hasLength(keys.length));
    expect(SyncSkipDomain.values.map((d) => d.killSwitchKey).toSet(),
        hasLength(SyncSkipDomain.values.length));
    for (final d in SyncSkipDomain.values) {
      expect(d.indexKey, matches(RegExp(r'^sync_[a-z_]+_payload_hash_index$')));
      expect(d.killSwitchKey, matches(RegExp(r'^disable_[a-z_]+_hash_skip$')));
    }
    expect(SyncSkipDomain.sched.indexKey, 'sync_sched_payload_hash_index');
    expect(SyncSkipDomain.exlog.indexKey, 'sync_exlog_payload_hash_index');
    expect(SyncSkipDomain.nlog.indexKey, 'sync_nlog_payload_hash_index');
    expect(SyncSkipDomain.sched.killSwitchKey, 'disable_sched_hash_skip');
    expect(SyncSkipDomain.exlog.killSwitchKey, 'disable_exlog_hash_skip');
    expect(SyncSkipDomain.nlog.killSwitchKey, 'disable_nlog_hash_skip');
  });
}
