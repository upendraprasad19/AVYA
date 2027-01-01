// AS4a-4 (plan docs/plans/athlete-state-as4a4-burn-cards.md): from stored food
// days and weigh-ins to the calorie card, the tap, the target the app then uses,
// the line in the Captain's Log and both ways back. Numbers by hand.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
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
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/profile/providers/daily_burn_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/burn_correction.dart';
import 'package:icanbefitter/features/profile/services/burn_proposal.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/burn_correction_line.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/captains_log_fixture.dart' show mealRow;
import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';
const _basis = 'desk_job|moderate|mifflin';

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
                    code: ProposalCode.n2,
                    key: 'k',
                    reason: 'r',
                    fullChange: 'c',
                    note: 'n'),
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
    final token = NotifierProvider<_Token, String>(_Token.new);
    // Monday 4 January 2027, noon IST: day 0.
    final start = DateTime.utc(2027, 1, 4, 6, 30);
    void onDay(int day) => setTestClockTo(start.add(Duration(days: day)));
    String key(int day) => dayKeyOf(DateTime.utc(2027, 1, 4 + day));
    Map<String, dynamic> profile() => Map<String, dynamic>.from(
        HiveService.instance.userBox.get('profile') as Map);

    /// The stored profile with [more], its targets worked out as an edit does.
    /// A man of 26, 80 kg, 175 cm, desk job, 4 days: 1719 * 1.55 - 100 =
    /// 2564.45. A Cut at the balanced pace is 440 less: 2,124, 0.4 kg a week.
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
          {...p, ...?recomputeDerivedTargets(p, now: nowWall())});
    }

    /// Every day from [from] to [to]: two meals of [kcal] together and a
    /// weigh-in, [kg] on day [to], going [rate] kg a week.
    Future<void> live(int from, int to,
        {double kcal = 2100, double kg = 80, double rate = 0}) async {
      await HiveService.instance.nutritionBox.putAll({
        for (var d = from; d <= to; d++) ...{
          'nlog_l_$d': mealRow(key(d), 'lunch', ['Rice'], kcal: kcal / 2),
          'nlog_d_$d': mealRow(key(d), 'dinner', ['Roti'], kcal: kcal / 2),
        },
      });
      await HiveService.instance.healthBox.putAll({
        for (var d = from; d <= to; d++)
          'weight_${key(d)}': {
            'type': 'weight_log',
            'date': key(d),
            'weight_kg': kg - (to - d) * rate / 7,
          },
      });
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
      await live(-60, 0);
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

    /// Reads the logs, the profile and the day again.
    void again() => c
      ..invalidate(userProfileProvider)
      ..invalidate(weightHistoryProvider)
      ..invalidate(dailyNutritionProvider)
      ..invalidate(nutritionHistoryProvider)
      ..invalidate(burnCandidateProvider);

    Proposal? raised() {
      again();
      return c.read(burnCandidateProvider);
    }

    Proposal? open() {
      again();
      c.invalidate(proposalsProvider);
      return c
          .read(proposalsProvider)
          .where((p) => p.code == ProposalCode.n2 || p.code == ProposalCode.n5)
          .firstOrNull;
    }

    /// The ask for food in the log, as the card's list has it.
    Proposal? ask() {
      again();
      c.invalidate(proposalsProvider);
      return c
          .read(proposalsProvider)
          .where((p) => p.code == ProposalCode.n6)
          .firstOrNull;
    }

    Future<void> pro(bool on) async {
      await MigratedKey.write('isPro', on);
      c.invalidate(subscriptionInfoProvider);
    }

    List<ProposalDecision> log() => c.read(proposalDecisionsProvider);

    /// The pair and the calories stored now.
    (Object?, Object?, Object?) stored() {
      final p = profile();
      return (
        p['burn_correction_pct'],
        p['burn_correction_basis'],
        p['daily_calories'],
      );
    }

    /// An accepted correction of [pct], written by its one door and logged.
    Future<void> accept(int pct,
        {ProposalCode code = ProposalCode.n2, bool logged = true}) async {
      final was = profile();
      final r = await c
          .read(userProfileProvider.notifier)
          .setBurnCorrection(pct, stillOwner: () => true);
      if (!logged) return;
      expect(
          c.read(proposalDecisionsProvider.notifier).decide(
              code, '${code.name}:k', ProposalDecisionKind.accepted,
              variant: ProposalVariant.full,
              payload: {
                'value': pct,
                'basis': r.change!.patch['burn_correction_basis'],
                'was_pct': was['burn_correction_pct'] ?? 0,
                'was_basis': was['burn_correction_basis'],
              }),
          isTrue);
      await HiveService.instance.userBox.flush();
    }

    // ── The card ──

    test('eight weeks at 2,100 and a steady weight: the card, its words and '
        'what an accept will store', () async {
      final p = open()!;
      expect(p.code, ProposalCode.n2);
      expect(p.key, 'n2:2027-01-04:-10');
      expect(
          p.reason,
          'Over the last 8 weeks your weight came out higher than planned. By '
          'your logs it holds at about 2,100 kcal a day; your target assumes '
          '2,550.');
      // 2308.005 - 440 and 2436.2275 - 440.
      expect(p.fullChange, '1,868 kcal a day (now 2,124)');
      expect(p.gentleChange, '1,996 kcal a day (now 2,124)');
      expect(
          p.note,
          'Your goal and pace settings stay. Carbs and fat follow; a saved diet '
          'plan stays as it is. Not for pregnancy or breastfeeding, or if a doctor '
          'set your food. Your first one is free.');
      expect(p.askLabel, isNull);
      expect(p.payload, {
        'value': -10,
        'basis': _basis,
        'was_pct': 0,
        'was_basis': null,
        'kcal_before': 2124,
        'kcal_after': 1868,
        'why': 'logs',
        'window_days': 56,
      });
      expect(p.gentlePayload, {...p.payload, 'value': -5, 'kcal_after': 1996});
      await pro(true);
      expect(open()!.note, isNot(contains('free')));
    });

    test('losing faster than planned on more food than the formula says: more, '
        'and no word about pregnancy', () async {
      // 2,100 and 0.8 kg a week: 2,980 a day, 16% over.
      await live(-60, 0, rate: -0.8);
      final p = open()!;
      expect(p.payload['value'], 10);
      expect(
          p.reason,
          'Over the last 8 weeks your weight came out lower than planned. By '
          'your logs it holds at about 3,000 kcal a day; your target assumes '
          '2,550.');
      expect(p.note, isNot(contains('pregnancy')));
    });

    test('a woman who holds her weight on less than the app plans: no number',
        () async {
      await setProfile({
        'gender': 'female',
        'current_weight_kg': 60.0,
        'height_cm': 160.0,
        'target_weight_kg': 55.0,
        'days_per_week': 3,
        'primary_goal': 'general_fitness',
      });
      // 1259 * 1.375 - 100 = 1631; 1,210 eaten, 0.05 kg a week up: 1,155.
      await live(-60, 0, kcal: 1210, kg: 60, rate: 0.05);
      expect(raised(), isNull, reason: 'as planned within a tenth of a kilo');
      await live(-60, 0, kcal: 1340, kg: 60, rate: 0.15);
      expect(
          raised()!.reason,
          'Over the last 8 weeks your weight came out higher than planned. By '
          'your logs it holds on less than the 1,650 kcal a day your target '
          'assumes.');
    });

    test('the last four weeks say another thing than the eight: none', () async {
      // Half the food of an eight-week reading at 1,800, half at 2,500: the
      // whole says under 2,200, the last weeks say what the formula says.
      await live(-60, -29, kcal: 1800);
      await live(-28, 0, kcal: 2500);
      expect(raised(), isNull);
      final v = c.read(dailyBurnProvider)!;
      expect((v.reading.windowDays, v.lastWeeks?.windowDays), (56, 28));
      expect(v.reading.kcal, inInclusiveRange(2050, 2250));
      expect(v.lastWeeks!.kcal, moreOrLessEquals(2500, epsilon: 5));
      BurnProposal? without(DailyBurn? lastWeeks) => burnProposalOf(profile(),
          reading: v.reading,
          lastWeeks: lastWeeks,
          kg: 80,
          floorKcal: v.floorKcal,
          now: nowWall(),
          bodyFatCalcDisabled: false);
      expect(without(null)?.code, ProposalCode.n2, reason: 'they decide it');
      expect(without(v.lastWeeks), isNull);
    });

    test('a reading of the last four weeks itself: no second look at them',
        () async {
      await HiveService.instance.nutritionBox.clear();
      await HiveService.instance.healthBox.clear();
      await live(-19, 0);
      final v = c.read(dailyBurnProvider)!;
      expect((v.reading.state, v.reading.windowDays, v.lastWeeks),
          (DailyBurnState.known, 28, null));
    });

    test('weekends left out of the log: none, though the days in between say '
        'less', () async {
      await HiveService.instance.nutritionBox.deleteAll([
        for (var d = -60; d <= 0; d++)
          if (d % 7 >= 5 && d % 28 > 6) ...['nlog_l_$d', 'nlog_d_$d'],
      ]);
      expect(raised(), isNull);
      final r = c.read(dailyBurnProvider)!.reading;
      expect((r.state, r.weekendsThin), (DailyBurnState.known, true));
      expect(r.kcal, moreOrLessEquals(2100, epsilon: 5));
    });

    test('signed out, another user, or before the restore: none', () async {
      expect(open(), isNotNull);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(raised(), isNull);
      SyncService.instance
          .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
      expect(raised(), isNull, reason: 'food or weigh-ins did not come back (OI-744)');
      for (final t in ['<anon>', _other]) {
        c.read(token.notifier).set(t);
        c.read(authUserIdTokenProvider);
        await c.pump();
        // A change of user takes the marker of the restore away.
        SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
        expect(raised(), isNull, reason: t);
      }
      c.read(token.notifier).set(kTestUserId);
      c.read(authUserIdTokenProvider);
      await c.pump();
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      expect(raised(), isNotNull);
    });

    test('there with nothing stored in configBox; none before the answers of '
        'the cloud are read', () async {
      await HiveService.instance.configBox.clear();
      expect(open(), isNotNull);
      await HiveService.instance.userBox.delete('proposal_decisions');
      ProposalDecisionStore.resetForTests();
      expect(open(), isNull, reason: 'a declined one must not flash up');
    });

    test('the first is free, the next is PRO; a second phone knows', () async {
      await accept(-5);
      onDay(28);
      await live(1, 28);
      expect(raised()!.code, ProposalCode.n2);
      expect(open(), isNull);
      await pro(true);
      expect(open()!.payload,
          containsPair('was_pct', -5));
      expect(open()!.payload, containsPair('was_basis', _basis));
      await pro(false);
      expect(open(), isNull);
    });

    test('the free change used and taken back: no card, no ask, and the logs '
        'are not read for one; PRO brings the card', () async {
      await accept(-5);
      await accept(0, logged: false);
      onDay(28);
      await live(1, 28);
      expect(raised(), isNull);
      expect(c.exists(nutritionHistoryProvider), isFalse);
      await pro(true);
      expect(raised()!.code, ProposalCode.n2);
      expect(c.exists(nutritionHistoryProvider), isTrue);
    });

    test('then a correction arrives from another phone: the logs are read '
        'again, with nothing else to wake the card', () async {
      await accept(-5);
      await accept(0, logged: false);
      onDay(28);
      await live(1, 28);
      final sub = c.listen(burnCandidateProvider, (_, _) {});
      addTearDown(sub.close);
      expect(sub.read(), isNull);
      expect(c.exists(nutritionHistoryProvider), isFalse);
      await accept(-10, logged: false);
      sub.read();
      expect(c.exists(nutritionHistoryProvider), isTrue);
    });

    test('a step rests for 28 days, then speaks again; "too much" brings the '
        'half alone', () async {
      await pro(true);
      await accept(-5);
      await live(1, 40);
      onDay(27);
      expect(raised(), isNull);
      onDay(28);
      final p = open()!;
      // -5 and the most of one card is held at the most of all cards.
      expect(p.payload['value'], -10);
      expect(p.gentlePayload!['value'], -8);
      c.read(proposalDecisionsProvider.notifier)
          .decide(p.code, p.key, ProposalDecisionKind.tooMuch);
      expect(open(), isNull);
      onDay(56);
      await live(41, 56);
      final half = open()!;
      expect(half.payload['value'], -8);
      expect(half.gentleChange, isNull);
      expect(half.askLabel, startsWith('SET 1,9'));
    });

    test('back toward the formula: 14 days after the step, for everyone',
        () async {
      await accept(-10);
      // From the accept on 2,100 a day and 0.8 kg a week lost; what was before
      // it is taken out, as a goal set that day does.
      await HiveService.instance.nutritionBox.clear();
      await HiveService.instance.healthBox.clear();
      await live(-45, 14, rate: -0.8, kg: 78);
      onDay(13);
      expect(raised(), isNull);
      onDay(14);
      final p = open()!;
      expect(p.code, ProposalCode.n5);
      expect(p.payload['value'], 0);
      expect(p.payload['was_pct'], -10);
      expect(p.askLabel, 'SET 2,124 KCAL');
      expect(p.gentleChange, isNull);
      expect(p.note, isNot(contains('free')));
    });

    test('underweight by now, on a target under the formula: back to it, '
        'whatever the logs say', () async {
      await accept(-10);
      onDay(14);
      // 175 cm: 18.5 is 56.66 kg. A synced weigh-in, the profile still says 80.
      await live(-60, 14, kg: 56);
      final p = open()!;
      expect(p.code, ProposalCode.n5);
      expect(p.key, 'n5:2027-01-18:0');
      expect(
          p.reason,
          'Your calorie target stands under the formula. The app asks that only '
          'of adults whose weight, and target weight, are not low for their '
          'height.');
      expect(c.read(dailyBurnProvider), isNull, reason: 'no number for them');
    });

    test('a throw hides this card only, and is reported', () async {
      final reported = <String>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => reported.add(reason);
      addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
      final broken = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
        dailyBurnProvider.overrideWith((ref) => throw StateError('no logs')),
        usualFoodsCandidateProvider.overrideWithValue(const Proposal(
            code: ProposalCode.n4, key: 'n4', reason: 'r', fullChange: 'f')),
      ]);
      addTearDown(broken.dispose);
      expect(broken.read(burnCandidateProvider), isNull);
      expect(reported, contains('burn_candidate'));
      expect([for (final p in broken.read(proposalCandidatesProvider)) p.code],
          [ProposalCode.n4], reason: 'the others still come');
    });

    // ── The ask for food in the log (AS4a-5) ──

    /// Weigh-ins every day as before; food at two meals only on [days].
    Future<void> foodOn(Iterable<int> days, {double kcal = 2100}) async {
      await HiveService.instance.nutritionBox.clear();
      await HiveService.instance.nutritionBox.putAll({
        for (final d in days) ...{
          'nlog_l_$d': mealRow(key(d), 'lunch', ['Rice'], kcal: kcal / 2),
          'nlog_d_$d': mealRow(key(d), 'dinner', ['Roti'], kcal: kcal / 2),
        },
      });
    }

    /// Sundays: day 0 is a Monday.
    Iterable<int> sundays(int from, int to) =>
        [for (var d = from; d <= to; d++) if (d % 7 == 6) d];

    test('a weight that stands still and food on Sundays alone: the ask, for '
        'free and PRO', () async {
      await foodOn(sundays(-60, 0));
      expect(c.read(goalForecastProvider)!.forecast.kind, ForecastKind.notMoving);
      final burn = c.read(dailyBurnProvider)!;
      expect((burn.reading.kcal, burn.reading.windowDays, burn.lastWeeks),
          (null, 56, null), reason: 'no number, so nothing to compare it with');
      final p = raised()!;
      expect((p.code, p.key), (ProposalCode.n6, 'n6'));
      expect(
          p.reason,
          'Your weight has not moved toward your goal lately, and your food log '
          'cannot show why yet.');
      expect(p.fullChange, contains('on 3 days a week'));
      expect(p.fullChange, contains('about 5 weeks'));
      expect(p.askLabel, 'LOG 3 DAYS A WEEK');
      expect(p.note, 'Nothing in your plan changes.');
      expect(p.gentleChange, isNull);
      expect(p.payload, isEmpty);
      expect(ask(), isNotNull);
      await pro(true);
      expect(ask(), isNotNull);
    });

    test('the same at 900 kcal on those days: nothing is suggested', () async {
      await foodOn(sundays(-60, 0), kcal: 900);
      again();
      expect(c.read(dailyBurnProvider)!.tooLow, isTrue);
      expect(raised(), isNull);
    });

    test('someone gaining who does not gain is asked too; a weight that moves '
        'is not', () async {
      await foodOn(sundays(-60, 0));
      await setProfile(
          {'primary_goal': 'build_muscle', 'target_weight_kg': 86.0});
      expect(raised()?.code, ProposalCode.n6);
      await setProfile();
      expect(raised()?.code, ProposalCode.n6);
      await HiveService.instance.healthBox.clear();
      await live(-60, 0, rate: -0.4);
      await foodOn(sundays(-60, 0));
      expect(raised(), isNull);
    });

    test('whoever logs three days a week by now is not asked, and a meal that '
        'changes no answer builds nothing again', () async {
      // Sunday, Tuesday and Thursday of the last two weeks.
      await foodOn([...sundays(-60, 0), -4, -6, -11, -13]);
      expect(raised(), isNull);
      await foodOn([...sundays(-60, 0), -4, -6, -11]);
      expect(raised()?.code, ProposalCode.n6);
      var built = 0;
      final sub = c.listen(burnCandidateProvider, (_, _) => built++);
      addTearDown(sub.close);
      await HiveService.instance.nutritionBox.put(
          'nlog_x', mealRow(key(-3), 'lunch', ['Rice'], kcal: 500));
      c
        ..invalidate(dailyNutritionProvider)
        ..invalidate(nutritionHistoryProvider);
      expect(c.read(burnCandidateProvider)?.code, ProposalCode.n6);
      expect(built, 0);
      await foodOn([...sundays(-60, 0), -4, -6, -11, -13]);
      c
        ..invalidate(dailyNutritionProvider)
        ..invalidate(nutritionHistoryProvider);
      expect(c.read(burnCandidateProvider), isNull);
      await c.pump();
      expect(built, 1);
    });

    test('not in the 28 days after a new target, nor once the free correction '
        'is used without PRO', () async {
      await pro(true);
      await accept(-5);
      Future<void> thin(int day) async {
        onDay(day);
        await live(1, day);
        await foodOn(sundays(-60, day));
      }

      // The way back may speak after 14 days; the ask may not either way.
      for (final day in [13, 14, 27]) {
        await thin(day);
        expect(raised(), isNull, reason: 'day $day');
      }
      await thin(28);
      expect(raised()?.code, ProposalCode.n6);
      await pro(false);
      expect(raised(), isNull);
    });

    test('no burn is shown, signed out, before the restore: none', () async {
      await foodOn(sundays(-60, 0));
      expect(raised()?.code, ProposalCode.n6);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(raised(), isNull);
      for (final t in ['<anon>', _other]) {
        c.read(token.notifier).set(t);
        c.read(authUserIdTokenProvider);
        await c.pump();
        // A change of user takes the marker of the restore away.
        SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
        expect(raised(), isNull, reason: t);
      }
      c.read(token.notifier).set(kTestUserId);
      c.read(authUserIdTokenProvider);
      await c.pump();
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      expect(raised(), isNotNull);
      await setProfile({'date_of_birth': '2010-01-05'});
      expect(raised(), isNull, reason: 'a user of 16');
      await setProfile();
      expect(raised()?.code, ProposalCode.n6);
    });

    test('an answer holds it 14 days, "stop" until it is turned on', () async {
      await foodOn(sundays(-60, 40));
      await HiveService.instance.healthBox.clear();
      await HiveService.instance.healthBox.putAll({
        for (var d = -60; d <= 40; d++)
          'weight_${key(d)}': {
            'type': 'weight_log',
            'date': key(d),
            'weight_kg': 80.0,
          },
      });
      void answer(ProposalDecisionKind kind) => c
          .read(proposalDecisionsProvider.notifier)
          .decide(ProposalCode.n6, 'n6', kind);
      answer(ProposalDecisionKind.notNow);
      onDay(13);
      expect(ask(), isNull);
      onDay(14);
      expect(ask(), isNotNull);
      answer(ProposalDecisionKind.stop);
      onDay(35);
      expect(ask(), isNull);
      answer(ProposalDecisionKind.resume);
      expect(ask(), isNotNull);
      await HiveService.instance.userBox.flush();
    });

    // ── The tap ──

    Future<void> pump(WidgetTester tester, List<Widget> children) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
    final gentle = find.byKey(const Key('proposal_gentle'));
    final line = find.byKey(const Key('burn_correction_line'));
    final formula = find.byKey(const Key('burn_correction_formula'));
    final sure = find.byKey(const Key('burn_correction_sure'));
    final card = find.byKey(const ValueKey('proposal_n2'));
    const one = [ProposalCards(limit: 1), BurnCorrectionLine()];
    const two = [ProposalCards(limit: 1), ProposalCards(limit: 1)];

    testWidgets('a free user\'s first tap on Full: no gate, stored, used by '
        'Nutrition, recorded, and said', (tester) async {
      await pump(tester, one);
      expect(line, findsNothing);
      expect(c.read(macroTargetsProvider)['calories'], 2124);
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await tester.tap(full);
      await tester.pump();
      expect(find.text(ProposalCopy.saving), findsOneWidget);
      expect(log(), isEmpty, reason: 'recorded only once stored');
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(tester, () => log().isNotEmpty);
      expect(find.byType(PaywallSheet), findsNothing);
      expect(stored(), (-10, _basis, 1868));
      expect(profile()['full_name'], 'keep me');
      expect(c.read(macroTargetsProvider)['calories'], 1868);
      expect(log().single.kind, ProposalDecisionKind.accepted);
      expect(log().single.variant, ProposalVariant.full);
      expect(log().single.payload['value'], -10);
      expect(log().single.payload['kcal_after'], 1868);
      expect(
          find.text('Your target is now 1,868 kcal a day. The way back is in '
              'the Captain\'s Log.'),
          findsOneWidget);
      expect(card, findsNothing);
      expect(
          tester.widget<Text>(line).data,
          'Your calorie target follows your own logs: it is made for a burn '
          '10% under the formula.');
    });

    testWidgets('the ask: recorded, no gate, nothing of the profile written, '
        'and the line says where the days are counted', (tester) async {
      await tester.runAsync(() => foodOn(sundays(-60, 0)));
      again();
      await pump(tester, one);
      final before = profile();
      expect(find.text('LOG 3 DAYS A WEEK'), findsOneWidget);
      expect(gentle, findsNothing);
      await tester.tap(full);
      await settle(tester, () => log().isNotEmpty);
      expect((log().single.code, log().single.kind),
          (ProposalCode.n6, ProposalDecisionKind.accepted));
      expect(log().single.payload, isEmpty);
      expect(profile(), before);
      expect(
          find.text("Noted. Your Captain's Log counts the days, under What's "
              'coming.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('proposal_n6')), findsNothing);
      expect(find.byType(PaywallSheet), findsNothing);
    });

    testWidgets('Gentle stores and records the half', (tester) async {
      await pump(tester, one);
      await tester.tap(gentle);
      await settle(tester, () => log().isNotEmpty);
      expect(stored(), (-5, _basis, 1996));
      expect(log().single.variant, ProposalVariant.gentle);
      expect(log().single.payload['value'], -5);
      expect(log().single.payload['kcal_after'], 1996);
    });

    testWidgets('N5 writes without a gate, for a user who used the free one',
        (tester) async {
      await tester.runAsync(() async {
        await accept(10);
        onDay(14);
        await live(1, 14);
      });
      again();
      await pump(tester, one);
      expect(find.text('SET 2,124 KCAL'), findsOneWidget);
      await tester.tap(full);
      await settle(tester, () => log().length == 2);
      expect(stored().$1, 0);
      expect(stored().$3, 2124);
      expect(log().last.code, ProposalCode.n5);
      expect(find.text('Your target is now 2,124 kcal a day.'), findsOneWidget,
          reason: 'on the formula there is no way back to speak of');
      expect(line, findsNothing);
      expect(find.byType(PaywallSheet), findsNothing);
    });

    testWidgets('the second N2 when PRO ran out after the card was drawn: the '
        'paywall, and nothing changes', (tester) async {
      await tester.runAsync(() async {
        await accept(-5);
        onDay(28);
        await live(1, 28);
        await pro(true);
      });
      again();
      await pump(tester, one);
      await tester.runAsync(() => MigratedKey.write('isPro', false));
      await tester.tap(full);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PaywallSheet), findsOneWidget);
      expect(log(), hasLength(1));
      expect(stored().$1, -5);
      await tester.runAsync(() => MigratedKey.write('isPro', true));
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(full);
      await settle(tester, () => log().length == 2);
      expect(stored().$1, -10);
    });

    testWidgets('the card in both places: one accept', (tester) async {
      await pump(tester, two);
      await tester.tap(full.first);
      await tester.tap(full.last);
      await settle(tester, () => log().isNotEmpty);
      expect(log(), hasLength(1));
      expect(stored().$1, -10);
    });

    testWidgets('another correction stored between the card and the tap: said, '
        'nothing recorded', (tester) async {
      await pump(tester, one);
      await tester.runAsync(() => HiveService.instance.userBox.put('profile', {
            ...profile(),
            'burn_correction_pct': 4,
            'burn_correction_basis': _basis,
          }));
      await tester.tap(full);
      await settle(tester,
          () => find.text(ProposalCopy.calorieChanged).evaluate().isNotEmpty);
      expect(stored().$1, 4);
      expect(log(), isEmpty);
    });

    testWidgets('this very correction is stored by now: recorded once',
        (tester) async {
      // By a tap whose record did not follow.
      await pump(tester, one);
      await tester.runAsync(() => accept(-10, logged: false));
      await tester.tap(full);
      await settle(tester, () => log().isNotEmpty);
      expect(log(), hasLength(1));
      expect(stored(), (-10, _basis, 1868));
    });

    for (final (basis, records) in [
      (_basis, 1),
      ('active_job|moderate|mifflin', 2), // the same percent of another answer
    ])
    testWidgets('another phone\'s accept of the same arrives during the write: '
        'recorded $records', (tester) async {
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await pump(tester, one);
      await tester.tap(full);
      await tester.pump();
      await tester.runAsync(() async {
        final p = profile();
        await HiveService.instance.userBox.put('profile', {
          ...p,
          ...burnCorrectionPatch(p, -10,
                  now: nowWall(), bodyFatCalcDisabled: false)!
              .patch,
        });
        c.read(proposalDecisionsProvider.notifier).decide(
            ProposalCode.n2, 'n2:theirs', ProposalDecisionKind.accepted,
            payload: {'value': -10, 'basis': basis, 'was_pct': 0});
        await HiveService.instance.userBox.flush();
      });
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(tester,
          () => find.text(ProposalCopy.saving).evaluate().isEmpty);
      expect(log(), hasLength(records));
      expect(log().first.key, 'n2:theirs');
      expect(stored(), (-10, _basis, 1868));
    });

    testWidgets('a write that fails: said, nothing recorded, and it can be '
        'tapped again', (tester) async {
      await pump(tester, one);
      ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk');
      await tester.tap(full);
      await settle(tester,
          () => find.text(ProposalCopy.calorieNotSaved).evaluate().isNotEmpty);
      expect(log(), isEmpty);
      expect(stored(), (null, null, 2124));
      await tester.tap(full);
      await settle(tester, () => log().isNotEmpty);
      expect(stored().$1, -10);
    });

    testWidgets('another user signed in before the write: nothing is written '
        'for either', (tester) async {
      final wrote = Completer<void>();
      final held = ProfileWriteService.instance.debugHoldLockUntil(wrote.future);
      await pump(tester, one);
      await tester.tap(full);
      await tester.pump();
      await tester.runAsync(() async {
        HiveUserSession.debugCurrentUidResolverForTests = () => _other;
        await HiveUserSession.openForUser(_other);
        await HiveService.instance.userBox.put('profile', {'full_name': 'B'});
      });
      wrote.complete();
      await tester.runAsync(() => held);
      await settle(
          tester, () => find.text(ProposalCopy.saving).evaluate().isEmpty);
      await tester.runAsync(() async {
        expect(profile(), {'full_name': 'B'});
        expect(ProposalDecisionStore.ordered(), isEmpty);
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
        await HiveUserSession.openForUser(kTestUserId);
        expect(stored(), (null, null, 2124));
        expect(ProposalDecisionStore.ordered(), isEmpty);
      });
      await tester.pump(const Duration(seconds: 1));
    });

    // ── The way back ──

    testWidgets('USE THE FORMULA: asked with both numbers, stored, recorded, '
        'and no card for 28 days', (tester) async {
      await tester.runAsync(() async {
        await pro(true);
        await accept(-10);
        await live(1, 45);
        onDay(10);
      });
      again();
      // What the Nutrition tab holds by now.
      expect(c.read(macroTargetsProvider)['calories'], 1868);
      await pump(tester, one);
      await tester.tap(formula);
      await tester.pumpAndSettle();
      expect(find.text('Your target goes from 1,868 to 2,124 kcal a day.'),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('burn_correction_keep')));
      await tester.pumpAndSettle();
      expect(stored().$1, -10);
      expect(log(), hasLength(1));
      await tester.tap(formula);
      await tester.pumpAndSettle();
      await tester.tap(sure);
      await settle(tester, () => log().length == 2);
      expect(stored().$1, 0);
      expect(stored().$3, 2124);
      expect(c.read(macroTargetsProvider)['calories'], 2124);
      expect(line, findsNothing);
      expect(find.text('Your target is now 2,124 kcal a day.'), findsOneWidget);
      final back = log().last;
      expect((back.code, back.kind),
          (ProposalCode.n2, ProposalDecisionKind.notNow));
      expect(back.payload, {
        'back': true,
        'was_pct': -10,
        'was_basis': _basis,
      });
      await tester.runAsync(() async {
        onDay(37);
        expect(raised(), isNull);
        onDay(38);
        expect(open()?.code, ProposalCode.n2);
      });
    });

    testWidgets('a way back while another correction came in: said, nothing '
        'changed', (tester) async {
      await tester.runAsync(() => accept(-10));
      await pump(tester, one);
      await tester.tap(formula);
      await tester.pumpAndSettle();
      await tester.runAsync(() => HiveService.instance.userBox
          .put('profile', {...profile(), 'burn_correction_pct': -12}));
      await tester.tap(sure);
      await settle(tester,
          () => find.text(ProposalCopy.calorieChanged).evaluate().isNotEmpty);
      expect(stored().$1, -12);
      expect(log(), hasLength(1));
    });

    testWidgets('the suggestion stopped before: a way back does not start it '
        'again', (tester) async {
      await tester.runAsync(() async {
        await accept(-10);
        c.read(proposalDecisionsProvider.notifier).decide(
            ProposalCode.n2, 'n2:k', ProposalDecisionKind.stop);
        await HiveService.instance.userBox.flush();
      });
      await pump(tester, one);
      await tester.tap(formula);
      await tester.pumpAndSettle();
      await tester.tap(sure);
      await settle(tester, () => log().length == 3);
      expect(log().last.kind, ProposalDecisionKind.stop);
      expect(log().last.payload['back'], true);
      expect(stored().$1, 0);
    });

    testWidgets('at rest after a new job answer: the line stays, with its way '
        'back', (tester) async {
      await tester.runAsync(() async {
        await accept(-5);
        await accept(-10);
        await setProfile({
          ...profile(),
          'lifestyle_activity': 'on_feet',
        });
      });
      again();
      await pump(tester, one);
      expect(card, findsNothing);
      expect(
          tester.widget<Text>(line).data,
          'You changed your job answer, so your calorie target is on the '
          'formula. The 10% learned before counts again if you change it back.');
      await tester.tap(formula);
      await tester.pumpAndSettle();
      expect(find.textContaining('Your target stays at '), findsOneWidget);
      expect(find.textContaining('The 10% learned before is given up.'),
          findsOneWidget);
      await tester.tap(sure);
      await settle(tester, () => log().length == 3);
      expect(stored().$1, 0);
      expect(line, findsNothing);
    });

    testWidgets('the line says the percent in force, not the stored one',
        (tester) async {
      await tester.runAsync(() async {
        await accept(-10);
        // 6 days: 1719 * 1.725 - 100 = 2865; 2308 is 19% under it.
        await setProfile({...profile(), 'days_per_week': 6});
      });
      again();
      await pump(tester, one);
      expect(tester.widget<Text>(line).data, contains('19% under'));
      await settle(tester, () => true);
    });

    testWidgets('an answer of a wrong type: the line says what is stored, and '
        'the way back says that it went wrong', (tester) async {
      final reported = <String>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => reported.add(reason);
      addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
      await tester.runAsync(() async {
        await accept(-10);
        await HiveService.instance.userBox
            .put('profile', {...profile(), 'height_cm': '175'});
      });
      again();
      await pump(tester, one);
      expect(tester.takeException(), isNull);
      expect(tester.widget<Text>(line).data, contains('10% under'));
      await tester.tap(formula);
      await tester.pumpAndSettle();
      expect(find.text(ProposalCopy.calorieNotSaved), findsOneWidget);
      expect(reported, contains('use_the_formula'));
      expect(stored().$1, -10);
      await settle(tester, () => true);
    });
  });
}
