// The pause feature, Travel Mode and the uncalled copy-week code were removed
// on 2026-11-30 (founder ruling, OI-538; ADR-0023). This file is the record
// that they stay removed.
//
//   1. BEHAVIOURAL: a `pause_plan` card offered by an older server (or a
//      replayed intent) is refused with a plain sentence, writes nothing and
//      reports its type to telemetry.
//   2. PRESENCE ONLY (source sweeps, stated as such): no product file names a
//      removed symbol, and the two removed status words appear as quoted
//      literals only in the two allowlisted files.
//
// The other halves of the removal are pinned next to the rules they change:
//   - streak and rank rate: `streak_terminal_rows_invisible_test.dart`
//     (a leftover row with a removed status is a missed day; the two status
//     sets are exactly {moved, dropped});
//   - day swap: `test/services/day_swap/day_swap_rules_test.dart`
//     ("a row with a removed status follows the ordinary rules");
//   - server: Deno `_shared/schedule_completion_test.ts` (moved / dropped rows) and
//     `_shared/tools/__tests__/registry_completion_tile_test.ts`.
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';

/// A real Riverpod [Ref], so the test drives `ToolDispatcher.execute` itself
/// (the pattern of `coach_regen_phase_stamp_behavioral_test.dart`).
final _refProvider = Provider<Ref>((ref) => ref);

