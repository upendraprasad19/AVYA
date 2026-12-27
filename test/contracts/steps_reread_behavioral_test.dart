// OI-724 (diagnose 5d2a7e): a past day kept the step count of its last sync.
// Plan docs/plans/athlete-state-as2d2-steps.md. The plugin is a function here;
// the healthBox, the writer and the session are the real ones.
//
// Run also with TZ=America/New_York: the intervals are IST days on any device.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/steps_reread.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/today_steps.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';

void main() {
  late Directory tmp;
  late List<({DateTime from, DateTime to})> asked;
  late Map<String, int?> answers;
  late List<String> told;

  /// Noon IST on 21 December 2026, plus [hours].
  void at({int days = 0, int minutes = 0}) =>
      setTestClockTo(DateTime.utc(2026, 12, 21 + days, 6, 30 + minutes));

  Box<dynamic> box() => HiveService.instance.healthBox;
  Map<dynamic, dynamic>? row(String day) => box().get('step_$day') as Map?;
  Object? marker() => box().get(StepsReread.markerKey);

  /// Answers from [answers] by the IST day an interval starts on; 0 without one.
  Future<int?> read(DateTime from, DateTime to) async {
    asked.add((from: from, to: to));
    final day = istDateStr(from);
    return answers.containsKey(day) ? answers[day] : 0;
  }

  /// A long limit: a test that opens a session inside [r] is slow on a busy
  /// machine. Only the test of the limit itself sets a short one.
  Future<void> run([StepsReader? r, int limitMs = 30000]) => StepsReread.instance
      .run(r ?? read, limit: Duration(milliseconds: limitMs));

  setUp(() async {
    tmp = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    StepsReread.instance.debugReset();
    asked = [];
    answers = {};
    told = [];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (_, _, {required reason, extra}) => told.add(reason);
    at();
  });

  tearDown(() async {
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    resetTestClock();
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tmp);
  });

  test('it asks for the 14 IST days before today, newest first', () async {
    await run();
    expect([for (final a in asked) istDateStr(a.from)], [
      for (var d = 20; d >= 7; d--) '2026-12-${d.toString().padLeft(2, '0')}',
    ]);
    expect(asked.first.from.toUtc(), DateTime.utc(2026, 12, 19, 18, 30));
    expect(asked.first.to.toUtc(), DateTime.utc(2026, 12, 20, 18, 30));
    expect(istDayInterval('2026-12-99'), isNull);
  });

  test('raised, filled, kept, and zero is never a count', () async {
    await box().putAll({
      'step_2026-12-20': {
        'type': 'step_log', 'date': '2026-12-20', 'steps': 900, //
        'source': 'cloud_restore',
      },
      'step_2026-12-18': {
        'type': 'step_log', 'date': '2026-12-18', 'steps': 9000, //
        'source': 'x',
      },
      'step_2026-12-17': {
        'type': 'step_log', 'date': '2026-12-17', 'steps': 0, //
      },
      'step_2026-12-16': {
        'type': 'step_log', 'date': '2026-12-16', 'steps': 700, //
      },
    });
    answers = {
      '2026-12-20': 8000, // low before
      '2026-12-19': 4000, // no row
      '2026-12-18': 8999, // lower than stored
      '2026-12-17': 50, // a stored 0
      '2026-12-16': 600, // lower than stored
      '2026-12-15': 0, // no data
    };
    await run();
    expect(row('2026-12-20'), {
      'type': 'step_log',
      'date': '2026-12-20',
      'steps': 8000,
      'source': 'health_connect',
      'created_at': '2026-12-21T06:30:00.000Z',
    });
    expect(todayStepLogOf(box().values, '2026-12-19'), 4000);
    expect(row('2026-12-18')!['steps'], 9000);
    expect(row('2026-12-18')!['source'], 'x');
    expect(row('2026-12-17')!['steps'], 50);
    expect(row('2026-12-16')!['steps'], 700);
    expect(row('2026-12-15'), isNull);
    expect(marker(), '2026-12-21');
    expect(told, isEmpty);
  });

  test('a 0 answer backs no stored count: restored rows on a phone with no '
      'steps leave the marker unwritten (diagnose 3c8e1f)', () async {
    // A restore onto a new phone: the cloud's counts, this phone has none.
    for (var d = 7; d <= 20; d++) {
      final day = '2026-12-${d.toString().padLeft(2, '0')}';
      await box().put('step_$day', {
        'type': 'step_log', 'date': day, 'steps': 3000 + d, //
        'source': 'health_connect',
      });
    }
    await run();
    expect(asked, hasLength(14));
    expect(marker(), isNull);
    expect(row('2026-12-20')!['steps'], 3020, reason: 'never lowered');
    expect(told, isEmpty, reason: 'no data is not an error');
    // A day with no row and a 0 answer is still answered: once the restored
    // rows hold 0 or real answers back them, the pass finishes.
    for (var d = 7; d <= 20; d++) {
      answers['2026-12-${d.toString().padLeft(2, '0')}'] = 4000;
    }
    answers['2026-12-09'] = 0;
    await box().delete('step_2026-12-09');
    at(minutes: 61);
    await run();
    expect(marker(), '2026-12-21');
    expect(row('2026-12-20')!['steps'], 4000);
  });

  test('once a day; the next day every day is asked again', () async {
    await run();
    await run();
    expect(asked, hasLength(14));
    at(days: 1);
    answers = {'2026-12-20': 5000}; // a watch that was late
    await run();
    expect(asked, hasLength(28));
    expect(row('2026-12-20')!['steps'], 5000);
    expect(marker(), '2026-12-22');
  });

  test('two calls at once are one pass', () async {
    await Future.wait([run(), run()]);
    expect(asked, hasLength(14));
  });

  test('a row written while the answer is awaited is respected', () async {
    await run((from, to) async {
      final day = istDateStr(from);
      if (day != '2026-12-20') return 0;
      await box().put('step_$day',
          {'type': 'step_log', 'date': day, 'steps': 7000, 'source': 'restore'});
      return 3000;
    });
    expect(row('2026-12-20')!['steps'], 7000);
  });

  test('a day without an answer is skipped; an hour until the next try',
      () async {
    answers = {'2026-12-20': null, '2026-12-10': 6000};
    await run();
    expect(asked, hasLength(14));
    expect(row('2026-12-10')!['steps'], 6000);
    expect(marker(), isNull);
    expect(told, isEmpty, reason: 'no answer is not an error');
    at(minutes: 59);
    await run();
    expect(asked, hasLength(14));
    at(minutes: 60);
    // The phone still holds the day it answered before (a 0 would back
    // nothing, diagnose 3c8e1f).
    answers = {'2026-12-10': 6000};
    await run();
    expect(asked, hasLength(28));
    expect(marker(), '2026-12-21');
  });

  test('errors and an answer after the limit: told once, nothing written',
      () async {
    final late = Completer<int?>();
    await run((from, to) {
      final day = istDateStr(from);
      if (day == '2026-12-20') return late.future;
      if (day == '2026-12-19' || day == '2026-12-18') {
        return Future.error(StateError('plugin'));
      }
      return Future.value(day == '2026-12-17' ? 1234 : 0);
    }, 100);
    expect(told, ['steps_reread']);
    expect(row('2026-12-17')!['steps'], 1234);
    expect(marker(), isNull);
    late.complete(9999);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(row('2026-12-20'), isNull);
  });

  test('another account during a wait: the pass ends and writes nothing',
      () async {
    await run((from, to) async {
      asked.add((from: from, to: to));
      if (asked.length == 2) await HiveUserSession.openForUser(_otherUser);
      return 5000;
    });
    expect(asked, hasLength(2));
    expect(row('2026-12-20'), isNull);
    expect(row('2026-12-19'), isNull);
    expect(marker(), isNull);
    // Their own first pass does not wait an hour.
    asked.clear();
    await run();
    expect(asked, hasLength(14));
  });

  test("another account's first call does not join a pass that still runs",
      () async {
    final hold = Completer<int?>();
    final first = run((from, to) => hold.future);
    await Future<void>.delayed(Duration.zero);
    await HiveUserSession.openForUser(_otherUser);
    await run();
    expect(asked, hasLength(14));
    expect(marker(), '2026-12-21');
    hold.complete(9000);
    await first;
    expect(row('2026-12-20'), isNull);
  });

  test('another account does not inherit the wait', () async {
    answers = {'2026-12-20': null};
    await run();
    await HiveUserSession.openForUser(_otherUser);
    asked.clear();
    answers = {};
    await run();
    expect(asked, hasLength(14));
  });

  test('signed out: nothing is read, and a sign-out during a wait ends it',
      () async {
    await run((from, to) async {
      asked.add((from: from, to: to));
      await HiveUserSession.closeAll();
      return 5000;
    });
    expect(asked, hasLength(1));
    await run();
    expect(asked, hasLength(1));
    expect(told, isEmpty);
  });

  test('the writer refuses another account, and an equal count writes nothing',
      () async {
    final writer = HealthWriteService.instance;
    await writer.raisePastSteps(
        dayKey: '2026-12-20', steps: 500, owner: kTestUserId);
    var writes = 0;
    final sub = box().watch().listen((_) => writes++);
    final equal = await writer.raisePastSteps(
        dayKey: '2026-12-20', steps: 500, owner: kTestUserId);
    expect(equal.success, isTrue);
    final other = await writer.raisePastSteps(
        dayKey: '2026-12-20', steps: 900, owner: _otherUser);
    final mark =
        await writer.markStepsReread(dayKey: '2026-12-21', owner: _otherUser);
    expect([other.success, mark.success], [false, false]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(writes, 0);
    await sub.cancel();
  });

  test('the sync hands over its reader after the weight step and does not wait',
      () {
    final src = File('lib/core/services/health_sync_service.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//[^\n]*'), '');
    const call = 'unawaited(StepsReread.instance.run(fetchStepsBetween));';
    expect(call.allMatches(src).length, 1);
    expect(src.indexOf(call), greaterThan(src.indexOf('fetchLatestWeight();')));
    expect(src, matches(RegExp(
        r'fetchStepsBetween\(DateTime from, DateTime to\) async \{\s*if \(kIsWeb\) return null;')));
    // Today: one instant names the day and ends the interval.
    expect(src, matches(RegExp(
        r'final stepsWall = nowWall\(\);\s*final todayStr = istDateStr\(stepsWall\);\s*'
        r'final steps = await fetchStepsToday\(stepsWall\);')));
    expect('final todayStr ='.allMatches(src.substring(src.indexOf('_syncToHiveLocked(bool mayAsk) async {'))).length, 1,
        reason: 'the steps of one sync go under one day; a weight under the day it was measured (OI-713)');
    expect(src, contains('final midnight = istMidnightUtc(wall);'));
    expect(src, contains('getTotalStepsInInterval(midnight, wall)'));
  });
}
