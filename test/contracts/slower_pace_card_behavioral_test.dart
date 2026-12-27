// AS8b (plan docs/plans/slower-pace-card.md): from logged lifts and weigh-ins to
// the card, the tap, the pace and the target the app then uses, and what the
// card holds back. Numbers by hand.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/burn_correction.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/captains_log_fixture.dart' show mealRow;
import '../helpers/hive_test_setup.dart';

const _lifts = ['Barbell Bench Press', 'Cable Row', 'Leg Press'];

class _Week extends CalendarWeekNotifier {
  @override
  List<CalendarDayData> build() {
    final n = nowWall();
    return [
      CalendarDayData(
          date: DateTime(n.year, n.month, n.day),
          dayName: 'M',
          status: CalendarDayStatus.none,
          isToday: true),
    ];
  }
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';

/// Its write waits for [go].
class _WaitsFirst extends UserProfileNotifier {
  final go = Completer<void>();
  bool? wrote;

  @override
  Future<bool> updateProfileIf(
    Map<String, dynamic>? Function(Map<String, dynamic> current) build, {
    required bool Function() stillOwner,
  }) async {
    await go.future;
    return wrote = await super.updateProfileIf(build, stillOwner: stillOwner);
  }
}

/// The log takes no accept.
class _NoRecord extends ProposalDecisionsNotifier {
  @override
  bool decide(ProposalCode code, String key, ProposalDecisionKind kind,
          {ProposalVariant? variant, Map<String, dynamic> payload = const {}}) =>
      false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('on real Hive', () {
    late Directory tmp;
    late ProviderContainer c;
    final token = NotifierProvider<_Token, String>(_Token.new);
    // Monday 4 January 2027, noon IST: day 0.
    final start = DateTime.utc(2027, 1, 4, 6, 30);
    void onDay(int day) => setTestClockTo(start.add(Duration(days: day)));
    String key(int day) => dayKeyOf(DateTime.utc(2027, 1, 4 + day));
    Map<String, dynamic> profile() => Map<String, dynamic>.from(
        HiveService.instance.userBox.get('profile') as Map);

    /// A man of 26, 80 kg, 175 cm, desk job, 4 days: 2564.45 burned. A Cut at
    /// the balanced pace is 440 less: 2,124; at the slow one 2,344.
    Future<void> setProfile([Map<String, dynamic> more = const {}]) async {
      final p = <String, dynamic>{
        'full_name': 'keep me',
        'current_weight_kg': 80.0,
        'height_cm': 175.0,
        'date_of_birth': '2000-06-01',
        'gender': 'male',
        'primary_goal': 'lose_fat',
        'target_weight_kg': 74.0,
        'lifestyle_activity': 'desk_job',
        'days_per_week': 4,
        'pace_preference': 'balanced',
        ...more,
      };
      await HiveService.instance.userBox.put('profile',
          {
            ...p,
            ...?recomputeDerivedTargets(p,
                now: nowWall(),
                bodyFatCalcDisabled: HiveService.instance.configBox
                        .get('disable_bodyfat_calc') ==
                    true),
          });
    }

    /// Two meals of [kcal] together and a weigh-in on every day of 61, the
    /// weight going [rate] kg a week.
    Future<void> live({double kcal = 2100, double rate = -0.4}) async {
      await HiveService.instance.nutritionBox.putAll({
        for (var d = -60; d <= 0; d++) ...{
          'nlog_l_$d': mealRow(key(d), 'lunch', ['Rice'], kcal: kcal / 2),
          'nlog_d_$d': mealRow(key(d), 'dinner', ['Roti'], kcal: kcal / 2),
        },
      });
      await HiveService.instance.healthBox.putAll({
        for (var d = -60; d <= 0; d++)
          'weight_${key(d)}': {
            'type': 'weight_log',
            'date': key(d),
            'weight_kg': 80 + d * rate / 7,
          },
      });
    }

    /// [name] at [before] kg on three days of the 28 before, and at [after] on
    /// three of the last 28.
    Future<void> lift(String name, double before, double after) async {
      for (final (ago, kg) in [
        (50, before), (43, before), (36, before), //
        (20, after), (13, after), (6, after),
      ]) {
        final r = await WorkoutWriteService.instance.logExercise(
            date: DateTime(2027, 1, 4, 12).subtract(Duration(days: ago)),
            exerciseName: name,
            sets: [ExerciseSet(weightKg: kg, reps: 8)],
            source: WriteSource.activeWorkout);
        expect(r.success, isTrue, reason: r.errorMessage);
      }
    }

    Future<void> weaker() async {
      await lift(_lifts[0], 80, 70);
      await lift(_lifts[1], 60, 50);
      await lift(_lifts[2], 100, 100);
    }

    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      await ProposalDecisionStore.mergeCloudRows(const [],
          expectedOwner: kTestUserId);
      onDay(0);
      await setProfile();
      await live();
      c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
      ]);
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

