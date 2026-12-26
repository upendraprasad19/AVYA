// AS4b-3 (plan docs/plans/athlete-state-as4b3-protein-meal.md): from meals
// logged through the real write service to the card for the meal short of
// protein, its answer in the decision log, and the plan the real Diet Plan
// screen builds with it. The rule and the generator alone are in
// test/nutrition/protein_meal_test.dart.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/diet_plan_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/nutrition/screens/diet_plan_route.dart';
import 'package:icanbefitter/features/nutrition/screens/diet_plan_screen.dart';
import 'package:icanbefitter/features/nutrition/services/curated_diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_flags.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/usual_foods_for_plan.dart';
import 'package:icanbefitter/features/nutrition/widgets/usual_foods_line.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Before the Hive helper mocks path_provider, so outside the group.
  testWidgets('fonts first', (tester) async {
    Text t(TextStyle s, [FontWeight? w]) =>
        Text('a', style: w == null ? s : s.copyWith(fontWeight: w));
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: [
              ProposalCard(
                proposal: const Proposal(
                  code: ProposalCode.n3,
                  key: 'k',
                  reason: 'r',
                  fullChange: 'c',
                  askLabel: 'PLAN MORE PROTEIN',
                ),
                onDecide: (_, _, _, {variant}) => true,
              ),
              t(AppTypography.h1),
              t(AppTypography.h3),
              t(AppTypography.titleS),
              t(AppTypography.bodyS),
              for (final w in [
                FontWeight.w400,
                FontWeight.w700,
                FontWeight.w800,
                FontWeight.w900,
              ]) ...[
                t(AppTypography.body, w),
                t(AppTypography.bodySm, w),
                t(AppTypography.monoXs, w),
                t(AppTypography.mono, w),
              ],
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
    late Map<String, Map<String, dynamic>> foods;
    final token = NotifierProvider<_Token, String>(_Token.new);
    // Monday 4 January 2027, noon IST: day 0.
    final start = DateTime.utc(2027, 1, 4, 6, 30);
    DateTime at(int day) => start.add(Duration(days: day));
    void onDay(int day) => setTestClockTo(at(day));

    /// One full day (2000 kcal), each meal with its grams of protein, as every
    /// logging door writes it.
    Future<void> eat(int day, Map<String, double> protein) async {
      for (final MapEntry(key: meal, value: grams) in protein.entries) {
        final r = await NutritionWriteService.instance.logMeal(
          date: at(day),
          mealType: meal,
          items: [
            FoodItem(
              name: 'Papad',
              quantityG: 100,
              calories: 2000 / protein.length,
              protein: grams,
              carbs: 10,
              fat: 3,
              fiber: 2,
            ),
          ],
          source: NutritionWriteSource.aiText,
        );
        expect(r.success, isTrue, reason: '${r.errorMessage}');
      }
    }

    Future<void> eatFor(
      int days,
      Map<String, double> protein, {
      int from = 0,
    }) async {
      for (var d = from; d < from + days; d++) {
        await eat(d, protein);
      }
    }

    // A target of 130 g: dinner's share is 32.5 g, breakfast's too.
    const shortDinner = {'breakfast': 30.0, 'lunch': 35.0, 'dinner': 12.0};
    const shortBreakfast = {'breakfast': 9.0, 'lunch': 35.0, 'dinner': 30.0};

    setUpAll(() {
      foods = {
        for (final r
            in (jsonDecode(
                      File('assets/data/food_database.json').readAsStringSync(),
                    )
                    as List)
                .cast<Map<String, dynamic>>())
          r['id'] as String: r,
      };
    });

    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      debugDietPlanSeedOverride = 11;
      debugDietPlanGenerations = 0;
      await HiveService.instance.foodBox.putAll(foods);
      await MigratedKey.write('isPro', true);
      await MigratedKey.write('expiresAt', '2099-01-01T00:00:00.000');
      await ProposalDecisionStore.mergeCloudRows(
        const [],
        expectedOwner: kTestUserId,
      );
      await HiveService.instance.userBox.put('profile', {
        'full_name': 'T',
        'diet_preference': 'non_veg',
        'daily_calories': 2200,
        'protein_grams': 130,
        'carb_grams': 270,
        'carbs_grams': 270,
        'fat_grams': 66,
      });
      onDay(0);
      expect(NutritionRepository.instance.reconcileTargetHistory(), isTrue);
      c = ProviderContainer(
        overrides: [
          authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        ],
      );
    });

    tearDown(() async {
      c.dispose();
      debugDietPlanSeedOverride = null;
      SyncService.pausedForSimulation = false;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      ErrorTelemetry.debugOnRecordNonFatalForTests = null;
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    Proposal? card() {
      c.invalidate(proteinMealCandidateProvider);
      return c.read(proteinMealCandidateProvider);
    }

    List<ProposalDecision> log() => c.read(proposalDecisionsProvider);

    Future<void> answer(String slot, ProposalDecisionKind kind) async {
      expect(
        c
            .read(proposalDecisionsProvider.notifier)
            .decide(ProposalCode.n3, proteinMealKey(slot), kind),
        isTrue,
      );
      await HiveService.instance.userBox.flush();
    }

    /// What the Captain's Log says of the same thing.
    String? logged() {
      c.invalidate(captainsLogProvider);
      final entry = c
          .read(captainsLogProvider)!
          .entries
          .firstWhere((e) => e.kind == CaptainsLogKind.proteinMeal);
      return (entry.reading as ProteinMealReading?)?.sentence;
    }

    Map<String, dynamic> saved(String food, String meal, int protein) => {
      'id': 'diet_plan_1',
      'created_at': '2027-01-01T06:00:00.000',
      'food_type': 'non_veg',
      'diet_strategy': 'balanced',
      'meals': [
        {
          'name': meal,
          'items': [
            {
              'food_id': 'F0001',
              'name': food,
              'serving_desc': '1 bowl',
              'serving_g': 100.0,
              'calories': 300,
              'protein': protein,
              'carbs': 30,
              'fat': 5,
              'category': 'grains',
            },
          ],
        },
      ],
    };

    // ── The card ──

    test(
      'seven full days with a short dinner: the card, its words and its '
      'key; it is one of the open suggestions; the log names the same meal',
      () async {
        await eatFor(7, shortDinner);
        onDay(6);
        expect(card(), isNull, reason: 'today does not count: six days');
        onDay(7);
        final p = card()!;
        expect((p.code, p.key), (ProposalCode.n3, 'n3:dinner'));
        expect(
          p.reason,
          'Over your full days, dinner gives you the least protein: about 12 g '
          'when you eat it.',
        );
        expect(
          p.fullChange,
          'Your next diet plans put more protein at dinner, as far as your '
          'targets and foods allow. A plan you saved stays as it is.',
        );
        expect(p.askLabel, 'PLAN MORE PROTEIN');
        expect(p.gentleChange, isNull);
        expect(p.payload, isEmpty);
        expect([
          for (final o in c.read(proposalsProvider)) o.code,
        ], contains(ProposalCode.n3));
        expect(logged(), startsWith('Dinner is your lowest-protein meal.'));
        onDay(28);
        expect(card(), isNotNull, reason: 'day 0 is 28 days ago');
        onDay(29);
        expect(card(), isNull, reason: 'six days are left in the window');
      },
    );

    test('the log and the card speak of the last 28 days', () async {
      await eatFor(20, shortBreakfast);
      await eatFor(14, shortDinner, from: 40);
      onDay(54);
      expect(card()!.key, 'n3:dinner');
      expect(logged(), startsWith('Dinner is your lowest-protein meal.'));
    });

    test(
      'a saved plan takes it away only with enough protein there, at once',
      () async {
        await eatFor(7, shortDinner);
        onDay(7);
        c.listen(proteinMealCandidateProvider, (_, _) {});
        Proposal? now() => c.read(proteinMealCandidateProvider);
        expect(now(), isNotNull);
        for (final (grams, shown) in [(29, true), (30, false), (12, true)]) {
          await UserRepository.instance.saveDietPlan(
            saved('Old Plan', 'Dinner', grams),
          );
          c.invalidate(dietPlanProvider); // as the Diet Plan screen does
          expect(now() != null, shown, reason: '$grams of 32.5 g');
        }
        await UserRepository.instance.saveDietPlan({
          ...saved('Old Plan', 'Dinner', 60),
          'food_type': 'veg',
        });
        c.invalidate(dietPlanProvider);
        expect(now(), isNotNull, reason: 'the app does not show that plan');
      },
    );

    test('a plan that a restore brings takes it away', () async {
      await eatFor(7, shortDinner);
      onDay(7);
      c.listen(proteinMealCandidateProvider, (_, _) {});
      expect(c.read(proteinMealCandidateProvider), isNotNull);
      expect(c.read(dietPlanProvider), isEmpty);
      // The restore writes the box and tells nobody but its tick.
      await MigratedKey.write('saved_diet_plan', saved('Plan', 'Dinner', 60));
      final tick = SyncService.instance.restoreCompletedTick;
      addTearDown(() => tick.value = 0);
      tick.value++;
      expect(c.read(dietPlanProvider).keys, contains('dinner'));
      expect(c.read(proteinMealCandidateProvider), isNull);
    });

    test('a target raised today counts today, as in the log', () async {
      await HiveService.instance.userBox.put('profile', {
        ...HiveService.instance.userBox.get('profile') as Map,
        'protein_grams': 80,
      });
      expect(NutritionRepository.instance.reconcileTargetHistory(), isTrue);
      await eatFor(7, shortDinner); // 77 g a day: over 90% of 80 g
      onDay(7);
      c.invalidate(macroTargetsProvider);
      expect(card(), isNull);
      await HiveService.instance.userBox.put('profile', {
        ...HiveService.instance.userBox.get('profile') as Map,
        'protein_grams': 130,
      });
      expect(NutritionRepository.instance.reconcileTargetHistory(), isTrue);
      c.invalidate(macroTargetsProvider);
      expect(card()!.key, 'n3:dinner');
      expect(logged(), startsWith('Dinner is your lowest-protein meal.'));
    });

    test('midnight brings it by itself', () async {
      await eatFor(7, shortDinner);
      onDay(6);
      c.listen(proteinMealCandidateProvider, (_, _) {});
      Proposal? now() => c.read(proteinMealCandidateProvider);
      expect(now(), isNull, reason: 'the seventh day is today');
      onDay(7);
      expect(now(), isNull);
      c.invalidate(calendarWeekProvider); // the rollover
      expect(now()?.key, 'n3:dinner');
    });

    test('a new target moves it by itself; a meal of today does not',
        () async {
      await eatFor(7, {'breakfast': 30, 'lunch': 35, 'dinner': 20});
      onDay(6);
      c.listen(proteinMealCandidateProvider, (_, _) {});
      Proposal? now() => c.read(proteinMealCandidateProvider);
      onDay(7);
      c.invalidate(calendarWeekProvider); // the rollover
      expect(now(), isNull, reason: '20 g is over 60% of 32.5 g');
      await eat(7, {'dinner': 1});
      expect(now(), isNull);
      await HiveService.instance.userBox.put('profile', {
        ...HiveService.instance.userBox.get('profile') as Map,
        'protein_grams': 150,
      });
      c.invalidate(macroTargetsProvider);
      expect(now()!.key, 'n3:dinner', reason: '60% of 37.5 g is 22.5 g');
    });

    test('every answer: away for 14 days, on, off for good, back', () async {
      await eatFor(50, shortDinner);
      onDay(7);
      await answer('dinner', ProposalDecisionKind.notNow);
      expect((card(), proteinMealOn(log())), (null, null));
      onDay(20);
      expect(card(), isNull);
      onDay(21);
      expect(card(), isNotNull);
      await answer('dinner', ProposalDecisionKind.accepted);
      expect((card(), proteinMealOn(log())), (null, 'dinner'));
      onDay(36);
      expect(card(), isNull, reason: 'on: nothing to ask');
      await answer('dinner', ProposalDecisionKind.stop);
      expect((card(), proteinMealOn(log())), (null, null));
      await answer('dinner', ProposalDecisionKind.resume);
      expect(proteinMealOn(log()), isNull);
      expect(card(), isNotNull);
    });

    test('another meal becomes the short one: its card comes, and only its '
        'accept replaces the first', () async {
      await eatFor(7, shortDinner);
      await eatFor(28, shortBreakfast, from: 20);
      onDay(7);
      await answer('dinner', ProposalDecisionKind.accepted);
      onDay(48);
      expect(card()!.key, 'n3:breakfast');
      expect(
        card()!.fullChange,
        startsWith('Your next diet plans put more protein at breakfast instead '
            'of dinner, as far as '),
      );
      await answer('breakfast', ProposalDecisionKind.notNow);
      expect((card(), proteinMealForPlan()), (null, 'dinner'));
      await answer('breakfast', ProposalDecisionKind.accepted);
      expect(proteinMealForPlan(), 'breakfast');
    });

    test('not for a free user, signed out, before the restore, or with a '
        'switch off', () async {
      await eatFor(7, shortDinner);
      onDay(7);
      expect(card(), isNotNull);
      await MigratedKey.write('isPro', false);
      c.invalidate(subscriptionInfoProvider);
      expect(card(), isNull);
      await MigratedKey.write('isPro', true);
      c.invalidate(subscriptionInfoProvider);
      expect(card(), isNotNull);
      for (final t in ['<anon>', _other]) {
        c.read(token.notifier).set(t);
        expect(card(), isNull, reason: t);
      }
      c.read(token.notifier).set(kTestUserId);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(card(), isNull);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      // The legacy generator knows no short meal.
      final config = HiveService.instance.configBox;
      await config.put(DietPlanFlags.disableCuratedKey, true);
      expect(card(), isNull);
      await config.delete(DietPlanFlags.disableCuratedKey);
      expect(card(), isNotNull);
      await answer('dinner', ProposalDecisionKind.accepted);
      expect(proteinMealForPlan(), 'dinner');
      await config.put(DietPlanFlags.disableCuratedKey, true);
      expect(proteinMealForPlan(), isNull);
    });

    test('a throw hides this card only, and is reported', () async {
      final reported = <String>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => reported.add(reason);
      await eatFor(7, shortDinner);
      onDay(7);
      expect(card(), isNotNull);
      await HiveService.instance.nutritionBox.close();
      expect(card(), isNull);
      expect(reported, contains('protein_meal_candidate'));
      final withOther = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        usualFoodsCandidateProvider.overrideWithValue(const Proposal(
            code: ProposalCode.n4, key: 'n4', reason: 'r', fullChange: 'f')),
      ]);
      addTearDown(withOther.dispose);
      expect([for (final p in withOther.read(proposalCandidatesProvider)) p.code],
          [ProposalCode.n4], reason: 'the others still come');
    });

    // ── The tap, the screen and the way back ──

    List<String> planned({String? meal, int seed = 11}) => [
      for (final m in CuratedDietPlanGenerator.instance.generate(
        DietPlanInputs(
          calorieTarget: 2200,
          proteinTarget: 130,
          dietPreference: 'non_veg',
          seed: seed,
          proteinMeal: meal,
        ),
      ))
        for (final i in m.items) i.name,
    ];

    /// The food names of the plan on screen.
    void expectPlan(List<String> names) {
      for (final n in names.toSet()) {
        expect(find.text(n), findsWidgets, reason: n);
      }
    }

    /// The plan's list builds what is on screen.
    void tall(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    late GoRouter router;

    /// The cards behind one tab and the Diet Plan's real route behind another,
    /// kept alive as the app's shell does.
    Future<void> pumpApp(WidgetTester tester, {String at = '/'}) async {
      tall(tester);
      router = GoRouter(
        initialLocation: at,
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => shell,
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/',
                    builder: (_, _) => const Scaffold(
                      body: SingleChildScrollView(
                        child: ProposalCards(limit: 1),
                      ),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/nutrition',
                    builder: (_, _) => const Scaffold(body: Text('NUTRITION')),
                    routes: [
                      GoRoute(path: 'diet-plan', builder: dietPlanRoute),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    /// Lets the box finish its writes, or closing it hangs.
    Future<void> settle(WidgetTester tester) async {
      await tester.pumpAndSettle();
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
    }

    Future<void> ready(WidgetTester tester) => tester.runAsync(() async {
      await eatFor(7, shortBreakfast);
      onDay(7);
      await UserRepository.instance.saveDietPlan(
        saved('My Old Khichdi', 'Lunch', 20),
      );
    });

    final button = find.byKey(const Key('proposal_full'));
    final line = find.byKey(const ValueKey('protein_meal_line'));
    final turnOff = find.byKey(const ValueKey('protein_meal_turn_off'));

    testWidgets('both lines after an accept, neither with the legacy '
        'generator: it plans with none of the two', (tester) async {
      final config = HiveService.instance.configBox;
      await tester.runAsync(() async {
        onDay(7);
        c.read(proposalDecisionsProvider.notifier).decide(
            ProposalCode.n4, kUsualFoodsKey, ProposalDecisionKind.accepted);
        await answer('dinner', ProposalDecisionKind.accepted);
      });
      for (final legacy in [false, true]) {
        await tester.runAsync(
            () => config.put(DietPlanFlags.disableCuratedKey, legacy));
        await tester.pumpWidget(UncontrolledProviderScope(
          key: ValueKey(legacy),
          container: c,
          child: const MaterialApp(
            home: Material(
              child: Column(children: [UsualFoodsLine(), ProteinMealLine()]),
            ),
          ),
        ));
        final shown = legacy ? findsNothing : findsOneWidget;
        expect(find.byKey(const ValueKey('usual_foods_line')), shown);
        expect(line, shown);
      }
      await settle(tester);
    });

    testWidgets('one tap: recorded, a new plan for the meal opens, the saved '
        'one stays; the refresh arrow keeps it until TURN OFF', (tester) async {
      await ready(tester);
      // Most plans have a dinner with enough of it as they are; breakfast is
      // what they leave short. A day whose plans differ with the meal.
      final seed = [for (var s = 1; s < 50; s++) s].firstWhere(
        (s) => [s, s + 7919].every(
          (s) =>
              '${planned(meal: 'breakfast', seed: s)}' != '${planned(seed: s)}',
        ),
      );
      debugDietPlanSeedOverride = seed;
      await pumpApp(tester);
      expect(find.text('PLAN MORE PROTEIN'), findsOneWidget);
      await tester.tap(button);
      await settle(tester);
      expect(log().single.kind, ProposalDecisionKind.accepted);
      expect(log().single.key, 'n3:breakfast');
      expect(find.byType(DietPlanScreen), findsOneWidget);
      expect(find.text('My Old Khichdi'), findsNothing);
      expectPlan(planned(meal: 'breakfast', seed: seed));
      expect(
        find.text(
          'A new plan that aims for more protein at breakfast. Save '
          'it to keep it.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(line).data,
        'New plans aim for more protein at breakfast.',
      );
      expect(
        jsonEncode(UserRepository.instance.getSavedDietPlan()),
        contains('My Old Khichdi'),
      );
      await tester.pump(const Duration(seconds: 5)); // the line of the accept
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.refresh));
      await settle(tester);
      expectPlan(planned(meal: 'breakfast', seed: seed + 7919));
      await tester.pump(const Duration(seconds: 5)); // the refresh's own line
      await tester.pumpAndSettle();
      await tester.tap(turnOff);
      await settle(tester);
      expect(line, findsNothing);
      expect(find.text(ProposalCopy.proteinMealOff), findsOneWidget);
      expect(
        (log().last.kind, log().last.key),
        (ProposalDecisionKind.notNow, 'n3:breakfast'),
      );
      expect(c.read(stoppedProposalsProvider), isEmpty);
      await tester.tap(find.byIcon(Icons.refresh));
      await settle(tester);
      expectPlan(planned(seed: seed + 2 * 7919));
    });

    testWidgets('TURN OFF after the user stopped another meal\'s card keeps '
        'that stop', (tester) async {
      await ready(tester);
      await tester.runAsync(() async {
        await answer('dinner', ProposalDecisionKind.accepted);
        await answer('breakfast', ProposalDecisionKind.stop);
      });
      await pumpApp(tester, at: '/nutrition/diet-plan');
      expect(line, findsOneWidget);
      await tester.tap(turnOff);
      await settle(tester);
      expect(line, findsNothing);
      expect(proteinMealOn(log()), isNull);
      expect(
        [for (final d in c.read(stoppedProposalsProvider)) d.code],
        [ProposalCode.n3],
      );
      onDay(40);
      await tester.runAsync(() => eatFor(7, shortDinner, from: 30));
      expect(card(), isNull, reason: 'stopped stays stopped');
    });

    testWidgets('both suggestions on: two lines, one plan with both', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await eatFor(7, shortDinner);
        for (var d = 0; d < 7; d++) {
          for (final n in ['Rice', 'Toor Dal (cooked)', 'Chapati']) {
            await NutritionWriteService.instance.logMeal(
              date: at(d),
              mealType: 'lunch',
              items: [
                FoodItem(
                  name: n,
                  quantityG: 10,
                  calories: 5,
                  protein: 0,
                  carbs: 1,
                  fat: 0,
                  fiber: 0,
                ),
              ],
              source: NutritionWriteSource.aiText,
            );
          }
        }
        onDay(7);
        c
            .read(proposalDecisionsProvider.notifier)
            .decide(
              ProposalCode.n4,
              kUsualFoodsKey,
              ProposalDecisionKind.accepted,
            );
        await answer('dinner', ProposalDecisionKind.accepted);
      });
      await pumpApp(tester, at: '/nutrition/diet-plan');
      expect(line, findsOneWidget);
      expect(find.byKey(const ValueKey('usual_foods_line')), findsOneWidget);
      // Two buttons with one word: a screen reader hears which is which.
      expect(
        [
          for (final name in ['protein_meal', 'usual_foods'])
            tester
                .widget<Text>(find.descendant(
                  of: find.byKey(ValueKey('${name}_turn_off')),
                  matching: find.byType(Text),
                ))
                .semanticsLabel,
        ],
        [
          'TURN OFF: New plans aim for more protein at dinner.',
          'TURN OFF: New plans use foods you eat often.',
        ],
      );
      final plan = c.read(dietPlanRequestProvider);
      final both = [
        for (final m in CuratedDietPlanGenerator.instance.generate(
          DietPlanInputs(
            calorieTarget: 2200,
            proteinTarget: 130,
            dietPreference: 'non_veg',
            seed: 11,
            usualFoods: usualFoodsForPlan(plan.foodType, plan.request),
            proteinMeal: 'dinner',
          ),
        ))
          for (final i in m.items) i.name,
      ];
      expect(both, isNot(planned(meal: 'dinner')));
      expectPlan(both);
      await settle(tester);
    });
  });
}
