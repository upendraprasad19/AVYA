// OI-538 Landing 4c — the server's on-target port (`supabase/functions/_shared/on_target.ts`)
// and the app agree on the SAME raw cloud rows.
//
// The app side runs for real: a fresh device restores the fixture's raw `nutrition_logs` rows through
// the nutrition slot engine (re-baseline: `NslotCloudRow.fromJson`, slot admission, the winner per
// slot, `toLocalEntries`), and the Nutrition History provider's pure assembly
// (`buildNutritionHistoryData`: `buildNutritionDays`, `TargetHistoryService.targetFor`, the
// zero-target rule, `dayStatusOf`) judges what landed in the box. The rows are served by a raw stub
// remote, because `FakeNslotServer.put` validates and could not hold an id-less entry or a bad meal type.
//
// Expectations are hand-written in `_shared/testdata/on_target_fixture.json`; the Deno test
// `_shared/on_target_test.ts` checks the port against the same ones.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_remote.dart';
import 'package:icanbefitter/core/services/target_history_service.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';

import '../sync/nutrition_slot_harness.dart';

const _fixturePath = 'supabase/functions/_shared/testdata/on_target_fixture.json';

/// Serves the raw rows once (one short page), no tombstones; never accepts a write.
class _RawRows implements NslotRemote {
  _RawRows(this.rows);
  final List<Map<String, dynamic>> rows;
  int rowReads = 0;

  @override
  Future<String> serverNow() async => '2026-12-02T10:00:00.000000+00:00';

  @override
  Future<List<Map<String, dynamic>>> rowsPage(
      {String? since, NslotRowKey? after, int limit = kNslotPageSize}) async {
    rowReads++;
    return after == null && since == null
        ? [for (final r in rows) Map<String, dynamic>.from(r)]
        : const [];
  }

  @override
  Future<List<Map<String, dynamic>>> tombsPage(
          {String? since, NslotTombKey? after, int limit = kNslotPageSize}) async =>
      const [];

  @override
  Future<NslotWriteResult> put({
    required String date,
    required String mealType,
    required int baseRev,
    required Map<String, dynamic> totals,
    required List<Map<String, dynamic>> entries,
    required List<Map<String, dynamic>> items,
  }) =>
      throw StateError('the parity test never writes');

  @override
  Future<NslotWriteResult> delete(
          {required String date,
          required String mealType,
          required int baseRev}) =>
      throw StateError('the parity test never writes');
}

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final today = fixture['today'] as String;
  late Directory dir;
  final open = <Dev>[];

  setUp(() {
    dir = Directory.systemTemp.createTempSync('on_target_parity');
    Hive.init(dir.path);
  });
  tearDown(() async {
    for (final d in open) {
      await d.close();
    }
    open.clear();
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });

  for (final s in (fixture['scenarios'] as List).cast<Map<String, dynamic>>()) {
    test('app restore + History judge the fixture: ${s['name']}', () async {
      final remote = _RawRows([
        for (final r in s['rows'] as List) Map<String, dynamic>.from(r as Map)
      ]);
      final dev = await Dev.open('P', remote);
      open.add(dev);
      await dev.pull();
      await dev.settle();
      expect(remote.rowReads, greaterThan(0), reason: 'the restore read the rows');
      expect(dev.meta['rebaselined'], isTrue, reason: 'the re-baseline committed');

      final data = buildNutritionHistoryData(
        inputs: (
          rows: dev.nut.values.toList(growable: false),
          waterByDay: const <String, int>{},
          trainingDays: const <String>{},
          onboardingDay: s['from'] as String,
          // What a restore leaves on the phone: the cloud merge over an empty local list (hermes 4c HB F4).
          targets: TargetHistoryService.mergedHistories(
              const [], TargetHistoryService.parse(s['target_history']), today),
        ),
        todayKey: today,
        waterTargetMl: 0,
        weights: const [],
      );
      expect(data.days.first.day.date, s['from']);
      expect(data.days.last.day.date, today);
      final want = (s['expect'] as Map)['days'] as Map;
      for (final j in data.days) {
        final w = (want[j.day.date] as Map?) ?? const {'status': 'notLogged'};
        expect(j.status.name, w['status'], reason: j.day.date);
        if (w['calories'] != null) {
          expect(j.day.calories, closeTo((w['calories'] as num).toDouble(), 1e-9),
              reason: '${j.day.date} calories');
        }
        if (w['protein'] != null) {
          expect(j.day.protein, closeTo((w['protein'] as num).toDouble(), 1e-9),
              reason: '${j.day.date} protein');
        }
        for (final k in const ['carbs', 'fat', 'fiber']) {
          if (w[k] == null) continue;
          final got = switch (k) { 'carbs' => j.day.carbs, 'fat' => j.day.fat, _ => j.day.fiber };
          expect(got, closeTo((w[k] as num).toDouble(), 1e-9), reason: '${j.day.date} $k');
        }
        if (w.containsKey('assumed')) {
          expect(j.target?.assumed, w['assumed'], reason: '${j.day.date} assumed');
        }
        if (w['target_calories'] != null) {
          expect(j.target?.calories, (w['target_calories'] as num).toDouble());
        }
      }

      // Founder decision 3: on-target days over complete days that have a target.
      final judged =
          data.days.where((j) => j.status.isComplete && j.target != null);
      final share = (s['expect'] as Map)['share'] as Map?;
      if (share == null) {
        expect(judged, isEmpty);
      } else {
        expect(judged.length, share['judged']);
        expect(judged.where((j) => j.status == DayStatus.onTarget).length,
            share['onTarget']);
      }
      final complete = data.days.where((j) => j.status.isComplete).toList();
      expect(complete.length, (s['expect'] as Map)['complete_days']);
      final avg = complete.fold<double>(0, (a, j) => a + j.day.calories) /
          complete.length;
      expect(avg, closeTo(((s['expect'] as Map)['avg_calories'] as num).toDouble(), 1e-9));
      for (final k in const ['protein', 'carbs', 'fat', 'fiber']) {
        final w = (s['expect'] as Map)['avg_$k'];
        if (w == null) continue;
        double of(NutritionDay d) =>
            switch (k) { 'protein' => d.protein, 'carbs' => d.carbs, 'fat' => d.fat, _ => d.fiber };
        final a = complete.fold<double>(0, (x, j) => x + of(j.day)) / complete.length;
        expect(a, closeTo((w as num).toDouble(), 1e-9), reason: 'avg $k');
      }
    });
  }
}
