// Landing 2a (diagnoses 7c2e91 / b3d5f8): a coach action never reports more
// than it did. Driven through the REAL `ToolDispatcher.execute` with real
// planner caches and real Hive boxes; the only seam is
// `WorkoutWriteService.debugUpsertScheduledResultForTests`, which makes ONE
// chosen write fail the way a thrown Hive error does.
//
// THE BUGS (pre-fix):
//   - hotel / regenerate / switch goal dropped `upsertScheduled`'s result and
//     listed the day as done;
//   - reschedule dropped the DESTINATION write's result and still stamped the
//     source `moved`, so the workout was on neither day; a failed `moved` /
//     `dropped` stamp was still counted, its logs moved, its prompt resolved;
//   - schedule template counted a rejected day as scheduled;
//   - a day completed between preview and APPLY was skipped in silence;
//   - a result that changed rows and then reported a failure skipped
//     execute()'s refresh / sync / dispatched-stamp tail.
//
// Every test below FAILS against that behaviour (mutation table in the
// diagnose doc).
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/regenerate_plan_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/reschedule_week_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/schedule_template_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_outcome.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart'
    show executedMessageFor;

import '../helpers/hive_test_setup.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  late Directory tempDir;
  late List<DateTime> writesSeen;
  // B-pass A5 / D4: the events and non-fatals the dispatcher really logged.
  late List<({String op, String? message})> events;
  late List<String> nonFatals;

  List<String> ops(String type) => [
        for (final e in events)
          if (e.op.startsWith('tool_dispatch_$type')) e.op,
      ];

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    writesSeen = <DateTime>[];
    events = <({String op, String? message})>[];
    nonFatals = <String>[];
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add((op: op, message: message));
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) => nonFatals.add(reason);
  });

  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    ToolDispatcher.debugAfterRescheduleRowsWrittenForTests = null;
    ToolDispatcher.debugBeforeApplyDayForTests = null;
    WorkoutWriteService.debugUpsertScheduledResultForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  final today = nowWall();
  String day(int offset) => istDateStr(today.add(Duration(days: offset)));

  /// Makes every `upsertScheduled` for an IST day in [dates] fail, and records
  /// the instant each caller handed in.
  void failWritesOn(Set<String> dates) {
    WorkoutWriteService.debugUpsertScheduledResultForTests = (date, source) {
      writesSeen.add(date);
      return dates.contains(istDateStr(date))
          ? WriteResult.fail('forced write failure')
          : null;
    };
  }

  ToolIntent intent(String id, String type,
          [Map<String, dynamic> payload = const <String, dynamic>{}]) =>
      ToolIntent(
        id: id,
        type: type,
        payload: payload,
        confirmationClass: ConfirmationClass.destructive,
        previewSummary: 'preview',
        createdAt: DateTime.now(),
      );

  Future<ToolExecutionResult> dispatch(ToolIntent i) {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return ToolDispatcher.instance.execute(container.read(_refProvider), i);
  }

  Map? row(String date) =>
      HiveService.instance.workoutBox.get('schedule_$date') as Map?;

  Future<void> seedRow(String date,
      {String name = 'Old Day', String status = 'planned'}) {
    return HiveService.instance.workoutBox.put('schedule_$date', {
      'date': date,
      'type': 'workout',
      'workout_name': name,
      'status': status,
      'exercises': [
        {'exercise_name': 'Bench Press'},
      ],
    });
  }

  /// B-pass A3: makes ONE day of a handler's loop throw (inside its `try`).
  void throwOn(String type, String date) {
    ToolDispatcher.debugBeforeApplyDayForTests = (t, d) {
      if (t == type && d == date) throw StateError('forced throw on $d');
    };
  }

  List<Map> gaps(ToolExecutionResult r) =>
      ((r.data! as Map)['not_applied'] as List).cast<Map>();

  bool stamped(String intentId) =>
      HiveService.instance.coachBox.get('intent_${intentId}_dispatched_at') !=
      null;

  // ── hotel ───────────────────────────────────────────────────────────────
  group('generate_hotel_workout', () {
    Map<String, dynamic> hotelRow(String date) => <String, dynamic>{
          'date': date,
          'type': 'workout',
          'workout_name': 'Hotel $date',
          'status': 'planned',
          'exercises': const <Map<String, dynamic>>[],
        };

    void cache(String id, List<String> dates) => HotelWorkoutPlanner.instance
        .cache(id, const <HotelWorkoutDay>[], [for (final d in dates) hotelRow(d)]);

    test('nothing failed: the result is exactly what it always was', () async {
      cache('h_ok', [day(1), day(2)]);
      final r = await dispatch(intent('h_ok', 'generate_hotel_workout'));
      expect(r.success, isTrue);
      expect((r.data! as Map).keys.toSet(), {'schedules'});
      expect(((r.data! as Map)['schedules'] as List).length, 2);
      expect(row(day(1))!['workout_name'], 'Hotel ${day(1)}');
      expect(ops('generate_hotel_workout'), isEmpty,
          reason: 'a full success logs neither event');
    });

    test('one write fails: that day is not done, is listed, and is untouched',
        () async {
      await seedRow(day(2), name: 'Still Here');
      cache('h_one', [day(1), day(2), day(3)]);
      failWritesOn({day(2)});

      final r = await dispatch(intent('h_one', 'generate_hotel_workout'));

      expect(r.success, isTrue, reason: 'two days were written');
      final data = r.data! as Map;
      expect([for (final s in data['schedules'] as List) (s as Map)['date']],
          [day(1), day(3)],
          reason: 'pre-fix the failed day was listed as generated');
      expect(gaps(r), [
        {'date': day(2), 'reason': NotAppliedReason.writeFailed},
      ]);
      expect((data['partial_errors'] as List).single, contains(day(2)));
      expect(row(day(2))!['workout_name'], 'Still Here');
      expect(row(day(1))!['workout_name'], 'Hotel ${day(1)}');
      expect(stamped('h_one'), isTrue);
      expect(ops('generate_hotel_workout'),
          ['tool_dispatch_generate_hotel_workout_partial']);
      expect(events.last.message, contains(day(2)),
          reason: 'the developer text of the gap goes to telemetry');
      expect(
        executedMessageFor(intent('h_one', 'generate_hotel_workout'), data),
        'Hotel plan generated in part · 1 of 3 changes had a problem',
      );
    });

    test('the instant handed to the write is UTC midnight of the IST day',
        () async {
      cache('h_utc', [day(1), day(2)]);
      failWritesOn(const <String>{});
      await dispatch(intent('h_utc', 'generate_hotel_workout'));
      expect(writesSeen.length, 2);
      for (final seen in writesSeen) {
        expect(seen.isUtc, isTrue,
            reason: 'DateTime.parse gives device-local midnight: the previous '
                'IST day on a device east of IST');
        expect([seen.hour, seen.minute, seen.second], [0, 0, 0]);
      }
      expect(writesSeen.map(istDateStr).toList(), [day(1), day(2)]);
    });

    test('every write fails: a failure, in the user\'s words, nothing stamped',
        () async {
      cache('h_all', [day(1), day(2)]);
      failWritesOn({day(1), day(2)});

      final r = await dispatch(intent('h_all', 'generate_hotel_workout'));

      expect(r.success, isFalse);
      expect(
        r.errorMessage,
        'Could not generate any workouts. '
        '${dayLabel(day(1))} (could not be saved), '
        '${dayLabel(day(2))} (could not be saved)',
      );
      expect(row(day(1)), isNull);
      expect(stamped('h_all'), isFalse);
      expect(ops('generate_hotel_workout'),
          ['tool_dispatch_generate_hotel_workout_failed']);
    });

    test('a day that THROWS is listed as an error; the other days are done',
        () async {
      cache('h_throw', [day(1), day(2), day(3)]);
      throwOn('generate_hotel_workout', day(2));

      final r = await dispatch(intent('h_throw', 'generate_hotel_workout'));

      expect(r.success, isTrue);
      final data = r.data! as Map;
      expect([for (final s in data['schedules'] as List) (s as Map)['date']],
          [day(1), day(3)]);
      expect(gaps(r), [
        {'date': day(2), 'reason': NotAppliedReason.error},
      ]);
      expect(row(day(2)), isNull);
      expect(toolOutcomeNote(toolOutcomeOf('generate_hotel_workout', data)),
          '${dayLabel(day(2))} (could not be changed)');
    });

    test('a day completed since the preview is left alone AND listed',
        () async {
      await seedRow(day(1), name: 'Done Day', status: 'completed');
      cache('h_done', [day(1), day(2)]);

      final r = await dispatch(intent('h_done', 'generate_hotel_workout'));

      expect(r.success, isTrue);
      expect(gaps(r), [
        {'date': day(1), 'reason': NotAppliedReason.completed},
      ], reason: 'pre-fix the day was skipped in silence');
      expect(row(day(1))!['status'], 'completed');
      expect(row(day(1))!['workout_name'], 'Done Day');
    });

    test('every offered day completed since the preview: a failure that says so',
        () async {
      await seedRow(day(1), status: 'completed');
      cache('h_all_done', [day(1)]);

      final r = await dispatch(intent('h_all_done', 'generate_hotel_workout'));

      expect(r.success, isFalse,
          reason: 'pre-fix: success with an empty list, pill "Applied"');
      expect(r.errorMessage,
          'Could not generate any workouts. ${dayLabel(day(1))} (already completed)');
    });
  });

  // ── reschedule ──────────────────────────────────────────────────────────
  group('reschedule_week', () {
    final from = day(0);
    final to = day(1);
    final exlogFrom = WorkoutWriteService.exlogKey(today, 'Bench Press');
    final exlogTo = WorkoutWriteService.exlogKey(
        today.add(const Duration(days: 1)), 'Bench Press');

    Future<void> seedSourceWithLogAndPrompt() async {
      await seedRow(from, name: 'Push A');
      await HiveService.instance.workoutBox.put(exlogFrom, {
        'date': from,
        'exercise_name': 'Bench Press',
        'sets': [
          {'weight_kg': 60.0, 'reps': 8},
        ],
      });
      await HiveService.instance.coachBox.put('completion_prompt_$from', {
        'kind': 'completion_prompt',
        'date': from,
      });
    }

    Object? promptResolvedAt() =>
        (HiveService.instance.coachBox.get('completion_prompt_$from')
            as Map?)?['resolved_at'];

    void cacheMove(String id) => RescheduleWeekPlanner.instance.cache(id, [
          RescheduleMove(
            fromDate: from,
            toDate: to,
            action: RescheduleAction.move,
            workoutName: 'Push A',
          ),
        ]);

    test('the destination write fails: the workout stays on its old day',
        () async {
      await seedSourceWithLogAndPrompt();
      cacheMove('r_dest');
      failWritesOn({to});

      final r = await dispatch(intent('r_dest', 'reschedule_week'));

      expect(r.success, isFalse, reason: 'nothing changed');
      expect(r.errorMessage,
          'Could not move any workouts. ${dayLabel(from)} to ${dayLabel(to)} (could not be saved)');
      expect(row(from)!['status'], 'planned',
          reason: 'pre-fix the source was stamped moved although the new day '
              'was never written: the workout was on neither day');
      expect(row(from)!.containsKey('moved_to'), isFalse);
      expect(row(to), isNull);
      expect(HiveService.instance.workoutBox.get(exlogFrom), isNotNull,
          reason: 'the logs stay with the day that still has the workout');
      expect(HiveService.instance.workoutBox.get(exlogTo), isNull);
      expect(promptResolvedAt(), isNull);
      expect(stamped('r_dest'), isFalse);
    });

    test('the old-day stamp fails: listed with both days, not counted, logs stay',
        () async {
      await seedSourceWithLogAndPrompt();
      cacheMove('r_src');
      failWritesOn({from});

      final r = await dispatch(intent('r_src', 'reschedule_week'));

      expect(r.success, isTrue,
          reason: 'the new day WAS written, so rows changed: a failure would '
              'skip the Train refresh and leave the copy invisible');
      final data = r.data! as Map;
      expect(data['moves'], isEmpty,
          reason: 'pre-fix the move was counted as done');
      expect(gaps(r), [
        {'date': from, 'reason': NotAppliedReason.sourceNotCleared, 'to': to},
      ]);
      expect(row(to)!['workout_name'], 'Push A');
      expect(row(from)!['status'], 'planned');
      expect(HiveService.instance.workoutBox.get(exlogFrom), isNotNull,
          reason: 'pre-fix the logs were moved off a day that is still live');
      expect(HiveService.instance.workoutBox.get(exlogTo), isNull);
      expect(promptResolvedAt(), isNull,
          reason: 'pre-fix the prompt was resolved');
      expect(stamped('r_src'), isTrue);
      expect(
        executedMessageFor(intent('r_src', 'reschedule_week'), data),
        'Week not fully reshuffled',
      );
      expect(toolOutcomeNote(toolOutcomeOf('reschedule_week', data)),
          '${dayLabel(from)} to ${dayLabel(to)} (copied, but it still shows on the old day too)');
    });

    test('a drop whose stamp fails is not a drop', () async {
      await seedSourceWithLogAndPrompt();
      RescheduleWeekPlanner.instance.cache('r_drop', [
        RescheduleMove(
          fromDate: from,
          action: RescheduleAction.drop,
          workoutName: 'Push A',
        ),
      ]);
      failWritesOn({from});

      final r = await dispatch(intent('r_drop', 'reschedule_week'));

      expect(r.success, isFalse, reason: 'pre-fix: counted as dropped');
      expect(r.errorMessage,
          'Could not move any workouts. ${dayLabel(from)} (could not be saved)');
      expect(row(from)!['status'], 'planned');
      expect(promptResolvedAt(), isNull,
          reason: 'pre-fix the prompt was resolved');
    });

    test('a drop of a day with no row is not counted', () async {
      RescheduleWeekPlanner.instance.cache('r_drop_none', [
        RescheduleMove(
          fromDate: from,
          action: RescheduleAction.drop,
          workoutName: 'Gone',
        ),
      ]);

      final r = await dispatch(intent('r_drop_none', 'reschedule_week'));

      expect(r.success, isFalse, reason: 'pre-fix: success, one "drop"');
      expect(r.errorMessage,
          'Could not move any workouts. ${dayLabel(from)} (no workout found on that day)');
    });

    test('one move works, one fails: in part, 1 of 2, both rows right',
        () async {
      await seedRow(from, name: 'Push A');
      await seedRow(day(2), name: 'Legs B');
      RescheduleWeekPlanner.instance.cache('r_mixed', [
        RescheduleMove(
            fromDate: from,
            toDate: to,
            action: RescheduleAction.move,
            workoutName: 'Push A'),
        RescheduleMove(
            fromDate: day(2),
            toDate: day(3),
            action: RescheduleAction.move,
            workoutName: 'Legs B'),
      ]);
      failWritesOn({day(3)});

      final r = await dispatch(intent('r_mixed', 'reschedule_week'));

      expect(r.success, isTrue);
      final data = r.data! as Map;
      expect((data['moves'] as List).length, 1);
      expect(gaps(r), [
        {'date': day(2), 'reason': NotAppliedReason.writeFailed, 'to': day(3)},
      ]);
      expect(row(from)!['status'], 'moved');
      expect(row(to)!['workout_name'], 'Push A');
      expect(row(day(2))!['status'], 'planned');
      expect(row(day(3)), isNull);
      expect(
        executedMessageFor(intent('r_mixed', 'reschedule_week'), data),
        'Week reshuffled in part · 1 of 2 changes had a problem',
      );
    });

    test('a clean move is exactly what it always was', () async {
      await seedSourceWithLogAndPrompt();
      cacheMove('r_ok');
      final r = await dispatch(intent('r_ok', 'reschedule_week'));
      expect(r.success, isTrue);
      expect((r.data! as Map).keys.toSet(), {'moves'});
      expect(row(from)!['status'], 'moved');
      expect(HiveService.instance.workoutBox.get(exlogTo), isNotNull);
      expect(promptResolvedAt(), isNotNull);
      expect(nonFatals, isEmpty);
    });

    // B-pass A1: a throw AFTER both rows were written used to list the move
    // as "not applied"; with every move hit, the action was a FAILURE
    // ("Could not move any workouts") for a workout that had moved, and
    // execute() skipped the Train refresh, the sync and the stamp.
    test('a throw after the rows moved: still a move, recorded, tail runs',
        () async {
      await seedSourceWithLogAndPrompt();
      cacheMove('r_after');
      ToolDispatcher.debugAfterRescheduleRowsWrittenForTests =
          (d) async => throw StateError('logs box gone');

      final r = await dispatch(intent('r_after', 'reschedule_week'));

      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final data = r.data! as Map;
      expect(data.keys.toSet(), {'moves'},
          reason: 'the move happened: it is not a gap');
      expect((data['moves'] as List).single,
          {'from': from, 'to': to, 'workout': 'Push A'});
      expect(row(from)!['status'], 'moved');
      expect(row(to)!['workout_name'], 'Push A');
      expect(nonFatals, ['reschedule_week_after_move']);
      expect(stamped('r_after'), isTrue);
    });

    test('a throw after a drop was stamped: still a drop, recorded', () async {
      await seedSourceWithLogAndPrompt();
      RescheduleWeekPlanner.instance.cache('r_drop_after', [
        RescheduleMove(
          fromDate: from,
          action: RescheduleAction.drop,
          workoutName: 'Push A',
        ),
      ]);
      ToolDispatcher.debugAfterRescheduleRowsWrittenForTests =
          (d) async => throw StateError('coach box gone');

      final r = await dispatch(intent('r_drop_after', 'reschedule_week'));

      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final data = r.data! as Map;
      expect(data.keys.toSet(), {'moves'});
      expect((data['moves'] as List).single,
          {'from': from, 'dropped': 'Push A'});
      expect(row(from)!['status'], 'dropped');
      expect(nonFatals, ['reschedule_week_after_drop']);
    });

    // B-pass delta F4: a day that is not a real day (the server's pattern
    // admits 2026-02-30) is refused BEFORE any write. The fallback to "now"
    // wrote the moved workout over TODAY's row.
    test('a move onto an impossible date writes nothing, today included',
        () async {
      await seedRow(day(0), name: 'Today Day');
      await seedRow(day(2), name: 'Push A');
      final todayBefore = jsonEncode(row(day(0)));
      RescheduleWeekPlanner.instance.cache('r_bad_to', [
        RescheduleMove(
          fromDate: day(2),
          toDate: '2026-02-30',
          action: RescheduleAction.move,
          workoutName: 'Push A',
        ),
      ]);

      final r = await dispatch(intent('r_bad_to', 'reschedule_week'));

      expect(r.success, isFalse, reason: 'nothing changed');
      expect(r.errorMessage,
          'Could not move any workouts. ${dayLabel(day(2))} to 2026-02-30 (could not be changed)');
      expect(jsonEncode(row(day(0))), todayBefore,
          reason: 'pre-fold the workout was written under today\'s key');
      expect(row(day(2))!['status'], 'planned');
      expect(writesSeen, isEmpty);
      expect(stamped('r_bad_to'), isFalse);
    });

    test('a move FROM a row stored under an impossible date writes nothing',
        () async {
      await seedRow('2026-02-30', name: 'Corrupt');
      RescheduleWeekPlanner.instance.cache('r_bad_from', [
        RescheduleMove(
          fromDate: '2026-02-30',
          toDate: day(1),
          action: RescheduleAction.move,
          workoutName: 'Corrupt',
        ),
      ]);

      final r = await dispatch(intent('r_bad_from', 'reschedule_week'));

      expect(r.success, isFalse);
      expect(row(day(1)), isNull,
          reason: 'pre-fold the moved stamp fell back to the destination '
              'instant and overwrote the row just written there');
      expect(row('2026-02-30')!['status'], 'planned');
      expect(writesSeen, isEmpty);
    });

    test('a drop of a row stored under an impossible date writes nothing',
        () async {
      await seedRow(day(0), name: 'Today Day');
      await seedRow('2026-02-30', name: 'Corrupt');
      final todayBefore = jsonEncode(row(day(0)));
      RescheduleWeekPlanner.instance.cache('r_bad_drop', [
        RescheduleMove(
          fromDate: '2026-02-30',
          action: RescheduleAction.drop,
          workoutName: 'Corrupt',
        ),
      ]);

      final r = await dispatch(intent('r_bad_drop', 'reschedule_week'));

      expect(r.success, isFalse);
      expect(jsonEncode(row(day(0))), todayBefore,
          reason: 'pre-fold the dropped row was written under today\'s key');
      expect(row('2026-02-30')!['status'], 'planned');
      expect(writesSeen, isEmpty);
    });

    test('a move that THROWS before anything is written: a failure that says so',
        () async {
      await seedSourceWithLogAndPrompt();
      cacheMove('r_throw');
      throwOn('reschedule_week', from);

      final r = await dispatch(intent('r_throw', 'reschedule_week'));

      expect(r.success, isFalse);
      expect(
        r.errorMessage,
        'Could not move any workouts. ${dayLabel(from)} to ${dayLabel(to)} '
        '(could not be changed)',
      );
      expect(row(from)!['status'], 'planned');
      expect(row(to), isNull);
      expect(stamped('r_throw'), isFalse);
      expect(ops('reschedule_week'), ['tool_dispatch_reschedule_week_failed']);
    });
  });

  // ── schedule template ───────────────────────────────────────────────────
  // B-pass delta F4: the log is keyed by the day string and written at the
  // instant; an impossible date used to fall back to "now" for the instant
  // only, so the two disagreed.
  group('log_set', () {
    test('an impossible date is refused and nothing is logged', () async {
      final i = intent('ls_bad', 'log_set', const {
        'exerciseId': 'Bench Press',
        'weightKg': 60,
        'reps': 8,
        'sets': 3,
        'date': '2026-02-30',
      });

      final r = await dispatch(i);

      expect(r.success, isFalse);
      expect(r.errorMessage,
          "That date isn't a real day, so nothing was logged.");
      expect(
        HiveService.instance.workoutBox.keys
            .where((k) => k.toString().startsWith('exlog_')),
        isEmpty,
      );
    });

    test('a real date still logs (the refusal is not the whole handler)',
        () async {
      final r = await dispatch(intent('ls_ok', 'log_set', {
        'exerciseId': 'Bench Press',
        'weightKg': 60,
        'reps': 8,
        'sets': 3,
        'date': day(0),
      }));

      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect(
        HiveService.instance.workoutBox.keys
            .where((k) => k.toString().startsWith('exlog_')),
        hasLength(1),
      );
    });
  });

  group('schedule_template', () {
    Future<void> seedTemplate(String id) =>
        HiveService.instance.workoutBox.put(id, {
          'name': 'Coach Push',
          'exercises': const <Map<String, dynamic>>[],
        });

    void cache(String id, List<({String date, String templateId})> a) =>
        ScheduleTemplatePlanner.instance.cache(
          id,
          ScheduleTemplateResult(
            assignments: const [],
            groupName: 'Coach Push',
            totalDaysInGroup: 1,
            willScheduleCount: a.length,
            skipCompletedCount: 0,
          ),
          a,
        );

    test('a deleted template is not scheduled, and is listed', () async {
      await seedTemplate('tmpl_ok');
      cache('t_missing', [
        (date: day(1), templateId: 'tmpl_gone'),
        (date: day(2), templateId: 'tmpl_ok'),
      ]);

      final r = await dispatch(intent('t_missing', 'schedule_template'));

      expect(r.success, isTrue);
      final data = r.data! as Map;
      expect([for (final s in data['scheduled'] as List) (s as Map)['date']],
          [day(2)],
          reason: 'pre-fix the rejected day was counted as scheduled');
      expect(data['count'], 1);
      expect(gaps(r), [
        {'date': day(1), 'reason': NotAppliedReason.templateMissing},
      ]);
      expect(row(day(1)), isNull);
    });

    test('a day that THROWS is listed as an error; the other day is scheduled',
        () async {
      await seedTemplate('tmpl_ok');
      cache('t_throw', [
        (date: day(1), templateId: 'tmpl_ok'),
        (date: day(2), templateId: 'tmpl_ok'),
      ]);
      throwOn('schedule_template', day(1));

      final r = await dispatch(intent('t_throw', 'schedule_template'));

      expect(r.success, isTrue);
      final data = r.data! as Map;
      expect([for (final s in data['scheduled'] as List) (s as Map)['date']],
          [day(2)]);
      expect(gaps(r), [
        {'date': day(1), 'reason': NotAppliedReason.error},
      ]);
      expect(row(day(1)), isNull);
    });

    test('a day completed since the preview is listed, not skipped in silence',
        () async {
      await seedTemplate('tmpl_ok');
      await seedRow(day(1), status: 'completed');
      cache('t_done', [
        (date: day(1), templateId: 'tmpl_ok'),
        (date: day(2), templateId: 'tmpl_ok'),
      ]);

      final r = await dispatch(intent('t_done', 'schedule_template'));

      expect(r.success, isTrue);
      expect(gaps(r), [
        {'date': day(1), 'reason': NotAppliedReason.completed},
      ]);
      expect(row(day(1))!['status'], 'completed');
    });

    test('a failed write is listed and leaves no backup behind', () async {
      await seedTemplate('tmpl_ok');
      await seedRow(day(1), name: 'Plan Day');
      cache('t_write', [
        (date: day(1), templateId: 'tmpl_ok'),
        (date: day(2), templateId: 'tmpl_ok'),
      ]);
      failWritesOn({day(1)});

      final r = await dispatch(intent('t_write', 'schedule_template'));

      expect(r.success, isTrue);
      expect(gaps(r), [
        {'date': day(1), 'reason': NotAppliedReason.writeFailed},
      ]);
      expect(row(day(1))!['workout_name'], 'Plan Day');
      expect(
          HiveService.instance.workoutBox.containsKey('displaced_${day(1)}'),
          isFalse);
    });

    test('every day rejected: a failure with the day and the reason', () async {
      cache('t_all', [(date: day(1), templateId: 'tmpl_gone')]);

      final r = await dispatch(intent('t_all', 'schedule_template'));

      expect(r.success, isFalse);
      expect(r.errorMessage,
          'Could not schedule any dates. ${dayLabel(day(1))} (the template no longer exists)');
    });

    test('nothing rejected: the result is exactly what it always was',
        () async {
      await seedTemplate('tmpl_ok');
      cache('t_ok', [(date: day(1), templateId: 'tmpl_ok')]);
      final r = await dispatch(intent('t_ok', 'schedule_template'));
      expect(r.success, isTrue);
      expect((r.data! as Map).keys.toSet(), {'scheduled', 'count'});
    });
  });

  // ── regenerate / switch goal: failure means nothing changed ─────────────
  group('regenerate_plan_block and switch_goal', () {
    setUp(() async {
      final exBox = HiveService.instance.exerciseBox;
      final rows = jsonDecode(
              File('assets/data/exercise_library.json').readAsStringSync())
          as List;
      for (final r in rows.whereType<Map>()) {
        await exBox.put(
            (r['id'] ?? r['name']).toString(), Map<String, dynamic>.from(r));
      }
    });

    final midnight = DateTime(today.year, today.month, today.day);

    /// A window that started 14 days ago and ends 10 days from now.
    Future<void> seedWindow() async {
      await MigratedKey.write('plan_start_date',
          midnight.subtract(const Duration(days: 14)).toIso8601String());
      await MigratedKey.write('plan_end_date',
          midnight.add(const Duration(days: 10)).toIso8601String());
    }

    Future<List<Map<String, dynamic>>> planAndCache(String id,
        {String goal = 'general_fitness'}) async {
      final result = await RegeneratePlanPlanner.instance.plan(
        weeks: 4,
        goal: goal,
        equipment: 'full_gym',
        daysPerWeek: 4,
      );
      expect(result.rawSchedules, isNotEmpty);
      RegeneratePlanPlanner.instance.cache(id, result.plan,
          result.rawSchedules, result.phase, result.regenStartWeek);
      return result.rawSchedules;
    }

    test('regenerate, one write fails: in part, that day unchanged', () async {
      await seedWindow();
      final raw = await planAndCache('g_one');
      final failed = raw[1]['date'] as String;
      await seedRow(failed, name: 'Kept Day');
      failWritesOn({failed});

      final r = await dispatch(intent('g_one', 'regenerate_plan_block',
          const {'goal': 'general_fitness'}));

      expect(r.success, isTrue);
      final data = r.data! as Map;
      expect((data['schedules'] as List).length, raw.length - 1);
      expect(data['count'], raw.length - 1);
      expect(gaps(r), [
        {'date': failed, 'reason': NotAppliedReason.writeFailed},
      ]);
      expect(row(failed)!['workout_name'], 'Kept Day');
    });

    test('regenerate, nothing swept and every write fails: a failure',
        () async {
      await seedWindow();
      final raw = await planAndCache('g_all');
      failWritesOn({for (final s in raw) s['date'] as String});

      final r = await dispatch(intent('g_all', 'regenerate_plan_block',
          const {'goal': 'general_fitness'}));

      expect(r.success, isFalse);
      expect(r.errorMessage, startsWith('Could not regenerate plan. '));
      expect(r.errorMessage, contains('(could not be saved)'));
      expect(stamped('g_all'), isFalse);
    });

    test(
        'regenerate, rows swept and every write fails: a SUCCESS that says '
        'what happened, so execute() runs its tail', () async {
      await seedWindow();
      // Two orphan workout rows past plan_end: the sweep removes them.
      await seedRow(day(12), name: 'Orphan 1');
      await seedRow(day(13), name: 'Orphan 2');
      final raw = await planAndCache('g_swept');
      failWritesOn({for (final s in raw) s['date'] as String});

      final r = await dispatch(intent('g_swept', 'regenerate_plan_block',
          const {'goal': 'general_fitness'}));

      expect(r.success, isTrue,
          reason: 'rows were removed: pre-fix this was a failure, and '
              'execute() skipped the Train refresh, the sync and the stamp');
      final data = r.data! as Map;
      expect(data['count'], 0);
      expect(data['schedules'], isEmpty);
      expect(data['cleared'], 2);
      expect(gaps(r).length, raw.length);
      expect(row(day(12)), isNull);
      expect(stamped('g_swept'), isTrue,
          reason: 'the dispatched stamp is written only by execute()\'s tail');
      expect(
        ops('regenerate_plan_block'),
        [
          'tool_dispatch_regenerate_plan_block_failed',
          'tool_dispatch_regenerate_plan_block_partial',
        ],
        reason: 'the whole list went wrong, so the handler\'s own failed '
            'event is logged ALSO when the result is a success',
      );
      expect(
        executedMessageFor(
            intent('g_swept', 'regenerate_plan_block'), data),
        'Old plan days cleared, no new days saved',
      );
      expect(partialPillLabel(toolOutcomeOf('regenerate_plan_block', data)),
          'Changed, not finished');
    });

    // B-pass A2: the result is keyed on `removed` (every key the sweep
    // deleted), the `cleared` number on `workouts` (what the preview showed).
    // With only REST rows swept the two differ: rows still changed, so it is
    // a success, and it cleared 0 workouts.
    test('regenerate, only REST rows swept and every write fails: a success '
        'with cleared 0', () async {
      await seedWindow();
      for (final d in [day(12), day(13)]) {
        await HiveService.instance.workoutBox.put('schedule_$d', {
          'date': d,
          'type': 'rest',
          'workout_name': 'Rest',
          'status': 'planned',
        });
      }
      final raw = await planAndCache('g_rest');
      failWritesOn({for (final s in raw) s['date'] as String});

      final r = await dispatch(intent('g_rest', 'regenerate_plan_block',
          const {'goal': 'general_fitness'}));

      expect(row(day(12)), isNull, reason: 'the fixture must really sweep');
      expect(r.success, isTrue,
          reason: 'two rows were removed: Hive changed, the calendar must '
              're-read');
      final data = r.data! as Map;
      expect(data['cleared'], 0,
          reason: 'no WORKOUT was cleared; the preview promised none');
      expect(data['count'], 0);
      expect(stamped('g_rest'), isTrue);
    });

    test('regenerate, a day that THROWS is listed as an error', () async {
      await seedWindow();
      final raw = await planAndCache('g_throw');
      final bad = raw.first['date'] as String;
      throwOn('regenerate_plan_block', bad);

      final r = await dispatch(intent('g_throw', 'regenerate_plan_block',
          const {'goal': 'general_fitness'}));

      expect(r.success, isTrue);
      expect(((r.data! as Map)['schedules'] as List).length, raw.length - 1);
      expect(gaps(r), [
        {'date': bad, 'reason': NotAppliedReason.error},
      ]);
    });

    test(
        'switch goal, every schedule write fails: the goal IS switched, so a '
        'success that says the plan was not rebuilt', () async {
      await seedWindow();
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'general_fitness',
        'days_per_week': 4,
        'fitness_experience': 'intermediate',
      });
      final raw = await planAndCache('s_all', goal: 'build_muscle');
      failWritesOn({for (final s in raw) s['date'] as String});

      final r = await dispatch(
          intent('s_all', 'switch_goal', const {'new_goal': 'build_muscle'}));

      expect(r.success, isTrue,
          reason: 'pre-fix: a failure ("Goal updated but plan regenerate '
              'failed") with the goal already written');
      final data = r.data! as Map;
      expect(data['new_goal'], 'build_muscle');
      expect(data['schedules'], isEmpty);
      expect(gaps(r).length, raw.length);
      expect(
          (HiveService.instance.userBox.get('profile') as Map)['primary_goal'],
          'build_muscle');
      expect(stamped('s_all'), isTrue);
      expect(ops('switch_goal'), [
        'tool_dispatch_switch_goal_failed',
        'tool_dispatch_switch_goal_partial',
      ]);
      expect(
        executedMessageFor(intent('s_all', 'switch_goal'), data),
        'Goal switched, plan not rebuilt',
      );
    });

    test('switch goal, one write fails: in part', () async {
      await seedWindow();
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'general_fitness',
        'days_per_week': 4,
        'fitness_experience': 'intermediate',
      });
      final raw = await planAndCache('s_one', goal: 'build_muscle');
      final failed = raw.first['date'] as String;
      failWritesOn({failed});

      final r = await dispatch(
          intent('s_one', 'switch_goal', const {'new_goal': 'build_muscle'}));

      expect(r.success, isTrue);
      final data = r.data! as Map;
      expect((data['schedules'] as List).length, raw.length - 1);
      expect(gaps(r), [
        {'date': failed, 'reason': NotAppliedReason.writeFailed},
      ]);
      expect(
        executedMessageFor(intent('s_one', 'switch_goal'), data),
        'Goal switched in part · 1 of ${raw.length} changes had a problem',
      );
      expect(ops('switch_goal'), ['tool_dispatch_switch_goal_partial']);
    });

    test('switch goal, a day that THROWS is listed as an error', () async {
      await seedWindow();
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'general_fitness',
        'days_per_week': 4,
        'fitness_experience': 'intermediate',
      });
      final raw = await planAndCache('s_throw', goal: 'build_muscle');
      final bad = raw.last['date'] as String;
      throwOn('switch_goal', bad);

      final r = await dispatch(intent(
          's_throw', 'switch_goal', const {'new_goal': 'build_muscle'}));

      expect(r.success, isTrue);
      expect(((r.data! as Map)['schedules'] as List).length, raw.length - 1);
      expect(gaps(r), [
        {'date': bad, 'reason': NotAppliedReason.error},
      ]);
    });
  });

  group('source pins (presence only; the behaviour is above)', () {
    final src = File('lib/features/ai_coach/services/tool_dispatcher.dart')
        .readAsStringSync();

    test('the six list-applying handlers settle through _settle', () {
      expect(RegExp(r'return _settle\(').allMatches(src).length, 6);
    });

    test('_settle logs the handler\'s own failed event and the partial event',
        () {
      final a = src.indexOf('ToolExecutionResult _settle({');
      final b = src.indexOf('String _templateRejectionReason(');
      expect(a, isNonNegative);
      expect(b, greaterThan(a));
      final body = src.substring(a, b);
      expect(body.contains('ErrorTelemetry.logEvent(failedEvent'), isTrue);
      expect(body.contains("'tool_dispatch_\${type}_partial'"), isTrue);
    });
  });
}