    void again() => c
      ..invalidate(userProfileProvider)
      ..invalidate(weightHistoryProvider)
      ..invalidate(dailyNutritionProvider)
      ..invalidate(nutritionHistoryProvider)
      ..invalidate(calendarWeekProvider)
      ..invalidate(fallenLiftsProvider)
      ..invalidate(burnCandidateProvider)
      ..invalidate(paceCandidateProvider)
      ..invalidate(proposalsProvider);

    Proposal? card() {
      again();
      return c.read(paceCandidateProvider);
    }

    Set<ProposalCode> open() {
      again();
      return {for (final p in c.read(proposalsProvider)) p.code};
    }

    List<ProposalDecision> log() => c.read(proposalDecisionsProvider);

    void answer(ProposalCode code, ProposalDecisionKind kind,
            [Map<String, dynamic> payload = const {}]) =>
        expect(
            c
                .read(proposalDecisionsProvider.notifier)
                .decide(code, '${code.name}:k', kind, payload: payload),
            isTrue);

    test('two of three lifts weaker while the weight goes down: the card and '
        'its words, for a free user', () async {
      await weaker();
      final p = card()!;
      expect((p.code, p.key), (ProposalCode.n7, 'n7:slow'));
      expect(
          p.reason,
          'Your weight goes down, but in the last 4 weeks 2 of 3 lifts were '
          'weaker than in the 4 weeks before. Your pace may be too fast for '
          'you.');
      expect(p.fullChange, startsWith('Slow pace instead of Balanced: '));
      expect(p.fullChange, contains('2,344'));
      expect(p.fullChange, contains('2,124'));
      expect(p.gentleChange, isNull);
      expect(
          p.note,
          'Your weight will go down more slowly. Sleep and protein matter for '
          'your lifts too, and a break, an injury or an illness can make them '
          'weaker. Carbs and fat follow; a saved diet plan stays as it is.');
      expect(p.payload, {
        'value': 'slow',
        'was_pace': 'balanced',
        'fell': 2,
        'of': 3,
        'kcal_before': 2124,
        'kcal_after': 2344,
      });
      expect(open(), contains(ProposalCode.n7));
    });

    test('the lifts hold: none; no weight lost: none; the slowest pace: none',
        () async {
      await lift(_lifts[0], 80, 70);
      await lift(_lifts[1], 60, 60);
      expect(card(), isNull, reason: 'one lift');
      await lift(_lifts[2], 100, 80);
      expect(card(), isNotNull);
      await live(rate: 0);
      expect(card(), isNull);
      await live();
      await setProfile({'pace_preference': 'slow'});
      expect(card(), isNull);
      await setProfile({'primary_goal': 'build_muscle'});
      expect(card(), isNull);
    });

    test('nobody is asked to eat less while the lifts fall; a card that gives '
        'more stays', () async {
      // 1,500 a day and 0.25 kg a week where 0.4 is planned: 1,775 burned.
      await live(kcal: 1500, rate: -0.25);
      again();
      final less = c.read(burnCandidateProvider)!;
      expect(less.code, ProposalCode.n2);
      expect(less.payload['kcal_after'], lessThan(2124));
      await weaker();
      expect(open(), {ProposalCode.n7});
      // 2,300 a day and 0.7 kg a week: 3,070 burned, a fifth over.
      await live(kcal: 2300, rate: -0.7);
      expect(open(), containsAll([ProposalCode.n2, ProposalCode.n7]));
    });

