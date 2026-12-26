// BEHAVIORAL TEST — hold_week_materialization (free-tier "Hold the Line")
//
// Concept:  hold_week_materialization
// Writer:   lib/core/services/workout_schedule_write_service.dart holdWeek()
// Reader:   Hive schedule_* rows + MigratedKey('plan_end_date' / 'plan_start_date')
//
// Pins the mechanic the ×2 review converged on. Each assertion FAILS if the
// mechanic regresses to the deleted redoWeek4's behavior:
//   1. First hold sources the PEAK week (plan_start+14), FLAT loads, stamps
//      'week'=4+N / is_hold / hold_ordinal, extends plan_end.  (not the
//      trailing/deload week; not 'week_number'; no decay)
//   2. rollStart is a Monday and a whole number of weeks from plan_start.
//   3. Every 4th hold sources the DELOAD week (plan_start+21).
//   4. Ordinal is gap-proof — a late return counts holds taken, not span.
//   5. Crash-idempotent — a partial hold at rollStart recomputes the SAME
//      ordinal on retry (no deload-cadence drift).
//   6. holdWeek NEVER writes plan_start (the #6 phantom-phase constraint).
//   7. A concurrent double-call yields exactly ONE hold.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/app_events_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_write_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/date_utils.dart' show formatDateKey;
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/reschedule_week_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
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

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  late Directory tempDir;
  const fakeUserId = 'aaaaaaaa-bbbb-cccc-dddd-000000000021';

  // plan_start = Monday 2026-06-01; plan_end = +27 = Sunday 2026-06-28.
  final planStart = DateTime(2026, 6, 1);
  final planEnd = planStart.add(const Duration(days: 27));

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('holdweek_behavioral_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    Hive.init(tempDir.path);
    await Hive.openBox(HiveService.exerciseBoxName);
    await Hive.openBox(HiveService.foodBoxName);
    await Hive.openBox(HiveService.syncBoxName);
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    HiveService.debugMarkInitializedForTests();
    GuardedBox.testBypassOwnership = true;
  });

  tearDownAll(() async {
    resetTestClock();
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveUserSession.openForUser(fakeUserId);
    await MigratedKey.write('plan_start_date', planStart.toIso8601String());
    await MigratedKey.write('plan_end_date', planEnd.toIso8601String());
    // Seed 4 weeks; each day carries a `src_week` marker (survives the verbatim
    // copy) so we can assert WHICH week a hold sourced. wk3 = Peak, wk4 = deload.
    for (int week = 1; week <= 4; week++) {
      for (int d = 0; d < 7; d++) {
        final date = planStart.add(Duration(days: (week - 1) * 7 + d));
        await WorkoutWriteService.instance.upsertScheduled(
          date: date,
          entry: {
            'type': 'workout',
            'date': formatDateKey(date),
            'week': week,
            'phase': 1,
            'src_week': week,
            'status': 'planned',
            'exercises': <Map<String, dynamic>>[
              {'name': 'Squat', 'sets': 3, 'reps': 5, 'weight': 100.0 + week},
            ],
          },
          source: WriteSource.schedSwap,
        );
      }
    }
  });

  tearDown(() async {
    resetTestClock();
    final box = HiveService.instance.workoutBox;
    for (final k in box.keys
        .where((k) => k.toString().startsWith('schedule_'))
        .toList()) {
      await box.delete(k);
    }
    await HiveUserSession.closeAll();
  });

  Map? rowAt(DateTime date) {
    final raw = HiveService.instance.workoutBox
        .get('schedule_${formatDateKey(date)}');
    return raw is Map ? raw : null;
  }

  test(
      'first hold sources the Peak week, hold_ordinal=1, week=5, is_hold, FLAT '
      'loads; extends plan_end', () async {
    setTestClockTo(DateTime(2026, 6, 29, 10)); // Monday right after plan_end
    final rollStart = DateTime(2026, 6, 29);

    await WorkoutScheduleWriteService.instance.holdWeek();

    final first = rowAt(rollStart);
    expect(first, isNotNull);
    expect(first!['src_week'], 3,
        reason: 'must copy the PEAK week (wk3), not the trailing deload week');
    expect(first['hold_ordinal'], 1);
    expect(first['is_hold'], true);
    expect(first['week'], 5,
        reason: "stamp 'week'=4+N (the field the push maps to week_number)");
    final ex = (first['exercises'] as List).cast<Map>().first;
    expect(ex['weight'], 103.0, reason: 'FLAT — the Peak load is copied verbatim');

    final newEnd = MigratedKey.read<String>('plan_end_date');
    expect(DateTime.parse(newEnd!), rollStart.add(const Duration(days: 6)));
  });

  test('rollStart is a Monday and (rollStart - plan_start) % 7 == 0', () async {
    setTestClockTo(DateTime(2026, 7, 1, 9)); // Wednesday
    await WorkoutScheduleWriteService.instance.holdWeek();
    final rollStart = DateTime(2026, 6, 29); // Monday of that week (backdate)
    expect(rollStart.weekday, DateTime.monday);
    expect(rowAt(rollStart), isNotNull,
        reason: "materialized at THIS week's Monday (backdate)");
    expect(rollStart.difference(planStart).inDays % 7, 0);
  });

  test('every 4th hold sources the deload week; earlier holds the Peak',
      () async {
    final rollStarts = <DateTime>[];
    for (int i = 0; i < 4; i++) {
      setTestClockTo(DateTime(2026, 6, 29).add(Duration(days: i * 7 + 2)));
      await WorkoutScheduleWriteService.instance.holdWeek();
      rollStarts.add(DateTime(2026, 6, 29).add(Duration(days: i * 7)));
    }
    expect(rowAt(rollStarts[0])!['src_week'], 3);
    expect(rowAt(rollStarts[0])!['hold_ordinal'], 1);
    expect(rowAt(rollStarts[2])!['src_week'], 3);
    expect(rowAt(rollStarts[2])!['hold_ordinal'], 3);
    expect(rowAt(rollStarts[3])!['src_week'], 4,
        reason: 'the 4th hold (N%4==0) copies the deload week');
    expect(rowAt(rollStarts[3])!['hold_ordinal'], 4);
  });

  test('a late return numbers the hold by holds-taken, not calendar span',
      () async {
    setTestClockTo(DateTime(2026, 6, 29, 10));
    await WorkoutScheduleWriteService.instance.holdWeek();
    expect(rowAt(DateTime(2026, 6, 29))!['hold_ordinal'], 1);

    // Vanish for weeks, then return far later → this is hold 2, not hold ~9.
    setTestClockTo(DateTime(2026, 8, 5, 10)); // Wednesday, weeks later (gap)
    await WorkoutScheduleWriteService.instance.holdWeek();
    final rollStart2 = DateTime(2026, 8, 3); // Monday of that week
    expect(rowAt(rollStart2)!['hold_ordinal'], 2,
        reason: 'gap-proof — a span-based ordinal would mis-fire the cadence');
  });

  test('a crash-partial hold at rollStart recomputes to the SAME ordinal on '
      'retry', () async {
    setTestClockTo(DateTime(2026, 6, 29, 10));
    final rollStart = DateTime(2026, 6, 29);
    // Simulate a CRASHED hold 1: rows stamped hold_ordinal=1 at rollStart, but
    // plan_end NOT yet extended (crash before the final write).
    for (int d = 0; d < 7; d++) {
      final date = rollStart.add(Duration(days: d));
      await WorkoutWriteService.instance.upsertScheduled(
        date: date,
        entry: {
          'type': 'workout',
          'date': formatDateKey(date),
          'week': 5,
          'is_hold': true,
          'hold_ordinal': 1,
          'src_week': 3,
          'status': 'planned',
          'exercises': <Map<String, dynamic>>[],
        },
        source: WriteSource.schedSwap,
      );
    }
    expect(MigratedKey.read<String>('plan_end_date'), planEnd.toIso8601String());

    await WorkoutScheduleWriteService.instance.holdWeek();

    expect(rowAt(rollStart)!['hold_ordinal'], 1,
        reason: 'the crash-partial AT rollStart is excluded from the ordinal '
            'scan → retry is idempotent (not bumped to 2)');
    expect(MigratedKey.read<String>('plan_end_date'),
        rollStart.add(const Duration(days: 6)).toIso8601String());
  });

  group('FOB-5 — a hold must be OBSERVABLE (hold_week_started telemetry)', () {
    setUp(() => AppEventsService.debugCapture = []);
    tearDown(() => AppEventsService.debugCapture = null);

    test('a materialized hold emits hold_week_started carrying its ordinal',
        () async {
      await WorkoutScheduleWriteService.instance.holdWeek();

      final events = AppEventsService.debugCapture!
          .where((e) => e.event == 'hold_week_started')
          .toList();
      expect(events, hasLength(1),
          reason: 'exactly one event per materialized hold');
      expect(events.single.metadata?['ordinal'], 1,
          reason: 'the ordinal is what makes holds COUNTABLE — without it the '
              'founder metric can total holds but never distinguish H1 from a '
              'user who has held four times');
    });

    test('each successive hold emits its own ascending ordinal', () async {
      await WorkoutScheduleWriteService.instance.holdWeek();
      setTestClockTo(nowWall().add(const Duration(days: 7)));
      await WorkoutScheduleWriteService.instance.holdWeek();

      final ordinals = AppEventsService.debugCapture!
          .where((e) => e.event == 'hold_week_started')
          .map((e) => e.metadata?['ordinal'])
          .toList();
      expect(ordinals, [1, 2]);
    });

    test('the mutex no-op does NOT emit a second event', () async {
      // Two overlapping calls yield exactly ONE hold (pinned elsewhere in this
      // file); the telemetry must agree, or holds_started_* over-counts every
      // double-tap on the Keep Training button.
      final f1 = WorkoutScheduleWriteService.instance.holdWeek();
      final f2 = WorkoutScheduleWriteService.instance.holdWeek();
      await Future.wait([f1, f2]);

      expect(
          AppEventsService.debugCapture!
              .where((e) => e.event == 'hold_week_started')
              .length,
          1);
    });

    test('a THROWING telemetry sink cannot fail or truncate a committed hold',
        () async {
      // Guards the try/catch around the emit in workout_schedule_write_service.
      // `AppEventsService.log never throws` is a property of a DIFFERENT file
      // that nothing pins; the emit sits inside holdWeek's try, whose `finally`
      // only clears the mutex, so a sync throw would escape AFTER the hold is
      // committed to Hive — surfacing a materialized hold to the caller as a
      // failure AND skipping the durability push that runs past the finally.
      //
      // An unmodifiable list makes `add` throw UnsupportedError, which is the
      // cheapest faithful stand-in for that sink. Remove the try/catch and this
      // test goes red on the `holdWeek()` await itself.
      AppEventsService.debugCapture =
          List<({String event, Map<String, dynamic>? metadata})>.unmodifiable(
              const []);

      // rollStart is normalizeToMonday(nowWall()), NOT plan_end-derived, so the
      // clock has to be pinned for the row assertions below to name a date.
      setTestClockTo(DateTime(2026, 6, 29, 10));
      final rollStart = DateTime(2026, 6, 29);

      await expectLater(
          WorkoutScheduleWriteService.instance.holdWeek(), completes,
          reason: 'telemetry must never be able to fail a committed hold');
      expect(rowAt(rollStart)?['hold_ordinal'], 1,
          reason: 'the hold itself still materialized');
      expect(MigratedKey.read<String>('plan_end_date'),
          rollStart.add(const Duration(days: 6)).toIso8601String(),
          reason: 'and plan_end was still extended');
    });
  });

  test('holdWeek NEVER writes plan_start (the #6 phantom-phase constraint)',
      () async {
    final before = MigratedKey.read<String>('plan_start_date');
    setTestClockTo(DateTime(2026, 6, 29, 10));
    await WorkoutScheduleWriteService.instance.holdWeek();
    setTestClockTo(DateTime(2026, 7, 8, 10));
    await WorkoutScheduleWriteService.instance.holdWeek();
    expect(MigratedKey.read<String>('plan_start_date'), before,
        reason: 'moving plan_start would pull hold rows into pastPhaseBlocks '
            'and let current_phase over-advance');
  });

  test('two overlapping holdWeek calls yield exactly ONE hold', () async {
    setTestClockTo(DateTime(2026, 6, 29, 10));
    final rollStart = DateTime(2026, 6, 29);
    final f1 = WorkoutScheduleWriteService.instance.holdWeek();
    final f2 = WorkoutScheduleWriteService.instance.holdWeek(); // mutex → no-op
    await Future.wait([f1, f2]);

    expect(rowAt(rollStart)!['hold_ordinal'], 1);
    expect(MigratedKey.read<String>('plan_end_date'),
        rollStart.add(const Duration(days: 6)).toIso8601String(),
        reason: 'exactly one hold — plan_end extended once, not twice');
  });

  // OI-734: the coach's reschedule leaves the old day as `status: moved` with
  // its session on it, and the session stands on the new day too.
  group('a source week the coach changed (OI-734)', () {
    setUp(() => SyncService.pausedForSimulation = true);
    tearDown(() => SyncService.pausedForSimulation = false);

    DateTime dayOf(int week, int d) =>
        planStart.add(Duration(days: (week - 1) * 7 + d));

    /// Mon, Tue, Wed are sessions S0..S2 and the rest are rest days, in the
    /// shape the plan writer gives both.
    Future<void> seed(int week) async {
      for (var d = 0; d < 7; d++) {
        final session = d < 3;
        await WorkoutWriteService.instance.upsertScheduled(
          date: dayOf(week, d),
          entry: {
            'date': formatDateKey(dayOf(week, d)),
            'phase': 1,
            'week': week,
            'day_of_week': d,
            'type': session ? 'workout' : 'rest',
            'workout_name': session ? 'S$d' : 'Rest Day',
            'workout_focus': session ? 'Full Body' : 'Recovery & mobility',
            'exercises': <Map<String, dynamic>>[
              if (session) {'name': 'Squat', 'sets': 3, 'reps': '5'},
            ],
            'week_character': 'Peak',
            'status': session ? 'planned' : 'rest',
            'completed_at': null,
            'is_swapped': false,
            'original_date': null,
          },
          source: WriteSource.planGenerator,
        );
      }
    }

    var intents = 0;

    /// The real coach reschedule; [to] null drops the day.
    Future<void> coach(int week, int from, int? to) async {
      // A used intent id is skipped without a word, also across tests.
      final id = 'oi734-${DateTime.now().microsecondsSinceEpoch}-${intents++}';
      RescheduleWeekPlanner.instance.cache(id, [
        RescheduleMove(
          fromDate: formatDateKey(dayOf(week, from)),
          toDate: to == null ? null : formatDateKey(dayOf(week, to)),
          action: to == null ? RescheduleAction.drop : RescheduleAction.move,
          workoutName: 'S$from',
        ),
      ]);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final result = await ToolDispatcher.instance.execute(
        container.read(_refProvider),
        ToolIntent(
          id: id,
          type: 'reschedule_week',
          payload: const {},
          confirmationClass: ConfirmationClass.destructive,
          previewSummary: 'x',
          createdAt: DateTime.now(),
        ),
      );
      expect(result.success, isTrue, reason: '$result');
      expect(rowAt(dayOf(week, from))!['status'],
          to == null ? 'dropped' : 'moved');
    }

    /// The hold's seven names, after a hold that starts on 29 June.
    Future<List<Object?>> hold() async {
      setTestClockTo(DateTime(2026, 6, 29, 10));
      expect(await WorkoutScheduleWriteService.instance.holdWeek(),
          HoldWeekOutcome.written);
      return [
        for (var d = 0; d < 7; d++) rowAt(dayOf(5, d))!['workout_name'],
      ];
    }

    const rest = 'Rest Day';

    test('a moved session is in the hold once, on its new day', () async {
      await seed(3);
      await coach(3, 1, 5);
      expect(await hold(), ['S0', rest, 'S2', rest, rest, 'S1', rest]);
      expect(rowAt(dayOf(5, 5))!['status'], 'planned');
    });

    test('the day it left is the plan\'s own rest day', () async {
      await seed(3);
      await coach(3, 1, 5);
      await hold();
      // Thursday was a rest day in the plan and is copied; Tuesday is built.
      Map<String, dynamic> plain(int d) =>
          Map<String, dynamic>.from(rowAt(dayOf(5, d))!)
            ..remove('updated_at_ms');
      expect(plain(1),
          {...plain(3), 'date': formatDateKey(dayOf(5, 1)), 'day_of_week': 1});
    });

    test('moved twice: only where it ended', () async {
      await seed(3);
      await coach(3, 1, 4);
      await coach(3, 4, 6);
      expect(await hold(), ['S0', rest, 'S2', rest, rest, rest, 'S1']);
    });

    test('moved, then the new day swapped with a rest day: still once',
        () async {
      await seed(3);
      await coach(3, 1, 5);
      final sat = Map<String, dynamic>.from(rowAt(dayOf(3, 5))!);
      final sun = Map<String, dynamic>.from(rowAt(dayOf(3, 6))!);
      for (final (d, row) in [(5, sun), (6, sat)]) {
        await WorkoutWriteService.instance.upsertScheduled(
          date: dayOf(3, d),
          entry: {...row, 'date': formatDateKey(dayOf(3, d)), 'day_of_week': d},
          source: WriteSource.schedSwap,
        );
      }
      expect(await hold(), ['S0', rest, 'S2', rest, rest, rest, 'S1']);
    });

    test('a dropped day comes back; no copied row keeps a reschedule stamp',
        () async {
      await seed(3);
      await coach(3, 1, 5);
      await coach(3, 2, null);
      expect(await hold(), ['S0', rest, 'S2', rest, rest, 'S1', rest]);
      for (var d = 0; d < 7; d++) {
        expect(
            rowAt(dayOf(5, d))!.keys.where((k) =>
                '$k'.startsWith('moved_') ||
                '$k'.startsWith('rescheduled_') ||
                '$k'.startsWith('dropped_')),
            isEmpty,
            reason: 'day $d');
      }
    });

    test('the fourth hold reads week 4 the same way', () async {
      await seed(4);
      await coach(4, 1, 5);
      late List<Object?> names;
      for (var n = 1; n <= 4; n++) {
        setTestClockTo(DateTime(2026, 6, 29 + (n - 1) * 7, 10));
        await WorkoutScheduleWriteService.instance.holdWeek();
      }
      names = [
        for (var d = 0; d < 7; d++) rowAt(dayOf(8, d))!['workout_name'],
      ];
      expect(names, ['S0', rest, 'S2', rest, rest, 'S1', rest]);
      expect(rowAt(dayOf(8, 0))!['hold_ordinal'], 4);
    });

    test('a day already trained in the hold week keeps its row', () async {
      await seed(3);
      await coach(3, 1, 5);
      await WorkoutWriteService.instance.upsertScheduled(
        date: dayOf(5, 1),
        entry: {
          'date': formatDateKey(dayOf(5, 1)),
          'type': 'workout',
          'workout_name': 'Trained',
          'exercises': <Map<String, dynamic>>[],
          'status': 'completed',
          'moved_via': 'kept',
        },
        source: WriteSource.schedSwap,
      );
      expect((await hold())[1], 'Trained');
      expect(rowAt(dayOf(5, 1))!['moved_via'], 'kept');
      expect(rowAt(dayOf(5, 1))!['is_hold'], true);
    });
  });
}
