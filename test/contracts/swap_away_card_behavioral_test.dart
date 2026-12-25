// AS5c-1 (plan docs/plans/athlete-state-as5c1-swap-card.md): from workouts in
// which a lift was swapped out, through the real Active Workout notifier and
// store, to the card, its accept in the decision log and the names a new phase
// sorts last.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/put_last_exercises.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_generator.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';

/// Library rows: (id, name).
const _bench = ('E002', 'Dumbbell Bench Press');
const _fly = ('E006', 'Dumbbell Fly');
const _row = ('E024', 'Dumbbell Row');
const _pulldown = ('E025', 'Lat Pulldown');
const _sumo = ('N14', 'Dumbbell Sumo Squat'); // the loaded version of E147

class _Week extends CalendarWeekNotifier {
  @override
  List<CalendarDayData> build() => <CalendarDayData>[];
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late ProviderContainer c;
  late List<Map<String, dynamic>> library;
  final reported = <String>[];
  final token = NotifierProvider<_Token, String>(_Token.new);
  // Friday 1 January 2027, noon IST.
  final start = DateTime.utc(2027, 1, 1, 6, 30);
  void onDay(int day) => setTestClockTo(start.add(Duration(days: day)));

  setUpAll(() {
    library = [
      for (final r
          in (jsonDecode(
                    File(
                      'assets/data/exercise_library.json',
                    ).readAsStringSync(),
                  )
                  as List)
              .whereType<Map>())
        Map<String, dynamic>.from(r),
    ];
  });