    test('a change of the target rests it for 28 days, and it rests the '
        'others', () async {
      await weaker();
      answer(ProposalCode.n2, ProposalDecisionKind.accepted, {'value': -5});
      expect(card(), isNull);
      await HiveService.instance.userBox.delete('proposal_decisions');
      ProposalDecisionStore.resetForTests();
      await ProposalDecisionStore.mergeCloudRows(const [],
          expectedOwner: kTestUserId);
      c.invalidate(proposalDecisionsProvider);
      await live(kcal: 2300, rate: -0.7);
      expect(open(), contains(ProposalCode.n2));
      answer(ProposalCode.n7, ProposalDecisionKind.accepted, {'value': 'slow'});
      expect(open(), isEmpty);
      await HiveService.instance.userBox.flush();
    });

    test('signed out, another user, or before the restore: none', () async {
      await weaker();
      expect(card(), isNotNull);
      SyncService.instance
          .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
      expect(card(), isNull);
      expect(c.read(fallenLiftsProvider), (read: false, fell: null));
      for (final t in ['<anon>', _otherUser]) {
        c.read(token.notifier).set(t);
        c.read(authUserIdTokenProvider);
        await c.pump();
        SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
        expect(card(), isNull, reason: t);
        expect(c.read(fallenLiftsProvider), (read: false, fell: null),
            reason: t);
      }
    });

    /// What a new day, or a workout that was stored, tells the providers.
    void newWeek() => c.invalidate(calendarWeekProvider);

    test('the day that ends the rest brings it, with nothing else told',
        () async {
      await weaker();
      onDay(-28);
      answer(ProposalCode.n2, ProposalDecisionKind.accepted, {'value': -5});
      onDay(-1);
      c.listen(paceCandidateProvider, (_, _) {});
      again();
      expect(c.read(paceCandidateProvider), isNull);
      onDay(0);
      newWeek();
      expect(c.read(paceCandidateProvider)?.code, ProposalCode.n7);
    });

    test('a workout stored while the card is watched brings it, and takes the '
        'one that asks for less', () async {
      await live(kcal: 1500, rate: -0.25);
      c.listen(paceCandidateProvider, (_, _) {});
      c.listen(burnCandidateProvider, (_, _) {});
      again();
      expect(c.read(burnCandidateProvider)?.code, ProposalCode.n2);
      expect(c.read(paceCandidateProvider), isNull);
      await weaker();
      newWeek();
      expect(c.read(paceCandidateProvider)?.code, ProposalCode.n7);
      expect(c.read(burnCandidateProvider), isNull);
    });

    test('the way back that lowers the target is held too; one that raises it '
        'is not', () async {
      Future<void> corrected(int pct) async {
        await setProfile();
        final p = profile();
        await HiveService.instance.userBox.put('profile', {
          ...p,
          ...burnCorrectionPatch(p, pct, now: nowWall(), bodyFatCalcDisabled: false)!
              .patch,
        });
      }

      // 1,900 a day and 0.25 kg a week: 2,175 burned. From 10% over the formula
      // the way back lowers the target.
      Future<void> over() async {
        await live(kcal: 1900, rate: -0.25);
        await corrected(10);
        again();
      }

      // 2,100 a day and 0.7 kg a week: 2,870. From 10% under it, it raises it.
      Future<void> under() async {
        await live(kcal: 2100, rate: -0.7);
        await corrected(-10);
        again();
      }

      (ProposalCode, bool)? card() => switch (c.read(burnCandidateProvider)) {
            null => null,
            final p => (
                p.code,
                (p.payload['kcal_after'] as int) <
                    (p.payload['kcal_before'] as int)
              ),
          };
      await over();
      expect(card(), (ProposalCode.n5, true));
      await under();
      expect(card(), (ProposalCode.n5, false));
      await weaker();
      await under();
      expect(card(), (ProposalCode.n5, false));
      await over();
      expect(card(), isNull);
    });

