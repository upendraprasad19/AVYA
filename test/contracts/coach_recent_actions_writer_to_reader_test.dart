// OI-538 Landing 3c (OI-536; plan docs/plans/2026-12-01-coach-parity-l3c-recent-actions.md 3.1).
//
// After the user taps APPLY on a list-applying coach card (or dismisses it),
// the outcome lived only in the card: the coach was never told that a
// reshuffle left a day out, that an apply failed, or that a card was declined,
// and answered "did that work?" from its own proposal. `CoachActionLog` is the
// ONE writer and the ONE reader of `coachBox['recent_coach_actions']`; the chat
// snapshot sends `recent_actions` from it.
//
// Real Hive through HiveUserSession, the real PendingToolIntentsNotifier, the
// real ToolDispatcher and its handlers (planners' caches seeded as the previews
// seed them). The only seams: the write service's forced result, the log's
// clock, and the profile-lock call.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/ai_service.dart';
import 'package:icanbefitter/core/services/coach_chat_clear.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_action_log.dart';
import 'package:icanbefitter/features/ai_coach/services/executed_message.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/injury_swap_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/regenerate_plan_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/reschedule_week_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/schedule_template_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_outcome.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';

const _second = 'dddddddd-0000-0000-0000-000000000000';

var _seq = 0;
ToolIntent _intent(
  String type, {
  Map<String, dynamic> payload = const <String, dynamic>{},
  String summary = 'preview',
  DateTime? createdAt,
}) => ToolIntent(
  id: 'ra_${type}_${_seq++}',
  type: type,
  payload: payload,
  confirmationClass: ConfirmationClass.destructive,
  previewSummary: summary,
  createdAt: createdAt ?? DateTime.now(),
);

Object? _stored() => HiveService.instance.coachBox.get(CoachActionLog.storeKey);

List<Map<String, dynamic>> _storedEntries() {
  final raw = _stored();
  if (raw == null) return const [];
  final decoded = jsonDecode(raw as String) as Map;
  return [
    for (final e in decoded['entries'] as List)
      Map<String, dynamic>.from(e as Map),
  ];
}

List<Map<String, dynamic>> _sent() => CoachActionLog.entriesForSnapshot();