  setUp(() async {
    tmp = await setUpHiveForTests();
    reported.clear();
    ProposalDecisionStore.resetForTests();
    SyncService.pausedForSimulation = true;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    await HiveService.instance.workoutBox
        .put(kSessionChangesRestoredKey, kSessionChangesVersion);
    await HiveService.instance.exerciseBox.putAll({
      for (final r in library) r['id'] as String: r,
    });
    await MigratedKey.write('isPro', true);
    await ProposalDecisionStore.mergeCloudRows(
      const [],
      expectedOwner: kTestUserId,
    );
    await HiveService.instance.userBox.put('profile', {
      'fitness_experience': 'beginner',
    });
    c = ProviderContainer(
      overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
      ],
    );
    onDay(0);
  });

  tearDown(() async {
    c.dispose();
    SyncService.pausedForSimulation = false;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  ExerciseData ex((String, String) lift) => ExerciseData(
    name: lift.$2,
    exerciseId: lift.$1,
    sets: '3',
    reps: '8',
    weight: '0kg',
    rest: '90s',
    loggingType: 'weight_reps',
  );

  /// One finished workout on [day] that planned [planned]; [to] replaces it.
  Future<void> workout(
    int day,
    (String, String) planned, {
    (String, String)? to,
  }) async {
    onDay(day);
    c.listen(activeWorkoutProvider, (_, _) {});
    final n = c.read(activeWorkoutProvider.notifier);
    n.startWorkout(
      WorkoutDayData(
        dayNumber: 1,
        name: 'W',
        date: nowWall(),
        exercises: [ex(planned)],
      ),
    );
    if (to != null) {
      expect(n.swapExercise(0, ex(to)), SessionExerciseChange.applied);
    }
    n.logSets(0, {0});
    n.recordSetValues(0, 0, const SetInputValues(weight: 20, reps: 8));
    await n.completeWorkout();
    expect(
      readSessions(
        HiveService.instance.workoutBox.get(sessionChangesKey(istTodayStr())),
      ),
      isNotEmpty,
    );
  }

  Future<void> swappedOut(
    (String, String) lift,
    List<int> days, {
    (String, String) to = _fly,
  }) async {
    for (final d in days) {
      await workout(d, lift, to: to);
    }
  }

  Proposal? card() {
    c.invalidate(swapAwayCandidateProvider);
    return c.read(swapAwayCandidateProvider);
  }

  Future<void> answer(ProposalDecisionKind kind) async {
    final p = card()!;
    expect(
      c
          .read(proposalDecisionsProvider.notifier)
          .decide(
            p.code,
            p.key,
            kind,
            variant: kind == ProposalDecisionKind.accepted
                ? ProposalVariant.full
                : null,
            payload: kind == ProposalDecisionKind.accepted
                ? p.payload
                : const {},
          ),
      isTrue,
    );
    await HiveService.instance.userBox.flush();
  }

  Set<String> last() => TrainingHistoryAnalyzer.demotedExercises();

  test('three days swapped out, once done: the card, its words, what an '
      'accept stores; it is one of the open suggestions', () async {
    await workout(0, _bench);
    await swappedOut(_bench, [2, 4]);
    expect(card(), isNull, reason: 'two days are no habit');
    await swappedOut(_bench, [6]);
    final p = card()!;
    expect(p.code, ProposalCode.t4);
    expect(p.key, 't4:E002');
    expect(
      p.reason,
      'In the last 12 weeks you swapped out Dumbbell Bench Press on 3 days and did it on 1 day.',
    );
    expect(
      p.fullChange,
      'From your next phase Dumbbell Bench Press is picked last for its place in the workout, for a year. It is still used when nothing else fits, and when you repeat a phase. This plan stays as it is.',
    );
    expect(p.askLabel, 'PLAN IT LAST');
    expect(p.gentleChange, isNull);
    expect(p.payload, {
      'value': ['Dumbbell Bench Press'],
      'ids': ['E002'],
      'swaps': 3,
      'done': 1,
    });
    expect([
      for (final o in c.read(proposalsProvider)) o.code,
    ], contains(ProposalCode.t4));
    expect(last(), isEmpty);
  });

  test('the words of 0, 1 and 2 done days, and of a lift with a loaded '
      'version', () {
    String r(int done) => ProposalCopy.t4Reason('X', 12, swaps: 5, done: done);
    expect(r(0), endsWith('on 5 days and did not do it.'));
    expect(r(1), endsWith('and did it on 1 day.'));
    expect(r(2), endsWith('and did it on 2 days.'));
    expect(
      ProposalCopy.t4Change('X', versions: true),
      startsWith(
        'From your next phase X and its loaded versions are picked last for their place in the workout, for a year.',
      ),
    );
  });

  test('accepted: the lift and its loaded versions are planned last, for 365 '
      'days; the card is gone; an accept is not a second coach swap', () async {
    const squat = ('E147', 'Sumo Squat');
    final name = library.firstWhere((r) => r['id'] == 'E147')['name'] as String;
    await swappedOut((squat.$1, name), [0, 2, 4]);
    expect(card()!.fullChange, contains('$name and its loaded versions'));
    await answer(ProposalDecisionKind.accepted);
    expect(last(), {name});
    expect(card(), isNull);
    // Its version is swapped out too: it already sinks with it.
    await swappedOut(_sumo, [6, 8, 10]);
    expect(card(), isNull);
    onDay(4 + 364);
    expect(last(), {name});
    onDay(4 + 365);
    expect(last(), isEmpty);
    expect(card(), isNull, reason: 'the old swaps are out of the window');
  });

  test(
    'the version swapped for its original is not a lift swapped out',
    () async {
      final name =
          library.firstWhere((r) => r['id'] == 'E147')['name'] as String;
      final box = HiveService.instance.workoutBox;
      Future<void> anew() async {
        await box.clear();
        await box.put(kSessionChangesRestoredKey, kSessionChangesVersion);
      }

      // Apart: the logs of one direction would count as done days of the other.
      await swappedOut(('E147', name), [0, 2, 4], to: _sumo);
      expect(card(), isNull);
      await anew();
      await swappedOut(_sumo, [6, 8, 10], to: ('E147', name));
      expect(card(), isNull);
      await anew();
      await swappedOut(_sumo, [12, 14, 16]);
      expect(card()!.key, 't4:N14', reason: 'another lift is a swap');
    },
  );

  test('the oldest swap day still counts on day 84, not on day 85', () async {
    await swappedOut(_bench, [0, 2, 4]);
    onDay(83);
    expect(card(), isNotNull);
    onDay(84);
    expect(card(), isNull);
  });

  test(
    'a lift is found by its id when the library no longer knows its name',
    () async {
      await swappedOut(_bench, [0, 2, 4]);
      await HiveService.instance.exerciseBox.put('E002', {
        ...library.firstWhere((r) => r['id'] == 'E002'),
        'name': 'DB Bench',
        'name_aliases': <String>[],
      });
      expect(card()!.reason, contains('swapped out DB Bench on 3 days'));
    },
  );

  test('only an accept of this card puts a lift last; a broken one costs only '
      'itself', () async {
    await swappedOut(_bench, [0, 2, 4]);
    await answer(ProposalDecisionKind.accepted);
    final box = HiveService.instance.userBox;
    final stored = box.get('proposal_decisions') as Map;
    final event = (stored['events'] as List).single as Map;
    Map<String, dynamic> about((String, String) lift, Map<String, dynamic> o) =>
        {
          ...event,
          'id': '3f2b8c1e-0a4d-4e6f-9b7a-00000000${lift.$1.padLeft(4, '0')}',
          'proposal_key': 't4:${lift.$1}',
          'payload': {
            'value': [lift.$2],
            'ids': [lift.$1],
          },
          ...o,
        };
    Future<Set<String>> lastWith(List<Map<String, dynamic>> more) async {
      await box.put('proposal_decisions', {
        ...stored,
        'events': [...more, event],
      });
      return last();
    }

    // The crafted event is read at all.
    expect(await lastWith([about(_row, {})]), {_row.$2, _bench.$2});
    expect(
      await lastWith([
        about(_row, {'code': 't1'}),
      ]),
      {_bench.$2},
    );
    expect(
      await lastWith([
        about(_row, {'kind': 'not_now', 'variant': null}),
      ]),
      {_bench.$2},
    );
    expect(
      await lastWith([
        about(_row, {
          'payload': {
            'value': [_row.$2],
            'ids': [_row.$1, 'E006'],
          },
        }),
      ]),
      {_bench.$2},
    );
  });

  test('the day of the last answer: this card only, whatever the answer', () {
    ProposalDecision d(ProposalCode code, String key, String day) =>
        ProposalDecision(
          code: code,
          key: key,
          kind: ProposalDecisionKind.notNow,
          day: day,
          seq: 1,
        );
    expect(
      swapAwayAnswers([
        d(ProposalCode.t4, 't4:E1', '2027-01-01'),
        d(ProposalCode.t4, 't4:E1', '2027-01-09'),
        d(ProposalCode.t1, 't4:E2', '2027-01-02'),
        d(ProposalCode.t4, 'x', '2027-01-03'),
      ]),
      {'E1': '2027-01-09'},
    );
  });

  test('an answer brings the next lift without a refresh', () async {
    await swappedOut(_bench, [0, 1, 2, 3]);
    await swappedOut(_row, [4, 5, 6], to: _pulldown);
    expect(card()!.key, 't4:E002');
    c.listen(swapAwayCandidateProvider, (_, _) {});
    final p = c.read(swapAwayCandidateProvider)!;
    c
        .read(proposalDecisionsProvider.notifier)
        .decide(p.code, p.key, ProposalDecisionKind.notNow);
    expect(c.read(swapAwayCandidateProvider)!.key, 't4:E024');
  });

  test('what is not asked about: a lift the library does not have, one above '
      'the user\'s level, one without a core level', () async {
    await swappedOut(('X1', 'My own press'), [0, 2, 4]);
    expect(card(), isNull);
    final hard = library.firstWhere(
      (r) => (r['core_levels'] as List?)?.join() == 'advanced',
    );
    await swappedOut(
      (hard['id'] as String, hard['name'] as String),
      [6, 8, 10],
    );
    expect(card(), isNull);
    await HiveService.instance.userBox.put('profile', {
      'fitness_experience': 'advanced',
    });
    expect(card()!.key, 't4:${hard['id']}');
    await HiveService.instance.userBox.put('profile', {
      'fitness_experience': 'beginner',
    });
    // The next phase is the third: the level widens then.
    final mid = library.firstWhere(
      (r) => (r['core_levels'] as List?)?.join(',') == 'intermediate,advanced',
    );
    await swappedOut(
      (mid['id'] as String, mid['name'] as String),
      [12, 14, 16],
    );
    expect(card(), isNull);
    await HiveService.instance.userBox.put('progress', {'current_phase': 2});
    expect(card()!.key, 't4:${mid['id']}');
  });

  test(
    'a renamed lift is one lift: logs and sessions under the old name',
    () async {
      await workout(0, _bench);
      await workout(1, _bench);
      await swappedOut(_bench, [2, 4, 6]);
      expect(card(), isNull, reason: 'done on two days');
      await HiveService.instance.exerciseBox.put('E002', {
        ...library.firstWhere((r) => r['id'] == 'E002'),
        'name': 'DB Bench',
        'name_aliases': [_bench.$2],
      });
      expect(card(), isNull);
      await swappedOut(_bench, [8, 10]);
      expect(card()!.reason, contains('swapped out DB Bench on 5 days'));
      await answer(ProposalDecisionKind.accepted);
      await HiveService.instance.exerciseBox.put('E002', {
        ...library.firstWhere((r) => r['id'] == 'E002'),
        'name': 'Bench, dumbbells',
      });
      expect(last(), {'Bench, dumbbells'});
      await HiveService.instance.exerciseBox.delete('E002');
      expect(last(), {'DB Bench'}, reason: 'the name it had');
    },
  );

  test('a lift only the easier level is given is not asked about', () async {
    final name = library.firstWhere((r) => r['id'] == 'E147')['name'] as String;
    await swappedOut(('E147', name), [0, 2, 4]);
    expect(card(), isNotNull);
    await HiveService.instance.userBox.put('profile', {
      'fitness_experience': 'intermediate',
    });
    expect(card(), isNull, reason: 'the next phase would not plan it');
  });

  test('every sequence of three answers over two lifts: a no brings the other '
      'lift after 14 days, a stop ends it for both', () async {
    const kinds = [
      ProposalDecisionKind.notNow,
      ProposalDecisionKind.tooMuch,
      ProposalDecisionKind.accepted,
    ];
    await swappedOut(_bench, [0, 1, 2, 3]);
    await swappedOut(_row, [4, 5, 6], to: _pulldown);
    c.listen(proposalsProvider, (_, _) {});
    ProposalCode? open() {
      card();
      return c
          .read(proposalsProvider)
          .where((p) => p.code == ProposalCode.t4)
          .firstOrNull
          ?.code;
    }

    for (final a in kinds) {
      for (final b in kinds) {
        for (final d in kinds) {
          await HiveService.instance.userBox.delete('proposal_decisions');
          ProposalDecisionStore.resetForTests();
          await ProposalDecisionStore.mergeCloudRows(
            const [],
            expectedOwner: kTestUserId,
          );
          c.invalidate(proposalDecisionsProvider);
          final left = {'t4:E002', 't4:E024'};
          final asked = <String>[];
          for (final (i, kind) in [a, b, d].indexed) {
            onDay(6 + 14 * i);
            if (left.isEmpty) {
              expect(card(), isNull);
              continue;
            }
            expect(open(), ProposalCode.t4, reason: '$a $b $d');
            final key = card()!.key;
            asked.add(key);
            await answer(kind);
            expect(open(), isNull, reason: 'held for 14 days');
            onDay(6 + 14 * i + 13);
            expect(open(), isNull);
            if (kind == ProposalDecisionKind.accepted) left.remove(key);
          }
          expect(asked.first, 't4:E002', reason: 'the most swap days');
          expect(asked[1], 't4:E024', reason: 'the one not asked yet');
          if (asked.length > 2) {
            expect(
              asked[2],
              a == ProposalDecisionKind.accepted ? 't4:E024' : 't4:E002',
              reason: 'answered longest ago, or the one left: $a $b $d',
            );
          }
        }
      }
    }
  });

  test('"do not suggest this" ends it for every lift', () async {
    await swappedOut(_bench, [0, 1, 2, 3]);
    await swappedOut(_row, [4, 5, 6], to: _pulldown);
    c.listen(proposalsProvider, (_, _) {});
    List<ProposalCode> open() =>
        [for (final p in c.read(proposalsProvider)) p.code];
    expect(open(), contains(ProposalCode.t4));
    await answer(ProposalDecisionKind.stop);
    onDay(40);
    expect(card()!.key, 't4:E024', reason: 'the rule still holds');
    expect(open(), isNot(contains(ProposalCode.t4)));
  });

  test('nothing before the stored sessions were read back once', () async {
    await swappedOut(_bench, [0, 2, 4]);
    expect(card(), isNotNull);
    await HiveService.instance.workoutBox.delete(kSessionChangesRestoredKey);
    c.invalidate(swapAwayCandidateProvider);
    expect(card(), isNull);
    await HiveService.instance.workoutBox
        .put(kSessionChangesRestoredKey, kSessionChangesVersion);
    await c.pump();
    expect(card(), isNotNull);
  });

  test('nothing before the restore of this run, signed out, or for another '
      'user; the lifts stay last when PRO runs out', () async {
    await swappedOut(_bench, [0, 2, 4]);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    expect(card(), isNull);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    expect(card(), isNotNull);
    c.read(token.notifier).set('<anon>');
    expect(card(), isNull);
    c.read(token.notifier).set(kTestUserId);
    await answer(ProposalDecisionKind.accepted);
    await MigratedKey.write('isPro', false);
    expect(last(), {_bench.$2});
    await HiveUserSession.openForUser(_other);
    expect(last(), isEmpty);
    expect(card(), isNull);
    await HiveUserSession.openForUser(kTestUserId);
    expect(last(), {_bench.$2});
  });

  test(
    'the memory: kept through the cloud rows of a sign-out; an unread log, '
    'a newer one, a payload that is no list, the flag OFF: today\'s set',
    () async {
      await swappedOut(_bench, [0, 2, 4]);
      await answer(ProposalDecisionKind.accepted);
      final box = HiveService.instance.userBox;
      final stored = box.get('proposal_decisions') as Map;
      final rows = [
        for (final e in ProposalDecisionStore.owed())
          {
            ...ProposalDecisionStore.rowOf(e, kTestUserId),
            'created_at': '2027-01-05T08:00:00+00:00',
          },
      ];
      await box.delete('proposal_decisions');
      expect(last(), isEmpty);
      await ProposalDecisionStore.mergeCloudRows(
        rows,
        expectedOwner: kTestUserId,
      );
      expect(last(), {_bench.$2});
      await box.put('proposal_decisions', {...stored, 'v': 99});
      expect(last(), isEmpty);
      for (final payload in [
        {
          'value': _bench.$2,
          'ids': ['E002'],
        },
        {
          'value': [_bench.$2],
          'ids': [],
        },
        {
          'value': [_bench.$2],
        },
        {
          'value': [3],
          'ids': ['E002'],
        },
        <String, dynamic>{},
      ]) {
        await box.put('proposal_decisions', {
          ...stored,
          'events': [
            {...(stored['events'] as List).single as Map, 'payload': payload},
          ],
        });
        expect(last(), isEmpty, reason: '$payload');
      }
      await box.put('proposal_decisions', stored);
      expect(last(), {_bench.$2});
    },
  );

  test('put last cannot be read: the coach\'s swaps still count', () async {
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (_, _, {required reason, extra}) => reported.add(reason);
    addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
    await swappedOut(_bench, [0, 2, 4]);
    await answer(ProposalDecisionKind.accepted);
    await HiveService.instance.workoutBox.put('schedule_2027-01-04', {
      'date': '2027-01-04',
      'exercises': [
        {'exercise_name': 'Cable Fly', 'swapped_from': _row.$2},
      ],
    });
    expect(last(), {_row.$2, _bench.$2});
    await HiveService.instance.exerciseBox.close();
    expect(last(), {_row.$2});
    expect(reported, contains('training_history_analyzer_put_last'));
    await Hive.openBox<dynamic>(HiveService.exerciseBoxName);
  });

  test('stored without an id, under an old name, or without a date', () async {
    final box = HiveService.instance.workoutBox;
    await HiveService.instance.exerciseBox.put('E002', {
      ...library.firstWhere((r) => r['id'] == 'E002'),
      'name': 'DB Bench',
      'name_aliases': [_bench.$2],
    });
    for (final d in ['2027-01-01', '2027-01-03', '2027-01-05']) {
      await box.put(sessionChangesKey(d), {
        'type': 'session_changes',
        'v': 1,
        'sessions': [
          {
            'id': 's$d',
            'completed_at': '${d}T06:00:00.000Z',
            'planned': [
              {'slot': 0, 'exercise_id': null, 'name': _bench.$2},
            ],
            'final': [
              {'slot': 0, 'exercise_id': null, 'name': _fly.$2},
            ],
          },
        ],
      });
    }
    onDay(6);
    expect(card()!.reason, endsWith('on 3 days and did not do it.'));
    // 01:00 IST on the 5th, one of the swap days.
    await box.put('exlog_x', {
      'exercise_name': _bench.$2,
      'created_at': '2027-01-04T19:30:00.000Z',
    });
    expect(card(), isNull, reason: 'done on the 5th after all');
  });

  test('a finished workout and midnight bring the card without a refresh',
      () async {
    c.listen(swapAwayCandidateProvider, (_, _) {});
    Proposal? now() => c.read(swapAwayCandidateProvider);
    await swappedOut(_bench, [0, 2]);
    expect(now(), isNull);
    await swappedOut(_bench, [4]);
    c.invalidate(calendarWeekProvider);
    expect(now(), isNotNull);
    onDay(84);
    c.invalidate(calendarWeekProvider);
    expect(now(), isNull);
  });

  test('a free user\'s logs are not walked; two years of logs are walked '
      'quickly', () async {
    await swappedOut(_bench, [600, 602, 604]);
    final box = HiveService.instance.workoutBox;
    await box.putAll({
      for (var d = 0; d < 600; d += 2)
        for (final r in library.skip(20).take(8))
          'exlog_${d}_${r['id']}': {
            'date': istDateStr(start.add(Duration(days: d))),
            'exercise_name': r['name'],
            'exercise_id': r['id'],
          },
    });
    final watch = Stopwatch()..start();
    expect(card(), isNotNull);
    // ignore: avoid_print
    print('swap card over ${box.length} rows: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    await MigratedKey.write('isPro', false);
    c.invalidate(subscriptionInfoProvider);
    expect(card(), isNull);
  });

  test('a throw hides this card only, and is reported', () async {
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (_, _, {required reason, extra}) => reported.add(reason);
    addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
    await swappedOut(_bench, [0, 2, 4]);
    await HiveService.instance.userBox.put('profile', {
      'fitness_experience': 7,
    });
    expect(card(), isNull);
    expect(reported, contains('swap_away_candidate'));
    final withOther = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      usualFoodsCandidateProvider.overrideWithValue(const Proposal(
          code: ProposalCode.n4, key: 'n4', reason: 'r', fullChange: 'f')),
    ]);
    addTearDown(withOther.dispose);
    expect([for (final p in withOther.read(proposalCandidatesProvider)) p.code],
        [ProposalCode.n4], reason: 'the others still come');
  });

  test('a phase built after the accept: the lift is not picked where another '
      'fits, no day is shorter; phase 1 does not change', () async {
    Phase plan(int phase) => PlanGenerator.instance.generateV4(
      goal: 'build_muscle',
      equipment: 'full_gym',
      daysPerWeek: 4,
      phase: phase,
      experienceLevel: 'beginner',
      injuries: const [],
    );
    List<List<String>> days(Phase p) => [
      for (final w in p.weekPlans)
        for (final d in w.workoutDays)
          [for (final e in d.exercises) e.exerciseName],
    ];
    final before = days(plan(2)), first = days(plan(1));
    // The first lift of the first day.
    final name = before.first.first;
    final id = library.firstWhere((r) => r['name'] == name)['id'] as String;
    int count(List<List<String>> d) =>
        d.expand((e) => e).where((n) => n == name).length;
    expect(count(before), greaterThan(0));
    await swappedOut((id, name), [0, 2, 4]);
    await answer(ProposalDecisionKind.accepted);
    final after = days(plan(2));
    expect(after.first.first, isNot(name));
    expect(count(after), lessThan(count(before)));
    expect(
      [for (final d in after) d.length],
      [for (final d in before) d.length],
    );
    expect(days(plan(1)), first);
  });

  test('one caller, one spelling of the key', () {
    final callers = <String>[], spelled = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('putLastExercises(')) callers.add(f.path);
      if (src.contains("'t4:")) spelled.add(f.path);
    }
    expect(callers..sort(), [
      'lib/features/train/services/put_last_exercises.dart',
      'lib/shared/repositories/plan_engine/training_history_analyzer.dart',
    ]);
    expect(spelled, ['lib/features/train/services/put_last_exercises.dart']);
  });
}
