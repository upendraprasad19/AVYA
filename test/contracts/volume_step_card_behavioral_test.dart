// AS5c-2 (plan docs/plans/athlete-state-as5c2-volume-step.md): from workouts in
// which chest sets were not done, through the real Active Workout notifier and
// store, to the card, its accept in the decision log and the sets the next
// phase gives.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_generator.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plateau_scan.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/volume_titration.dart';
import 'package:icanbefitter/features/train/services/volume_step.dart';
import 'package:icanbefitter/features/train/services/volume_step_accepts.dart';
import 'package:icanbefitter/features/train/services/volume_step_reader.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';

/// Library rows: (id, name).
const _bench = ('E002', 'Dumbbell Bench Press');
const _row = ('E024', 'Dumbbell Row');
const _legs = ('E039', 'Leg Press');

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

  /// The plan's third week: twelve chest and twelve back sets on three days,
  /// and an easy week of four after it.
  Future<void> planWeek({
    List<int> sets = const [4, 4, 4],
    int phase = 1,
    bool custom = false,
  }) async {
    await MigratedKey.write('plan_end_date', '2027-01-31T00:00:00.000');
    for (final (week, character, d, n) in [
      (3, 'peak', '2027-01-18', sets[0]),
      (3, 'peak', '2027-01-20', sets[1]),
      (3, 'peak', '2027-01-22', sets[2]),
      (4, 'deload', '2027-01-25', 4),
    ]) {
      {
        await HiveService.instance.workoutBox.put('schedule_$d', {
          'date': d,
          'phase': phase,
          'week': week,
          'week_character': character,
          'exercises': [
            for (final l in [_bench, _row])
              {'exercise_id': l.$1, 'exercise_name': l.$2, 'sets': n},
            if (custom)
              {
                'exercise_id': _bench.$1,
                'exercise_name': _bench.$2,
                'sets': 3,
                'custom_origin': 'user',
              },
          ],
        });
      }
    }
  }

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
    await HiveService.instance.exerciseBox.putAll({
      for (final r in library) r['id'] as String: r,
    });
    await CaptainsLogFlag.debugSet(true);
    await ProposalsFlag.debugSet(true);
    await PlanEngineFlags.debugSetLearnedVolumeStep(true);
    await MigratedKey.write('isPro', true);
    await ProposalDecisionStore.mergeCloudRows(
      const [],
      expectedOwner: kTestUserId,
    );
    await HiveService.instance.userBox.put('profile', {
      'fitness_experience': 'beginner',
      'primary_goal': 'build_muscle',
    });
    await HiveService.instance.userBox.put('progress', {'current_phase': 1});
    await planWeek();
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

  ExerciseData ex((String, String) lift, [int sets = 3]) => ExerciseData(
    name: lift.$2,
    exerciseId: lift.$1,
    sets: '$sets',
    reps: '8',
    weight: '0kg',
    rest: '90s',
    loggingType: 'weight_reps',
  );

  /// One finished workout on [day]: [bench] of 3 bench sets, [row] of 3 rows.
  Future<void> workout(
    int day, {
    int bench = 2,
    int row = 3,
    int legs = 0,
    double kg = 20,
  }) async {
    onDay(day);
    c.listen(activeWorkoutProvider, (_, _) {});
    final n = c.read(activeWorkoutProvider.notifier);
    n.startWorkout(
      WorkoutDayData(
        dayNumber: 1,
        name: 'W',
        date: nowWall(),
        exercises: [ex(_bench), ex(_row), if (legs > 0) ex(_legs, legs)],
      ),
    );
    for (final (i, sets) in [bench, row, legs].indexed) {
      for (var s = 0; s < sets; s++) {
        n.logSets(i, {s});
        n.recordSetValues(i, s, SetInputValues(weight: kg, reps: 8));
      }
    }
    await n.completeWorkout();
    expect(
      readSessions(
        HiveService.instance.workoutBox.get(sessionChangesKey(istTodayStr())),
      ),
      isNotEmpty,
    );
  }

  Future<void> workouts(List<int> days, {int bench = 2, int row = 3}) async {
    for (final d in days) {
      await workout(d, bench: bench, row: row);
    }
  }

  Proposal? card() {
    c.invalidate(volumeStepCandidateProvider);
    return c.read(volumeStepCandidateProvider);
  }

  Future<void> answer(ProposalDecisionKind kind) async {
    final p = card()!;
    final yes = kind == ProposalDecisionKind.accepted;
    expect(
      c
          .read(proposalDecisionsProvider.notifier)
          .decide(
            p.code,
            p.key,
            kind,
            variant: yes ? ProposalVariant.full : null,
            payload: yes ? p.payload : const {},
          ),
      isTrue,
    );
    await HiveService.instance.userBox.flush();
  }

  Future<void> checkIns(int count) async {
    for (var i = 0; i < count; i++) {
      final d = istDateStr(nowWall().subtract(Duration(days: i)));
      await HiveService.instance.healthBox.put('readiness_$d', {
        'date': d,
        'sleep': 0,
        'soreness': 0,
        'energy': 0,
      });
    }
  }

  Map<String, int> deltas([int phase = 2]) =>
      VolumeTitration.resolveDeltas(phase: phase);

  test('four workouts with a chest set not done: the card, its words, what an '
      'accept stores; it is one of the open suggestions', () async {
    await workouts([0, 2, 4]);
    expect(card(), isNull, reason: 'three days say nothing');
    await workout(6);
    final p = card()!;
    expect(p.code, ProposalCode.t3);
    expect(p.key, 't3:Chest:fewer');
    expect(p.reason, 'In the last 5 weeks you did 8 of 12 planned chest sets.');
    expect(
      p.fullChange,
      'For the next 12 weeks, each new phase plans one set a week less for chest than it normally would, if the week can spare it. This plan, the easy weeks and a repeated phase stay as they are.',
    );
    expect(p.askLabel, 'ONE SET FEWER');
    expect(p.gentleChange, isNull);
    expect(p.payload, {
      'value': ['Chest'],
      'step': -1,
      'planned': 12,
      'done': 8,
    });
    expect([
      for (final o in c.read(proposalsProvider)) o.code,
    ], contains(ProposalCode.t3));
    expect(deltas(), isEmpty);
  });

  test('every set done, or the same share of everything: no card', () async {
    await workouts([0, 2, 4, 6], bench: 3);
    expect(card(), isNull);
    await HiveService.instance.workoutBox.clear();
    await planWeek();
    await workouts([8, 10, 12, 14], row: 2);
    expect(card(), isNull);
  });

  test('accepted: one set less than the app says, for 84 days', () async {
    await workouts([0, 2, 4, 6]);
    await answer(ProposalDecisionKind.accepted);
    expect(card(), isNull, reason: 'it holds');
    expect(deltas(1), isEmpty);
    expect(deltas(), {'Chest': -1});
    expect(deltas(3), {'Chest': -1}, reason: 'every new phase');
    await checkIns(3);
    expect(deltas(), {'Chest': 0, 'Back': 1}, reason: 'normally one more each');
    expect(card(), isNull, reason: 'and it still holds');
    onDay(6 + 83);
    expect(deltas(), {'Chest': -1});
    onDay(6 + 84);
    expect(deltas(), isEmpty);
  });

  test('a stalled muscle normally gets one more from the plateau rule: with '
      'the accept it gets none', () async {
    await workouts([0, 2, 4, 6]);
    await answer(ProposalDecisionKind.accepted);
    await workout(29, bench: 3);
    expect(
      PlateauScan.plateauedGroups(phase: 2),
      containsAll(['Chest', 'Back']),
    );
    expect(deltas(), {'Chest': 0});
    expect(PlateauScan.mergePlateauSetDeltas(deltas(), phase: 2), {
      'Chest': 0,
      'Back': 1,
    });
  });

  test('a lift that got weaker: the app takes the set away itself, no card, '
      'and never two', () async {
    await workouts([0, 2, 4]);
    await workout(6);
    await answer(ProposalDecisionKind.accepted);
    await workout(8, kg: 15);
    expect(deltas()['Chest'], -1);
    await HiveService.instance.userBox.delete('proposal_decisions');
    ProposalDecisionStore.resetForTests();
    await ProposalDecisionStore.mergeCloudRows(
      const [],
      expectedOwner: kTestUserId,
    );
    c.invalidate(proposalDecisionsProvider);
    expect(deltas()['Chest'], -1);
    expect(card(), isNull);
  });

  test('no card without room, before an easier phase, with titration off, or '
      'when the phase is not known', () async {
    await workouts([0, 2, 4, 6]);
    final box = HiveService.instance.userBox;
    final config = HiveService.instance.configBox;
    expect(card(), isNotNull);
    // Ten a week is the minimum; eleven leaves one to take.
    await planWeek(sets: [4, 3, 3]);
    expect(card(), isNull);
    await planWeek(sets: [4, 4, 3]);
    expect(card(), isNotNull);
    await planWeek();
    // The plan of another phase is not this plan.
    await box.put('progress', {'current_phase': 2});
    expect(card(), isNull);
    await box.put('progress', <String, dynamic>{});
    expect(card(), isNull);
    await box.put('progress', {'current_phase': 1});
    await config.put('disable_volume_titration', true);
    expect(card(), isNull);
    await config.delete('disable_volume_titration');
    expect(card(), isNotNull);
    await planWeek(sets: [5, 5, 5]);
    for (final d in ['2027-01-18', '2027-01-20', '2027-01-22']) {
      final row = HiveService.instance.workoutBox.get('schedule_$d') as Map;
      await HiveService.instance.workoutBox.put('schedule_$d', {
        ...row,
        'phase': 3,
      });
    }
    await box.put('progress', {'current_phase': 3});
    expect(card(), isNull, reason: 'phase 4 is a lighter one');
  });

  test('a day with a chest log and no stored session: no card; one of another '
      'muscle, or before the window, changes nothing', () async {
    await workouts([10, 12, 14, 16]);
    final box = HiveService.instance.workoutBox;
    Future<void> log(String day, (String, String) lift) => box.put('exlog_x', {
      'date': day,
      'exercise_name': lift.$2,
      'exercise_id': lift.$1,
    });
    onDay(35);
    await log('2027-01-04', _row);
    expect(card(), isNotNull);
    await log('2027-01-01', _bench);
    expect(card(), isNotNull, reason: 'day 36');
    await log('2027-01-02', _bench);
    expect(card(), isNull, reason: 'day 35');
  });

  test('the window: day 35 counts, day 36 does not', () async {
    await workouts([0, 2, 4, 6]);
    onDay(34);
    expect(card(), isNotNull);
    onDay(35);
    expect(card(), isNull);
  });

  test(
    'the next plan: one chest set a week less, the same exercises, the '
    'easy week the same; a build that does not opt in is unchanged',
    () async {
      List<List<String>> weeks({bool advance = true}) => [
        for (final w
            in PlanGenerator.instance
                .generateV4(
                  goal: 'build_muscle',
                  equipment: 'full_gym',
                  daysPerWeek: 6,
                  phase: 2,
                  experienceLevel: 'beginner',
                  injuries: const [],
                  sessionDuration: 60,
                  applyVolumeTitration: advance,
                  applyPlateauEscalation: advance,
                )
                .weekPlans)
          [
            for (final d in w.workoutDays)
              for (final e in d.exercises) '${e.exerciseName} ${e.sets}',
          ],
      ];
      await workouts([0, 2, 4, 6]);
      final before = weeks(), other = weeks(advance: false);
      await answer(ProposalDecisionKind.accepted);
      final after = weeks();
      expect(after, hasLength(4));
      for (var w = 0; w < 4; w++) {
        final changed = [
          for (var i = 0; i < before[w].length; i++)
            if (before[w][i] != after[w][i]) (before[w][i], after[w][i]),
        ];
        expect(after[w], hasLength(before[w].length));
        if (w == 3) {
          expect(changed, isEmpty);
          continue;
        }
        final (was, now) = changed.single;
        final cut = was.lastIndexOf(' ');
        expect(now.substring(0, cut), was.substring(0, cut));
        expect(
          int.parse(was.substring(cut + 1)) - int.parse(now.substring(cut + 1)),
          1,
        );
      }
      expect(weeks(advance: false), other);
    },
  );

  test('either switch OFF: no card and no step', () async {
    await workouts([0, 2, 4, 6]);
    await PlanEngineFlags.debugSetLearnedVolumeStep(false);
    expect(card(), isNull);
    await PlanEngineFlags.debugSetLearnedVolumeStep(true);
    await answer(ProposalDecisionKind.accepted);
    expect(deltas(), {'Chest': -1});
    await PlanEngineFlags.debugSetLearnedVolumeStep(false);
    expect(deltas(), isEmpty);
    await PlanEngineFlags.debugSetLearnedVolumeStep(true);
    await ProposalsFlag.debugSet(false);
    expect(deltas(), isEmpty);
    expect(card(), isNull);
  });

  test('declined: gone for 28 days, then back; stopped: gone', () async {
    await workouts([0, 2, 4, 6]);
    c.listen(proposalsProvider, (_, _) {});
    bool open() =>
        c.read(proposalsProvider).any((p) => p.code == ProposalCode.t3);
    expect(open(), isTrue);
    await answer(ProposalDecisionKind.notNow);
    expect(deltas(), isEmpty);
    onDay(33);
    c.invalidate(calendarWeekProvider);
    expect(open(), isFalse);
    onDay(34);
    c.invalidate(calendarWeekProvider);
    expect(open(), isTrue);
    await answer(ProposalDecisionKind.stop);
    expect(open(), isFalse);
  });

  test('nothing before the restore of this run, signed out, for another user '
      'or a free one; an accept outlives PRO', () async {
    await workouts([0, 2, 4, 6]);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    expect(card(), isNull);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    c.read(token.notifier).set('<anon>');
    expect(card(), isNull);
    c.read(token.notifier).set(kTestUserId);
    await answer(ProposalDecisionKind.accepted);
    await MigratedKey.write('isPro', false);
    c.invalidate(subscriptionInfoProvider);
    expect(card(), isNull);
    expect(deltas(), {'Chest': -1});
    await HiveUserSession.openForUser(_other);
    expect(deltas(), isEmpty);
    await HiveUserSession.openForUser(kTestUserId);
    expect(deltas(), {'Chest': -1});
  });

  test('an unread log, a newer one, another code, a no, a broken payload: '
      'no step', () async {
    await workouts([0, 2, 4, 6]);
    await answer(ProposalDecisionKind.accepted);
    final box = HiveService.instance.userBox;
    final stored = box.get('proposal_decisions') as Map;
    final event = (stored['events'] as List).single as Map;
    Future<Map<String, int>> withEvent(Map<String, dynamic> o) async {
      await box.put('proposal_decisions', {
        ...stored,
        'events': [
          {...event, ...o},
        ],
      });
      return deltas();
    }

    expect(await withEvent({}), {'Chest': -1});
    expect(await withEvent({'code': 't1'}), isEmpty);
    expect(await withEvent({'kind': 'not_now', 'variant': null}), isEmpty);
    for (final payload in [
      {
        'value': ['Chest'],
        'step': 1,
      },
      {
        'value': ['Chest'],
      },
      {'value': 'Chest', 'step': -1},
      {
        'value': [3],
        'step': -1,
      },
      {
        'value': ['Nope'],
        'step': -1,
      },
      <String, dynamic>{},
    ]) {
      expect(
        await withEvent({'payload': payload}),
        isEmpty,
        reason: '$payload',
      );
    }
    await box.put('proposal_decisions', {...stored, 'v': 99});
    expect(deltas(), isEmpty);
    await box.delete('proposal_decisions');
    expect(deltas(), isEmpty);
    expect(volumeStepAnswers(const []), isEmpty);
  });

  test('a throw hides this card only, and is reported', () async {
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (_, _, {required reason, extra}) => reported.add(reason);
    addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
    await workouts([0, 2, 4, 6]);
    await HiveService.instance.userBox.put('profile', {
      'fitness_experience': 7,
      'primary_goal': 'build_muscle',
    });
    expect(card(), isNull);
    expect(reported, contains('volume_step_candidate'));
    expect(c.read(proposalCandidatesProvider), isNotEmpty);
  });

  test('which groups a library row counts for', () {
    Set<String> of(Object? type, Object? muscles) =>
        budgetGroupsOf({'logging_type': type, 'primary_muscles': muscles});
    expect(of('weight_reps', ['Chest', 'Triceps']), {'Chest', 'Triceps'});
    expect(of('weight_reps', 'Lats'), {'Back'});
    expect(of('weight_reps', ['Quads', 'Glutes']), {'Quads'});
    expect(of('timed', ['Chest']), isEmpty);
    expect(of('weight_reps', null), isEmpty);
    expect(budgetGroupsOf(null), isEmpty);
  });

  test('two muscles done short: one card, the one answered longest ago last; '
      'the decision alone brings the other', () async {
    for (final d in [0, 2, 4, 6]) {
      await workout(d, bench: 1, row: 2, legs: 10);
    }
    expect(card()!.key, 't3:Chest:fewer', reason: 'the larger share');
    c.listen(volumeStepCandidateProvider, (_, _) {});
    c
        .read(proposalDecisionsProvider.notifier)
        .decide(ProposalCode.t3, 't3:Chest:fewer', ProposalDecisionKind.notNow);
    expect(c.read(volumeStepCandidateProvider)!.key, 't3:Back:fewer');
  });

  test('the answers: this card only', () {
    ProposalDecision d(ProposalCode code, String key, String day) =>
        ProposalDecision(
          code: code,
          key: key,
          kind: ProposalDecisionKind.notNow,
          day: day,
          seq: 1,
        );
    expect(
      volumeStepAnswers([
        d(ProposalCode.t3, 't3:Chest:fewer', '2027-01-01'),
        d(ProposalCode.t3, 't3:Chest:fewer', '2027-01-09'),
        d(ProposalCode.t1, 't3:Back:fewer', '2027-01-02'),
        d(ProposalCode.t3, 't3:Back:more', '2027-01-03'),
        d(ProposalCode.t3, 'x:fewer', '2027-01-03'),
        d(ProposalCode.t3, 't3:fewer', '2027-01-03'),
      ]),
      {'Chest': '2027-01-09'},
    );
  });

  test('a renamed lift is found by its id; the rows of the phase before are '
      'not this plan', () async {
    await workouts([0, 2, 4, 6]);
    await HiveService.instance.exerciseBox.put('E002', {
      ...library.firstWhere((r) => r['id'] == 'E002'),
      'name': 'DB Bench',
      'name_aliases': <String>[],
    });
    expect(card(), isNotNull);
    await HiveService.instance.workoutBox.put('schedule_2027-01-03', {
      'date': '2027-01-03',
      'phase': 0,
      'week': 9,
      'week_character': 'peak',
      'exercises': [
        {'exercise_id': _bench.$1, 'exercise_name': _bench.$2, 'sets': 3},
      ],
    });
    expect(card(), isNotNull);
  });

  test('the card comes by itself: after the fourth workout, and with a goal '
      'or a level that has another minimum', () async {
    await workouts([0, 2, 4]);
    c.listen(proposalsProvider, (_, _) {});
    bool open() =>
        c.read(proposalsProvider).any((p) => p.code == ProposalCode.t3);
    expect(open(), isFalse);
    await workout(6);
    c.invalidate(calendarWeekProvider);
    expect(open(), isTrue);

    // Ten sets: the minimum to build muscle, one over it to lose fat.
    await planWeek(sets: [4, 3, 3]);
    c.invalidate(calendarWeekProvider);
    expect(open(), isFalse);
    Future<void> profile(String goal, String level) async {
      await HiveService.instance.userBox.put('profile', {
        'fitness_experience': level,
        'primary_goal': goal,
      });
      c.invalidate(userProfileProvider);
    }

    await profile('lose_fat', 'beginner');
    expect(open(), isTrue);
    await profile('lose_fat', 'intermediate');
    expect(open(), isFalse);
  });

  test('the minimum is the next phase\'s: a beginner is planned as an '
      'intermediate from phase 3', () async {
    await workouts([0, 2, 4, 6]);
    await HiveService.instance.userBox.put('progress', {'current_phase': 2});
    await planWeek(phase: 2);
    expect(card(), isNull, reason: 'twelve is the minimum there');
    await planWeek(phase: 2, sets: [5, 4, 4]);
    expect(card(), isNotNull);
  });

  test('a lift the user added to the plan is no room; a log is known by its '
      'id, and so is a lift renamed inside a session', () async {
    await workouts([0, 2, 4, 6]);
    await planWeek(sets: [4, 3, 3], custom: true);
    expect(card(), isNull);
    await planWeek();
    final box = HiveService.instance.workoutBox;
    for (final d in ['01', '03', '05', '07']) {
      final key = 'session_changes_2027-01-$d';
      final day = jsonDecode(jsonEncode(box.get(key))) as Map<String, dynamic>;
      for (final s in day['sessions'] as List) {
        for (final e in (s as Map)['final'] as List) {
          if ((e as Map)['exercise_id'] == _bench.$1) e['name'] = 'DB Bench';
        }
      }
      await box.put(key, day);
    }
    expect(card()!.payload['planned'], 12);
    await box.put('exlog_x', {
      'date': '2027-01-04',
      'exercise_name': 'An old name',
      'exercise_id': _bench.$1,
    });
    expect(card(), isNull);
  });

  test('no plan is read when no muscle is left to ask about', () async {
    await workouts([0, 2, 4, 6]);
    var reads = 0;
    GroupSets? ask() => muscleDoneShort(
      HiveService.instance.workoutBox,
      todayKey: istTodayStr(),
      nextPhase: 2,
      leastWeeklySets: 10,
      inForce: const {},
      answeredOn: const {},
      planDays: () {
        reads++;
        return const [];
      },
    );
    expect(ask(), isNull);
    expect(reads, 1);
    await HiveService.instance.workoutBox.put('exlog_x', {
      'date': '2027-01-04',
      'exercise_name': _bench.$2,
      'exercise_id': _bench.$1,
    });
    expect(ask(), isNull);
    expect(reads, 1);
  });

  test('room is read from the latest week that is no easy one', () {
    Map<String, dynamic> day(int week, int sets, [String kind = 'peak']) => {
      'week': week,
      'week_character': kind,
      'exercises': [
        {'exercise_name': 'X', 'sets': sets},
      ],
    };
    Set<String> room(List<Map<String, dynamic>> days) =>
        groupsWithRoom(days, 10, (_) => {'Chest'});
    expect(room([day(1, 12), day(3, 10)]), isEmpty);
    expect(room([day(3, 12), day(1, 10)]), {'Chest'});
    expect(room([day(3, 12), day(4, 4, 'deload')]), {'Chest'});
  });

  test('a throw in the accept costs the accept only, and is reported', () async {
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (_, _, {required reason, extra}) => reported.add(reason);
    VolumeTitration.debugAcceptedSteps = () => throw StateError('x');
    addTearDown(() {
      ErrorTelemetry.debugOnRecordNonFatalForTests = null;
      VolumeTitration.debugAcceptedSteps = null;
    });
    await workouts([0, 2, 4, 6]);
    await checkIns(3);
    expect(deltas(), {'Chest': 1, 'Back': 1});
    expect(reported, contains('volume_titration_accepted_steps'));
  });

  test('one caller, one spelling of the key and of the switch', () {
    final callers = <String>{}, spelled = <String>[], switched = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('acceptedVolumeSteps()')) callers.add(f.path);
      if (src.contains("'t3:'")) spelled.add(f.path);
      if (src.contains("'enable_learned_volume_step'")) switched.add(f.path);
    }
    expect(callers, {
      'lib/features/train/services/volume_step_accepts.dart',
      'lib/features/profile/providers/proposals_provider.dart',
      'lib/shared/repositories/plan_engine/volume_titration.dart',
    });
    expect(spelled, ['lib/features/train/services/volume_step_accepts.dart']);
    expect(switched, [
      'lib/shared/repositories/plan_engine/plan_engine_flags.dart',
    ]);
  });
}
