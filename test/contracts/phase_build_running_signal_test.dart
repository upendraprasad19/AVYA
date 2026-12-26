// BEHAVIORAL contract: the phase-build signal (OI-646, diagnose a7c3d1, plan
// docs/plans/web-obs-home-preparing-phase.md, section 5 test 2; concept
// `phase_build_running_signal`).
//
// THE FOUNDER'S CASE (web app, 2026-12-07): right after login a PRO user whose
// phase had ended saw REST DAY and "WK 1 PHASE 5" on Home while the next phase
// was being built. The build writes the plan window first, then the rows, then
// awaits the plan push, and commits the phase number LAST; Home had no way to
// know a build was running. `phaseBuildRunningFor(uid)` is that knowledge.
// These tests drive the REAL advance on a real Hive and the real generator
// (the harness of pro_phase_ensure_current_behavioral_test.dart), holding the
// plan push, which sits AFTER the rows and BEFORE the commit.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/phase_build_running_signal_test.dart
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/app_events_service.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/date_utils.dart' show formatDateKey;
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';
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

/// Fri 2026-10-16, 09:30: the pinned moment of the ensure harness.
final _today = DateTime(2026, 10, 16, 9, 30);

/// A schedule service whose generation does not finish normally: it says the
/// phase is expired, then throws or reports "nothing generated". The seam is
/// INSIDE generation (a throwing plan push is swallowed by the real service).
class _FailingSchedule implements WorkoutScheduleService {
  _FailingSchedule({required this.throws});
  final bool throws;
  bool sawRunning = false;
  Object? preferredDays;

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #isPhaseExpired) return true;
    if (i.memberName == #currentPhaseCompletionRate) return 1.0;
    if (i.memberName == #autoGenerateNextPhaseIfNeeded) {
      preferredDays = i.namedArguments[#preferredDays];
      return () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        sawRunning = phaseBuildRunningFor(_user);
        if (throws) throw StateError('generation failed');
        return (generated: false, repeated: false);
      }();
    }
    return super.noSuchMethod(i);
  }
}

/// Says "expired" to every caller and holds each generation until released.
class _HeldSchedule implements WorkoutScheduleService {
  final holds = <Completer<void>>[];

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #isPhaseExpired) return true;
    if (i.memberName == #currentPhaseCompletionRate) return 1.0;
    if (i.memberName == #autoGenerateNextPhaseIfNeeded) {
      final hold = Completer<void>();
      holds.add(hold);
      return hold.future.then((_) => (generated: false, repeated: false));
    }
    return super.noSuchMethod(i);
  }
}

