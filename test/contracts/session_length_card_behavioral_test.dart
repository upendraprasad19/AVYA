// AS5b-3 (plan docs/plans/athlete-state-as5b3-session-length.md): from workouts
// whose last sets were not done, through the real Active Workout notifier and
// store, to the card, the stored session length and the next phase the real
// service builds with it.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';
import 'package:icanbefitter/features/train/services/training_days_mover.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';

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

  // Before the Hive helper mocks path_provider, so outside the group.
  testWidgets('fonts first', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: [
              ProposalCard(
                proposal: const Proposal(
                  code: ProposalCode.t2,
                  key: 'k',
                  reason: 'r',
                  fullChange: 'c',
                  askLabel: 'PLAN 45 MINUTES',
                ),
                onDecide: (_, _, _, {variant}) => true,
              ),
              Text('a', style: AppTypography.h1),
              Text('b', style: AppTypography.h3),
              Text('c', style: AppTypography.bodySm),
              Text('d', style: AppTypography.monoXs),
              Text('e', style: AppTypography.titleS),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  });

  group('on real Hive', () {
    late Directory tmp;
    late ProviderContainer c;
    late List<Map<String, dynamic>> library;
    final plans = WorkoutScheduleReadService.instance;
    final token = NotifierProvider<_Token, String>(_Token.new);
    // Monday 4 January 2027, noon IST: day 0, the first of the phase.
    final start = DateTime.utc(2027, 1, 4, 6, 30);
    void onDay(int day) => setTestClockTo(start.add(Duration(days: day)));
    Map<String, dynamic> profile() => Map<String, dynamic>.from(
      HiveService.instance.userBox.get('profile') as Map,
    );
    Object? builtFor() =>
        MigratedKey.read<Map>('last_phase_profile')?['session_minutes'];

    /// Phase [phase] from day [from], as an advance builds it: at the minutes
    /// of the stored profile. [repeat]: the lifts of the phase before.
    Future<void> build(int phase, int from, {bool repeat = false}) async {
      final pins = repeat
          ? plans.buildRepeatPinsForAdvance(
              goal: 'general_fitness',
              equipment: 'full_gym',
              daysPerWeek: 3,
              experienceLevel: 'intermediate',
              newPhase: phase,
            )
          : null;
      expect(pins != null, repeat);
      final day = DateTime(2027, 1, 4 + from);
      await plans.generateAndSchedule(
        goal: 'general_fitness',
        equipment: 'full_gym',
        daysPerWeek: 3,
        startDate: day,
        experienceLevel: 'intermediate',
        phase: phase,
        pinnedExercisesByDay: pins,
      );
      await HiveService.instance.userBox.put('progress', {
        'current_phase': phase,
      });
    }

    /// The training days of the plan from day [from], as days from the start.
    List<int> sessionDays(int from, int count) => [
      for (var i = from; i < from + 28; i++)
        if (TrainingDaysMover.rowOf(
              dayKeyOf(DateTime.utc(2027, 1, 4 + i)),
            )?['type'] ==
            'workout')
          i,
    ].take(count).toList();

    int plannedSets(int from) => [
      for (final d in sessionDays(from, 99))
        for (final e
            in (TrainingDaysMover.rowOf(
                      dayKeyOf(DateTime.utc(2027, 1, 4 + d)),
                    )!['exercises']
                    as List)
                .whereType<Map>())
          e['sets'] as int,
    ].fold(0, (a, b) => a + b);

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
        'fitness_experience': 'intermediate',
        'primary_goal': 'general_fitness',
        'days_per_week': 3,
        'full_name': 'keep me',
      });
      onDay(0);
      await build(1, 0);
      c = ProviderContainer(
        overrides: [
          authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
          calendarWeekProvider.overrideWith(_Week.new),
        ],
      );
    });

    tearDown(() async {
      c.dispose();
      ProfileWriteService.instance.debugFailNextPatchWith = null;
      SyncService.pausedForSimulation = false;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    /// One finished workout on [day]: four lifts of three sets, the first
    /// [sets] of the twelve done. [removeLast]: the fourth lift taken out.
    Future<void> workout(int day, {int sets = 8, bool removeLast = false}) async {
      onDay(day);
      c.listen(activeWorkoutProvider, (_, _) {});
      final n = c.read(activeWorkoutProvider.notifier);
      n.startWorkout(
        WorkoutDayData(
          dayNumber: 1,
          name: 'W',
          date: nowWall(),
          exercises: [
            for (final id in ['E002', 'E024', 'E039', 'E005'])
              ExerciseData(
                name: '${library.firstWhere((r) => r['id'] == id)['name']}',
                exerciseId: id,
                sets: '3',
                reps: '8',
                weight: '0kg',
                rest: '90s',
                loggingType: 'weight_reps',
              ),
          ],
        ),
      );
      if (removeLast) n.removeExercise(3);
      for (var s = 0; s < sets; s++) {
        n.logSets(s ~/ 3, {s % 3});
        n.recordSetValues(s ~/ 3, s % 3, const SetInputValues(weight: 20, reps: 8));
      }
      await n.completeWorkout();
      expect(
        readSessions(
          HiveService.instance.workoutBox.get(sessionChangesKey(istTodayStr())),
        ),
        isNotEmpty,
      );
    }

    Future<void> workouts(Iterable<int> days, {int sets = 8}) async {
      for (final d in days) {
        await workout(d, sets: sets);
      }
    }

    Proposal? card() {
      c.invalidate(sessionLengthCandidateProvider);
      return c.read(sessionLengthCandidateProvider);
    }

    Set<ProposalCode> open() {
      c
        ..invalidate(sessionLengthCandidateProvider)
        ..invalidate(volumeStepCandidateProvider);
      return {for (final p in c.read(proposalsProvider)) p.code};
    }

    List<ProposalDecision> log() => c.read(proposalDecisionsProvider);

    Future<void> decide(ProposalDecisionKind kind) async {
      final p = card()!;
      expect(
        c.read(proposalDecisionsProvider.notifier).decide(p.code, p.key, kind),
        isTrue,
      );
      await HiveService.instance.userBox.flush();
    }

    /// What Edit Profile does without a rebuild.
    Future<void> setMinutes(Object? minutes) => c
        .read(userProfileProvider.notifier)
        .updateProfile({'session_duration_minutes': minutes});

    test('six workouts that lost their last sets: the card and its words; it '
        'is one of the open suggestions', () async {
      expect(builtFor(), 60, reason: 'no length stored means 60');
      await workouts([0, 2, 4, 7, 9]);
      expect(card(), isNull, reason: 'five say nothing');
      await workout(11, sets: 9, removeLast: true);
      final p = card()!;
      expect(p.code, ProposalCode.t2);
      expect(p.key, 't2:60:45');
      expect(
        p.reason,
        'In 6 workouts of this phase 23 of 72 planned sets were not done, '
        'most of them at the end.',
      );
      expect(
        p.fullChange,
        'From your next phase workouts are planned for about 45 minutes '
        'instead of 60: fewer sets, so that you reach the last ones. The '
        'exercises and the split of your days may change. You can set it back '
        'in Edit Profile. Your current plan does not change now.',
      );
      expect(p.askLabel, 'PLAN 45 MINUTES');
      expect(p.gentleChange, isNull);
      expect(p.payload, {
        'value': 45,
        'from': 60,
        'sessions': 6,
        'planned': 72,
        'done': 49,
      });
      expect(open(), contains(ProposalCode.t2));
    });

    test('everything done: no card; half not done: two steps', () async {
      await workouts([0, 2, 4, 7, 9, 11], sets: 12);
      expect(card(), isNull);
      await HiveService.instance.workoutBox.deleteAll([
        for (var i = 0; i < 28; i++)
          sessionChangesKey(dayKeyOf(DateTime.utc(2027, 1, 4 + i))),
      ]);
      await workouts([14, 16, 18, 21, 23, 25], sets: 6);
      expect(card()!.key, 't2:60:30');
    });

    test('the workouts of this phase only, one a day', () async {
      await workouts([0, 2, 4, 7, 9, 11]);
      expect(card(), isNotNull);
      await workout(11);
      expect(card(), isNull, reason: 'a second one that day: five are left');
      await workout(14);
      expect(card(), isNotNull);
      onDay(28);
      await build(2, 28);
      expect(card(), isNull, reason: 'a new phase starts at none');
      await workouts([28, 30, 32, 35, 37]);
      expect(card(), isNull);
      await workout(39);
      expect(card(), isNotNull);
      // Held weeks: never more than 35 days back.
      onDay(28 + 34);
      expect(card(), isNotNull);
      onDay(28 + 35);
      expect(card(), isNull, reason: 'the first of the six is out');
      await MigratedKey.delete('plan_start_date');
      onDay(39);
      expect(card(), isNull);
    });

    test('only while the phase was built for the length the profile has: not '
        'after a change by hand, on a phone that did not build it, or with the '
        'switch of that value off', () async {
      await workouts([0, 2, 4, 7, 9, 11]);
      expect(card(), isNotNull);
      await setMinutes(45);
      expect(card(), isNull, reason: 'the next phase is shorter already');
      await setMinutes(60);
      expect(card(), isNotNull);
      final config = HiveService.instance.configBox;
      await config.put('disable_adherence_gate', true);
      expect(PlanEngineFlags.adherenceGateEnabled, isFalse);
      expect(card(), isNull);
      await config.delete('disable_adherence_gate');
      expect(card(), isNotNull);
      final built = MigratedKey.read<Map>('last_phase_profile')!;
      await MigratedKey.write('last_phase_profile', {...built, 'session_minutes': 45});
      expect(card(), isNull);
      await MigratedKey.delete('last_phase_profile');
      expect(card(), isNull);
    });

    test('a stored 90 below advanced is 60; advanced is offered 60 for 90', () async {
      await setMinutes(90);
      await build(1, 0);
      expect(builtFor(), 60);
      await workouts([0, 2, 4, 7, 9, 11]);
      expect(card()!.key, 't2:60:45');
      await c
          .read(userProfileProvider.notifier)
          .updateProfile({'fitness_experience': 'advanced'});
      expect(card(), isNull, reason: 'built for 60, 90 from the next phase');
      await build(1, 0);
      expect(card()!.key, 't2:90:60');
    });

    test('a new phone: no card from a part of the sessions; it comes with '
        'the end of their own read, without another start', () async {
      await workouts([0, 2, 4, 7, 9, 11]);
      final box = HiveService.instance.workoutBox;
      for (final notDone in [null, 0]) {
        notDone == null
            ? await box.delete(kSessionChangesRestoredKey)
            : await box.put(kSessionChangesRestoredKey, notDone);
        await c.pump();
        c.invalidate(sessionLengthCandidateProvider);
        final seen = <String?>[];
        final sub = c.listen(sessionLengthCandidateProvider,
            (_, p) => seen.add(p?.key), fireImmediately: true);
        expect(seen, [null], reason: 'marker $notDone');
        await box.put(kSessionChangesRestoredKey, kSessionChangesVersion);
        await c.pump();
        expect(seen, [null, 't2:60:45'], reason: 'marker $notDone');
        sub.close();
      }
    });

    test('signed out, another user, before the restore, or without PRO: '
        'no card', () async {
      await workouts([0, 2, 4, 7, 9, 11]);
      expect(card(), isNotNull);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(card(), isNull);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      for (final t in ['<anon>', _other]) {
        c.read(token.notifier).set(t);
        expect(card(), isNull, reason: t);
      }
      c.read(token.notifier).set(kTestUserId);
      expect(card(), isNotNull);
      await MigratedKey.write('isPro', false);
      c.invalidate(subscriptionInfoProvider);
      expect(card(), isNull);
      await MigratedKey.write('isPro', true);
      c.invalidate(subscriptionInfoProvider);
      expect(card(), isNotNull);
    });

    test('the card follows the week and the length by itself', () async {
      final seen = c.listen(sessionLengthCandidateProvider, (_, _) {});
      expect(seen.read(), isNull);
      await workouts([0, 2, 4, 7, 9, 11]);
      c.invalidate(calendarWeekProvider); // what every workout write does
      expect(seen.read()?.key, 't2:60:45');
      await setMinutes(45);
      expect(seen.read(), isNull);
      await setMinutes(90); // 60 for this level
      expect(seen.read()?.key, 't2:60:45');
    });

    test('a throw hides this card only, and is reported', () async {
      final reported = <String>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => reported.add(reason);
      addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
      await workouts([0, 2, 4, 7, 9, 11]);
      await MigratedKey.write('plan_start_date', 'no date');
      expect(card(), isNull);
      expect(reported, contains('session_length_candidate'));
      final withOther = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        usualFoodsCandidateProvider.overrideWithValue(const Proposal(
            code: ProposalCode.n4, key: 'n4', reason: 'r', fullChange: 'f')),
      ]);
      addTearDown(withOther.dispose);
      expect([for (final p in withOther.read(proposalCandidatesProvider)) p.code],
          [ProposalCode.n4], reason: 'the others still come');
    });

    test('declined: back on day 28 (the phase still runs); stopped: gone', () async {
      await workouts([0, 2, 4, 7, 9, 11]);
      await decide(ProposalDecisionKind.notNow);
      expect(open(), isNot(contains(ProposalCode.t2)));
      await workouts([14, 16, 18, 21, 23, 25]);
      onDay(11 + 27);
      expect(card(), isNotNull);
      expect(open(), isNot(contains(ProposalCode.t2)));
      onDay(11 + 28);
      expect(open(), contains(ProposalCode.t2));
      await decide(ProposalDecisionKind.stop);
      expect(open(), isNot(contains(ProposalCode.t2)));
    });

    // ── The card about one muscle (T3) ──

    /// Chest is the last lift, and left out: both rules see something.
    Future<void> chestLast(Iterable<int> days, {int sets = 6}) async {
      for (final d in days) {
        onDay(d);
        final n = c.read(activeWorkoutProvider.notifier);
        c.listen(activeWorkoutProvider, (_, _) {});
        ExerciseData ex(String id, int sets) => ExerciseData(
          name: '${library.firstWhere((r) => r['id'] == id)['name']}',
          exerciseId: id,
          sets: '$sets',
          reps: '8',
          weight: '0kg',
          rest: '90s',
          loggingType: 'weight_reps',
        );
        n.startWorkout(
          WorkoutDayData(
            dayNumber: 1,
            name: 'W',
            date: nowWall(),
            exercises: [ex('E024', 5), ex('E002', 4)],
          ),
        );
        for (var s = 0; s < sets; s++) {
          final (i, at) = s < 5 ? (0, s) : (1, s - 5);
          n.logSets(i, {at});
          n.recordSetValues(i, at, const SetInputValues(weight: 20, reps: 8));
        }
        await n.completeWorkout();
      }
    }

    /// Chest sets to spare in the third week of the phase from day [from]: the
    /// muscle card asks for room.
    Future<void> chestHasRoom(int from) async {
      final day = dayKeyOf(
        DateTime.utc(2027, 1, 4 + sessionDays(from + 14, 1).single),
      );
      final row = TrainingDaysMover.rowOf(day)!;
      await HiveService.instance.workoutBox.put('schedule_$day', {
        ...row,
        'exercises': [
          ...row['exercises'] as List,
          {'exercise_id': 'E002', 'exercise_name': 'Bench', 'sets': 12},
        ],
      });
    }

    test('one cause, one card: the muscle card waits behind an open one, and '
        'after an accept it counts only the shorter phase', () async {
      await chestHasRoom(0);
      // Nine sets, chest last: 3 of its 4 not done.
      await chestLast([0, 2, 4, 7, 9]);
      expect(open(), contains(ProposalCode.t3));
      expect(open(), isNot(contains(ProposalCode.t2)));
      await chestLast([11]);
      expect(open(), contains(ProposalCode.t2));
      expect(open(), isNot(contains(ProposalCode.t3)));
      // A no to this one frees the other.
      await decide(ProposalDecisionKind.notNow);
      expect(open(), contains(ProposalCode.t3));
      await decide(ProposalDecisionKind.stop);
      expect(open(), contains(ProposalCode.t3));
      // An accept answers for the muscle too, until the shorter phase runs.
      await decide(ProposalDecisionKind.accepted);
      await setMinutes(45);
      expect(open(), isNot(contains(ProposalCode.t3)));
      c
          .read(proposalDecisionsProvider.notifier)
          .decide(ProposalCode.t2, 't2:60:45', ProposalDecisionKind.stop);
      expect(open(), isNot(contains(ProposalCode.t3)), reason: 'still accepted');
      await chestLast([25]);
      onDay(28);
      await build(2, 28);
      expect(builtFor(), 45);
      await chestHasRoom(28);
      expect(open(), isNot(contains(ProposalCode.t3)),
          reason: 'the longer phase is in its 35 days, and not read');
      await chestLast([28, 30, 32]);
      expect(open(), isNot(contains(ProposalCode.t3)));
      await chestLast([35]);
      expect(open(), contains(ProposalCode.t3), reason: 'four of the new one');
    });

    test('with no accept of this one, the muscle card does not ask when the '
        'plan started', () async {
      await chestHasRoom(0);
      await chestLast([0, 2, 4, 7, 9]);
      await MigratedKey.write('plan_start_date', 'no date');
      expect(open(), contains(ProposalCode.t3));
    });

    // ── The tap ──

    Future<void> pump(WidgetTester tester, List<Widget> children) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: Column(children: children)),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    /// Lets the fake clock and the disk take turns until [done] and the box is
    /// quiet, or closing it hangs.
    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
      var quiet = false;
      for (var i = 0; i < 100 && !quiet; i++) {
        await tester.pump();
        quiet =
            await tester.runAsync(
              () => HiveService.instance.userBox
                  .flush()
                  .then((_) => true)
                  .timeout(
                    const Duration(milliseconds: 100),
                    onTimeout: () => false,
                  ),
            ) ??
            false;
      }
      expect(quiet, isTrue);
      await tester.pump(const Duration(milliseconds: 750));
    }

    final button = find.byKey(const Key('proposal_full'));
    final notNow = find.byKey(const Key('proposal_not_now'));
    const one = [ProposalCards(limit: 1)];
    const two = [ProposalCards(limit: 1), ProposalCards(limit: 1)];
    const six = [0, 2, 4, 7, 9, 11];

    testWidgets('one tap: SAVING, stored, then recorded; the next phase and a '
        'repeat are built shorter, and nothing asks again', (tester) async {
      await tester.runAsync(() => workouts(six));
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await pump(tester, one);
      expect(find.text('PLAN 45 MINUTES'), findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      expect(find.text(ProposalCopy.saving), findsOneWidget);
      expect(find.text(ProposalCopy.moving), findsNothing);
      expect(log(), isEmpty, reason: 'recorded only once stored');
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(tester, () => log().isNotEmpty);
      expect(log().single.kind, ProposalDecisionKind.accepted);
      expect(log().single.key, 't2:60:45');
      expect(log().single.payload, {
        'value': 45,
        'from': 60,
        'sessions': 6,
        'planned': 72,
        'done': 48,
      });
      expect(profile()['session_duration_minutes'], 45);
      expect(profile()['full_name'], 'keep me');
      expect(c.read(userProfileProvider)['session_duration_minutes'], 45);
      expect(find.byKey(const ValueKey('proposal_t2')), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await tester.runAsync(() async {
        expect(card(), isNull);
        final before = plannedSets(0);
        onDay(28);
        await build(2, 28);
        expect(builtFor(), 45);
        final after = plannedSets(28);
        expect(after, lessThan(before));
        await workouts([28, 30, 32, 35, 37, 39], sets: 9);
        expect(card(), isNull, reason: '25% is under the bar for 30 minutes');
        // Accepted once more, for the user who still runs out of time.
        await workouts([42, 44, 46, 49, 51, 53], sets: 7);
        expect(card()!.key, 't2:45:30');
      });
    });

    test('a repeated phase after the accept: the same lifts, one of the '
        "user's own among them, at 45 minutes", () async {
      {
        await HiveService.instance.customBox.put('custom_exercise_sl', {
          'type': 'custom_exercise',
          'name': 'Rope Climb Hold',
          'primary_muscle': 'Back',
          'logging_type': 'timed',
        });
        final day = dayKeyOf(DateTime.utc(2027, 1, 4 + sessionDays(0, 1).single));
        final row = TrainingDaysMover.rowOf(day)!;
        await HiveService.instance.workoutBox.put('schedule_$day', {
          ...row,
          'exercises': [
            ...row['exercises'] as List,
            {
              'exercise_name': 'Rope Climb Hold',
              'sets': 3,
              'swapped_via': 'ai_coach',
            },
          ],
        });
        await setMinutes(45);
        onDay(28);
        await build(2, 28, repeat: true);
      }
      expect(builtFor(), 45);
      final names = [
        for (final d in sessionDays(28, 99))
          for (final e
              in (TrainingDaysMover.rowOf(
                        dayKeyOf(DateTime.utc(2027, 1, 4 + d)),
                      )!['exercises']
                      as List)
                  .whereType<Map>())
            e['exercise_name'],
      ];
      expect(names, contains('Rope Climb Hold'));
      expect(card(), isNull);
    });

    testWidgets('the card in both places: the second tap finds the length '
        'changed; one accept', (tester) async {
      await tester.runAsync(() => workouts(six));
      await pump(tester, two);
      await tester.tap(button.first);
      await tester.ensureVisible(button.last);
      await tester.tap(button.last);
      await settle(tester, () => log().isNotEmpty);
      expect(log(), hasLength(1));
      expect(profile()['session_duration_minutes'], 45);
    });

    testWidgets('the length changed between the card and the tap: nothing is '
        'written, nothing recorded', (tester) async {
      await tester.runAsync(() => workouts(six));
      await pump(tester, one);
      final stored = profile();
      await tester.runAsync(
        () => HiveService.instance.userBox.put('profile', {
          ...stored,
          'session_duration_minutes': 30,
        }),
      );
      await tester.tap(button);
      await tester.pump();
      await settle(tester, () => find.text(ProposalCopy.saving).evaluate().isEmpty);
      expect(profile()['session_duration_minutes'], 30);
      expect(log(), isEmpty);
    });

    testWidgets('"Don\'t suggest this" on the other place during the write '
        'stays the last answer', (tester) async {
      await tester.runAsync(() => workouts(six));
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await pump(tester, two);
      await tester.tap(button.first);
      await tester.pump();
      await tester.ensureVisible(notNow.last);
      await tester.tap(notNow.last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proposal_reason_stop')));
      await tester.pumpAndSettle();
      expect(log().single.kind, ProposalDecisionKind.stop);
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(tester, () => log().length == 3);
      expect(log().last.kind, ProposalDecisionKind.stop);
      expect(profile()['session_duration_minutes'], 45);
    });

    testWidgets('a write that fails: said, nothing recorded, the card can be '
        'tapped again', (tester) async {
      await tester.runAsync(() => workouts(six));
      await pump(tester, one);
      ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk');
      await tester.tap(button);
      await settle(
        tester,
        () => find.text(ProposalCopy.notSaved).evaluate().isNotEmpty,
      );
      expect(log(), isEmpty);
      expect(profile().containsKey('session_duration_minutes'), isFalse);
      await tester.tap(button);
      await settle(tester, () => log().isNotEmpty);
      expect(profile()['session_duration_minutes'], 45);
    });

    testWidgets('another user signed in before the write: nothing is written '
        'for either', (tester) async {
      await tester.runAsync(() => workouts(six));
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await pump(tester, one);
      await tester.tap(button);
      await tester.pump();
      await tester.runAsync(() async {
        HiveUserSession.debugCurrentUidResolverForTests = () => _other;
        await HiveUserSession.openForUser(_other);
        await HiveService.instance.userBox.put('profile', {'full_name': 'B'});
      });
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(tester, () => find.text(ProposalCopy.saving).evaluate().isEmpty);
      await tester.runAsync(() async {
        expect(profile(), {'full_name': 'B'});
        expect(ProposalDecisionStore.ordered(), isEmpty);
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
        await HiveUserSession.openForUser(kTestUserId);
        expect(profile().containsKey('session_duration_minutes'), isFalse);
        expect(ProposalDecisionStore.ordered(), isEmpty);
      });
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('PRO gone after the card was drawn: nothing changes', (
      tester,
    ) async {
      await tester.runAsync(() => workouts(six));
      await pump(tester, one);
      await tester.runAsync(() => MigratedKey.write('isPro', false));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(log(), isEmpty);
      expect(profile().containsKey('session_duration_minutes'), isFalse);
    });

  });
}
