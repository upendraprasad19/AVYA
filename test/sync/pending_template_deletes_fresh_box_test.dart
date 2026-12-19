// OI-270: `PendingTemplateDeletes.read()` returns the `const []` literal when
// nothing is queued, and `add` / `remove` / `removeByName` mutated it. The
// first template delete on a device threw inside `deleteTemplate` AFTER the
// local delete: no tombstone was queued, the call returned a failure, and the
// next template restore brought the template back.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_template_deletes.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_identity.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
  });

  tearDown(() async {
    HiveUserSession.debugCurrentUidResolverForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  test('the fixture is a fresh box: no queue key at all', () {
    expect(HiveService.instance.userBox.get('pending_template_deletes'), isNull);
    expect(PendingTemplateDeletes.read(), isEmpty);
  });

  test('the first delete on a device succeeds and queues its tombstone',
      () async {
    final id = WorkoutWriteService.instance.newTemplateKey();
    await WorkoutWriteService.instance.upsertTemplate(
      templateId: id,
      template: {'name': 'Push Day'},
      source: WriteSource.manual,
    );

    final deleted = await WorkoutWriteService.instance.deleteTemplate(id);

    expect(deleted.success, isTrue,
        reason: 'pre-fix: "Cannot add to an unmodifiable list" after the '
            'local delete');
    expect(HiveService.instance.workoutBox.get(id), isNull);
    expect(PendingTemplateDeletes.read(), [
      {'id': cloudIdFromKey(id), 'name': 'Push Day'},
    ]);
  });

  test('remove and removeByName on an empty queue do not throw', () async {
    await PendingTemplateDeletes.remove('ffffffff-1111-2222-3333-444444444444');
    await PendingTemplateDeletes.removeByName('Nobody');
    expect(PendingTemplateDeletes.read(), isEmpty);
  });

  test('a second entry joins the first; remove takes only its own', () async {
    await PendingTemplateDeletes.add(id: 'a', name: 'A');
    await PendingTemplateDeletes.add(id: null, name: 'Legacy');
    await PendingTemplateDeletes.add(id: 'a', name: 'A again');
    expect(PendingTemplateDeletes.read().map((e) => e['name']), ['A', 'Legacy']);

    await PendingTemplateDeletes.remove('a');
    expect(PendingTemplateDeletes.read().map((e) => e['name']), ['Legacy']);
    await PendingTemplateDeletes.removeByName('Legacy');
    expect(PendingTemplateDeletes.read(), isEmpty);
  });
}