Future<void> _until(bool Function() ok, String what) async {
  final end = DateTime.now().add(const Duration(seconds: 60));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late Directory tempDir;
  var ticks = 0;
  void onTick() => ticks++;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('phase_build_signal_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    Hive.init(tempDir.path);
    await Hive.openBox(HiveService.foodBoxName);
    await Hive.openBox(HiveService.syncBoxName);
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    final exBox = await Hive.openBox(HiveService.exerciseBoxName);
    final rows =
        jsonDecode(File('assets/data/exercise_library.json').readAsStringSync())
            as List;
    for (final r in rows.whereType<Map>()) {
      await exBox.put(
        (r['id'] ?? r['name']).toString(),
        Map<String, dynamic>.from(r),
      );
    }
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
    // This phone has read the accepted suggestions before; a new phone waits
    // for them first (pro_phase_ensure_current_behavioral_test.dart).
    ProposalDecisionStore.resetForTests();
    await ProposalDecisionStore.mergeCloudRows([], expectedOwner: _user);
    setTestClockTo(_today);
    HiveUserSession.debugCurrentUidResolverForTests = () => _user;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(_user);
    SyncService.instance.debugSetLastRestoreWithheldReasonForTest(null);
    SyncService.pausedForSimulation = false;
    debugResetProPhaseEnsureState();
    debugResetAdvanceLockForTests();
    AppEventsService.debugCapture = [];
    ticks = 0;
    phaseBuildTick.addListener(onTick);
  });

  tearDown(() async {
    phaseBuildTick.removeListener(onTick);
    final pending = DayRolloverObserver.debugLastEnsure;
    if (pending != null) await pending;
    SyncService.debugPlanPushOverride = null;
    AppEventsService.debugCapture = null;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    SyncService.instance.debugSetLastRestoreWithheldReasonForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    debugResetAdvanceLockForTests();
    resetTestClock();
  });

  int phaseNow() =>
      (UserRepository.instance.getProgress()!['current_phase'] as num).toInt();

  test('held between the rows and the commit: the signal is up, the window is '
      'the NEW one, rows of it exist and the phase is still the OLD number '
      '(the founder\'s "WK 1 PHASE 5" state); released: down, committed, one '
      'tick per edge', () async {
    await _seedRestoredProUser();
    final reached = Completer<void>();
    final release = Completer<void>();
    // A failed expectation must not leave the build held (tearDown awaits it).
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    SyncService.debugPlanPushOverride = () {
      if (!reached.isCompleted) reached.complete();
      return release.future;
    };
    expect(phaseBuildRunningFor(_user), isFalse);

    final run = ensureProPhaseAfterRestore(site: 'rollover');
    expect(phaseBuildRunningFor(_user), isTrue,
        reason: 'raised before the first await of the ensure path');
    expect(ticks, 1);
    await reached.future.timeout(const Duration(seconds: 60));

    final read = WorkoutScheduleReadService.instance;
    expect(phaseBuildRunningFor(_user), isTrue);
    expect(read.isPhaseExpired(), isFalse,
        reason: 'the new window is written: nothing looks expired');
    final start = read.getPlanStartDate()!;
    expect(DateTime(start.year, start.month, start.day), DateTime(2026, 10, 12));
    expect(
      HiveService.instance.workoutBox.keys
          .whereType<String>()
          .where((k) => k.startsWith('schedule_2026-10-1') && k.compareTo('schedule_2026-10-12') >= 0),
      isNotEmpty,
      reason: 'rows of the new window are written',
    );
    expect(phaseNow(), 3, reason: 'the phase number is committed LAST');
    expect(phaseBuildRunningFor(_other), isFalse,
        reason: 'another account never reads this build');
    expect(phaseBuildRunningFor(null), isFalse);

    release.complete();
    expect(await run, ProPhaseEnsureOutcome.generated);
    expect(phaseBuildRunningFor(_user), isFalse);
    expect(phaseNow(), 4);
    expect(ticks, 2, reason: 'one tick for the raise, one for the end');
    expect(debugNoPhaseBuildLeft, isTrue);
  });

  test('a user who is not PRO, and a phase that is not expired, never raise '
      'it', () async {
    await _seedRestoredProUser(pro: false);
    await ensureProPhaseAfterRestore(site: 'rollover');
    expect(ticks, 0);

    await MigratedKey.write('isPro', true);
    await MigratedKey.write('expiresAt',
        DateTime.now().add(const Duration(days: 365)).toIso8601String());
    await MigratedKey.write(
        'plan_end_date', DateTime(2026, 11, 8).toIso8601String());
    await HiveService.instance.workoutBox.put('schedule_2026-10-16', {
      'date': '2026-10-16',
      'phase': 3,
      'week': 1,
      'day_of_week': 4,
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'x',
      'exercises': <dynamic>[],
    });
    expect(WorkoutScheduleReadService.instance.isPhaseExpired(), isFalse);
    await ensureProPhaseAfterRestore(site: 'heal');
    expect(ticks, 0);
    expect(phaseBuildRunningFor(_user), isFalse);
  });

  for (final throws in [true, false]) {
    test(
        throws
            ? 'a generation that THROWS lowers it'
            : 'a generation that returns "nothing generated" lowers it',
        () async {
      await _seedRestoredProUser();
      final fake = _FailingSchedule(throws: throws);
      final c = ProviderContainer(overrides: [
        // ignore: deprecated_member_use
        workoutScheduleServiceProvider.overrideWithValue(fake),
      ]);
      addTearDown(c.dispose);

      if (throws) {
        await expectLater(advanceProPhaseIfExpiredIn(c), throwsStateError);
      } else {
        expect(await advanceProPhaseIfExpiredIn(c), isFalse);
      }
      expect(fake.sawRunning, isTrue,
          reason: 'the signal was up while the generation ran');
      expect(phaseBuildRunningFor(_user), isFalse);
      expect(debugNoPhaseBuildLeft, isTrue);
      expect(ticks, 2);
    });
  }

  test('the automatic next phase is built on the days the user chose '
      '(AS5b-2 D3)', () async {
    for (final (days, passed) in [
      (null, null),
      ([1, 3, 5], [0, 2, 4]),
    ]) {
      await _seedRestoredProUser();
      final profile = HiveService.instance.userBox.get('profile');
      await HiveService.instance.userBox.put('profile',
          {if (profile is Map) ...profile, 'days_per_week': 3});
      if (days != null) {
        ProposalDecisionStore.resetForTests();
        await ProposalDecisionStore.append(
            ProposalDecisionStore.add(
                ProposalCode.t1, 't1', ProposalDecisionKind.accepted,
                variant: ProposalVariant.full,
                payload: {kProposalValueKey: days}),
            expectedOwner: _user);
      }
      final fake = _FailingSchedule(throws: false);
      final c = ProviderContainer(overrides: [
        // ignore: deprecated_member_use
        workoutScheduleServiceProvider.overrideWithValue(fake),
      ]);
      addTearDown(c.dispose);
      await advanceProPhaseIfExpiredIn(c);
      expect(fake.sawRunning, isTrue);
      expect(fake.preferredDays, passed);
    }
    // The same choice through the real generator (Phase IV: 2026-10-12 on).
    expect(await ensureProPhaseAfterRestore(site: 'rollover'),
        ProPhaseEnsureOutcome.generated);
    for (var i = 0; i < 28; i++) {
      final d = DateTime(2026, 10, 12 + i);
      final row = HiveService.instance.workoutBox
          .get('schedule_${formatDateKey(d)}') as Map;
      expect(row['type'] == 'workout', [1, 3, 5].contains(d.weekday),
          reason: '$d');
    }
  });

  test('a declined commit (the account switches during the build) lowers the '
      'count of the account that STARTED it; nothing is left for either',
      () async {
    await _seedRestoredProUser();
    var sawRunningForStarter = false;
    SyncService.debugPlanPushOverride = () async {
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(_other);
      sawRunningForStarter =
          phaseBuildRunningFor(_user) && !phaseBuildRunningFor(_other);
    };

    final out = await ensureProPhaseAfterRestore(site: 'heal');

    expect(out, ProPhaseEnsureOutcome.declined);
    expect(sawRunningForStarter, isTrue);
    expect(phaseBuildRunningFor(_user), isFalse);
    expect(phaseBuildRunningFor(_other), isFalse);
    expect(debugNoPhaseBuildLeft, isTrue,
        reason: 'the end lowers the key it raised, not the current owner\'s');
  });

  test('two bodies overlapping (the lock switched off): the signal stays up '
      'until the SECOND ends', () async {
    // With the real services a second body cannot pass the guards: the first
    // one's window write is in the box before any later caller runs (measured:
    // a second ensure answers deferredRestoreIncomplete). The count is the
    // guard for a schedule that still reads "expired"; this fake is one.
    await _seedRestoredProUser();
    await HiveService.instance.configBox.put(kDisablePhaseAdvanceLockKey, true);
    final fake = _HeldSchedule();
    final c = ProviderContainer(overrides: [
      // ignore: deprecated_member_use
      workoutScheduleServiceProvider.overrideWithValue(fake),
    ]);
    addTearDown(c.dispose);
    addTearDown(() {
      for (final h in fake.holds) {
        if (!h.isCompleted) h.complete();
      }
    });

    final a = advanceProPhaseIfExpiredIn(c);
    final b = advanceProPhaseIfExpiredIn(c);
    await _until(() => fake.holds.length == 2, 'both bodies generating');
    expect(ticks, 2, reason: 'both bodies passed the guards and raised');
    expect(phaseBuildRunningFor(_user), isTrue);

    fake.holds[0].complete();
    await _until(() => ticks == 3, 'the first body to end');
    expect(phaseBuildRunningFor(_user), isTrue,
        reason: 'one body is still generating');

    fake.holds[1].complete();
    await a;
    await b;
    expect(ticks, 4);
    expect(phaseBuildRunningFor(_user), isFalse);
    expect(debugNoPhaseBuildLeft, isTrue);
  });
}

