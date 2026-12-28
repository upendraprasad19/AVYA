// AS4b-2 (plan docs/plans/athlete-state-as4b2-usual-foods.md): from meals
// logged through the real write service to the card, its answer in the decision
// log, and the plan the real Diet Plan screen builds with it.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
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
import 'package:icanbefitter/features/nutrition/screens/diet_plan_route.dart';
import 'package:icanbefitter/features/nutrition/screens/diet_plan_screen.dart';
import 'package:icanbefitter/features/nutrition/services/curated_diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_address.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_flags.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_generator.dart';
import 'package:icanbefitter/features/nutrition/providers/usual_plan_foods_provider.dart';
import 'package:icanbefitter/features/nutrition/services/usual_foods_for_plan.dart';
import 'package:icanbefitter/features/nutrition/widgets/diet_plan_food_row.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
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

const _balanced = (strategy: DietStrategy.balanced, carbTarget: null);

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
                  code: ProposalCode.n4,
                  key: 'k',
                  reason: 'r',
                  fullChange: 'c',
                  askLabel: 'USE MY FOODS',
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

    /// One meal with [names] on [day], as every logging door writes it.
    Future<void> eat(int day, List<String> names) async {
      final r = await NutritionWriteService.instance.logMeal(
        date: at(day),
        mealType: 'lunch',
        items: [
          for (final n in names)
            FoodItem(
              name: n,
              quantityG: 100,
              calories: 100,
              protein: 5,
              carbs: 10,
              fat: 3,
              fiber: 2,
            ),
        ],
        source: NutritionWriteSource.aiText,
      );
      expect(r.success, isTrue, reason: '${r.errorMessage}');
    }

    Future<void> eatFor(int days, List<String> names, {int from = 0}) async {
      for (var d = from; d < from + days; d++) {
        await eat(d, names);
      }
    }

    const staples = ['Rice', 'Toor Dal (cooked)', 'Chapati'];

    Future<void> setProfile(Map<String, dynamic> fields) =>
        c.read(userProfileProvider.notifier).updateProfile(fields);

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
      c.invalidate(usualFoodsCandidateProvider);
      return c.read(usualFoodsCandidateProvider);
    }

    List<ProposalDecision> log() => c.read(proposalDecisionsProvider);

    Future<void> answer(ProposalDecisionKind kind) async {
      expect(
        c
            .read(proposalDecisionsProvider.notifier)
            .decide(ProposalCode.n4, kUsualFoodsKey, kind),
        isTrue,
      );
      await HiveService.instance.userBox.flush();
    }

    // ── The card ──

    test('seven days with the same foods before today: the card and its words; '
        'it is one of the open suggestions', () async {
      await eatFor(7, staples);
      onDay(6);
      expect(card(), isNull, reason: 'today does not count: six days');
      onDay(7);
      final p = card()!;
      expect((p.code, p.key), (ProposalCode.n4, 'n4'));
      expect(p.reason, 'You often eat chapati, dal and rice.');
      expect(
        p.fullChange,
        'Your next diet plans use foods you eat often, as far as your targets '
        'allow. A plan you saved stays as it is.',
      );
      expect(p.askLabel, 'USE MY FOODS');
      expect(p.gentleChange, isNull);
      expect(p.payload, isEmpty);
      expect(
        [for (final o in c.read(proposalsProvider)) o.code],
        contains(ProposalCode.n4),
      );
      onDay(28);
      expect(card(), isNotNull, reason: 'day 0 is 28 days ago');
      onDay(29);
      expect(card(), isNull, reason: 'six days are left in the window');
    });

    test('a food on two days is not usual', () async {
      await eatFor(5, ['Papad']);
      await eatFor(2, staples, from: 5);
      onDay(7);
      expect(card(), isNull);
      await eat(4, staples);
      expect(card(), isNotNull);
    });

    test('foods for three places are too few', () async {
      // The bar itself is held by test/nutrition/usual_foods_plan_test.dart.
      int places(FoodType t) {
        final usual = usualFoodsFor(t, _balanced);
        return CuratedDietPlanGenerator.instance.usualPlaces(
          foodType: t,
          strategy: DietStrategy.balanced,
          carbTarget: null,
          usualFoods: usual.ids,
        );
      }

      await eatFor(7, ['Egg', 'Milk', 'Banana', 'Salad']);
      onDay(7);
      expect(places(FoodType.nonVeg), 3);
      expect(card(), isNull);
      await eatFor(7, ['Rice']);
      expect(places(FoodType.nonVeg), greaterThanOrEqualTo(4));
      expect(card(), isNotNull);
    });

    test('it names only foods this plan can hold, and follows the food type '
        'and the strategy by itself', () async {
      await eatFor(7, ['Chicken', 'Curd', 'Paneer', 'Milk', 'Rice', 'Papad']);
      onDay(7);
      c.listen(usualFoodsCandidateProvider, (_, _) {});
      Proposal? now() => c.read(usualFoodsCandidateProvider);
      expect(now()!.reason, 'You often eat chicken, curd and milk.');
      await setProfile({'diet_preference': 'veg'});
      expect(now()!.reason, 'You often eat curd, milk and paneer.');
      await setProfile({'diet_preference': 'vegan'});
      expect(now(), isNull, reason: 'rice alone');
      await setProfile({'diet_preference': 'non_veg'});
      expect(now(), isNotNull);
    });

    test('for Low carb it counts the places of a Low carb day', () async {
      await eatFor(7, staples);
      onDay(7);
      c.listen(usualFoodsCandidateProvider, (_, _) {});
      expect(c.read(usualFoodsCandidateProvider), isNotNull);
      UserProfileNotifier.debugFoodTypeEffects = FoodTypeWriteEffects(
        currentUserId: () => kTestUserId,
        pushSnapshot: () {},
        lockFields: (_) async {},
      );
      addTearDown(() => UserProfileNotifier.debugFoodTypeEffects = null);
      expect(
        await c
            .read(userProfileProvider.notifier)
            .setDietStrategy(DietStrategy.lowCarb),
        isTrue,
      );
      expect(
        c.read(dietPlanRequestProvider).request.strategy,
        DietStrategy.lowCarb,
      );
      expect(c.read(usualFoodsCandidateProvider), isNull, reason: 'three of 8');
    });

    test('midnight brings it; a meal of today does not', () async {
      await eatFor(7, staples);
      onDay(6);
      c.listen(usualFoodsCandidateProvider, (_, _) {});
      expect(c.read(usualFoodsCandidateProvider), isNull);
      onDay(7);
      c.invalidate(calendarWeekProvider); // the rollover
      expect(c.read(usualFoodsCandidateProvider), isNotNull);
    });

    test('every answer: away for 14 days, on, off for good, back', () async {
      await eatFor(7, staples);
      await eatFor(7, staples, from: 14);
      onDay(7);
      await answer(ProposalDecisionKind.notNow);
      expect(card(), isNull);
      expect(usualFoodsOn(log()), isFalse);
      onDay(20);
      expect(card(), isNull);
      onDay(21);
      expect(card(), isNotNull);
      await answer(ProposalDecisionKind.accepted);
      expect(usualFoodsOn(log()), isTrue);
      expect(card(), isNull);
      onDay(35);
      expect(card(), isNull, reason: 'on: nothing to ask');
      await answer(ProposalDecisionKind.stop);
      expect(usualFoodsOn(log()), isFalse);
      expect(card(), isNull);
      await answer(ProposalDecisionKind.resume);
      expect(usualFoodsOn(log()), isFalse);
      expect(card(), isNotNull);
    });

    test('not for a free user, signed out, before the restore, or with a '
        'switch off', () async {
      await eatFor(7, staples);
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
      expect(card(), isNotNull);

      // The legacy generator knows no usual foods.
      await HiveService.instance.configBox
          .put(DietPlanFlags.disableCuratedKey, true);
      expect(card(), isNull);
    });

    test('a throw hides this card only, and is reported', () async {
      final reported = <String>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => reported.add(reason);
      await eatFor(7, staples);
      onDay(7);
      await answer(ProposalDecisionKind.accepted);
      expect(usualFoodsForPlan(FoodType.nonVeg, _balanced), isNotEmpty);
      await answer(ProposalDecisionKind.resume);
      await HiveService.instance.foodBox.close();
      expect(card(), isNull);
      expect(reported, contains('usual_foods_candidate'));
      final withOther = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        proteinMealCandidateProvider.overrideWithValue(const Proposal(
            code: ProposalCode.n3, key: 'n3', reason: 'r', fullChange: 'f')),
      ]);
      addTearDown(withOther.dispose);
      expect([for (final p in withOther.read(proposalCandidatesProvider)) p.code],
          [ProposalCode.n3], reason: 'the others still come');
      await answer(ProposalDecisionKind.accepted);
      expect(usualFoodsForPlan(FoodType.nonVeg, _balanced), isEmpty);
      expect(reported, contains('usual_foods_for_plan'));
    });

    test('the plan gets them only while they are on', () async {
      await eatFor(7, staples);
      onDay(7);
      Set<String> now() => usualFoodsForPlan(FoodType.nonVeg, _balanced);
      expect(now(), isEmpty, reason: 'never asked');
      await answer(ProposalDecisionKind.accepted);
      final names = {for (final id in now()) foods[id]!['name']};
      expect(names, containsAll(['Roti (Whole Wheat)', 'Jeera Rice', 'Dal Fry']));
      expect(names, isNot(contains('Chicken Curry')));
      final config = HiveService.instance.configBox;
      await config.put(DietPlanFlags.disableCuratedKey, true);
      expect(now(), isEmpty);
      await config.delete(DietPlanFlags.disableCuratedKey);
      await answer(ProposalDecisionKind.notNow);
      expect(now(), isEmpty);
    });

    test('the stars of a Low carb plan come from the Low carb foods, and a '
        'second look reads the log again', () async {
      await setProfile({'diet_strategy': 'low_carb'});
      await eatFor(7, [...staples, 'Paneer']);
      onDay(7);
      await answer(ProposalDecisionKind.accepted);
      Set<String> stars() {
        final sub = c.listen(usualPlanFoodsProvider, (_, _) {});
        addTearDown(sub.close);
        final got = sub.read();
        sub.close();
        return got;
      }

      final request = c.read(dietPlanRequestProvider).request;
      expect(request.strategy, DietStrategy.lowCarb);
      final first = stars();
      expect(first, usualFoodsFor(FoodType.nonVeg, request).ids);
      expect(first, isNot(usualFoodsFor(FoodType.nonVeg, _balanced).ids));
      await pumpEventQueue();
      await eatFor(7, ['Egg']);
      expect(stars().length, greaterThan(first.length));
    });

    testWidgets('a food without alternatives has no swap button',
        (tester) async {
      for (final onSwap in [null, () {}]) {
        await tester.pumpWidget(MaterialApp(
          home: Material(
            child: DietPlanFoodRow(
              name: 'Whey',
              detail: '1 scoop',
              calories: 120,
              usual: true,
              onSwap: onSwap,
            ),
          ),
        ));
        expect(find.byIcon(Icons.swap_horiz),
            onSwap == null ? findsNothing : findsOneWidget);
        expect(find.byIcon(Icons.star), findsOneWidget);
      }
    });

    testWidgets('a long name gives way to the star, at large text too',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Material(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                child: DietPlanFoodRow(
                  name: 'Low Fat Paneer Bhurji with Capsicum and Onion',
                  detail: '150 g',
                  calories: 320,
                  usual: true,
                  onSwap: () {},
                ),
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      final name = find.textContaining('Low Fat Paneer');
      expect(tester.getSize(name).height, lessThan(60), reason: 'one line');
      expect(tester.renderObject<RenderParagraph>(find.descendant(
              of: name, matching: find.byType(RichText))).didExceedMaxLines,
          isTrue);
      expect(find.byIcon(Icons.star), findsOneWidget);
    });

    testWidgets('the star stands right after a short name', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Material(
          child: DietPlanFoodRow(
            name: 'Curd',
            detail: '100 g',
            calories: 60,
            usual: true,
            onSwap: null,
          ),
        ),
      ));
      final star = tester.getTopLeft(find.byIcon(Icons.star)).dx;
      expect(star - tester.getTopRight(find.text('Curd')).dx, 4);
      expect(star, lessThan(100), reason: 'not at the far end of the row');
    });

    // ── The tap, the screen and the way back ──

    List<String> planned({required bool usual, int seed = 11}) => [
      for (final m in CuratedDietPlanGenerator.instance.generate(
        DietPlanInputs(
          calorieTarget: 2200,
          proteinTarget: 130,
          dietPreference: 'non_veg',
          seed: seed,
          usualFoods: usual
              ? usualFoodsFor(FoodType.nonVeg, _balanced).ids
              : const {},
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

    Map<String, dynamic> saved(String name) => {
      'id': 'diet_plan_1',
      'created_at': '2027-01-01T06:00:00.000',
      'food_type': 'non_veg',
      'diet_strategy': 'balanced',
      'meals': [
        {
          'name': 'Lunch',
          'items': [
            {
              'food_id': 'F0001',
              'name': name,
              'serving_desc': '1 bowl',
              'serving_g': 100.0,
              'calories': 300,
              'protein': 20,
              'carbs': 30,
              'fat': 5,
              'category': 'grains',
            },
          ],
        },
      ],
    };

    Future<void> ready(WidgetTester tester, {bool savedPlan = true}) =>
        tester.runAsync(() async {
          await eatFor(7, staples);
          onDay(7);
          if (savedPlan) {
            await UserRepository.instance.saveDietPlan(saved('My Old Khichdi'));
          }
        });

    final button = find.byKey(const Key('proposal_full'));
    final line = find.byKey(const ValueKey('usual_foods_line'));
    final turnOff = find.byKey(const ValueKey('usual_foods_turn_off'));

    testWidgets('one tap: recorded, and a new plan with the foods opens, the '
        'saved one stays and loads the next time', (tester) async {
      await ready(tester);
      await pumpApp(tester);
      expect(find.text('USE MY FOODS'), findsOneWidget);
      await tester.tap(button);
      await settle(tester);
      expect(log().single.kind, ProposalDecisionKind.accepted);
      expect(log().single.key, 'n4');
      expect(find.byType(DietPlanScreen), findsOneWidget);
      expect(find.text('My Old Khichdi'), findsNothing);
      expect(debugDietPlanGenerations, 1);
      final usual = planned(usual: true);
      expect(usual, isNot(planned(usual: false)));
      expectPlan(usual);
      expect(find.text(ProposalCopy.n4Done), findsOneWidget);
      // Each of the user's own foods has its star, and the line counts them.
      final own = usualFoodsFor(FoodType.nonVeg, _balanced).ids;
      final rows = tester.widgetList<DietPlanFoodRow>(
        find.byType(DietPlanFoodRow),
      );
      expect([for (final r in rows) r.name], usual);
      final starred = [
        for (final r in rows)
          if (r.usual) r.name,
      ];
      expect(starred, [
        for (final n in usual)
          if (own.any((id) => foods[id]!['name'] == n)) n,
      ]);
      expect(starred.length, greaterThan(2));
      expect(starred.length, lessThan(usual.length));
      expect(
        find.bySemanticsLabel(RegExp('Matches a food you eat often')),
        findsNWidgets(starred.length),
      );
      expect(
        tester.widget<Text>(line).data,
        'New plans use foods you eat often: ${starred.length} of the '
        '${usual.length} in this one, marked with a star.',
      );
      expect(
        find.bySemanticsLabel('TURN OFF: New plans use foods you eat often.'),
        findsOneWidget,
      );
      expect(
        jsonEncode(UserRepository.instance.getSavedDietPlan()),
        contains('My Old Khichdi'),
      );
      router.go('/nutrition');
      await tester.pumpAndSettle();
      router.go('/nutrition/diet-plan');
      await tester.pumpAndSettle();
      expect(find.text('My Old Khichdi'), findsOneWidget);
      expect(line, findsOneWidget, reason: 'it speaks of new plans');
      router.go('/');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('proposal_n4')), findsNothing);
      await settle(tester);
    });

    testWidgets('a Diet Plan already open behind another tab is built anew',
        (tester) async {
      await ready(tester);
      await pumpApp(tester, at: '/nutrition/diet-plan');
      expect(find.text('My Old Khichdi'), findsOneWidget);
      expect(line, findsNothing);
      router.go('/');
      await tester.pumpAndSettle();
      await tester.tap(button);
      await settle(tester);
      expect(find.text('My Old Khichdi'), findsNothing);
      expectPlan(planned(usual: true));
    });

    testWidgets('the address of an earlier tap opens the saved plan',
        (tester) async {
      await ready(tester);
      final then = DateTime.now().subtract(const Duration(seconds: 61));
      await pumpApp(tester, at: newDietPlanAddress(then));
      expect(find.text('My Old Khichdi'), findsOneWidget);
      expect(debugDietPlanGenerations, 0);
    });

    testWidgets('TURN OFF: off at once, no stopped suggestion, and the refresh '
        'arrow plans without them', (tester) async {
      await ready(tester, savedPlan: false);
      await pumpApp(tester);
      await tester.tap(button);
      await settle(tester);
      final before = planned(usual: true);
      await tester.pump(const Duration(seconds: 5)); // the line of the accept
      await tester.pumpAndSettle();
      await tester.tap(turnOff);
      await settle(tester);
      expect(line, findsNothing);
      expect(find.text(ProposalCopy.usualFoodsOff), findsOneWidget);
      expect(log().last.kind, ProposalDecisionKind.notNow);
      expect(c.read(stoppedProposalsProvider), isEmpty);
      expectPlan(before); // the plan on screen is not swapped
      expect(find.byIcon(Icons.star), findsNothing);
      await tester.tap(find.byIcon(Icons.refresh));
      await settle(tester);
      expectPlan(planned(usual: false, seed: 11 + 7919));
    });

    testWidgets('signed out behind the card or the line: nothing is recorded, '
        'said or opened', (tester) async {
      await ready(tester);
      await pumpApp(tester);
      HiveUserSession.debugCurrentUidResolverForTests = () => _other;
      final hit = tester.widget<ProposalCard>(find.byType(ProposalCard));
      c.read(token.notifier).set('<anon>');
      expect(
        await hit.onDecide(
          ProposalCode.n4,
          kUsualFoodsKey,
          ProposalDecisionKind.accepted,
        ),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(find.byType(DietPlanScreen), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(ProposalDecisionStore.ordered(), isEmpty);
    });

    testWidgets('an accept from another phone shows the line; a food type that '
        'leaves none of them says so', (tester) async {
      await ready(tester);
      await pumpApp(tester, at: '/nutrition/diet-plan');
      expect(line, findsNothing);
      await tester.runAsync(() => answer(ProposalDecisionKind.accepted));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(line).data,
        ProposalCopy.usualFoodsHere(1, 1),
        reason: 'the saved plan is one bowl of rice, and they often eat rice',
      );
      await tester.runAsync(() async {
        await HiveService.instance.nutritionBox.clear();
        await eatFor(7, ['Chicken', 'Egg']);
      });
      c.read(userProfileProvider.notifier);
      await tester.runAsync(() => setProfile({'diet_preference': 'veg'}));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(line).data,
        'New plans will use foods you eat often once your log shows some.',
      );
      // A restore that ends while the screen is open brings the log back.
      await tester.runAsync(() => eatFor(7, staples));
      final tick = SyncService.instance.restoreCompletedTick;
      addTearDown(() => tick.value = 0);
      tick.value++;
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(line).data,
        ProposalCopy.usualFoodsHere(1, 1),
      );
      // A plan without any of them speaks of new plans.
      await tester.runAsync(() async {
        await HiveService.instance.nutritionBox.clear();
        await eatFor(7, ['Curd', 'Toor Dal (cooked)']);
      });
      tick.value++;
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(line).data, ProposalCopy.usualFoodsLine);
      expect(find.byIcon(Icons.star), findsNothing);
      await settle(tester);
    });
  });

  test('one door to the match and the plan', () {
    List<String> naming(String needle) => [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains(needle))
          f.path,
    ]..sort();
    const services = 'lib/features/nutrition/services';
    expect(naming('usualCatalogFoods('), [
      '$services/usual_foods.dart',
      '$services/usual_foods_for_plan.dart',
    ]);
    expect(naming('usualFoodsForPlan('), [
      'lib/features/nutrition/providers/usual_plan_foods_provider.dart',
      'lib/features/nutrition/screens/diet_plan_screen.dart',
      '$services/usual_foods_for_plan.dart',
    ]);
    // The app opens the screen through its address only.
    expect(naming('DietPlanScreen('), [
      'lib/features/nutrition/screens/diet_plan_route.dart',
      'lib/features/nutrition/screens/diet_plan_screen.dart',
    ]);
    expect(
      File('lib/core/router/app_router.dart').readAsStringSync(),
      contains("name: 'dietPlan',\n                    builder: dietPlanRoute,"),
    );
  });

  test('an address opens a new plan for a minute', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1800000000000);
    String? asked(Duration ago) => Uri.parse(
      newDietPlanAddress(now.subtract(ago)),
    ).queryParameters[kNewDietPlanParam];
    expect(Uri.parse(newDietPlanAddress(now)).path, '/nutrition/diet-plan');
    expect(opensNewDietPlan(asked(Duration.zero), now), isTrue);
    expect(opensNewDietPlan(asked(const Duration(seconds: 59)), now), isTrue);
    expect(opensNewDietPlan(asked(const Duration(seconds: 60)), now), isFalse);
    expect(opensNewDietPlan(asked(const Duration(seconds: -5)), now), isFalse);
    for (final bad in [null, '', 'x', '1.5']) {
      expect(opensNewDietPlan(bad, now), isFalse, reason: '$bad');
    }
  });

  test('the words for the foods with a star', () {
    expect(ProposalCopy.usualFoodsHere(8, 13),
        'New plans use foods you eat often: 8 of the 13 in this one, marked with a star.');
  });

  test('the words for one, two and three foods', () {
    expect(ProposalCopy.n4Reason(['rice']), 'You often eat rice.');
    expect(
      ProposalCopy.n4Reason(['rice', 'dal']),
      'You often eat rice and dal.',
    );
    expect(
      ProposalCopy.n4Reason(['rice', 'dal', 'a very long name of a food']),
      'You often eat rice, dal and a very long name of a f….',
    );
  });
}
