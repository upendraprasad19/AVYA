@Timeout(Duration(minutes: 10))
library;

// OI-538 Landing 4d-ii (diagnose 7b3e9d) — the server's plateau scan (`supabase/functions/_shared/plateau_scan.ts`)
// and the app agree on the SAME raw cloud rows.
//
// The app side runs for real: a fresh device restores the fixture's `workout_log_exercises` / `workout_log_sets` /
// `readiness_daily` rows through the sync-domain restore (`restoreExerciseLogsForSyncDomain`,
// `restoreReadinessForSyncDomain`: `selectLiveSummaries`, the day from the v5 id, the Hive key, local-wins, the per-set
// join and its rank cut), the library rows sit in the exercise box as the asset holds them, and the app's own scan
// judges what landed: `buildE1rmByDate`, `PlateauScan.isFlat` / `flatCompoundLifts(recentWithinDays: 14)` /
// `fatiguePresent`, `ExerciseRepository.isCompoundByExactName`, and the coach insight through
// `PatternDetector.analyze()`.
//
// Expectations are hand-written in `supabase/functions/_shared/testdata/plateau_scan_fixture.json`; the Deno test
// `_shared/plateau_scan_test.ts` checks the port against the same ones.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/e1rm_history.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plateau_scan.dart';

import '../sync/sync_domain_skip_harness.dart';

const _fixturePath = 'supabase/functions/_shared/testdata/plateau_scan_fixture.json';

/// Synthetic library rows (no asset twin): an alias-only compound, an isolation row whose name another row lists as
/// an alias, the alias holder, an inactive row (never seeded: the app's box holds no retired row), null types; and
/// (B-pass round, case F) two compound lifts whose names order differently by code unit and by locale, and a compound
/// lift (Z908) that an approved community row once shadowed (OI-610: compound on both sides now).
const _syntheticLibraryIds = {'Z901', 'Z902', 'Z903', 'Z904', 'Z905', 'Z906', 'Z907', 'Z908'};

Object? _mapLogId(Object? v) {
  if (v is! String || !v.startsWith('wl:')) return v;
  return SyncService.workoutLogIdForDate(v.substring(3));
}

List<Map<String, dynamic>> _cloudRows(List rows) => [
      for (final r in rows)
        {
          ...Map<String, dynamic>.from(r as Map),
          if ((r).containsKey('workout_log_id')) 'workout_log_id': _mapLogId(r['workout_log_id']),
        },
    ];

