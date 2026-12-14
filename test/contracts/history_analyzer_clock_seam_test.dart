// TrainingHistoryAnalyzer's two look-back windows (weakMuscles, demotedExercises)
// count back from the app clock (`nowWall()`), not the raw system clock.
//
// Read from the raw clock, the window moved under a simulated history: the
// titration gate (clock pinned to 2026-11-16) went red on main from 2026-12-14
// with no code change. Release behaviour is identical: `nowWall()` is
// `DateTime.now()` there.
//
// The clock is pinned far from the real date in both directions, so a raw
// `DateTime.now()` in either function fails a case on any run date.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('analyzer_clock_seam');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tempDir.path,
    );
    Hive.init(tempDir.path);
    GuardedBox.testBypassOwnership = true;
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    await Hive.openBox(HiveService.exerciseBoxName);
    HiveService.instance.markInitializedForTests();
    await HiveUserSession.openForUser('aaaaaaaa-bbbb-cccc-dddd-eeeeeeee7714');
    await HiveService.instance.exerciseBox.putAll({
      'x1': {'id': 'x1', 'name': 'Seam Press', 'primary_muscles': ['chest']},
      'x2': {'id': 'x2', 'name': 'Seam Row', 'primary_muscles': ['back']},
    });
  });

  tearDownAll(() async {
    await HiveUserSession.closeAll();
    GuardedBox.testBypassOwnership = false;
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async => HiveService.instance.workoutBox.clear());
  tearDown(resetTestClock);

  String key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Twenty logged days ending [last]; the back lift carries far less volume.
  Future<void> logLifts(DateTime last) async {
    for (var i = 0; i < 20; i++) {
      final date = key(last.subtract(Duration(days: i)));
      for (final (name, kg) in [('Seam Press', 100), ('Seam Row', 10)]) {
        await HiveService.instance.workoutBox.put('exlog_${date}_$name', {
          'exercise_name': name,
          'date': date,
          'logging_type': 'weight_reps',
          'sets': [
            {'weight_kg': kg, 'reps_completed': 8},
          ],
        });
      }
    }
  }

  Future<void> logSwap(DateTime on) => HiveService.instance.workoutBox.put('schedule_${key(on)}', {
        'date': key(on),
        'exercises': [
          {'exercise_name': 'Seam Press', 'swapped_from': 'Old Press'},
        ],
      });

  group('clock pinned in the past: rows just before it are inside the window', () {
    final pinned = DateTime(2020, 6, 15, 9);

    test('weakMuscles', () async {
      setTestClockTo(pinned);
      await logLifts(pinned.subtract(const Duration(days: 1)));
      expect(TrainingHistoryAnalyzer.weakMuscles(), ['back']);
    });

    test('demotedExercises', () async {
      setTestClockTo(pinned);
      await logSwap(pinned.subtract(const Duration(days: 10)));
      expect(TrainingHistoryAnalyzer.demotedExercises(), {'Old Press'});
    });
  });

  group('clock pinned in the future: rows of the real present are outside it', () {
    final pinned = DateTime(2099, 6, 15, 9);

    test('weakMuscles', () async {
      setTestClockTo(pinned);
      await logLifts(DateTime.now());
      expect(TrainingHistoryAnalyzer.weakMuscles(), isEmpty);
    });

    test('demotedExercises', () async {
      setTestClockTo(pinned);
      await logSwap(DateTime.now());
      expect(TrainingHistoryAnalyzer.demotedExercises(), isEmpty);
    });
  });
}