/// Lets an `unawaited` record (reject) finish.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late Directory tempDir;
  final today = nowWall();
  String day(int offset) => istDateStr(today.add(Duration(days: offset)));

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    SwapService.debugOnPlanPushForTests = () {};
    ToolDispatcher.lockFields = (fields) async {};
    CoachActionLog.resetForTests();
  });

  tearDown(() async {
    WorkoutWriteService.debugUpsertScheduledResultForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    ToolDispatcher.lockFields = (fields) async {};
    SyncService.pausedForSimulation = false;
    CoachActionLog.resetForTests();
    await tearDownHiveForTests(tempDir);
  });

  ProviderContainer makeContainer() {
    final c = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => const Stream.empty()),
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Adds [i] as the server would and taps APPLY through the real notifier.
  Future<(ToolExecutionResult, ToolIntent)> apply(
    ToolIntent i, {
    ProviderContainer? container,
  }) async {
    final c = container ?? makeContainer();
    final n = c.read(pendingToolIntentsProvider.notifier);
    n.addIntents([i]);
    final r = await n.confirm(i.id);
    return (
      r,
      c.read(pendingToolIntentsProvider).firstWhere((x) => x.id == i.id),
    );
  }

  Map<String, dynamic> hotelRow(String date) => <String, dynamic>{
    'date': date,
    'type': 'workout',
    'workout_name': 'Hotel',
    'status': 'planned',
    'exercises': const <Map<String, dynamic>>[],
  };

  void cacheHotel(String id, List<String> dates) =>
      HotelWorkoutPlanner.instance.cache(id, const <HotelWorkoutDay>[], [
        for (final d in dates) hotelRow(d),
      ]);

  void failWritesOn(Set<String> dates) {
    WorkoutWriteService.debugUpsertScheduledResultForTests = (date, source) =>
        dates.contains(istDateStr(date))
        ? WriteResult.fail('forced write failure')
        : null;
  }

  Future<void> putSchedule(String date, {String status = 'planned'}) =>
      HiveService.instance.workoutBox.put('schedule_$date', {
        'date': date,
        'type': 'workout',
        'workout_name': 'Planned Day',
        'status': status,
        'exercises': const <Map<String, dynamic>>[],
      });

  Map<String, dynamic> dayOf(String name) => {
    'dayName': name,
    'exercises': [
      {
        'exerciseId': 'E_$name',
        'exerciseName': '$name Press',
        'sets': 3,
        'reps': '8',
      },
    ],
  };

  String templateIdOf(String name) => [
    for (final v in HiveService.instance.workoutBox.values)
      if (v is Map && v['type'] == 'template' && v['name'] == name)
        v['id'] as String,
  ].single;

  /// The schedule_template preview: read the pairs, plan, cache.
  Future<ToolIntent> previewSchedule(Map<String, String> templateByDate) async {
    final payload = {
      'assignments': [
        for (final e in templateByDate.entries)
          {'template_id': e.value, 'date': e.key},
      ],
    };
    final i = _intent(
      'schedule_template',
      payload: payload,
      summary: 'Schedule 2 templates',
    );
    final read = scheduleTemplatePairsOf(payload);
    final planned = await ScheduleTemplatePlanner.instance.plan(
      pairs: read.pairs,
      droppedCount: read.dropped,
    );
    ScheduleTemplatePlanner.instance.cache(
      i.id,
      planned.plan,
      planned.assignments,
    );
    return i;
  }

  // ── the six results, through the real notifier and handlers ─────────────

  group('results recorded by confirm (real notifier, real handlers)', () {
    test(
      'a: schedule_template on a free day and a day completed after the '
      'preview is applied_in_part, the day named in the pill\'s words',
      () async {
        // createTemplate resolves every exercise before any write (OI-538
        // Landing 3d-ii, diagnose d7a3e9): the fixture's exercise is seeded.
        await HiveService.instance.exerciseBox.put('E_Solo', {
          'id': 'E_Solo',
          'name': 'Solo Press',
        });
        await WorkoutRepository.instance.createTemplate(
          name: 'Solo',
          days: [dayOf('Solo')],
        );
        final id = templateIdOf('Solo');
        final i = await previewSchedule({day(1): id, day(2): id});
        await putSchedule(
          day(2),
          status: 'completed',
        ); // completed before APPLY
        final (r, stored) = await apply(i);
        expect(r.success, isTrue, reason: '${r.errorMessage}');

        final e = _sent().single;
        expect(e['result'], CoachActionResult.appliedInPart);
        expect(e['summary'], 'Schedule 2 templates');
        expect(
          e['not_applied'],
          stored.outcomeNote,
          reason: 'the coach is told the pill\'s own words',
        );
        expect(e['not_applied'], '${dayLabel(day(2))} (already completed)');
        expect(e['shown'], executedMessageFor(i, r.data));
        expect(e.containsKey('error'), isFalse);
      },
    );

    test(
      'b: everything applied is applied, shown is the card\'s line',
      () async {
        final i = _intent(
          'generate_hotel_workout',
          summary: '2-day hotel plan',
        );
        cacheHotel(i.id, [day(1), day(2)]);
        final (r, _) = await apply(i);
        expect(r.success, isTrue);
        final e = _sent().single;
        expect(e['result'], CoachActionResult.applied);
        expect(e['shown'], 'Hotel plan generated');
        expect(e['shown'], executedMessageFor(i, r.data));
        expect(e.containsKey('not_applied'), isFalse);
        expect(e.containsKey('error'), isFalse);
      },
    );

    test(
      'e: a failed apply (every write refused) is failed with its error',
      () async {
        final i = _intent('generate_hotel_workout');
        cacheHotel(i.id, [day(1), day(2)]);
        failWritesOn({day(1), day(2)});
        final (r, _) = await apply(i);
        expect(r.success, isFalse);
        final e = _sent().single;
        expect(e['result'], CoachActionResult.failed);
        expect(e['error'], r.errorMessage);
        expect(e.containsKey('shown'), isFalse);
        expect(e.containsKey('not_applied'), isFalse);
      },
    );

    test(
      'e: a template that no longer exists is failed with the real reason',
      () async {
        final i = await previewSchedule({
          day(1): 'tmpl_gone_a',
          day(2): 'tmpl_gone_b',
        });
        final (r, _) = await apply(i);
        expect(r.success, isFalse);
        final e = _sent().single;
        expect(e['result'], CoachActionResult.failed);
        expect(e['error'], r.errorMessage);
        expect(e['error'], contains('no longer in your library'));
      },
    );

    test('d: an injury with no swaps but a saved profile token is applied, '
        'shown equal to the card\'s line', () async {
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'lose_fat',
        'injuries': const ['none'],
      });
      final i = _intent(
        'modify_workout_for_injury',
        payload: {'bodyPart': 'knee', 'severity': 'mild'},
      );
      InjurySwapPlanner.instance.cacheSwaps(i.id, const <InjurySwap>[]);
      final (r, _) = await apply(i);
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final e = _sent().single;
      expect(e['result'], CoachActionResult.applied);
      expect(e['shown'], 'No workouts changed · Knee added to your injuries');
      expect(
        e['shown'],
        executedMessageFor(i, r.data),
        reason: 'ToolConfirmCard._buildExecutedState renders this call',
      );
    });

    test('d3: an empty, gap-free reshuffle and hotel plan are nothing_changed, '
        'and the card says so too', () async {
      final res = _intent('reschedule_week');
      RescheduleWeekPlanner.instance.cache(res.id, const <RescheduleMove>[]);
      final (r1, _) = await apply(res);
      final hotel = _intent('generate_hotel_workout');
      cacheHotel(hotel.id, const []);
      final (r2, _) = await apply(hotel);
      expect(r1.success, isTrue, reason: '${r1.errorMessage}');
      expect(r2.success, isTrue, reason: '${r2.errorMessage}');
      for (final (intent, r) in [(res, r1), (hotel, r2)]) {
        expect(isNothingChanged(r.data), isTrue, reason: intent.type);
        expect(
          executedMessageFor(intent, r.data),
          kNothingChangedText,
          reason:
              'pre-fix the card said "Week reshuffled" / '
              '"Hotel plan generated" over an apply that changed nothing',
        );
      }
      expect(
        [for (final e in _sent()) e['result']],
        [CoachActionResult.nothingChanged, CoachActionResult.nothingChanged],
      );
      expect(_sent().every((e) => !e.containsKey('shown')), isTrue);
    });

    test('d3: schedule_template answers an empty plan with a failure, never '
        'an empty success', () async {
      final i = await previewSchedule(const {});
      final (r, _) = await apply(i);
      expect(r.success, isFalse);
      expect(_sent().single['result'], CoachActionResult.failed);
    });

    test(
      'a success that wrote a day keeps today\'s data (no nothing_changed key)',
      () async {
        final i = _intent('generate_hotel_workout');
        cacheHotel(i.id, [day(1)]);
        final (r, _) = await apply(i);
        expect((r.data! as Map).containsKey(kNothingChangedKey), isFalse);
      },
    );
  });

  group('goal switch (real planner and handler)', () {
    setUp(() async {
      final exBox = HiveService.instance.exerciseBox;
      final rows =
          jsonDecode(
                File('assets/data/exercise_library.json').readAsStringSync(),
              )
              as List;
      for (final r in rows.whereType<Map>()) {
        await exBox.put(
          (r['id'] ?? r['name']).toString(),
          Map<String, dynamic>.from(r),
        );
      }
      // An expired window: the regenerated block is empty, the goal write is
      // the only effect.
      final now = DateTime.now();
      final start = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 62));
      await MigratedKey.write('plan_start_date', start.toIso8601String());
      await MigratedKey.write(
        'plan_end_date',
        start.add(const Duration(days: 27)).toIso8601String(),
      );
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'lose_fat',
        'current_weight_kg': 75.0,
        'target_weight_kg': 71.0,
        'height_cm': 175.0,
        'gender': 'male',
        'date_of_birth': '1995-06-15',
        'activity_level': 'moderate',
        'days_per_week': 4,
        'fitness_experience': 'intermediate',
        'pace_preference': 'balanced',
      });
    });

    Future<ToolIntent> previewSwitch({List<Map<String, dynamic>>? raw}) async {
      final i = _intent(
        'switch_goal',
        payload: {'new_goal': 'build_muscle'},
        summary: 'Switch to Build',
      );
      final result = await RegeneratePlanPlanner.instance.plan(
        weeks: 4,
        goal: 'build_muscle',
        equipment: 'full_gym',
        daysPerWeek: 4,
      );
      RegeneratePlanPlanner.instance.cache(
        i.id,
        result.plan,
        raw ?? result.rawSchedules,
        result.phase,
        result.regenStartWeek,
      );
      return i;
    }

    test('d: a goal switch with no rebuilt day is applied (the goal changed), '
        'shown equal to the card\'s line', () async {
      final i = await previewSwitch();
      final (r, _) = await apply(i);
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect((r.data! as Map)['schedules'], isEmpty);
      final e = _sent().single;
      expect(e['result'], CoachActionResult.applied);
      expect(e['shown'], executedMessageFor(i, r.data));
      expect(e['shown'], 'Goal switched');
    });

    test('c: a goal switch whose plan could not be rebuilt is '
        'changed_not_finished, with the day and its reason', () async {
      final i = await previewSwitch(
        raw: [
          {'date': 'not-a-date'},
        ],
      );
      final (r, stored) = await apply(i);
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final e = _sent().single;
      expect(e['result'], CoachActionResult.changedNotFinished);
      expect(e['shown'], 'Goal switched, plan not rebuilt');
      expect(e['not_applied'], stored.outcomeNote);
      expect(e.containsKey('error'), isFalse);
    });
  });

  // ── what is NOT recorded ─────────────────────────────────────────────────

  group('nothing recorded', () {
    test(
      'd2: a failed swap_workout_days (not a list type) records nothing',
      () async {
        final (r, _) = await apply(
          _intent(
            'swap_workout_days',
            payload: {'from_date': 'bad', 'to_date': 'bad'},
          ),
        );
        expect(r.success, isFalse);
        expect(_stored(), isNull);
      },
    );

    test('d2: confirm\'s own early returns record nothing', () async {
      final c = makeContainer();
      final n = c.read(pendingToolIntentsProvider.notifier);
      final expired = _intent(
        'generate_hotel_workout',
        createdAt: DateTime.now().subtract(const Duration(hours: 3)),
      );
      n.addIntents([expired]);
      final r = await n.confirm(expired.id);
      expect(r.success, isFalse);
      final done = _intent('generate_hotel_workout');
      cacheHotel(done.id, [day(1)]);
      await apply(done, container: c);
      final before = _stored();
      final again = await n.confirm(done.id); // "Already handled."
      expect(again.errorMessage, 'Already handled.');
      expect(_stored(), before);
      expect(_storedEntries().length, 1);
    });

    test('j: a non-list type (log_set) applied, failed or declined records '
        'nothing', () async {
      final i = _intent('log_set');
      final owner = HiveUserSession.currentOwnerFullId;
      await CoachActionLog.record(
        i,
        expectedOwner: owner,
        success: true,
        data: const {},
      );
      await CoachActionLog.record(i, expectedOwner: owner, errorMessage: 'x');
      await CoachActionLog.record(i, expectedOwner: owner, declined: true);
      final c = makeContainer();
      final n = c.read(pendingToolIntentsProvider.notifier);
      final pending = _intent('log_set');
      n.addIntents([pending]);
      n.reject(pending.id);
      await _settle();
      expect(_stored(), isNull);
      expect(CoachActionLog.records('log_set'), isFalse);
      expect(
        {for (final t in kToolDoneListKey.keys) t: CoachActionLog.records(t)},
        {for (final t in kToolDoneListKey.keys) t: true},
      );
    });

    test(
      'h: a replay of an intent the dispatcher already ran records nothing '
      'new (the bare replay success never replaces the real result)',
      () async {
        final i = _intent('generate_hotel_workout');
        cacheHotel(i.id, [day(1), day(2)]);
        failWritesOn({day(2)});
        await apply(i);
        final first = _storedEntries().single;
        expect(first['result'], CoachActionResult.appliedInPart);
        expect(CoachActionLog.wasDispatched(i.id), isTrue);

        // The app restarted: the same intent comes back as a pending card.
        WorkoutWriteService.debugUpsertScheduledResultForTests = null;
        final replayed = ToolIntent(
          id: i.id,
          type: i.type,
          payload: i.payload,
          confirmationClass: i.confirmationClass,
          previewSummary: i.previewSummary,
          createdAt: i.createdAt,
        );
        final (r, _) = await apply(replayed);
        expect(r.success, isTrue);
        expect(_storedEntries().single, first);
      },
    );
  });

  group('declines and retries', () {
    test('f: dismissing a pending card records declined', () async {
      final c = makeContainer();
      final n = c.read(pendingToolIntentsProvider.notifier);
      final i = _intent('reschedule_week', summary: 'Reshuffle this week');
      n.addIntents([i]);
      n.reject(i.id);
      expect(
        c.read(pendingToolIntentsProvider).single.status,
        ToolIntentStatus.rejected,
        reason: 'the state write stays synchronous',
      );
      await _settle();
      final e = _sent().single;
      expect(e['result'], CoachActionResult.declined);
      expect(e['summary'], 'Reshuffle this week');
      expect(e.keys.toSet(), {'result', 'summary', 'at_ist', 'minutes_ago'});
    });

    test(
      'f: dismissing a failed card replaces its failed entry with declined',
      () async {
        final c = makeContainer();
        final i = _intent('generate_hotel_workout');
        cacheHotel(i.id, [day(1)]);
        failWritesOn({day(1)});
        await apply(i, container: c);
        expect(_sent().single['result'], CoachActionResult.failed);
        c.read(pendingToolIntentsProvider.notifier).reject(i.id);
        await _settle();
        expect(
          [for (final e in _sent()) e['result']],
          [CoachActionResult.declined],
        );
      },
    );

    // B-pass seat A finding 4: a card past its hour that the sweep has not
    // yet marked expired could no longer be applied (confirm refuses it), so
    // dismissing it is not a decline.
    test('g: dismissing a card past its expiry records nothing', () async {
      final c = makeContainer();
      final n = c.read(pendingToolIntentsProvider.notifier);
      final i = _intent(
        'reschedule_week',
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      );
      n.addIntents([i]); // the sweep runs before the add, so it stays pending
      expect(c.read(pendingToolIntentsProvider).single.status,
          ToolIntentStatus.pending);
      expect(c.read(pendingToolIntentsProvider).single.isExpired, isTrue);
      n.reject(i.id);
      await _settle();
      expect(_stored(), isNull);
    });

    // Delta seat: a card already marked expired, or one mid-apply, is not a
    // decline either (only an actionable card is).
    for (final status in [
      ToolIntentStatus.expired,
      ToolIntentStatus.confirming,
      ToolIntentStatus.executing,
    ]) {
      test('g: dismissing a card in status ${status.name} records nothing',
          () async {
        final c = makeContainer();
        final n = c.read(pendingToolIntentsProvider.notifier);
        final i = _intent('reschedule_week').copyWith(status: status);
        n.addIntents([i]);
        expect(c.read(pendingToolIntentsProvider).single.status, status);
        n.reject(i.id);
        await _settle();
        expect(_stored(), isNull);
      });
    }

    test('g: dismissing an executed card records nothing', () async {
      final c = makeContainer();
      final i = _intent('generate_hotel_workout');
      cacheHotel(i.id, [day(1)]);
      await apply(i, container: c);
      final before = _stored();
      c.read(pendingToolIntentsProvider.notifier).reject(i.id);
      await _settle();
      expect(_stored(), before);
      expect(_sent().single['result'], CoachActionResult.applied);
    });

    test(
      'i: a retry after a failure leaves ONE applied entry for that id',
      () async {
        final c = makeContainer();
        final n = c.read(pendingToolIntentsProvider.notifier);
        final i = _intent('generate_hotel_workout');
        n.addIntents([i]);
        cacheHotel(i.id, [day(1), day(2)]);
        failWritesOn({day(1), day(2)});
        expect((await n.confirm(i.id)).success, isFalse);
        expect(_storedEntries().single['result'], CoachActionResult.failed);
        WorkoutWriteService.debugUpsertScheduledResultForTests = null;
        cacheHotel(i.id, [day(1), day(2)]);
        expect((await n.retry(i.id)).success, isTrue);
        final entries = _storedEntries();
        expect(entries.length, 1);
        expect(entries.single['id'], i.id);
        expect(entries.single['result'], CoachActionResult.applied);
      },
    );
  });

  // ── the store: bounds, window, Clear, sessions ──────────────────────────

  group('store', () {
    Future<void> recordApplied(ToolIntent i, {Map<String, dynamic>? data}) =>
        CoachActionLog.record(
          i,
          expectedOwner: HiveUserSession.currentOwnerFullId,
          success: true,
          data:
              data ??
              {
                'schedules': [hotelRow(day(1))],
              },
        );

    test('k: a fourth entry pushes the oldest out; the stored list is at most '
        '1,200 chars', () async {
      final ids = <String>[];
      for (var n = 0; n < 4; n++) {
        final i = _intent('generate_hotel_workout', summary: 'plan $n');
        ids.add(i.id);
        await recordApplied(i);
      }
      expect(
        [for (final e in _storedEntries()) e['id']],
        [ids[3], ids[2], ids[1]],
        reason: 'newest first, at most 3',
      );
      expect(jsonEncode(_storedEntries()).length, lessThanOrEqualTo(1200));
    });

    test(
      'k: long entries are dropped oldest-first until the list fits',
      () async {
        final gaps = [
          for (var d = 1; d <= 6; d++)
            {
              'date': day(d),
              'reason': NotAppliedReason.writeFailed,
              'to': day(d + 7),
            },
        ];
        for (var n = 0; n < 3; n++) {
          await recordApplied(
            _intent('reschedule_week', summary: 'x' * 200),
            data: {
              'moves': [
                {'from': day(1), 'to': day(2)},
              ],
              'not_applied': gaps,
            },
          );
        }
        final stored = _storedEntries();
        expect(jsonEncode(stored).length, lessThanOrEqualTo(1200));
        expect(stored.length, lessThan(3));
        expect(
          stored.first['summary'],
          hasLength(80),
          reason: 'summary cut to 80 runes',
        );
        expect(
          (stored.first['not_applied'] as String).runes.length,
          lessThanOrEqualTo(240),
        );
        expect(
          (stored.first['shown'] as String).runes.length,
          lessThanOrEqualTo(120),
        );
      },
    );

    test('l: entries older than 24 h and entries at or before Clear are not '
        'sent, on the injected clock', () async {
      final t0 = DateTime.utc(2026, 12, 1, 4, 30); // 10:00 IST
      CoachActionLog.now = () => t0;
      await recordApplied(_intent('generate_hotel_workout', summary: 'old'));
      CoachActionLog.now = () => t0.add(const Duration(hours: 2));
      await recordApplied(_intent('generate_hotel_workout', summary: 'kept'));

      CoachActionLog.now = () => t0.add(const Duration(hours: 24, minutes: 30));
      var sent = _sent();
      expect([for (final e in sent) e['summary']], ['kept']);
      expect(sent.single['at_ist'], '2026-12-01 12:00');
      expect(sent.single['minutes_ago'], 22 * 60 + 30);

      // A Clear after it hides it.
      await HiveService.instance.userBox.put(
        CoachChatClear.markerKey,
        t0.add(const Duration(hours: 3)).toIso8601String(),
      );
      expect(_sent(), isEmpty);
      // A Clear exactly at its instant hides it too ("at or before").
      await HiveService.instance.userBox.put(
        CoachChatClear.markerKey,
        t0.add(const Duration(hours: 2)).toIso8601String(),
      );
      expect(_sent(), isEmpty);
      // A Clear before it does not.
      await HiveService.instance.userBox.put(
        CoachChatClear.markerKey,
        t0.add(const Duration(hours: 1)).toIso8601String(),
      );
      expect([for (final e in _sent()) e['summary']], ['kept']);
    });

    // B-pass seat A (RV7, RV8, RV9 survived): each bound has its own case.
    test('l: an entry exactly 24 h old is outside the window (strict <)',
        () async {
      final t0 = DateTime.utc(2026, 12, 1, 4, 30);
      CoachActionLog.now = () => t0;
      await recordApplied(_intent('generate_hotel_workout', summary: 'edge'));
      CoachActionLog.now = () =>
          t0.add(const Duration(hours: 23, minutes: 59, seconds: 59));
      expect([for (final e in _sent()) e['summary']], ['edge']);
      CoachActionLog.now = () => t0.add(const Duration(hours: 24));
      expect(_sent(), isEmpty);
    });

    test('a clock that stepped back never sends a negative minutes_ago',
        () async {
      final t0 = DateTime.utc(2026, 12, 1, 4, 30);
      CoachActionLog.now = () => t0;
      await recordApplied(_intent('generate_hotel_workout', summary: 'x'));
      CoachActionLog.now = () => t0.subtract(const Duration(minutes: 5));
      expect(_sent().single['minutes_ago'], 0);
    });

    test('the error text is cut at 120 runes', () async {
      final long = List.filled(300, 'e').join();
      await CoachActionLog.record(
        _intent('generate_hotel_workout'),
        expectedOwner: HiveUserSession.currentOwnerFullId,
        errorMessage: long,
      );
      final e = _storedEntries().single;
      expect(e['result'], CoachActionResult.failed);
      expect(e['error'], long.substring(0, 120));
    });

    test('l: the write also drops entries outside the window', () async {
      final t0 = DateTime.utc(2026, 12, 1, 4, 30);
      CoachActionLog.now = () => t0;
      await recordApplied(_intent('generate_hotel_workout', summary: 'old'));
      CoachActionLog.now = () => t0.add(const Duration(hours: 25));
      await recordApplied(_intent('generate_hotel_workout', summary: 'new'));
      expect([for (final e in _storedEntries()) e['summary']], ['new']);
    });

    test('at_ist is the IST wall time, never the UTC one', () {
      expect(
        istDateTimeStr(DateTime.utc(2026, 12, 1, 18, 45)),
        '2026-12-02 00:15',
      );
      expect(
        istDateTimeStr(DateTime.utc(2026, 12, 1, 0, 0)),
        '2026-12-01 05:30',
      );
      expect(
        istDateTimeStr(DateTime.utc(2026, 1, 9, 3, 5)),
        '2026-01-09 08:35',
      );
      // B-pass seat B: the IST evening, where a second shift of the DATE
      // (istDateStr of the already-shifted instant) would print tomorrow.
      expect(
        istDateTimeStr(DateTime.utc(2026, 12, 1, 13, 30)),
        '2026-12-01 19:00',
      );
      expect(
        istDateTimeStr(DateTime.utc(2026, 12, 1, 18, 29)),
        '2026-12-01 23:59',
      );
    });

    test('m: the record survives closing and reopening the session', () async {
      await recordApplied(_intent('generate_hotel_workout', summary: 'kept'));
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(kTestUserId);
      expect([for (final e in _sent()) e['summary']], ['kept']);
    });

    test('n: an owner switch between the action and the record writes to '
        'neither account', () async {
      final owner = HiveUserSession.currentOwnerFullId;
      expect(owner, isNotNull);
      await HiveUserSession.openForUser(_second);
      await CoachActionLog.record(
        _intent('generate_hotel_workout'),
        expectedOwner: owner,
        success: true,
        data: const {'schedules': []},
      );
      expect(_stored(), isNull, reason: 'the second account got nothing');
      await HiveUserSession.openForUser(kTestUserId);
      expect(_stored(), isNull, reason: 'nor the first');
    });

    test('n: confirm captures the owner BEFORE the action runs', () async {
      // The switch lands INSIDE execute: the injury handler awaits the
      // profile-field lock after its profile write.
      await HiveService.instance.userBox.put('profile', {
        'primary_goal': 'lose_fat',
        'injuries': const ['none'],
      });
      var switched = false;
      ToolDispatcher.lockFields = (fields) async {
        await HiveUserSession.openForUser(_second);
        switched = true;
      };
      final i = _intent(
        'modify_workout_for_injury',
        payload: {'bodyPart': 'knee', 'severity': 'mild'},
      );
      InjurySwapPlanner.instance.cacheSwaps(i.id, const <InjurySwap>[]);
      final (r, _) = await apply(i);
      expect(switched, isTrue);
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect(HiveUserSession.currentOwnerFullId, _second);
      expect(_stored(), isNull, reason: 'the second account got nothing');
      await HiveUserSession.openForUser(kTestUserId);
      expect(_stored(), isNull, reason: 'nor the first');
    });

    test('n: an auth switch the Hive session has not caught up with writes '
        'nothing (the guarded box)', () async {
      debugAuthUidResolverForTests = () => _second;
      await CoachActionLog.record(
        _intent('generate_hotel_workout'),
        expectedOwner: HiveUserSession.currentOwnerFullId,
        success: true,
        data: const {'schedules': []},
      );
      expect(
        CoachActionLog.entriesForSnapshot(),
        isEmpty,
        reason: 'the read is refused too, never thrown',
      );
      debugAuthUidResolverForTests = () => HiveUserSession.currentOwnerFullId;
      expect(_stored(), isNull);
    });

    test('o: with no session open the record is a silent no-op', () async {
      final owner = HiveUserSession.currentOwnerFullId;
      await HiveUserSession.closeAll();
      await CoachActionLog.record(
        _intent('generate_hotel_workout'),
        expectedOwner: owner,
        success: true,
        data: const {'schedules': []},
      );
      expect(_sent(), isEmpty);
      await HiveUserSession.openForUser(kTestUserId);
      expect(_stored(), isNull);
    });
  });

  // ── readers ─────────────────────────────────────────────────────────────

  group('readers', () {
    test(
      'p: coachBox value loops skip the key (a JSON String, not a Map)',
      () async {
        await HiveService.instance.coachBox.put('coach_1700000000000', {
          'user_message': 'hi',
          'ai_response': 'hello',
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'channel': 'app',
        });
        final countBefore = CoachInteractionRepository.instance
            .getTodayUserMessageCount();
        final historyBefore = CoachInteractionRepository.instance
            .recentHistoryExchanges();
        await CoachActionLog.record(
          _intent('generate_hotel_workout'),
          expectedOwner: HiveUserSession.currentOwnerFullId,
          success: true,
          data: const {'schedules': []},
        );
        expect(_stored(), isA<String>());
        expect(
          CoachInteractionRepository.instance.getTodayUserMessageCount(),
          countBefore,
        );
        expect(
          CoachInteractionRepository.instance.recentHistoryExchanges(),
          historyBefore,
        );
        final ctx = AiSnapshotBuilder.instance.buildAiContext();
        expect(ctx['recent_actions'], isA<List>());
      },
    );

    test('r: a snapshot with nothing recorded has no recent_actions key', () {
      expect(
        AiSnapshotBuilder.instance.buildAiContext().containsKey(
          'recent_actions',
        ),
        isFalse,
      );
    });

    test('the snapshot sends what entriesForSnapshot returns', () async {
      final i = _intent('generate_hotel_workout', summary: 'sent');
      cacheHotel(i.id, [day(1)]);
      await apply(i);
      final ctx = AiSnapshotBuilder.instance.buildAiContext();
      expect(ctx['recent_actions'], _sent());
      expect(((ctx['recent_actions'] as List).single as Map)['summary'], 'sent');
    });

    // B-pass seat B: newest first, as the addendum tells the model, read
    // through the snapshot itself.
    test('the snapshot lists the newest action first', () async {
      final t0 = DateTime.utc(2026, 12, 1, 4, 30);
      CoachActionLog.now = () => t0;
      await CoachActionLog.record(_intent('generate_hotel_workout', summary: 'older'),
          expectedOwner: HiveUserSession.currentOwnerFullId,
          errorMessage: 'x');
      CoachActionLog.now = () => t0.add(const Duration(hours: 1));
      await CoachActionLog.record(_intent('generate_hotel_workout', summary: 'newer'),
          expectedOwner: HiveUserSession.currentOwnerFullId,
          errorMessage: 'y');
      final list = AiSnapshotBuilder.instance.buildAiContext()['recent_actions']
          as List;
      expect([for (final e in list) (e as Map)['summary']], ['newer', 'older']);
      expect((list[0] as Map)['minutes_ago'], 0);
      expect((list[1] as Map)['minutes_ago'], 60);
    });

    // B-pass seat B: recent_actions is counted INSIDE buildAiContext's own
    // budget. The fixture sits just under 8,500 chars without entries, so the
    // entries can only fit if the trim takes room from another key.
    test('recent_actions is counted in buildAiContext\'s own budget',
        () async {
      var n = 0;
      int size() => jsonEncode(AiSnapshotBuilder.instance.buildAiContext()).length;
      while (size() < 7800) {
        for (var k = 0; k < 5; k++, n++) {
          await HiveService.instance.customBox.put('budget_ex_$n', {
            'type': 'exercise',
            'id': 'budget_ex_$n',
            'name': 'Budget fixture exercise number $n',
            'equipment_needed': 'dumbbell',
            'category': 'chest',
          });
        }
      }
      final base = size();
      expect(base, inInclusiveRange(7800, 8450),
          reason: 'fixture must sit just under the budget');
      for (var k = 0; k < 3; k++) {
        await CoachActionLog.record(
          _intent('generate_hotel_workout', summary: 'S' * 100),
          expectedOwner: HiveUserSession.currentOwnerFullId,
          errorMessage: 'E' * 300,
        );
      }
      final ctx = AiSnapshotBuilder.instance.buildAiContext();
      expect((ctx['recent_actions'] as List).length, 3);
      expect(base + jsonEncode(ctx['recent_actions']).length,
          greaterThan(8500),
          reason: 'without the trim the entries would not fit');
      expect(jsonEncode(ctx).length, lessThanOrEqualTo(8500));
    });

    test('q: the daily snapshot push carries no recent_actions', () async {
      final i = _intent('generate_hotel_workout');
      cacheHotel(i.id, [day(1)]);
      await apply(i);
      expect(
        AiSnapshotBuilder.instance.buildAiContext().containsKey(
          'recent_actions',
        ),
        isTrue,
      );
      expect(
        SyncService.instance.compileDailySnapshot().containsKey(
          'recent_actions',
        ),
        isFalse,
      );
    });

    test('s: a snapshot over budget because of another field keeps '
        'recent_actions through both trims and the compaction', () async {
      final i = _intent('reschedule_week', summary: 'Reshuffle');
      await CoachActionLog.record(
        i,
        expectedOwner: HiveUserSession.currentOwnerFullId,
        success: true,
        data: {
          'moves': [
            {'from': day(1), 'to': day(2)},
          ],
          'not_applied': [
            {'date': day(3), 'reason': NotAppliedReason.completed},
          ],
        },
      );
      final base = AiSnapshotBuilder.instance.buildAiContext();
      final sent = base['recent_actions'];
      expect(sent, isA<List>());
      // Two shapes over budget: one big other field, and many fields each
      // SMALLER than recent_actions (the trim removes the biggest non-kept
      // key first, so only the second reaches recent_actions if it were not
      // kept).
      final sentLen = jsonEncode(sent).length;
      expect(sentLen, greaterThan(150));
      final oneBig = <String, dynamic>{
        ...base,
        'weekly_volume_history': [
          for (var n = 0; n < 400; n++) 'week $n volume 12345 kg',
        ],
      };
      final manySmall = <String, dynamic>{
        ...base,
        for (var n = 0; n < 40; n++) 'pad_$n': 'p' * (sentLen - 20),
      };
      for (final big in [oneBig, manySmall]) {
        expect(jsonEncode(big).length, greaterThan(9500));
        for (final budget in [8500, 9500]) {
          final trimmed = AiSnapshotBuilder.trimSnapshotToBudget(
            Map<String, dynamic>.from(big),
            budget: budget,
          );
          expect(trimmed['recent_actions'], sent, reason: 'budget $budget');
          expect(jsonEncode(trimmed).length, lessThanOrEqualTo(budget));
        }
        final compact = AiService.compactForTest(
          AiSnapshotBuilder.trimSnapshotToBudget(
            Map<String, dynamic>.from(big),
          ),
        );
        expect(compact['recent_actions'], sent);
        expect(jsonEncode(compact).length, lessThan(10000));
      }
    });
  });
}