    test('a log that cannot be read asks nobody to eat less', () async {
      await live(kcal: 1500, rate: -0.25);
      final broken = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
        fallenLiftsProvider.overrideWithValue((read: false, fell: null)),
      ]);
      addTearDown(broken.dispose);
      expect(c.read(burnCandidateProvider)?.code, ProposalCode.n2);
      expect(broken.read(burnCandidateProvider), isNull);
      expect(broken.read(paceCandidateProvider), isNull);
      await HiveService.instance.workoutBox.close();
      again();
      expect(c.read(fallenLiftsProvider), (read: false, fell: null));
    });

    test('a pace or a target changed by hand rests it for 28 days', () async {
      await weaker();
      Future<void> history(List<(int, int)> entries) =>
          HiveService.instance.userBox.put('target_history', [
            for (final (day, kcal) in entries)
              {
                'from': key(day),
                'calories': kcal,
                'protein': 148,
                'carbs': 200,
                'fat': 60,
                'strategy': 'balanced',
                'at_ms': 0,
              },
          ]);
      await history([(-50, 1904), (-27, 2124)]);
      expect(card(), isNull, reason: 'a day too early');
      await history([(-50, 1904), (-28, 2124)]);
      expect(card(), isNotNull);
      await history([(-50, 2344), (-3, 2124)]);
      expect(card(), isNull, reason: 'faster, by hand');
      await history([(-50, 2200), (-20, 2150), (-3, 2124)]);
      expect(card(), isNotNull, reason: 'the weight moves it that much');
      await history([(-10, 2124)]);
      expect(card(), isNotNull, reason: 'the first one known');
      await history([(-50, 2124), (-20, 2344), (-3, 2124)]);
      expect(card(), isNull, reason: 'there and back');
      // 80 kg today: 80 kcal is the bar.
      await history([(-50, 2044), (-3, 2124)]);
      expect(card(), isNull);
      await history([(-50, 2045), (-3, 2124)]);
      expect(card(), isNotNull);
      await HiveService.instance.configBox.put('disable_target_history', true);
      expect(card(), isNull, reason: 'nobody can say that nothing was moved');
    });

    test('with the body fat taken out of the targets by its switch, out of the '
        'step too', () async {
      await weaker();
      await HiveService.instance.configBox.put('disable_bodyfat_calc', true);
      await setProfile({'body_fat_percent': 12.0});
      final p = profile();
      final without = recomputeDerivedTargets(
          {...p, 'pace_preference': 'slow'},
          now: nowWall(), bodyFatCalcDisabled: true)!['daily_calories'];
      final using = recomputeDerivedTargets(
          {...p, 'pace_preference': 'slow'},
          now: nowWall(), bodyFatCalcDisabled: false)!['daily_calories'];
      expect(without, isNot(using));
      expect(card()!.payload['kcal_after'], without);
    });

    test('the numbers stand on the weight the stored targets stand on',
        () async {
      await weaker();
      await HiveService.instance.userBox
          .put('profile', {...profile(), 'current_weight_kg': 78.0});
      expect(card()!.payload['kcal_after'], 2344);
    });

    // ── The tap ──

    Future<void> pump(WidgetTester tester, {int limit = 1}) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      again();
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ProposalCards(limit: limit)),
          ),
        ),
      ));
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(done(), isTrue);
      var quiet = false;
      for (var i = 0; i < 100 && !quiet; i++) {
        await tester.pump();
        quiet = await tester.runAsync(() => HiveService.instance.userBox
                .flush()
                .then((_) => true)
                .timeout(const Duration(milliseconds: 100),
                    onTimeout: () => false)) ??
            false;
      }
      expect(quiet, isTrue);
      await tester.pump(const Duration(milliseconds: 750));
    }

    final full = find.byKey(const Key('proposal_full'));

    testWidgets('one tap: the pace and the targets stored, Nutrition on the new '
        'one, recorded, said, no paywall', (tester) async {
      await tester.runAsync(weaker);
      await pump(tester);
      expect(find.text('GO SLOWER'), findsOneWidget);
      expect(c.read(macroTargetsProvider)['calories'], 2124);
      final before = profile();
      await tester.tap(full);
      await settle(tester, () => log().isNotEmpty);
      final after = profile();
      expect((after['pace_preference'], after['daily_calories']),
          ('slow', 2344));
      final edited = recomputeDerivedTargets(
          {...before, 'pace_preference': 'slow'}, now: nowWall())!;
      for (final k in correctedTargetKeys) {
        expect(after[k], edited[k], reason: k);
      }
      expect(after['full_name'], 'keep me');
      expect(c.read(macroTargetsProvider)['calories'], 2344);
      expect((log().single.code, log().single.kind, log().single.payload['value']),
          (ProposalCode.n7, ProposalDecisionKind.accepted, 'slow'));
      expect(find.byType(PaywallSheet), findsNothing);
      expect(
          find.text('Your pace is Slow now. Your target is now 2,344 kcal a '
              'day. You can change it in Edit Profile.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('proposal_n7')), findsNothing);
    });

    testWidgets('the pace changed since the card was drawn: said, nothing stored',
        (tester) async {
      await tester.runAsync(weaker);
      await pump(tester);
      await tester.runAsync(() => setProfile({'pace_preference': 'aggressive'}));
      await tester.tap(full);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(seconds: 1));
      expect(log(), isEmpty);
      expect((profile()['pace_preference'], profile()['daily_calories']),
          ('aggressive', 1904));
      expect(find.text(ProposalCopy.calorieChanged), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('another account by the time of the write: its profile stays',
        (tester) async {
      await tester.runAsync(weaker);
      final late = _WaitsFirst();
      c.dispose();
      c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
        userProfileProvider.overrideWith(() => late),
      ]);
      await pump(tester);
      await tester.tap(full);
      // To an account with the same profile.
      final mine = profile();
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(_otherUser);
        HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
        await HiveService.instance.userBox.put('profile', mine);
      });
      late.go.complete();
      await tester.pump();
      await tester.pump();
      expect((late.wrote, HiveUserSession.currentOwnerFullId),
          (false, _otherUser));
      expect((profile()['pace_preference'], profile()['daily_calories']),
          ('balanced', 2124));
      expect(log(), isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('two cards that ask for another target: a second tap while the '
        'first is stored does nothing', (tester) async {
      await tester.runAsync(() async {
        await live(kcal: 2300, rate: -0.7);
        await weaker();
      });
      await pump(tester, limit: 3);
      expect(full, findsNWidgets(2));
      await tester.tap(full.at(0));
      await tester.tap(full.at(1));
      await settle(tester, () => log().isNotEmpty);
      expect(log(), hasLength(1));
      expect(log().single.code, ProposalCode.n2);
      expect(profile()['pace_preference'], 'balanced');
      expect(full, findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('stored, but its record did not follow: said and shown all the '
        'same', (tester) async {
      await tester.runAsync(weaker);
      c.dispose();
      c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
        proposalDecisionsProvider.overrideWith(_NoRecord.new),
      ]);
      await pump(tester);
      expect(c.read(macroTargetsProvider)['calories'], 2124);
      await tester.tap(full);
      await settle(tester, () => profile()['pace_preference'] == 'slow');
      expect(log(), isEmpty);
      expect(c.read(macroTargetsProvider)['calories'], 2344);
      expect(find.textContaining('Your pace is Slow now.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the switch of the body fat counts at the tap too',
        (tester) async {
      late Object? without;
      await tester.runAsync(() async {
        await weaker();
        await HiveService.instance.configBox.put('disable_bodyfat_calc', true);
        await setProfile({'body_fat_percent': 12.0});
        without = recomputeDerivedTargets(
            {...profile(), 'pace_preference': 'slow'},
            now: nowWall(), bodyFatCalcDisabled: true)!['daily_calories'];
      });
      await pump(tester);
      await tester.tap(full);
      await settle(tester, () => log().isNotEmpty);
      expect(profile()['daily_calories'], without);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a write that fails: said, not recorded, the pace as it was',
        (tester) async {
      await tester.runAsync(weaker);
      await pump(tester);
      ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk');
      await tester.tap(full);
      await settle(tester,
          () => find.text(ProposalCopy.n7NotSaved).evaluate().isNotEmpty);
      expect(log(), isEmpty);
      expect(profile()['pace_preference'], 'balanced');
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
