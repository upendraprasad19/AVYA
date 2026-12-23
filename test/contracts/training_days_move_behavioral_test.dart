// AS5b-2 landing B (plan docs/plans/athlete-state-as5b2-training-days.md, D1,
// D2, D4): the training-days card from the logs to the moved rows, on real
// Hive, the real write, the real log and the real gate.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/theme/typography.dart';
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
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';
import 'package:icanbefitter/features/train/services/training_days_mover.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';
const _start = '2026-12-14'; // a Monday; the plan ends Sunday 2027-01-10
const _from = '2026-12-28';
String _d(int i) => DaySwapRules.addDays(_start, i);

class _Week extends CalendarWeekNotifier {
  static int builds = 0;
  @override
  List<CalendarDayData> build() {
    builds++;
    return <CalendarDayData>[];
  }
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

void main() {
  // Before the Hive helper mocks path_provider, so outside the group.
  testWidgets('fonts first', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: [
              ProposalCard(
                proposal: const Proposal(
                  code: ProposalCode.t1,
                  key: 'k',
                  reason: 'r',
                  fullChange: 'c',
                  askLabel: ProposalCopy.t1Ask,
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
    late int planPushes;
    final token = NotifierProvider<_Token, String>(_Token.new);

    Map<String, dynamic>? row(String date) => TrainingDaysMover.rowOf(date);
    Map<String, dynamic>? backup(String date) {
      final raw = HiveService.instance.workoutBox.get('displaced_$date');
      return raw is Map ? Map<String, dynamic>.from(raw) : null;
    }

    /// The workout names of the week from [monday], a dot for a rest day.
    String week(String monday) => [
      for (final d in DaySwapRules.weekDates(monday))
        row(d)?['type'] == 'rest' ? '.' : '${row(d)?['workout_name']}',
    ].join(' ');

    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      debugResetAdvanceLockForTests();
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      setTestClockTo(DateTime.utc(2026, 12, 21, 6, 30)); // Monday noon IST
      planPushes = 0;
      SyncService.debugPlanPushOverride = () async => planPushes++;
      await CaptainsLogFlag.debugSet(true);
      await ProposalsFlag.debugSet(true);
      await MigratedKey.write('isPro', true);
      await ProposalDecisionStore.mergeCloudRows(
        const [],
        expectedOwner: kTestUserId,
      );
      await HiveService.instance.userBox.put('profile', {'days_per_week': 3});
      await MigratedKey.write('plan_start_date', '2026-12-14T00:00:00.000');
      await MigratedKey.write('plan_end_date', '2027-01-10T00:00:00.000');
      final box = HiveService.instance.workoutBox;
      // The plan: Mon Tue Thu, four weeks.
      for (var i = 0; i < 28; i++) {
        final k = const [0, 1, 3].indexOf(i % 7);
        final w = i ~/ 7 + 1;
        await box.put('schedule_${_d(i)}', {
          'date': _d(i),
          'phase': 2,
          'week': w,
          'day_of_week': i % 7,
          'week_character': 'c$w',
          if (w == 4) ...{'is_hold': true, 'hold_ordinal': 1},
          'type': k < 0 ? 'rest' : 'workout',
          'status': k < 0 ? 'rest' : 'planned',
          'workout_name': k < 0 ? 'Rest' : 'W$w$k',
          if (k >= 0) 'workout_day_index': k,
          'exercises': [
            if (k >= 0) {'name': 'E$w$k', 'sets': 3 + k, 'swapped_from': 'X$k'},
          ],
        });
      }
      // The logs: Mon Wed Fri for five weeks.
      for (var i = 1; i <= 35; i++) {
        final d = DaySwapRules.addDays('2026-12-21', -i);
        if (!const [1, 3, 5].contains(DaySwapRules.utcDate(d).weekday)) {
          continue;
        }
        await box.put('wlog_$d', {
          'type': 'workout_log',
          'date': d,
          'completed_at': '${d}T12:00:00.000Z',
          'workout_name': 'x',
        });
      }
      c = ProviderContainer(
        overrides: [
          authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
          calendarWeekProvider.overrideWith(_Week.new),
        ],
      );
    });
    tearDown(() async {
      c.dispose();
      TrainingDaysMover.debugWriteForTests = null;
      WorkoutWriteService.debugAfterPreMarkForTests = null;
      SyncService.debugPlanPushOverride = null;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      SyncService.pausedForSimulation = false;
      debugResetAdvanceLockForTests();
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    Proposal? card() => c.read(trainingDaysCandidateProvider);
    Future<TrainingDaysMove> move({String owner = kTestUserId}) =>
        TrainingDaysMover.move(
          days: [1, 3, 5],
          fromMonday: _from,
          owner: owner,
        );

    test('the card: the words, the ask and what an accept stores', () {
      final p = card()!;
      expect(p.key, 't1:135');
      expect(
        p.reason,
        'In the last 5 weeks you mostly trained on Mon, Wed and Fri. Your plan has Mon, Tue and Thu.',
      );
      expect(
        p.fullChange,
        'Your sessions move to Mon, Wed and Fri from Monday 28 Dec, and later phases use those days. The exercises stay the same.',
      );
      expect(p.askLabel, 'MOVE MY DAYS');
      expect(p.gentleChange, isNull);
      expect(p.payload, {
        'value': [1, 3, 5],
        'before': [1, 2, 4],
        'from': _from,
      });
      expect([
        for (final o in c.read(proposalsProvider)) o.code,
      ], contains(ProposalCode.t1));
    });

    test(
      'a week with an added workout: left alone, and the card says so',
      () async {
        await HiveService.instance.workoutBox.put('schedule_${_d(27)}', {
          ...row(_d(27))!,
          'type': 'workout',
          'status': 'planned',
          'exercises': [1],
          'workout_name': 'T',
        });
        expect(
          card()!.fullChange,
          endsWith(' A week with another number of sessions stays as it is.'),
        );
        expect(await move(), TrainingDaysMove.moved);
        expect(week(_d(14)), 'W30 . W31 . W32 . .');
        expect(week(_d(21)), 'W40 W41 . W42 . . T');
      },
    );

    test('no card: signed out, another owner than the open box, the plan\'s '
        'days per week changed', () async {
      c.listen(trainingDaysCandidateProvider, (_, _) {});
      expect(card(), isNotNull);
      c.read(token.notifier).set('<anon>');
      expect(card(), isNull);
      c.read(token.notifier).set(_other);
      expect(card(), isNull);
      c.read(token.notifier).set(kTestUserId);
      expect(card(), isNotNull);
      await HiveService.instance.userBox.put('profile', {'days_per_week': 4});
      c.dispose();
      c = ProviderContainer(
        overrides: [
          authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
          calendarWeekProvider.overrideWith(_Week.new),
        ],
      );
      expect(card(), isNull);
    });

    test(
      'moved: both weeks to come, this week and the past untouched; the '
      'content travels, the date keeps its week and stamps; one plan push',
      () async {
        final before = {for (var i = 0; i < 28; i++) i: row(_d(i))!};
        expect(await move(), TrainingDaysMove.moved);
        expect(week(_d(14)), 'W30 . W31 . W32 . .');
        expect(week(_d(21)), 'W40 . W41 . W42 . .');
        for (var i = 0; i < 14; i++) {
          expect(row(_d(i)), before[i], reason: _d(i));
        }
        // Tue's session is on Wed, Thu's on Fri.
        for (final (to, source) in [
          (14, 14),
          (16, 15),
          (18, 17),
          (21, 21),
          (23, 22),
          (25, 24),
        ]) {
          final now = row(_d(to))!, was = before[source]!, date = before[to]!;
          for (final k in [
            'workout_name',
            'exercises',
            'workout_day_index',
            'type',
            'status',
          ]) {
            expect(now[k], was[k], reason: '${_d(to)} $k');
          }
          for (final k in [
            'date',
            'week',
            'phase',
            'day_of_week',
            'week_character',
            'is_hold',
            'hold_ordinal',
          ]) {
            expect(now[k], date[k], reason: '${_d(to)} $k');
          }
        }
        for (var i = 14; i < 28; i++) {
          expect(row(_d(i))!.keys, isNot(contains('is_swapped')));
          expect(row(_d(i))!.keys, isNot(contains('original_date')));
        }
        expect(row(_d(16))!['arranged_at_ms'], isA<int>());
        expect(planPushes, 1);
        expect(
          HiveService.instance.userBox.keys.where(
            (k) => '$k'.contains('day_swap'),
          ),
          isEmpty,
          reason: 'no allowance spent',
        );
        expect(card(), isNull, reason: 'the rows are on the days');

        expect(await move(), TrainingDaysMove.moved, reason: 'nothing to do');
        expect(planPushes, 1);
      },
    );

    test(
      'a template\'s backup travels with it, a user\'s own MOVED mark goes',
      () async {
        final box = HiveService.instance.workoutBox;
        await box.put('displaced_${_d(15)}', {
          ...row(_d(15))!,
          'workout_name': 'Under',
        });
        await box.put('schedule_${_d(17)}', {
          ...row(_d(17))!,
          'is_swapped': true,
          'original_date': _d(19),
        });
        expect(await move(), TrainingDaysMove.moved);
        expect(backup(_d(15)), isNull);
        expect(backup(_d(16))!['workout_name'], 'Under');
        expect(backup(_d(16))!['date'], _d(16));
        expect(backup(_d(16))!.keys, isNot(contains('is_swapped')));
        expect(row(_d(18))!['is_swapped'], isNull);
        expect(row(_d(18))!['original_date'], isNull);
      },
    );

    test(
      'refused: another owner, a Monday that has begun, no plan end',
      () async {
        expect(await move(owner: _other), TrainingDaysMove.none);
        setTestClockTo(DateTime.utc(2026, 12, 28, 6, 30));
        expect(await move(), TrainingDaysMove.none);
        setTestClockTo(DateTime.utc(2026, 12, 27, 6, 30));
        await HiveService.instance.userBox.delete('plan_end_date');
        await MigratedKey.delete('plan_end_date');
        expect(await move(), TrainingDaysMove.none);
        expect(week(_d(14)), 'W30 W31 . W32 . . .');
        expect(planPushes, 0);
      },
    );

    test('a failure at each exchange: whole sessions on real dates, said as '
        'none or partly, and a second run finishes', () async {
      final box = HiveService.instance.workoutBox;
      final rows = {for (final k in box.keys) k: box.get(k)};
      for (var failAt = 1; failAt <= 4; failAt++) {
        await box.putAll(rows);
        var n = 0;
        TrainingDaysMover.debugWriteForTests =
            ({required dateA, required dateB, required build}) async {
              n++;
              if (n == failAt && failAt.isEven) throw StateError('disk');
              if (n == failAt) return WriteResult.fail('disk');
              return WorkoutWriteService.instance.swapScheduledDays(
                dateA: dateA,
                dateB: dateB,
                build: build,
              );
            };
        expect(
          await move(),
          failAt == 1 ? TrainingDaysMove.none : TrainingDaysMove.partly,
          reason: 'failure $failAt',
        );
        expect(n, failAt, reason: 'it stops there');
        for (final m in [_d(14), _d(21)]) {
          final w = week(m)[1];
          expect(week(m).split(' ').where((s) => s != '.'), [
            'W${w}0',
            'W${w}1',
            'W${w}2',
          ]);
        }
        expect(await move(), TrainingDaysMove.moved);
        expect(week(_d(14)), 'W30 . W31 . W32 . .');
        expect(week(_d(21)), 'W40 . W41 . W42 . .');
      }
    });

    test(
      'a day completed midway stays, and the owner changing midway stops it',
      () async {
        final box = HiveService.instance.workoutBox;
        var n = 0;
        WorkoutWriteService.debugAfterPreMarkForTests = () async {
          if (++n == 2) {
            await box.put('schedule_${_d(16)}', {
              ...row(_d(16))!,
              'status': 'completed',
            });
          }
        };
        expect(await move(), TrainingDaysMove.partly);
        expect(row(_d(16))!['status'], 'completed');

        WorkoutWriteService.debugAfterPreMarkForTests = null;
        TrainingDaysMover.debugWriteForTests =
            ({required dateA, required dateB, required build}) async {
              await HiveUserSession.openForUser(_other);
              return WorkoutWriteService.instance.swapScheduledDays(
                dateA: dateA,
                dateB: dateB,
                build: build,
              );
            };
        // The second user's plan has the same dates: first as this one's was,
        // then already on the days.
        final rows = {
          for (var i = 0; i < 28; i++) 'schedule_${_d(i)}': row(_d(i))!,
        };
        for (final onDays in [false, true]) {
          await HiveUserSession.openForUser(_other);
          for (var i = 0; i < 28; i++) {
            final on = (onDays ? const [0, 2, 4] : const [0, 1, 3]).contains(
              i % 7,
            );
            await HiveService.instance.workoutBox.put('schedule_${_d(i)}', {
              'date': _d(i),
              'type': on ? 'workout' : 'rest',
              'status': on ? 'planned' : 'rest',
              'workout_name': 'O$i',
              'exercises': on ? [1] : [],
            });
          }
          final others = Map.of(HiveService.instance.workoutBox.toMap());
          await HiveUserSession.openForUser(kTestUserId);
          for (final e in rows.entries) {
            await HiveService.instance.workoutBox.put(e.key, {
              ...e.value,
              if (e.value['status'] == 'completed') 'status': 'planned',
            });
          }
          expect(
            await move(),
            TrainingDaysMove.none,
            reason: 'on days: $onDays',
          );
          expect(HiveUserSession.currentOwnerFullId, _other);
          expect(
            HiveService.instance.workoutBox.toMap(),
            others,
            reason: 'nothing written into the second user\'s box',
          );
        }
      },
    );

    test('busy while a phase is being built, and for a second run', () async {
      final hold = Completer<void>();
      final other = withPhaseAdvanceLock(() => hold.future, ifBusy: null);
      expect(await move(), TrainingDaysMove.busy);
      hold.complete();
      await other;
      final both = await Future.wait([move(), move()]);
      expect(both, [TrainingDaysMove.moved, TrainingDaysMove.busy]);
      expect(planPushes, 1);
    });

    test('only weeks with another number of sessions: nothing is moved, so '
        'nothing is recorded', () async {
      for (final i in [20, 27]) {
        await HiveService.instance.workoutBox.put('schedule_${_d(i)}', {
          ...row(_d(i))!,
          'type': 'workout',
          'status': 'planned',
          'exercises': [1],
        });
      }
      expect(card(), isNull);
      expect(await move(), TrainingDaysMove.none);
      expect(planPushes, 0);
    });

    test('after a move every screen that draws the plan is told', () {
      final src = File(
        'lib/features/profile/widgets/proposal_cards.dart',
      ).readAsStringSync();
      for (final name in ['currentPlan', 'todayWorkout', 'aiInsight']) {
        expect(
          '..invalidate(${name}Provider)'.allMatches(src).length,
          1,
          reason: name,
        );
      }
    });

    test('no card before the restore of this run has settled; it comes with '
        'the restore', () async {
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      c.listen(trainingDaysCandidateProvider, (_, _) {});
      expect(card(), isNull);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      SyncService.instance.restoreCompletedTick.value++;
      await Future<void>.delayed(Duration.zero);
      expect(card(), isNotNull);
    });

    test('a workout write brings the card without a refresh; a free user has '
        'none', () async {
      final box = HiveService.instance.workoutBox;
      final logs = {
        for (final k in box.keys)
          if ('$k'.startsWith('wlog_')) k: box.get(k),
      };
      await box.deleteAll(logs.keys);
      c.listen(trainingDaysCandidateProvider, (_, _) {});
      expect(card(), isNull);
      await box.putAll(logs);
      c.invalidate(calendarWeekProvider);
      expect(card(), isNotNull);
      await MigratedKey.write('isPro', false);
      c.invalidate(subscriptionInfoProvider);
      expect(card(), isNull);
    });

    test('the first week that differs is the one named; the weeks before it '
        'stay', () async {
      expect(await move(), TrainingDaysMove.moved);
      // The last week goes back to Mon Tue Thu.
      final box = HiveService.instance.workoutBox;
      for (final (a, b) in [(22, 23), (24, 25)]) {
        final x = row(_d(a))!, y = row(_d(b))!;
        await box.put('schedule_${_d(a)}', {...y, 'date': _d(a)});
        await box.put('schedule_${_d(b)}', {...x, 'date': _d(b)});
      }
      expect(week(_d(21)), 'W40 W41 . W42 . . .');
      expect(card()!.payload['from'], _d(21));
      expect(card()!.fullChange, contains('from Monday 4 Jan,'));
    });

    test('a template day: the day it leaves keeps its phase, week and hold '
        'stamps', () async {
      // As `assignTemplateToDate` writes it: a date and a week, no more.
      await HiveService.instance.workoutBox.put('schedule_${_d(22)}', {
        'date': _d(22),
        'week': 4,
        'type': 'custom_template',
        'status': 'planned',
        'template_id': 'T',
        'workout_name': 'Mine',
        'exercises': [1],
      });
      expect(await move(), TrainingDaysMove.moved);
      expect(row(_d(23))!['workout_name'], 'Mine');
      final left = row(_d(22))!;
      expect(
        [
          for (final k in [
            'type', 'date', 'week', 'phase', 'day_of_week', //
            'week_character', 'is_hold', 'hold_ordinal',
          ])
            left[k],
        ],
        ['rest', _d(22), 4, 2, 1, 'c4', true, 1],
      );
    });

    test(
      'a run that lasts over midnight leaves the week that has begun',
      () async {
        TrainingDaysMover.debugWriteForTests =
            ({required dateA, required dateB, required build}) async {
              setTestClockTo(DateTime.utc(2026, 12, 28, 6, 30));
              return WorkoutWriteService.instance.swapScheduledDays(
                dateA: dateA,
                dateB: dateB,
                build: build,
              );
            };
        expect(await move(), TrainingDaysMove.none);
        expect(week(_d(14)), 'W30 W31 . W32 . . .');
      },
    );

    test(
      'one run at a time with the phase-advance lock switched off too',
      () async {
        await HiveService.instance.configBox.put(
          kDisablePhaseAdvanceLockKey,
          true,
        );
        final both = await Future.wait([move(), move()]);
        expect(both, [TrainingDaysMove.moved, TrainingDaysMove.busy]);
        expect(await move(), TrainingDaysMove.moved);
      },
    );

    test('without PRO: no card', () async {
      await MigratedKey.write('isPro', false);
      final free = ProviderContainer(
        overrides: [
          authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
          calendarWeekProvider.overrideWith(_Week.new),
        ],
      );
      addTearDown(free.dispose);
      expect([
        for (final p in free.read(proposalsProvider)) p.code,
      ], isNot(contains(ProposalCode.t1)));
    });

    // ── The card ──

    Future<void> pump(WidgetTester tester, List<Widget> children) async {
      SyncService.pausedForSimulation = true;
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

    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
      // The writes were started on the fake clock: let it and the disk take
      // turns until both boxes are quiet, or closing them hangs.
      for (final box in [
        HiveService.instance.userBox,
        HiveService.instance.workoutBox,
      ]) {
        var quiet = false;
        for (var i = 0; i < 100 && !quiet; i++) {
          await tester.pump();
          quiet =
              await tester.runAsync(
                () => box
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
      }
      await tester.pump(const Duration(milliseconds: 750));
    }

    final button = find.byKey(const Key('proposal_full'));
    final running = find.text(ProposalCopy.moving);
    List<ProposalDecision> log() => c.read(proposalDecisionsProvider);

    /// Every exchange waits for the returned completer.
    Completer<void> held() {
      final hold = Completer<void>();
      TrainingDaysMover.debugWriteForTests =
          ({required dateA, required dateB, required build}) async {
            await hold.future;
            return WorkoutWriteService.instance.swapScheduledDays(
              dateA: dateA,
              dateB: dateB,
              build: build,
            );
          };
      return hold;
    }

    testWidgets('one tap: MOVING, no button answers, moved, then recorded with '
        'its days; the memory has them and the card is gone', (tester) async {
      final hold = held();
      await pump(tester, const [ProposalCards(limit: 1)]);
      final weekBuilds = _Week.builds;
      expect(find.text('MOVE MY DAYS'), findsOneWidget);
      expect(find.textContaining('Full:'), findsNothing);
      expect(find.text('FULL'), findsNothing);
      await tester.tap(button);
      await tester.tap(button); // before the card is drawn again
      await tester.pump();
      expect(running, findsOneWidget);
      for (final key in ['proposal_full', 'proposal_not_now']) {
        expect(
          tester.widget<WardButton>(find.byKey(Key(key))).onPressed,
          isNull,
        );
      }
      await tester.tap(button, warnIfMissed: false);
      await tester.tap(
        find.byKey(const Key('proposal_not_now')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ProposalReasonSheet), findsNothing);
      expect(find.text(ProposalCopy.moveBusy), findsNothing);
      expect(log(), isEmpty, reason: 'recorded only once moved');
      hold.complete();
      await settle(tester, () => log().isNotEmpty);
      expect(log().single.kind, ProposalDecisionKind.accepted);
      expect(log().single.payload['value'], [1, 3, 5]);
      expect(chosenTrainingDays(3), [0, 2, 4]);
      expect(_Week.builds, greaterThan(weekBuilds));
      // The debug fixture takes the free place.
      expect(find.byKey(const ValueKey('proposal_t1')), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('the card in both places: the second says busy; the card gone '
        'during the move: still recorded', (tester) async {
      final hold = held();
      await pump(tester, const [
        ProposalCards(limit: 1),
        ProposalCards(limit: 1),
      ]);
      await tester.tap(button.first);
      await tester.pump();
      await tester.tap(button.last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text(ProposalCopy.moveBusy), findsOneWidget);
      expect(running, findsOneWidget);
      await pump(tester, const [SizedBox()]);
      hold.complete();
      await settle(tester, () => log().isNotEmpty);
      expect(log(), hasLength(1));
    });

    testWidgets('"Don\'t suggest this" on the other place during the move '
        'stays the last answer; the days are remembered', (tester) async {
      final hold = held();
      await pump(tester, const [
        ProposalCards(limit: 1),
        ProposalCards(limit: 1),
      ]);
      final notNow = find.byKey(const Key('proposal_not_now'));
      await tester.tap(button.first);
      await tester.pump();
      await tester.ensureVisible(notNow.last);
      await tester.tap(notNow.last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proposal_reason_stop')));
      await tester.pumpAndSettle();
      expect(log().single.kind, ProposalDecisionKind.stop);
      hold.complete();
      await settle(tester, () => log().length == 3);
      expect(log().last.kind, ProposalDecisionKind.stop);
      expect(chosenTrainingDays(3), [0, 2, 4]);
      expect(c.read(stoppedProposalsProvider), hasLength(1));
    });

    testWidgets(
      'a failure: said, nothing recorded, the card can be tapped again',
      (tester) async {
        var n = 0;
        TrainingDaysMover.debugWriteForTests =
            ({required dateA, required dateB, required build}) async {
              if (++n == 1 || n == 3) return WriteResult.fail('disk');
              return WorkoutWriteService.instance.swapScheduledDays(
                dateA: dateA,
                dateB: dateB,
                build: build,
              );
            };
        await pump(tester, const [ProposalCards(limit: 1)]);
        await tester.tap(button);
        await settle(
          tester,
          () => find.text(ProposalCopy.movedNone).evaluate().isNotEmpty,
        );
        expect(log(), isEmpty);
        await tester.tap(button);
        await settle(tester, () => n == 3 && running.evaluate().isEmpty);
        expect(log(), isEmpty);
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(ProposalCopy.movedPartly), findsOneWidget);
        await tester.tap(button);
        await settle(tester, () => log().isNotEmpty);
        expect(week(_d(21)), 'W40 . W41 . W42 . .');
      },
    );

    testWidgets('PRO gone after the card was drawn: nothing moves', (
      tester,
    ) async {
      await pump(tester, const [ProposalCards(limit: 1)]);
      await tester.runAsync(() => MigratedKey.write('isPro', false));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(log(), isEmpty);
      expect(week(_d(14)), 'W30 W31 . W32 . . .');
    });
  });
}
