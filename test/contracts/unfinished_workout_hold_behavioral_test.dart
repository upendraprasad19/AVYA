// The unfinished workout's rule and store: how long it can be finished, which
// day it holds, and what stays behind when it runs out.
// Writer/reader: lib/core/services/unfinished_workout_store.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/workout_box_walks.dart';

/// [hhmm] on [day] in IST, as an instant.
DateTime ist(String day, String hhmm) =>
    DateTime.parse('${day}T$hhmm:00+05:30');

const fri = '2026-12-25';
const sat = '2026-12-26';

UnfinishedWorkout draft({DateTime? started, DateTime? lastSet, int sets = 3}) =>
    UnfinishedWorkout(
      startedAt: started ?? ist(fri, '23:15'),
      lastSetAt: lastSet ?? ist(fri, '23:50'),
      saveableSets: sets,
      session: const {'x': 1},
    );

void main() {
  late Directory dir;
  var released = 0;

  Box<dynamic> config() => HiveService.instance.configBox;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('unfinished_hold_');
    Hive.init(dir.path);
    for (final b in [
      HiveService.exerciseBoxName,
      HiveService.foodBoxName,
      HiveService.syncBoxName,
      HiveService.configBoxName,
      HiveService.migrationBoxName,
    ]) {
      await Hive.openBox(b);
    }
    HiveService.debugMarkInitializedForTests();
    GuardedBox.testBypassOwnership = true;
    await HiveUserSession.openForUser('aaaaaaaa-bbbb-cccc-dddd-0000000000d1');
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveService.instance.workoutBox.clear();
    await config().delete(UnfinishedWorkoutStore.killSwitch);
    released = 0;
    UnfinishedWorkoutStore.onHeldDayReleased = () => released++;
  });
  tearDown(() {
    resetTestClock();
    UnfinishedWorkoutStore.onHeldDayReleased = null;
  });

  group('how long', () {
    bool lives(DateTime now) => unfinishedWorkoutLives(
        startedAt: ist(fri, '09:00'), lastSetAt: ist(fri, '23:50'), now: now);

    test('all of the day it started', () {
      expect(
          unfinishedWorkoutLives(
              startedAt: ist(fri, '01:00'),
              lastSetAt: ist(fri, '01:30'),
              now: ist(fri, '23:59')),
          isTrue);
    });
    test('then under three hours after the last set', () {
      expect(lives(ist(sat, '00:05')), isTrue);
      expect(lives(ist(sat, '02:49')), isTrue);
      expect(lives(ist(sat, '02:50')), isFalse);
    });
    test('a clock set back does not end it', () {
      expect(lives(ist('2026-12-24', '12:00')), isTrue);
    });
  });

  test('its own day is not held; the next day is, until three hours are over',
      () {
    setTestClockTo(ist(fri, '23:55'));
    UnfinishedWorkoutStore.write(draft());
    expect(UnfinishedWorkoutStore.heldDay(), isNull);

    setTestClockTo(ist(sat, '00:05'));
    expect(UnfinishedWorkoutStore.heldDay(), fri);
    expect(UnfinishedWorkoutStore.endsAt()!.toUtc(),
        ist(sat, '02:50').toUtc());

    setTestClockTo(ist(sat, '02:50'));
    expect(UnfinishedWorkoutStore.heldDay(), isNull);
    expect(UnfinishedWorkoutStore.read(), isNull);
  });

  test('a day completed another way is not held and leaves no missed line',
      () async {
    setTestClockTo(ist(sat, '00:05'));
    UnfinishedWorkoutStore.write(draft());
    await HiveService.instance.workoutBox
        .put('schedule_$fri', {'type': 'workout', 'status': 'completed'});
    expect(UnfinishedWorkoutStore.heldDay(), isNull);
    expect(UnfinishedWorkoutStore.read(), isNotNull, reason: 'still offered');

    setTestClockTo(ist(sat, '08:00'));
    expect(UnfinishedWorkoutStore.sweep(), isTrue);
    expect(UnfinishedWorkoutStore.missedDay(), isNull);
  });

  test('running out: gone, remembered as missed, and the hold is released',
      () async {
    setTestClockTo(ist(sat, '00:05'));
    UnfinishedWorkoutStore.write(draft());
    expect(UnfinishedWorkoutStore.sweep(), isFalse, reason: 'still alive');
    await Future<void>.delayed(Duration.zero);
    expect(released, 0);

    setTestClockTo(ist(sat, '08:00'));
    expect(UnfinishedWorkoutStore.sweep(), isTrue);
    expect(HiveService.instance.workoutBox.get(UnfinishedWorkoutStore.key),
        isNull);
    expect(UnfinishedWorkoutStore.missedDay(), fri);
    await Future<void>.delayed(Duration.zero);
    expect(released, 1);

    // Logged through the coach since: the line would be false.
    final box = HiveService.instance.workoutBox;
    await box.put('schedule_$fri', {'type': 'workout', 'status': 'completed'});
    expect(UnfinishedWorkoutStore.missedDay(), isNull);
    await box.delete('schedule_$fri');

    UnfinishedWorkoutStore.clearMissed();
    expect(UnfinishedWorkoutStore.missedDay(), isNull);
  });

  test('running out with no set leaves no missed line', () {
    setTestClockTo(ist(sat, '08:00'));
    UnfinishedWorkoutStore.write(draft(sets: 0));
    expect(UnfinishedWorkoutStore.sweep(), isTrue);
    expect(UnfinishedWorkoutStore.missedDay(), isNull);
  });

  test('removing or replacing an earlier day releases it; today does not',
      () async {
    setTestClockTo(ist(sat, '00:30'));
    UnfinishedWorkoutStore.write(draft());
    UnfinishedWorkoutStore.remove();
    await Future<void>.delayed(Duration.zero);
    expect(released, 1);

    UnfinishedWorkoutStore.write(draft());
    UnfinishedWorkoutStore.write(
        draft(started: ist(sat, '00:30'), lastSet: ist(sat, '00:30')));
    await Future<void>.delayed(Duration.zero);
    expect(released, 2);

    UnfinishedWorkoutStore.remove();
    await Future<void>.delayed(Duration.zero);
    expect(released, 2);
  });

  test('an unreadable draft is never offered, never held, and is removed',
      () async {
    setTestClockTo(ist(sat, '00:05'));
    for (final Object bad in <Object>[
      'not json',
      '{}',
      '{"v":2,"started_at":"2026-12-25T17:45:00Z","last_set_at":"2026-12-25T18:20:00Z","saveable_sets":1,"session":{}}',
      '{"v":1,"started_at":"x","last_set_at":"y","saveable_sets":1,"session":{}}',
      <String, dynamic>{'v': 1},
    ]) {
      await HiveService.instance.workoutBox
          .put(UnfinishedWorkoutStore.key, bad);
      expect(UnfinishedWorkoutStore.read(), isNull, reason: '$bad');
      expect(UnfinishedWorkoutStore.heldDay(), isNull, reason: '$bad');
      expect(UnfinishedWorkoutStore.sweep(), isTrue, reason: '$bad');
      expect(HiveService.instance.workoutBox.get(UnfinishedWorkoutStore.key),
          isNull);
    }
  });

  test('the kill switch: nothing written, read or held', () async {
    setTestClockTo(ist(sat, '00:05'));
    UnfinishedWorkoutStore.write(draft());
    await config().put(UnfinishedWorkoutStore.killSwitch, true);
    expect(UnfinishedWorkoutStore.read(), isNull);
    expect(UnfinishedWorkoutStore.heldDay(), isNull);
    await HiveService.instance.workoutBox.clear();
    UnfinishedWorkoutStore.write(draft());
    expect(HiveService.instance.workoutBox.isEmpty, isTrue);
  });

  test('sign-in and Hive disagree: a write is dropped, never thrown', () {
    setTestClockTo(ist(sat, '00:05'));
    UnfinishedWorkoutStore.write(draft());
    final box = HiveService.instance.workoutBox;
    final kept = box.get(UnfinishedWorkoutStore.key);
    debugAuthUidResolverForTests = () => 'bbbbbbbb-bbbb-cccc-dddd-0000000000d2';
    addTearDown(() => debugAuthUidResolverForTests = null);
    expect(() => UnfinishedWorkoutStore.write(draft(sets: 9)), returnsNormally);
    expect(UnfinishedWorkoutStore.read(), isNull);
    expect(box.get(UnfinishedWorkoutStore.key), kept);
  });

  test('no open session: nothing goes into the box of whoever signs in next',
      () async {
    const uid = 'aaaaaaaa-bbbb-cccc-dddd-0000000000d1';
    final name = HiveService.instance.workoutBox.name;
    await HiveUserSession.closeAll();
    final box = await Hive.openBox<dynamic>(name);
    debugAuthUidResolverForTests = () => uid;
    addTearDown(() async {
      debugAuthUidResolverForTests = null;
      await HiveUserSession.openForUser(uid);
    });
    UnfinishedWorkoutStore.write(draft());
    expect(box.isEmpty, isTrue);
  });

  test('the data export has no draft', () {
    setTestClockTo(ist(fri, '23:55'));
    UnfinishedWorkoutStore.write(draft());
    expect(HiveService.instance.workoutBox.isEmpty, isFalse);
    expect(exportedWorkoutRows(HiveService.instance.workoutBox.values), isEmpty);
  });
}
