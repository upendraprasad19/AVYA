// Landing 2b: the library has ONE order, for Train's MY TEMPLATES and for the
// `saved_templates` list the coach reads. The box is keyed by UUID, so its own
// order is random: a coach split used to show its days scattered, and the
// coach read them in a different order from the user.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';

Map<String, dynamic> _row(String id, String name, Object? createdAt) =>
    {'id': id, 'name': name, 'created_at': createdAt};

void main() {
  group('templatesInLibraryOrder (pure)', () {
    List<String> order(List<Map<String, dynamic>> rows) =>
        [for (final r in templatesInLibraryOrder(rows)) r['id'] as String];

    test('oldest first, a new template at the end', () {
      expect(
        order([
          _row('c', 'C', '2026-12-03T10:00:00.000Z'),
          _row('a', 'A', '2026-12-01T10:00:00.000Z'),
          _row('b', 'B', '2026-12-02T10:00:00.000Z'),
        ]),
        ['a', 'b', 'c'],
      );
    });

    test('one millisecond apart is an order (a coach split\'s days)', () {
      expect(
        order([
          _row('legs', 'PPL - Legs', '2026-12-01T10:00:00.002Z'),
          _row('push', 'PPL - Push', '2026-12-01T10:00:00.000Z'),
          _row('pull', 'PPL - Pull', '2026-12-01T10:00:00.001Z'),
        ]),
        ['push', 'pull', 'legs'],
        reason: 'by name this would be Legs, Pull, Push',
      );
    });

    test('the three stored spellings compare as instants', () {
      // Z, an explicit offset with microseconds (the cloud's string), and the
      // same instant written in another offset.
      expect(
        order([
          _row('third', 'x', '2026-12-01T10:00:00.000300+00:00'),
          _row('first', 'x', '2026-12-01T10:00:00.000100Z'),
          _row('second', 'x', '2026-12-01T15:30:00.000200+05:30'),
        ]),
        ['first', 'second', 'third'],
      );
    });

    test('an equal stamp falls to the name, then the id (a split made before '
        'this rule: its days share one stamp)', () {
      const stamp = '2026-11-01T08:00:00.000';
      expect(
        order([
          _row('2', 'PPL - Push', stamp),
          _row('1', 'PPL - Legs', stamp),
          _row('4', 'PPL - Pull', stamp),
          _row('3', 'PPL - Pull', stamp),
        ]),
        ['1', '3', '4', '2'],
      );
    });

    test('a stamp that does not parse, or is missing, sorts last', () {
      expect(
        order([
          _row('bad', 'A', 'yesterday'),
          _row('none', 'B', null),
          _row('int', 'C', 1764583200000),
          _row('good', 'Z', '2026-12-01T10:00:00.000Z'),
        ]),
        ['good', 'bad', 'none', 'int'],
      );
    });

    test('the input list is not reordered in place', () {
      final rows = [
        _row('b', 'B', '2026-12-02T10:00:00.000Z'),
        _row('a', 'A', '2026-12-01T10:00:00.000Z'),
      ];
      templatesInLibraryOrder(rows);
      expect(rows.first['id'], 'b');
    });
  });

  group('the two readers', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      // OI-538 3d-ii: createTemplate resolves every exercise to a real row.
      for (final name in ['Push', 'Pull', 'Legs', 'Arms']) {
        await HiveService.instance.exerciseBox
            .put('E_$name', {'id': 'E_$name', 'name': '$name Press'});
      }
    });

    tearDown(() async {
      HiveUserSession.debugCurrentUidResolverForTests = null;
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(tempDir);
    });

    Map<String, dynamic> dayOf(String name) => {
          'dayName': name,
          'exercises': [
            {'exerciseId': 'E_$name', 'exerciseName': '$name Press', 'sets': 3, 'reps': '8'},
          ],
        };

    test('Train and the coach snapshot list a split in day order, after the '
        'older template', () async {
      // An older hand-made template, then a coach split whose day order is
      // neither alphabetical nor (with random UUID keys) the box order.
      await HiveService.instance.workoutBox.put('tmpl_zz_old', {
        'id': 'tmpl_zz_old',
        'type': 'template',
        'name': 'Aaa Old Template',
        'exercises': const <Map<String, dynamic>>[],
        'created_at': '2026-01-01T08:00:00.000Z',
      });
      await WorkoutRepository.instance.createTemplate(
          name: 'Split',
          days: [dayOf('Push'), dayOf('Pull'), dayOf('Legs'), dayOf('Arms')]);

      const expected = [
        'Aaa Old Template',
        'Split - Push',
        'Split - Pull',
        'Split - Legs',
        'Split - Arms',
      ];

      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect([for (final t in container.read(templatesProvider)) t['name']],
          expected);

      final saved = AiCoachRepository.instance.buildAiContext()['saved_templates']
          as List;
      expect([for (final t in saved) (t as Map)['name']], expected);
      expect((saved[1] as Map).keys.toSet(),
          {'id', 'name', 'days_count', 'exercise_count'},
          reason: 'the snapshot row shape is unchanged');
      expect((saved[1] as Map)['id'], startsWith('tmpl_'));
    });

    // B-pass seat B finding 3d: a legacy row with no `id` field is listed
    // under its Hive key, so the coach can still name it.
    test('a template row with no id field is listed under its key', () async {
      await HiveService.instance.workoutBox.put('tmpl_legacy_1', {
        'type': 'template',
        'name': 'Legacy',
        'exercises': const <Map<String, dynamic>>[],
        'created_at': '2026-01-01T08:00:00.000Z',
      });
      final saved = AiCoachRepository.instance.buildAiContext()['saved_templates']
          as List;
      expect((saved.single as Map)['id'], 'tmpl_legacy_1');
    });
  });
}
