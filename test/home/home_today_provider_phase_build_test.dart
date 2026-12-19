// OI-646 (diagnose a7c3d1): Home's providers follow the phase-build signal.
// A ProviderContainer on a real Hive session; the signal is set through its
// test seam (the real advance is driven in
// test/contracts/phase_build_running_signal_test.dart).
//
// Run: TZ=Asia/Kolkata flutter test test/home/home_today_provider_phase_build_test.dart
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

const _user = 'ad0a11ce-3c3c-4141-9999-c0ffeec0ffee';
const _other = 'bbbbbbbb-3c3c-4141-9999-c0ffeec0ffee';

String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> _row(String date, String name) => {
      'date': date,
      'phase': 3,
      'week': 1,
      'day_of_week': 0,
      'type': 'workout',
      'status': 'planned',
      'workout_name': name,
      'exercises': <dynamic>[],
    };

void main() {
  late Directory tempDir;
  late ProviderContainer c;
  // The providers read "today" from the device clock.
  final today = DateTime.now();
  final monday = DateTime(today.year, today.month, today.day)
      .subtract(Duration(days: today.weekday - 1));
  final todayKey = 'schedule_${_ymd(today)}';

  /// Lets the tick listener's invalidation and the rebuild it causes land.
  Future<void> settle() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('home_phase_build_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    Hive.init(tempDir.path);
    await Hive.openBox(HiveService.foodBoxName);
    await Hive.openBox(HiveService.syncBoxName);
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    await Hive.openBox(HiveService.exerciseBoxName);
    HiveService.debugMarkInitializedForTests();
    GuardedBox.testBypassOwnership = true;
    debugAuthUidResolverForTests = () => HiveUserSession.currentOwnerFullId;
  });

  tearDownAll(() async {
    debugAuthUidResolverForTests = null;
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(_user);
    await HiveService.instance.userBox.clear();
    await HiveService.instance.workoutBox.clear();
    await HiveService.instance.configBox.clear();
    HiveUserSession.debugCurrentUidResolverForTests = () => _user;
    debugResetAdvanceLockForTests();
    // A plan whose window covers this week, with a workout on its Monday, so
    // the plan provider has a plan and never starts its repair.
    await MigratedKey.write('plan_start_date', monday.toIso8601String());
    await MigratedKey.write('plan_end_date',
        monday.add(const Duration(days: 27)).toIso8601String());
    final box = HiveService.instance.workoutBox;
    await box.put('current_plan', {'phase': 3, 'week_plans': <dynamic>[]});
    await box.put('schedule_${_ymd(monday)}', _row(_ymd(monday), 'Monday'));
    await UserRepository.instance.saveProgress({'current_phase': 3});
    await UserRepository.instance.saveProfile({
      'primary_goal': 'build_muscle',
      'equipment_access': 'full_gym',
      'days_per_week': 4,
      'fitness_experience': 'intermediate',
    });
    c = ProviderContainer();
  });

  tearDown(() async {
    c.dispose();
    debugResetAdvanceLockForTests();
    HiveUserSession.debugCurrentUidResolverForTests = null;
  });

  test('todayWorkoutProvider holds what it read (the staleness) and re-reads '
      'on each edge of a build', () async {
    await HiveService.instance.workoutBox.delete(todayKey);
    final sub = c.listen(todayWorkoutProvider, (_, __) {});
    addTearDown(sub.close);
    expect(c.read(todayWorkoutProvider), isNull);

    await HiveService.instance.workoutBox
        .put(todayKey, _row(_ymd(today), 'Push'));
    await settle();
    expect(c.read(todayWorkoutProvider), isNull,
        reason: 'a Hive write alone does not rebuild the provider');

    debugSetPhaseBuildRunning(_user, true);
    await settle();
    expect(c.read(phaseBuildRunningProvider), isTrue);
    expect(c.read(todayWorkoutProvider)?['workout_name'], 'Push',
        reason: 're-read when the build starts');

    await HiveService.instance.workoutBox
        .put(todayKey, _row(_ymd(today), 'Pull'));
    debugSetPhaseBuildRunning(_user, false);
    await settle();
    expect(c.read(phaseBuildRunningProvider), isFalse);
    expect(c.read(todayWorkoutProvider)?['workout_name'], 'Pull',
        reason: 're-read when the build ends');
  });

  test('the calendar week re-reads on each edge', () async {
    final sub = c.listen(calendarWeekProvider, (_, __) {});
    addTearDown(sub.close);
    final first = c.read(calendarWeekProvider);

    debugSetPhaseBuildRunning(_user, true);
    await settle();
    final second = c.read(calendarWeekProvider);
    expect(identical(second, first), isFalse);

    debugSetPhaseBuildRunning(_user, false);
    await settle();
    expect(identical(c.read(calendarWeekProvider), second), isFalse);
  });

  test('the insight says the phase is being prepared while a build runs',
      () async {
    final sub = c.listen(aiInsightProvider, (_, __) {});
    addTearDown(sub.close);
    final idle = c.read(aiInsightProvider);
    expect(idle, isNot('Your next phase is being prepared.'));

    debugSetPhaseBuildRunning(_user, true);
    await settle();
    expect(c.read(aiInsightProvider), 'Your next phase is being prepared.');

    debugSetPhaseBuildRunning(_user, false);
    await settle();
    expect(c.read(aiInsightProvider), idle);
  });

  test('currentPlanProvider does NOT rebuild when a build starts (the window '
      'can be written with no row yet) and DOES when it ends', () async {
    final sub = c.listen(currentPlanProvider, (_, __) {});
    addTearDown(sub.close);
    final before = c.read(currentPlanProvider);
    expect(before.hasPlan, isTrue);

    debugSetPhaseBuildRunning(_user, true);
    // The half-written state of a real build: the new window, no row in it.
    final next = monday.add(const Duration(days: 28));
    await MigratedKey.write('plan_start_date', next.toIso8601String());
    await MigratedKey.write(
        'plan_end_date', next.add(const Duration(days: 27)).toIso8601String());
    await settle();
    expect(identical(c.read(currentPlanProvider), before), isTrue,
        reason: 'no rebuild on the true edge');
    expect(c.read(currentPlanProvider).hasPlan, isTrue);

    // The build finishes: the rows of the new window are there.
    await HiveService.instance.workoutBox
        .put('schedule_${_ymd(next)}', _row(_ymd(next), 'Next Monday'));
    debugSetPhaseBuildRunning(_user, false);
    await settle();
    final after = c.read(currentPlanProvider);
    expect(identical(after, before), isFalse,
        reason: 'the false edge re-reads the plan');
    expect(after.hasPlan, isTrue);
    expect(after.weeks.first.first.name.toUpperCase(), 'NEXT MONDAY');
  });

  test('a build of ANOTHER account is not this account\'s: the signal stays '
      'false and nothing re-reads', () async {
    await HiveService.instance.workoutBox.delete(todayKey);
    final sub = c.listen(todayWorkoutProvider, (_, __) {});
    addTearDown(sub.close);
    expect(c.read(todayWorkoutProvider), isNull);
    await HiveService.instance.workoutBox
        .put(todayKey, _row(_ymd(today), 'Push'));

    debugSetPhaseBuildRunning(_other, true);
    await settle();
    expect(c.read(phaseBuildRunningProvider), isFalse);
    expect(c.read(todayWorkoutProvider), isNull);
    debugSetPhaseBuildRunning(_other, false);
  });

  test('the switch disable_pro_phase_ensure keeps the signal false', () async {
    await HiveService.instance.configBox.put('disable_pro_phase_ensure', true);
    debugSetPhaseBuildRunning(_user, true);
    await settle();
    expect(c.read(phaseBuildRunningProvider), isFalse);
    debugSetPhaseBuildRunning(_user, false);
  });

  test('a disposed container no longer listens to the tick', () async {
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = old);

    final own = ProviderContainer();
    expect(own.read(phaseBuildRunningProvider), isFalse);
    own.dispose();

    debugSetPhaseBuildRunning(_user, true);
    debugSetPhaseBuildRunning(_user, false);
    await settle();
    expect(errors, isEmpty,
        reason: 'a listener left on the tick would invalidate a disposed ref');
  });
}
