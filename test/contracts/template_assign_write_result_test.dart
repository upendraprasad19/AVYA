// Landing 2a (diagnose 7c2e91): the template service dropped the result of its
// schedule write in both directions.
//   - `assignTemplateToDate`: a failed write still returned `AssignTemplateOk`
//     (all three routes announced the day), left the `displaced_<date>` backup
//     it had just written, and stamped `last_used_at`.
//   - `unscheduleTemplateFromDate`: when putting the displaced workout back
//     failed, the backup was deleted anyway, so that workout was gone.
// `TemplateAssignCopy` is the one wording the two Train routes show for a day
// that was not scheduled.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_assign_copy.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/date_utils.dart' show formatDateKey;

import '../helpers/hive_test_setup.dart';

const _templateId = 'tmpl_l2a';
final _date = DateTime(2026, 7, 15);

void main() {
  late Directory tempDir;
  final dateKey = formatDateKey(_date);
  final scheduleKey = 'schedule_$dateKey';
  final displacedKey = 'displaced_$dateKey';

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    await HiveService.instance.workoutBox.put(_templateId, {
      'name': 'Custom Pull Day',
      'exercises': const <Map<String, dynamic>>[],
    });
  });

  tearDown(() async {
    WorkoutWriteService.debugUpsertScheduledResultForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  void failEveryWrite() =>
      WorkoutWriteService.debugUpsertScheduledResultForTests =
          (date, source) => WriteResult.fail('forced write failure');

  Map<String, dynamic> planned([String name = 'Original Chest Day']) => {
        'type': 'workout',
        'date': dateKey,
        'workout_name': name,
        'status': 'planned',
        'exercises': const <Map<String, dynamic>>[],
      };

  Object? box(String key) => HiveService.instance.workoutBox.get(key);

  group('assignTemplateToDate', () {
    test('a failed write is a rejection: nothing changed, no backup left',
        () async {
      await HiveService.instance.workoutBox.put(scheduleKey, planned());
      final before = jsonEncode(box(scheduleKey));
      failEveryWrite();

      final result =
          await TemplateService.instance.assignTemplateToDate(_templateId, _date);

      expect(result, isA<AssignTemplateRejected>(),
          reason: 'pre-fix: AssignTemplateOk for a day that was never written');
      expect((result as AssignTemplateRejected).reason,
          AssignTemplateRejectionReason.writeFailed);
      expect(jsonEncode(box(scheduleKey)), before);
      expect(box(displacedKey), isNull,
          reason: 'the backup this call wrote must not outlive a write that '
              'did not happen (it would later "restore" over a newer day)');
      expect((box(_templateId)! as Map).containsKey('last_used_at'), isFalse,
          reason: 'a template that was not scheduled was not used');
    });

    test('a backup that existed BEFORE the call survives a failed write',
        () async {
      await HiveService.instance.workoutBox
          .put(scheduleKey, planned('Some Later Day'));
      await HiveService.instance.workoutBox
          .put(displacedKey, planned('The Real Original'));
      failEveryWrite();

      final result =
          await TemplateService.instance.assignTemplateToDate(_templateId, _date);

      expect(result, isA<AssignTemplateRejected>());
      expect((box(displacedKey)! as Map)['workout_name'], 'The Real Original',
          reason: 'only a backup written by THIS call is removed');
    });

    test('a clean assign still returns Ok, backs up and stamps (control)',
        () async {
      await HiveService.instance.workoutBox.put(scheduleKey, planned());

      final result =
          await TemplateService.instance.assignTemplateToDate(_templateId, _date);

      expect(result, isA<AssignTemplateOk>());
      expect((box(scheduleKey)! as Map)['type'], 'custom_template');
      expect((box(displacedKey)! as Map)['workout_name'], 'Original Chest Day');
      expect((box(_templateId)! as Map)['last_used_at'], isNotNull);
    });
  });

  group('unscheduleTemplateFromDate', () {
    Future<void> seedTemplateOverBackup() async {
      await HiveService.instance.workoutBox.put(scheduleKey, {
        ...planned('Custom Pull Day'),
        'type': 'custom_template',
        'template_id': _templateId,
      });
      await HiveService.instance.workoutBox.put(displacedKey, planned());
    }

    test('a failed restore KEEPS the backup and reports false', () async {
      await seedTemplateOverBackup();
      failEveryWrite();

      final ok =
          await TemplateService.instance.unscheduleTemplateFromDate(_date);

      expect(ok, isFalse);
      expect((box(displacedKey) as Map?)?['workout_name'], 'Original Chest Day',
          reason: 'pre-fix the backup was deleted although the workout it '
              'held had not been written back: that workout was lost');
      expect((box(scheduleKey)! as Map)['type'], 'custom_template');
    });

    test('a clean restore puts the workout back and removes the backup',
        () async {
      await seedTemplateOverBackup();

      final ok =
          await TemplateService.instance.unscheduleTemplateFromDate(_date);

      expect(ok, isTrue);
      expect((box(scheduleKey)! as Map)['workout_name'], 'Original Chest Day');
      expect(box(displacedKey), isNull);
    });
  });

  group('TemplateAssignCopy', () {
    const completed = AssignTemplateRejectionReason.alreadyCompleted;
    const missing = AssignTemplateRejectionReason.templateMissing;
    const failed = AssignTemplateRejectionReason.writeFailed;

    test('nothing rejected: nothing to say', () {
      expect(TemplateAssignCopy.skippedLines(const {}), isEmpty);
      expect(
          TemplateAssignCopy.builderSummary(scheduled: 3, rejected: const {}),
          isNull);
    });

    test('each reason has its own line, singular and plural', () {
      expect(TemplateAssignCopy.skippedLines(const {completed: 1}), [
        "1 day already completed — can't reschedule a logged workout.",
      ]);
      expect(TemplateAssignCopy.skippedLines(const {completed: 2}), [
        "2 days already completed — can't reschedule a logged workout.",
      ]);
      expect(TemplateAssignCopy.skippedLines(const {missing: 4}), [
        'This template no longer exists, so it was not scheduled.',
      ]);
      expect(TemplateAssignCopy.skippedLines(const {failed: 1}), [
        '1 day could not be saved. Try again.',
      ]);
    });

    test('mixed reasons come in one fixed order', () {
      expect(
        TemplateAssignCopy.skippedLines(
            const {failed: 2, completed: 1, missing: 1}),
        [
          'This template no longer exists, so it was not scheduled.',
          "1 day already completed — can't reschedule a logged workout.",
          '2 days could not be saved. Try again.',
        ],
      );
    });

    test('count tallies by reason', () {
      final rejected = <AssignTemplateRejectionReason, int>{};
      TemplateAssignCopy.count(rejected, completed);
      TemplateAssignCopy.count(rejected, completed);
      TemplateAssignCopy.count(rejected, failed);
      expect(rejected, {completed: 2, failed: 1});
    });

    test('the builder line says how many days did land', () {
      expect(
        TemplateAssignCopy.builderSummary(
            scheduled: 0, rejected: const {completed: 2}),
        "Template saved, but no day was scheduled. 2 days already completed — "
        "can't reschedule a logged workout.",
      );
      expect(
        TemplateAssignCopy.builderSummary(
            scheduled: 3, rejected: const {failed: 1}),
        'Template saved and scheduled on 3 days. 1 day could not be saved. '
        'Try again.',
      );
      expect(
        TemplateAssignCopy.builderSummary(
            scheduled: 1, rejected: const {completed: 1}),
        startsWith('Template saved and scheduled on 1 day. '),
      );
    });
  });

  group('both Train routes use the one wording (presence only)', () {
    final train = File('lib/features/train/screens/train/schedule_template.dart')
        .readAsStringSync();
    final builder = File('lib/features/train/screens/template_builder_screen.dart')
        .readAsStringSync();

    test('Train SCHEDULE collects every rejection, not only completed days',
        () {
      expect(train.contains('TemplateAssignCopy.count(rejected, result.reason)'),
          isTrue);
      expect(train.contains('TemplateAssignCopy.skippedLines(rejected)'), isTrue);
      expect(
        train.contains(
            'result.reason == AssignTemplateRejectionReason.alreadyCompleted'),
        isFalse,
        reason: 'the single-reason branch announced a deleted template as '
            'scheduled',
      );
      expect(train.contains('already completed'), isFalse,
          reason: 'the screen must not build its own text again');
    });

    test('Template Builder reports a refused day by its reason', () {
      expect(
          builder.contains('TemplateAssignCopy.count(rejected, result.reason)'),
          isTrue);
      expect(builder.contains('TemplateAssignCopy.builderSummary('), isTrue);
      expect(builder.contains('refusedSummary == null'), isTrue,
          reason: 'the phase-end line is only for a save where no day was '
              'attempted');
    });
  });
}