/// The product files the sweeps cover: the app, the gate scripts and the
/// Edge Functions, minus the server's own tests and fixtures. Tests are
/// outside the sweep on purpose: several must name the removed words to
/// assert their absence.
List<File> _productFiles() {
  bool isServerTest(String p) =>
      p.endsWith('_test.ts') ||
      p.endsWith('.test.ts') ||
      p.contains('/__tests__/') ||
      p.contains('/testdata/');
  final out = <File>[];
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is File && f.path.endsWith('.dart')) out.add(File(f.path.replaceAll(r'\', '/')));
  }
  for (final f in Directory('scripts').listSync()) {
    if (f is File && f.path.endsWith('.dart')) out.add(File(f.path.replaceAll(r'\', '/')));
  }
  for (final f in Directory('supabase/functions').listSync(recursive: true)) {
    if (f is File && f.path.endsWith('.ts') && !isServerTest(f.path.replaceAll(r'\', '/'))) {
      out.add(File(f.path.replaceAll(r'\', '/')));
    }
  }
  return out;
}

/// `path:line` of every line in [files] that matches [pattern].
List<String> _hits(List<File> files, RegExp pattern) {
  final out = <String>[];
  for (final f in files) {
    final lines = f.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      if (pattern.hasMatch(lines[i])) out.add('${f.path}:${i + 1}');
    }
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a pause card from an older server is refused', () {
    late Directory tempDir;
    final events = <String>[];

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('test_pause_removed');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => tempDir.path,
      );
      Hive.init(tempDir.path);
      GuardedBox.testBypassOwnership = true;
    });

    tearDownAll(() async {
      GuardedBox.testBypassOwnership = false;
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    setUp(() async {
      for (final name in [
        HiveService.workoutBoxName,
        HiveService.coachBoxName,
        HiveService.configBoxName,
        HiveService.migrationBoxName,
        'workoutBox_aaaaaaaa',
        'coachBox_aaaaaaaa',
        'userBox_aaaaaaaa',
      ]) {
        if (Hive.isBoxOpen(name)) await Hive.box(name).close();
        try {
          await Hive.deleteBoxFromDisk(name);
        } catch (_) {}
      }
      await Hive.openBox(HiveService.configBoxName);
      await Hive.openBox(HiveService.migrationBoxName);
      HiveService.instance.markInitializedForTests();
      await HiveUserSession.openForUser(
          'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee');
      SyncService.pausedForSimulation = true;
      events.clear();
      ErrorTelemetry.debugOnLogEventForTests = (opType, {message}) {
        events.add('$opType|${message ?? ''}');
      };
    });

    tearDown(() async {
      ErrorTelemetry.debugOnLogEventForTests = null;
      SyncService.pausedForSimulation = false;
      await HiveUserSession.closeAll();
    });

    test('valid payload over a planned day: failure, plain sentence, row and '
        'marker untouched, type reported', () async {
      final todayStr = istDateStr(nowWall());
      final row = <String, dynamic>{
        'date': todayStr,
        'type': 'workout',
        'workout_name': 'Push A',
        'status': 'planned',
        'exercises': [
          {'exercise_name': 'Bench Press', 'sets': 4, 'reps': 8},
        ],
      };
      await HiveService.instance.workoutBox.put('schedule_$todayStr', row);
      final before =
          jsonEncode(HiveService.instance.workoutBox.get('schedule_$todayStr'));
      final keysBefore = HiveService.instance.workoutBox.keys.toSet();

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final res = await ToolDispatcher.instance.execute(
        container.read(_refProvider),
        ToolIntent(
          id: 'old_server_pause_1',
          type: 'pause_plan',
          // The payload the removed tool used to build: a valid one, so the
          // refusal cannot be a payload rejection.
          payload: <String, dynamic>{'start_date': todayStr, 'days': 1},
          confirmationClass: ConfirmationClass.destructive,
          previewSummary: 'Pause plan for 1 day',
          createdAt: DateTime.now(),
        ),
      );

      expect(res.success, isFalse);
      expect(res.errorMessage, 'That action is not available any more.');
      expect(
        jsonEncode(HiveService.instance.workoutBox.get('schedule_$todayStr')),
        before,
        reason: 'the day must be byte-identical: nothing is paused',
      );
      expect(HiveService.instance.workoutBox.keys.toSet(), keysBefore,
          reason: 'no other workout key may be written');
      expect(
        HiveService.instance.coachBox
            .get('intent_old_server_pause_1_dispatched_at'),
        isNull,
        reason: 'a refused intent is not stamped as dispatched',
      );
      expect(events, contains('tool_dispatch_unknown_type|type=pause_plan'),
          reason: 'the unknown type must stay visible to us: $events');
    });
  });

  group('source sweeps (presence only)', () {
    final files = _productFiles();

    test('the sweep reads a real tree', () {
      // A sweep over an empty list passes for the wrong reason.
      expect(files.length, greaterThan(800));
      expect(
        files.any((f) =>
            f.path == 'lib/features/ai_coach/services/tool_dispatcher.dart'),
        isTrue,
      );
      expect(
        files.any(
            (f) => f.path == 'supabase/functions/_shared/tools/registry.ts'),
        isTrue,
      );
      expect(
        files.any((f) => f.path.contains('/__tests__/')),
        isFalse,
      );
    });

    test('no product file names a removed symbol', () {
      final pattern = RegExp(
        r'pausePlan|pause_plan|pauseRange|PausePlan|activateTravelMode|'
        r'isTravelDay|copyWeek|alreadyPaused|'
        r'DaySwapRefusal\.(paused|travel)|CalendarDayStatus\.travel',
      );
      expect(_hits(files, pattern), isEmpty,
          reason: 'pause, Travel Mode and copy-week were removed 2026-11-30 '
              '(ADR-0023). Do not bring a name back; a new feature takes a '
              'new decision.');
    });

    test('the removed status words are quoted only in the two allowlisted '
        'files', () {
      final pattern = RegExp('''['"]paused['"]|['"]travel['"]''');
      final hitFiles =
          _hits(files, pattern).map((h) => h.split(':').first).toSet();
      expect(hitFiles, {
        // A comment about a paused DIET strategy (a different concept).
        'lib/features/nutrition/widgets/diet_strategy_section.dart',
        // The coach's "never claim you did this" word list.
        'supabase/functions/_shared/write_claim_detector.ts',
      });
    });
  });
}