/// A RESTORED PRO user in the founder's state: Phase III window Mon 2026-09-14
/// → Sun 2026-10-11, progress at phase 3, the plan blob stamped [blobPhase],
/// past-phase rows for I and II, Phase III rows (the last completed on Oct 9),
/// nothing from today onward — so `isPhaseExpired()` is true on 2026-10-16.
Future<void> _seedRestoredProUser({bool pro = true, int blobPhase = 3}) async {
  if (pro) {
    await MigratedKey.write('isPro', true);
    await MigratedKey.write(
      'expiresAt',
      DateTime.now().add(const Duration(days: 365)).toIso8601String(),
    );
  }
  await MigratedKey.write(
    'plan_start_date',
    DateTime(2026, 9, 14).toIso8601String(),
  );
  await MigratedKey.write(
    'plan_end_date',
    DateTime(2026, 10, 11).toIso8601String(),
  );
  final box = HiveService.instance.workoutBox;
  await box.put('current_plan', {
    'phase': blobPhase,
    'week_plans': <dynamic>[],
  });
  Future<void> row(
    String date,
    int phase, {
    String status = 'completed',
    String type = 'workout',
  }) => box.put('schedule_$date', {
    'date': date,
    'phase': phase,
    'week': 1,
    'day_of_week': 0,
    'type': type,
    'status': status,
    'workout_name': 'x',
    'exercises': <dynamic>[],
  });
  await row('2026-07-20', 1);
  await row('2026-08-17', 2);
  await row('2026-09-14', 3);
  await row('2026-09-28', 3);
  await row('2026-10-07', 3);
  await row('2026-10-08', 3, status: 'planned');
  await row('2026-10-09', 3);
  await row('2026-10-10', 3, status: 'planned');
  await row('2026-10-11', 3, status: 'rest', type: 'rest');
  await UserRepository.instance.saveProgress({
    'current_phase': 3,
    'current_week': 4,
    'total_workouts_done': 34,
    'current_streak_weeks': 3,
    'streak_freezes_available': 1,
  });
  await UserRepository.instance.saveProfile({
    'primary_goal': 'build_muscle',
    'equipment_access': 'full_gym',
    'days_per_week': 4,
    'fitness_experience': 'intermediate',
  });
}