double _round4(double v) => (v * 10000).round() / 10000;

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final today = fixture['today'] as String;
  final library = (fixture['library'] as List).cast<Map<String, dynamic>>();
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  // 12:00 IST on the fixture's day, whatever the host zone.
  final noonIst = DateTime.parse('${today}T06:30:00Z');

  // The bucket row in case A carries a zone-less `completed_at`, which the app (and the port) read as local time =
  // IST. On a host in another zone that row lands on another day: say so instead of failing on a lift's numbers
  // (B-pass seat B F6). Run with TZ=Asia/Kolkata, as CI does.
  test('the host runs in IST (the zone-less fixture row needs it)', () {
    expect(DateTime(2026, 12, 2).timeZoneOffset, const Duration(hours: 5, minutes: 30),
        reason: 'run this file with TZ=Asia/Kolkata');
  });

  test('the fixture library mirrors the asset (name and exercise_type list)', () {
    final asset = {
      for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>())
        r['id'] as String: r,
    };
    for (final row in library) {
      final id = row['id'] as String;
      if (_syntheticLibraryIds.contains(id)) continue;
      final a = asset[id];
      expect(a, isNotNull, reason: '$id is not an asset row (add it to the synthetic set only if it is synthetic)');
      expect(row['name'], a!['name'], reason: id);
      expect(row['exercise_types'], a['exercise_type'], reason: id);
    }
    expect(library.where((r) => _syntheticLibraryIds.contains(r['id'])).length, _syntheticLibraryIds.length);
  });

  for (final c in cases) {
    group('fixture case ${c['name']}', () {
      final h = SyncHarness();
      setUp(() async {
        await h.setUp();
        setTestClockTo(noonIst);
        final exBox = HiveService.instance.exerciseBox;
        for (final r in library.where((r) => r['is_active'] == true)) {
          await exBox.put(r['id'], {
            'id': r['id'],
            'name': r['name'],
            if (r['name_aliases'] != null) 'name_aliases': r['name_aliases'],
            'exercise_type': r['exercise_types'],
          });
        }
        // No community rows: the box holds the bundled library only (OI-568 removed the pulled copies; the delete
        // and the lookup after it are proven in community_pulled_copies_removal_behavioral_test.dart, OI-610).
        // The fixture holds logs with totals but too few set rows: the server reads them as they are. The app's restore
        // leaves such a log out until its sets come (OI-782), so that rule is off here: this file compares values.
        await HiveService.instance.configBox.put('disable_exlog_keep_sets', true);
        h.server.pagedTables['workout_log_exercises'] = _cloudRows(c['summaries'] as List);
        h.server.pagedTables['workout_log_sets'] = _cloudRows(c['sets'] as List);
        h.server.pagedTables['readiness_daily'] = _cloudRows(c['readiness'] as List);
        h.server.clear();
        await SyncService.instance
            .restoreExerciseLogsForSyncDomain(since: '2020-01-01T00:00:00Z')
            .timeout(const Duration(minutes: 2));
        await SyncService.instance
            .restoreReadinessForSyncDomain(since: '2020-01-01T00:00:00Z')
            .timeout(const Duration(minutes: 2));
        expect(h.server.pagedErrors, isEmpty,
            reason: 'every restore read must be one the stub models (else it answered 400 and restored nothing)');
      });
      tearDown(() async {
        resetTestClock();
        await h.tearDown();
      });

      test('lifts, fatigue, the insight list and its notice equal the fixture', () {
        final expect_ = c['expect'] as Map<String, dynamic>;
        final repo = ExerciseRepository.instance;

        // `lifts`: every exact name with an e1RM session in the window, through the app's own pieces.
        final cutoff = istDateStr(nowWall().subtract(const Duration(days: 63)));
        final byExercise = buildE1rmByDate(HiveService.instance.workoutBox, cutoff: cutoff);
        final got = <String, Map<String, Object>>{};
        byExercise.forEach((name, dated) {
          final dates = dated.keys.toList()..sort();
          final values = [for (final d in dates) dated[d]!];
          final span = DateTime.parse(dates.last).difference(DateTime.parse(dates.first)).inDays;
          final evaluated = dates.length >= 3 && span >= 28;
          got[name] = {
            'name': name,
            'sessions': dates.length,
            'spanDays': span,
            'evaluated': evaluated,
            'flatRaw': evaluated && PlateauScan.isFlat(values),
            'lastDate': dates.last,
            'compound': repo.isCompoundByExactName(name),
            'bestE1rm': _round4(values.reduce((a, b) => a > b ? a : b)),
          };
        });
        final wantLifts = {
          for (final l in (expect_['lifts'] as List).cast<Map<String, dynamic>>())
            l['name'] as String: {...l, 'bestE1rm': _round4((l['bestE1rm'] as num).toDouble())},
        };
        expect(got.keys.toSet(), wantLifts.keys.toSet(), reason: 'lift names');
        for (final name in wantLifts.keys) {
          expect(got[name], wantLifts[name], reason: 'lift "$name"');
        }

        expect(PlateauScan.fatiguePresent(), expect_['fatigue'], reason: 'fatigue');

        // `flat`: the app's insight list (`flatCompoundLifts(14)`, empty under fatigue), in pickPlateauLift's order.
        final wantFlat = (expect_['flat'] as List).cast<String>();
        final flat = PlateauScan.fatiguePresent()
            ? const <FlatLift>[]
            : PlateauScan.flatCompoundLifts(recentWithinDays: PatternDetector.plateauRecentDays);
        final ordered = [...flat]..sort((a, b) {
            final s = b.spanDays.compareTo(a.spanDays);
            return s != 0 ? s : a.name.compareTo(b.name);
          });
        expect([for (final f in ordered) f.name], wantFlat);
        if (ordered.isNotEmpty) {
          expect(PatternDetector.pickPlateauLift(flat).name, wantFlat.first);
        }
        for (final e in (expect_['notices'] as Map<String, dynamic>).entries) {
          final lift = flat.firstWhere((f) => f.name == e.key);
          expect(PatternDetector.plateauInsightFor(lift).userMessage, e.value);
        }

        // The coach insight itself (its own readiness gate): one plateau insight naming the first lift, or none.
        final insights = [
          for (final i in PatternDetector.instance.analyze())
            if (i.patternId.startsWith('plateau_')) i,
        ];
        if (wantFlat.isEmpty) {
          expect(insights, isEmpty);
        } else {
          expect(insights.single.patternId, 'plateau_${wantFlat.first.toLowerCase()}');
        }
      });
    });
  }
}
