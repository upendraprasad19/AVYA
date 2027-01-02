// Landing 2b (coach/app one rule, OI-538 item 6; diagnose 9d4e1b).
//
// A template is ONE day, for the coach as for Train. Before this landing a
// coach split was "grouped" through five Hive-local fields that the next
// template restore dropped: after it, scheduling the split put ONE day on
// every date, and the same split could be created twice.
//
// Real services throughout: WorkoutRepository.createTemplate, the template
// restore (through its test seam, fed the rows the push sends), the planner
// and ToolDispatcher. Hive on disk.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_template_deletes.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_identity.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/schedule_template_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_outcome.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    // OI-538 3d-ii: createTemplate resolves every exercise to a real row and
    // refuses one that names nothing, so the fixtures' exercises exist. E3 and
    // E4 are two exercises named "Row" and "row", so they are still a repeat.
    final box = HiveService.instance.exerciseBox;
    for (final name in [
      'Push', 'Pull', 'Legs', 'A', 'B', 'Anything', 'Rest', 'Solo', 'Upper',
      'upper ', 'x', '  ',
      for (var i = 0; i < 14; i++) 'D$i',
    ]) {
      await box.put('E_$name', {'id': 'E_$name', 'name': '$name Press'});
    }
    await box.put('E1', {'id': 'E1', 'name': 'Row'});
    await box.put('E2', {'id': 'E2', 'name': 'Curl'});
    await box.put('E3', {'id': 'E3', 'name': 'Row'});
    await box.put('E4', {'id': 'E4', 'name': 'row'});
  });

  tearDown(() async {
    WorkoutWriteService.debugUpsertTemplateResultForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  final today = nowWall();
  String day(int offset) => istDateStr(today.add(Duration(days: offset)));

  Map<String, dynamic> dayOf(String name, {bool empty = false}) => {
        'dayName': name,
        'exercises': empty
            ? const <Map<String, dynamic>>[]
            : [
                {
                  'exerciseId': 'E_$name',
                  'exerciseName': '$name Press',
                  'sets': 3,
                  'reps': '8',
                },
              ],
      };

  List<Map<String, dynamic>> ppl() =>
      [dayOf('Push'), dayOf('Pull'), dayOf('Legs')];

  List<Map<String, dynamic>> library() => [
        for (final v in HiveService.instance.workoutBox.values)
          if (v is Map && v['type'] == 'template') Map<String, dynamic>.from(v),
      ];

  String idOf(String name) =>
      library().singleWhere((t) => t['name'] == name)['id'] as String;

  /// One template restore with the rows the cloud would hold: the columns the
  /// push sends (`_syncWorkoutTemplates`), nothing else. This is what drops
  /// every Hive-local field.
  Future<void> restoreFromCloudCopy() async {
    final rows = [
      for (final t in library())
        {
          'id': cloudIdFromKey(t['id'] as String),
          'name': t['name'],
          'description': null,
          'workout_type': 'custom',
          'created_at': t['created_at'],
          'last_used_at': null,
          'deleted_at': null,
          'template_exercises': [
            for (final (i, e) in (t['exercises'] as List).indexed)
              {
                'exercise_name': (e as Map)['exercise_name'],
                'exercise_id': e['exercise_id'],
                'order_index': i,
                'prescribed_sets': e['sets'],
                'prescribed_reps': e['reps'],
                'prescribed_weight': null,
                'rest_seconds': e['rest_seconds'],
              },
          ],
        },
    ];
    await SyncService.instance
        .restoreWorkoutTemplatesForTest(kTestUserId, preFetched: rows);
  }

  ToolIntent intent(String id, String type, Map<String, dynamic> payload) =>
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

  /// What the preview does (read the pairs, plan, cache), then APPLY.
  Future<({ScheduleTemplateResult plan, ToolExecutionResult result})> schedule(
      String id, Map<String, dynamic> payload) async {
    final i = intent(id, 'schedule_template', payload);
    final read = scheduleTemplatePairsOf(payload);
    final planned = await ScheduleTemplatePlanner.instance
        .plan(pairs: read.pairs, droppedCount: read.dropped);
    ScheduleTemplatePlanner.instance
        .cache(i.id, planned.plan, planned.assignments);
    return (plan: planned.plan, result: await dispatch(i));
  }

  Map? row(String date) =>
      HiveService.instance.workoutBox.get('schedule_$date') as Map?;

  Map<String, dynamic> pairsPayload(Map<String, String> templateByDate) => {
        'assignments': [
          for (final e in templateByDate.entries)
            {'template_id': e.value, 'date': e.key},
        ],
      };

  Future<void> createPpl() =>
      WorkoutRepository.instance.createTemplate(name: 'PPL', days: ppl());

  group('scheduling a split: each date gets the template it names', () {
    Future<void> expectThreeDifferentDays(String id) async {
      final r = await schedule(
          id,
          pairsPayload({
            day(1): idOf('PPL - Push'),
            day(2): idOf('PPL - Pull'),
            day(3): idOf('PPL - Legs'),
          }));
      expect(r.result.success, isTrue, reason: '${r.result.errorMessage}');
      expect([for (final d in [1, 2, 3]) row(day(d))!['workout_name']],
          ['PPL - Push', 'PPL - Pull', 'PPL - Legs']);
      expect([for (final d in [1, 2, 3]) row(day(d))!['template_id']],
          [idOf('PPL - Push'), idOf('PPL - Pull'), idOf('PPL - Legs')]);
      expect(r.plan.title, '3 templates');
      expect(r.plan.templateCount, 3);
      expect((r.result.data! as Map)['not_applied'], isNull);
    }

    test('after a template restore (pre-fix: one day on all three dates)',
        () async {
      await createPpl();
      await restoreFromCloudCopy();
      await expectThreeDifferentDays('s_after');
    });

    test('before any restore: the same result, so nothing rests on a '
        'device-local field', () async {
      await createPpl();
      await expectThreeDifferentDays('s_before');
    });

    test('the older payload {template_id, dates} is that ONE template on each '
        'date', () async {
      await createPpl();
      final r = await schedule('s_old', {
        'template_id': idOf('PPL - Pull'),
        'dates': [day(1), day(2)],
      });
      expect(r.result.success, isTrue, reason: '${r.result.errorMessage}');
      expect([row(day(1))!['workout_name'], row(day(2))!['workout_name']],
          ['PPL - Pull', 'PPL - Pull']);
      expect(r.plan.title, 'PPL - Pull');
      expect(r.plan.templateCount, 1);
    });

    test('a date naming a template that is gone, or a row that is not a '
        'template, is shown as not found and not written; the rest is',
        () async {
      await createPpl();
      await HiveService.instance.workoutBox.put('schedule_${day(9)}', {
        'date': day(9),
        'type': 'workout',
        'workout_name': 'Not A Template',
        'status': 'planned',
        'exercises': const <Map<String, dynamic>>[],
      });
      final r = await schedule(
          's_missing',
          pairsPayload({
            day(1): 'tmpl_does_not_exist',
            day(2): 'schedule_${day(9)}',
            day(3): idOf('PPL - Legs'),
          }));

      expect([for (final a in r.plan.assignments) a.skipReason], [
        ScheduleTemplateSkip.templateMissing,
        ScheduleTemplateSkip.templateMissing,
        null,
      ], reason: 'pre-fix any Map under the given key counted as a template');
      expect(r.plan.skipMissingCount, 2);
      expect(r.plan.willScheduleCount, 1);
      expect(r.result.success, isTrue, reason: '${r.result.errorMessage}');
      expect(row(day(1)), isNull);
      expect(row(day(2)), isNull);
      expect(row(day(3))!['workout_name'], 'PPL - Legs');
    });

    test('a date listed twice keeps its first template; a past date is shown '
        'as past and not written', () async {
      await createPpl();
      final payload = {
        'assignments': [
          {'template_id': idOf('PPL - Push'), 'date': day(1)},
          {'template_id': idOf('PPL - Pull'), 'date': day(1)},
          {'template_id': idOf('PPL - Legs'), 'date': day(-1)},
        ],
      };
      final r = await schedule('s_twice', payload);

      expect(r.plan.droppedCount, 1);
      expect([for (final a in r.plan.assignments) (a.date, a.skipReason)], [
        (day(1), null),
        (day(-1), ScheduleTemplateSkip.past),
      ]);
      expect(r.plan.skipPastCount, 1);
      expect(r.result.success, isTrue, reason: '${r.result.errorMessage}');
      expect(row(day(1))!['workout_name'], 'PPL - Push');
      expect(row(day(-1)), isNull,
          reason: 'pre-fix the coach route wrote a planned row on a past day');
    });

    // B-pass seat A finding 1: the title names the template only when the
    // request names exactly ONE template and it is in the library.
    test('the title: one found template by name; two named, one missing, is '
        '"2 templates"', () async {
      await createPpl();
      final one = await schedule(
          's_title_one',
          pairsPayload({
            day(1): idOf('PPL - Push'),
            day(2): idOf('PPL - Push'),
          }));
      expect(one.plan.title, 'PPL - Push');
      expect(one.plan.templateCount, 1);

      final mixed = await schedule(
          's_title_mixed',
          pairsPayload({
            day(3): idOf('PPL - Pull'),
            day(4): 'tmpl_does_not_exist',
          }));
      expect(mixed.plan.title, '2 templates');
      expect(mixed.plan.templateCount, 2);
    });

    // B-pass seat A finding 2: one reason per row, in the recorded order
    // past, then template_missing, then completed.
    test('a row with two reasons shows the first in the order past, missing, '
        'completed', () async {
      await createPpl();
      Future<void> completed(String date) =>
          HiveService.instance.workoutBox.put('schedule_$date', {
            'date': date,
            'type': 'workout',
            'workout_name': 'Done Day',
            'status': 'completed',
            'exercises': const <Map<String, dynamic>>[],
          });
      await completed(day(-2));
      await completed(day(4));
      final r = await schedule(
          's_order',
          pairsPayload({
            day(-1): 'tmpl_does_not_exist', // past AND missing
            day(-2): idOf('PPL - Push'), // past AND completed
            day(4): 'tmpl_does_not_exist', // missing AND completed
          }));
      expect([for (final a in r.plan.assignments) (a.date, a.skipReason)], [
        (day(-1), ScheduleTemplateSkip.past),
        (day(-2), ScheduleTemplateSkip.past),
        (day(4), ScheduleTemplateSkip.templateMissing),
      ]);
      expect(r.plan.skipPastCount, 2);
      expect(r.plan.skipMissingCount, 1);
      expect(r.plan.skipCompletedCount, 0);
      expect(row(day(4))!['workout_name'], 'Done Day');
    });

    // B-pass seat A finding 4: the lookup by `id` field (after the direct key)
    // also takes only a row that IS a template.
    test('a non-template row whose id field is the named id is not found',
        () async {
      await HiveService.instance.workoutBox.put('schedule_${day(9)}', {
        'id': 'ghost_template',
        'date': day(9),
        'type': 'workout',
        'workout_name': 'Not A Template',
        'status': 'planned',
        'exercises': const <Map<String, dynamic>>[],
      });
      final r = await schedule(
          's_ghost', pairsPayload({day(2): 'ghost_template'}));
      expect(r.plan.assignments.single.skipReason,
          ScheduleTemplateSkip.templateMissing);
      expect(row(day(2)), isNull);
    });

    test('14 dates naming 14 templates all land', () async {
      for (var i = 0; i < 14; i++) {
        await WorkoutRepository.instance
            .createTemplate(name: 'Solo $i', days: [dayOf('D$i')]);
      }
      final r = await schedule('s_14',
          pairsPayload({for (var i = 0; i < 14; i++) day(i + 1): idOf('Solo $i')}));
      expect(r.result.success, isTrue, reason: '${r.result.errorMessage}');
      expect([for (var i = 0; i < 14; i++) row(day(i + 1))!['workout_name']],
          [for (var i = 0; i < 14; i++) 'Solo $i']);
      expect(r.plan.title, '14 templates');
    });

    test('nothing to write: APPLY says why, in the real reason\'s words',
        () async {
      final missing = await schedule(
          's_all_missing',
          pairsPayload({day(1): 'tmpl_gone_a', day(2): 'tmpl_gone_b'}));
      expect(missing.result.success, isFalse);
      expect(
          missing.result.errorMessage,
          'Nothing to schedule: 2 days with a template that is no longer in '
          'your library.',
          reason: 'pre-fix: "All target dates were already completed"');
      expect(missing.plan.title, '2 templates');

      final unreadable = await schedule('s_unreadable', {
        'assignments': [
          {'template_id': '', 'date': day(1)},
          {'template_id': 'tmpl_x', 'date': '2026-02-30'},
          'not a map',
        ],
      });
      expect(unreadable.plan.droppedCount, 3);
      expect(unreadable.result.success, isFalse);
      expect(unreadable.result.errorMessage, kScheduleTemplateUnreadable,
          reason: 'pre-fix: "Open the diff preview first"');
    });

    test('a day that passes between the preview and APPLY is listed, not '
        'written', () async {
      await createPpl();
      final payload = pairsPayload({
        day(0): idOf('PPL - Push'),
        day(1): idOf('PPL - Pull'),
      });
      final i = intent('s_midnight', 'schedule_template', payload);
      final read = scheduleTemplatePairsOf(payload);
      final planned =
          await ScheduleTemplatePlanner.instance.plan(pairs: read.pairs);
      expect(planned.assignments, hasLength(2),
          reason: 'today is not past at preview time');
      ScheduleTemplatePlanner.instance
          .cache(i.id, planned.plan, planned.assignments);

      // The intent lives an hour: APPLY lands after midnight.
      setTestClockTo(today.add(const Duration(days: 1)));
      final r = await dispatch(i);

      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final data = r.data! as Map;
      expect(data['not_applied'], [
        {'date': day(0), 'reason': NotAppliedReason.past},
      ]);
      expect(row(day(0)), isNull,
          reason: 'a planned row on a day that is over is debited by the '
              'streak reckon');
      expect(row(day(1))!['workout_name'], 'PPL - Pull');
      expect(reasonText(NotAppliedReason.past), 'that day has passed');
    });
  });

  group('creating templates: one name once, one writer', () {
    Future<Object?> thrownBy(Future<Object?> Function() body) async {
      try {
        await body();
      } catch (e) {
        return e;
      }
      return null;
    }

    test('the same split twice is refused, also after a restore (pre-fix: '
        'accepted after a restore, six templates)', () async {
      await createPpl();
      final first = await thrownBy(createPpl);
      expect((first! as CreateTemplateException).code, 'duplicate_name');

      await restoreFromCloudCopy();
      final second = await thrownBy(createPpl);
      expect(second, isA<CreateTemplateException>());
      expect((second! as CreateTemplateException).code, 'duplicate_name');
      expect((second as CreateTemplateException).message,
          TemplateNames.alreadyExistsMessage('PPL - Push'));
      expect(library(), hasLength(3));
    });

    test('a day whose saved name is already in the library refuses the whole '
        'call before any write; case and spacing do not make a new name',
        () async {
      await WorkoutRepository.instance
          .createTemplate(name: 'ppl -  pull', days: [dayOf('Solo')]);
      final e = await thrownBy(createPpl);
      expect((e! as CreateTemplateException).code, 'duplicate_name');
      expect((e as CreateTemplateException).message,
          TemplateNames.alreadyExistsMessage('PPL - Pull'));
      expect(library().map((t) => t['name']), ['ppl -  pull'],
          reason: 'PPL - Push comes first and must not have been written');
    });

    test('two days of one call with one name are refused', () async {
      final e = await thrownBy(() => WorkoutRepository.instance.createTemplate(
          name: 'Twin', days: [dayOf('Upper'), dayOf('upper ')]));
      expect((e! as CreateTemplateException).code, 'duplicate_name');
      expect((e as CreateTemplateException).message, contains('Twin - upper'));
      expect(library(), isEmpty);
    });

    test('a day with no valid exercise cannot refuse the call for its name; a '
        'blank day name is Day N; the bare name needs ONE input day',
        () async {
      await WorkoutRepository.instance
          .createTemplate(name: 'Taken - Rest', days: [dayOf('x')]);
      final created = await WorkoutRepository.instance.createTemplate(
        name: 'Taken',
        days: [dayOf('Rest', empty: true), dayOf('  '), dayOf('Legs', empty: true)],
      );
      expect([for (final t in created) t.name], ['Taken - Day 2'],
          reason: 'three input days: never the bare name, although one row is '
              'written; the empty "Rest" day does not collide');

      final solo = await WorkoutRepository.instance
          .createTemplate(name: 'Solo', days: [dayOf('Anything')]);
      expect([for (final t in solo) t.name], ['Solo']);
    });

    test('every created row is a write-service row with no group field, in '
        'day order by created_at', () async {
      final created = await WorkoutRepository.instance.createTemplate(
          name: 'PPL', days: ppl(), assignedDays: [1, 3, 5]);
      expect([for (final t in created) t.name],
          ['PPL - Push', 'PPL - Pull', 'PPL - Legs']);

      final rows = [
        for (final t in created)
          Map<String, dynamic>.from(
              HiveService.instance.workoutBox.get(t.id) as Map),
      ];
      for (final r in rows) {
        expect(r['type'], 'template');
        expect(r['source'], WriteSource.aiCoach.code);
        expect(r['updated_at'], isA<String>());
        expect(r['workout_type'], 'custom');
        expect(r.keys.where((k) => k.startsWith('group_') || k == 'day_name'),
            isEmpty);
      }
      expect([for (final r in rows) r['assigned_days']], [
        [1],
        [3],
        [5],
      ]);
      final stamps = [
        for (final r in rows) DateTime.parse(r['created_at'] as String),
      ];
      expect(stamps[1].difference(stamps[0]), const Duration(milliseconds: 1));
      expect(stamps[2].difference(stamps[1]), const Duration(milliseconds: 1));
      expect([for (final t in templatesInLibraryOrder(library())) t['name']],
          ['PPL - Push', 'PPL - Pull', 'PPL - Legs']);

      // The order survives the restore (the cloud keeps created_at).
      await restoreFromCloudCopy();
      expect([for (final t in templatesInLibraryOrder(library())) t['name']],
          ['PPL - Push', 'PPL - Pull', 'PPL - Legs']);
    });

    test('a write that fails on day 2 leaves nothing of the call behind',
        () async {
      var calls = 0;
      WorkoutWriteService.debugUpsertTemplateResultForTests = (id, source) {
        calls++;
        return calls == 2 ? WriteResult.fail('forced write failure') : null;
      };
      final e = await thrownBy(createPpl);
      expect((e! as CreateTemplateException).code, 'write_failed');
      expect(calls, 2, reason: 'day 3 is not attempted');
      expect(library(), isEmpty,
          reason: 'day 1 was written and must be removed again: a split with '
              'a day missing is not what was asked for, and its name would '
              'block the retry');
      expect(PendingTemplateDeletes.read().map((e) => e['name']),
          ['PPL - Push'],
          reason: 'the rolled-back row is queued for a cloud tombstone');

      WorkoutWriteService.debugUpsertTemplateResultForTests = null;
      await createPpl();
      expect(library(), hasLength(3), reason: 'the retry is not blocked');
    });

    // B-pass seat B finding 3a: more than one written row is rolled back.
    test('a write that fails on day 3 removes BOTH earlier days', () async {
      var calls = 0;
      WorkoutWriteService.debugUpsertTemplateResultForTests = (id, source) {
        calls++;
        return calls == 3 ? WriteResult.fail('forced write failure') : null;
      };
      final e = await thrownBy(createPpl);
      expect((e! as CreateTemplateException).code, 'write_failed');
      expect(library(), isEmpty);
      expect(PendingTemplateDeletes.read().map((e) => e['name']).toSet(),
          {'PPL - Push', 'PPL - Pull'});
      WorkoutWriteService.debugUpsertTemplateResultForTests = null;
    });

    // Delta seat finding 2: a rollback whose deletes all succeed reports
    // nothing; one whose deletes fail reports how many rows stayed.
    test('a clean rollback logs no rollback-delete event', () async {
      final events = <String>[];
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {message}) => events.add(op);
      addTearDown(() => ErrorTelemetry.debugOnLogEventForTests = null);
      var calls = 0;
      WorkoutWriteService.debugUpsertTemplateResultForTests = (id, source) {
        calls++;
        return calls == 2 ? WriteResult.fail('forced write failure') : null;
      };
      await thrownBy(createPpl);
      WorkoutWriteService.debugUpsertTemplateResultForTests = null;
      expect(events, isNot(contains('create_template_rollback_delete_failed')));
    });

    // Delta seat findings 2 + 3: the box becomes unreadable at the failing
    // write. The probe of this call's row must not throw past the rollback
    // (the caller still gets write_failed), the deletes fail and say so.
    test('an unreadable box during the rollback: write_failed, and the '
        'failed deletes are reported', () async {
      final events = <(String, String?)>[];
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {message}) => events.add((op, message));
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (e, st, {required reason, extra}) {};
      addTearDown(() {
        ErrorTelemetry.debugOnLogEventForTests = null;
        ErrorTelemetry.debugOnRecordNonFatalForTests = null;
        GuardedBox.testBypassOwnership = true;
      });
      var calls = 0;
      WorkoutWriteService.debugUpsertTemplateResultForTests = (id, source) {
        calls++;
        if (calls != 2) return null;
        // From here every read of the user's box throws (no session).
        GuardedBox.testBypassOwnership = false;
        return WriteResult.fail('box went away');
      };
      final e = await thrownBy(createPpl);
      GuardedBox.testBypassOwnership = true;
      WorkoutWriteService.debugUpsertTemplateResultForTests = null;
      expect(e, isA<CreateTemplateException>());
      expect((e! as CreateTemplateException).code, 'write_failed');
      expect(
          events.where((ev) => ev.$1 == 'create_template_rollback_delete_failed'),
          [('create_template_rollback_delete_failed', '2 of 2 rows')],
          reason: 'day 1 and (unknown, so tried) day 2 could not be deleted');
    });

    // B-pass seat B finding 1: a write that lands and THEN reports a failure
    // (the write service's catch-all runs after its put) is removed too.
    test('a row whose put landed before its write failed is removed too',
        () async {
      var calls = 0;
      WorkoutWriteService.debugUpsertTemplateResultForTests = (id, source) {
        calls++;
        if (calls != 2) return null;
        // The put happened; the write then reports a failure.
        HiveService.instance.workoutBox.put(id, {
          'id': id,
          'type': 'template',
          'name': 'PPL - Pull',
          'exercises': const <Map<String, dynamic>>[],
        });
        return WriteResult.fail('failed after the put');
      };
      final e = await thrownBy(createPpl);
      expect((e! as CreateTemplateException).code, 'write_failed');
      expect(library(), isEmpty,
          reason: 'pre-fold the landed day-2 row stayed and held its name');
      WorkoutWriteService.debugUpsertTemplateResultForTests = null;
      await createPpl();
      expect(library(), hasLength(3), reason: 'the retry is not blocked');
    });

    // B-pass seat B findings 3b / 3c / 4a.
    test('exercise_count is the row\'s own count; assigned weekdays go to the '
        'days in ascending order; a blank day name is Day N everywhere',
        () async {
      final created = await WorkoutRepository.instance.createTemplate(
          name: 'Split',
          days: [
            dayOf('A'),
            {
              'dayName': 'B',
              'exercises': [
                {'exerciseId': 'E1', 'exerciseName': 'Row', 'sets': 3, 'reps': '8'},
                {'exerciseId': 'E2', 'exerciseName': 'Curl', 'sets': 3, 'reps': '8'},
              ],
            },
          ],
          assignedDays: [5, 1]);
      final rows = [
        for (final t in created)
          Map<String, dynamic>.from(
              HiveService.instance.workoutBox.get(t.id) as Map),
      ];
      expect([for (final r in rows) r['exercise_count']], [1, 2]);
      expect([for (final r in rows) r['assigned_days']], [
        [1],
        [5],
      ]);

      final e = await thrownBy(() => WorkoutRepository.instance.createTemplate(
            name: 'Dup',
            days: [
              {
                'dayName': '   ',
                'exercises': [
                  {'exerciseId': 'E3', 'exerciseName': 'Row', 'sets': 3, 'reps': '8'},
                  {'exerciseId': 'E4', 'exerciseName': 'row', 'sets': 3, 'reps': '8'},
                ],
              },
            ],
          ));
      expect((e! as CreateTemplateException).message,
          '"row" is listed twice in Day 1.');
    });
  });

  group('through the dispatcher', () {
    Map<String, dynamic> createPayload() => {'name': 'PPL', 'days': ppl()};

    test('a created split reports the templates it made', () async {
      final r = await dispatch(
          intent('c_ok', 'create_custom_template', createPayload()));
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final data = r.data! as Map;
      expect(data.keys.toSet(), {'name', 'days_count', 'templates'});
      expect(data['days_count'], 3);
      expect([for (final t in data['templates'] as List) (t as Map)['name']],
          ['PPL - Push', 'PPL - Pull', 'PPL - Legs']);
      expect([for (final t in data['templates'] as List) (t as Map)['id']],
          [idOf('PPL - Push'), idOf('PPL - Pull'), idOf('PPL - Legs')]);
    });

    // B-pass seat B finding 4b: the result names the templates as saved.
    test('the result carries the trimmed name the templates were saved under',
        () async {
      final r = await dispatch(intent('c_trim', 'create_custom_template',
          {'name': '  PPL  ', 'days': ppl()}));
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect((r.data! as Map)['name'], 'PPL');
      expect(library().map((t) => t['name']).toSet(),
          {'PPL - Push', 'PPL - Pull', 'PPL - Legs'});
    });

    test('days_count is what was created, not what was asked', () async {
      final r = await dispatch(intent('c_skip', 'create_custom_template', {
        'name': 'Mixed',
        'days': [dayOf('A'), dayOf('B', empty: true)],
      }));
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect((r.data! as Map)['days_count'], 1);
    });

    // OI-538 3d-ii B-pass seat B F2: the refusal of an exercise the app does
    // not have reaches the model through the dispatcher, nothing written.
    test('an unknown exercise: the dispatcher returns the refusal, no template '
        'is written', () async {
      final r = await dispatch(intent('c_unknown', 'create_custom_template', {
        'name': 'Arms',
        'days': [
          {
            'dayName': 'A',
            'exercises': [
              {'exerciseId': 'Zottman', 'exerciseName': 'Zottman Curl', 'sets': 3, 'reps': '10'},
            ],
          },
        ],
      }));
      expect(r.success, isFalse);
      expect(r.errorMessage,
          '"Zottman Curl" is not in your exercise library. Did you mean Curl? '
          'If not, create it first, then ask again.');
      expect(library(), isEmpty);
    });

    test('a taken name is answered in the Template Builder\'s sentence, '
        'naming the taken template', () async {
      await createPpl();
      await restoreFromCloudCopy();
      final r = await dispatch(
          intent('c_dup', 'create_custom_template', createPayload()));
      expect(r.success, isFalse);
      expect(r.errorMessage, TemplateNames.alreadyExistsMessage('PPL - Push'));
      expect(r.errorMessage,
          'A template called "PPL - Push" already exists in your library.');
    });
  });
}
