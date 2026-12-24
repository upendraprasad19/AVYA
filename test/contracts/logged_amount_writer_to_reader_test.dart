// The amount the AI named ("2 rotis") from every writer to the stored item, and
// through every copier of a logged food (docs/plans/food-amount-text.md, task 2).
// The photo scan has its own file: test/widgets/scan_amount_test.dart.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/logged_amount_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_meal_log.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../nutrition_write_service/helpers/nws_test_setup.dart';

final _svc = NutritionWriteService.instance;
Box<dynamic> get _box => HiveService.instance.nutritionBox;

/// The amount texts of the stored items of [key].
List<Object?> _amounts(String key) => [
      for (final i in (_box.get(key) as Map)['items'] as List)
        (i as Map)[kItemAmountKey],
    ];

Object? _grams(String key) =>
    (((_box.get(key) as Map)['items'] as List).first as Map)['quantity_g'];

AiFoodItem _ai(String name, String quantity, {double? grams}) => AiFoodItem(
      name: name,
      quantity: quantity,
      calories: 200,
      protein: '6g',
      carbs: '40g',
      fat: '1g',
      quantityG: grams,
    );

FoodItem _food(String name, {String? amount, double grams = 100}) => FoodItem(
      name: name,
      quantityG: grams,
      calories: 100,
      protein: 5,
      carbs: 10,
      fat: 2,
      fiber: 1,
      amountText: amount,
    );

Future<String> _log(List<FoodItem> items, {String meal = 'lunch'}) async =>
    (await _svc.logMeal(
      date: DateTime.now(),
      mealType: meal,
      items: items,
      source: NutritionWriteSource.manualSearch,
    ))
        .logKey!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer c;

  setUp(() async {
    await nwsTestSetup();
    for (final name in [
      HiveService.configBoxName,
      HiveService.migrationBoxName,
    ]) {
      if (!Hive.isBoxOpen(name)) await Hive.openBox(name);
    }
    SyncService.pausedForSimulation = true;
    c = ProviderContainer();
  });
  tearDown(() async {
    c.dispose();
    SyncService.pausedForSimulation = false;
    await nwsTestTeardown();
  });

  group('the AI tab', () {
    Future<String> save(List<AiFoodItem> items,
        {void Function(AiBreakdownNotifier n)? edit}) async {
      final n = c.read(aiBreakdownProvider.notifier);
      n.state = AiBreakdownData(
          mealName: 'Lunch', totalKcal: 200 * items.length, items: items);
      edit?.call(n);
      final r = await n.saveMeal(mealType: 'lunch');
      expect(r.success, isTrue, reason: r.errorMessage);
      return r.logKey!;
    }

    test('keeps the amount; "1 serving" is no amount', () async {
      final k = await save([_ai('Roti', '2 rotis'), _ai('Dal', '1 serving')]);
      expect(_amounts(k), ['2 rotis', null]);
      expect(_grams(k), 100);
    });

    test('also when the numbers were corrected on the card', () async {
      final k = await save([_ai('Roti', '2 rotis')],
          edit: (n) => n.updateItem(0,
              calories: 260, protein: 8, carbs: 50, fat: 2));
      expect(_amounts(k), ['2 rotis']);
    });

    test('a saved food keeps its real grams and the text with its unit',
        () async {
      final k = await save([_ai('Milk', '250 ml', grams: 250)]);
      expect(_amounts(k), ['250 ml']);
      expect(_grams(k), 250);
    });

    group('an answer whose quantity is no text', () {
      late HttpServer server;
      Object? quantity;

      setUp(() async {
        HttpOverrides.global = null;
        AiBreakdownNotifier.resetCircuitBreakerForTests();
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((req) async {
          await utf8.decoder.bind(req).join();
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'meal_name': 'Eggs',
            'items': [
              {
                'name': 'Egg', 'quantity': quantity, 'calories': 155,
                'protein': 13, 'carbs': 1, 'fat': 11, 'fiber': 0,
              },
            ],
          }));
          await req.response.close();
        });
        final client =
            SupabaseClient('http://127.0.0.1:${server.port}', 'stub-anon-key');
        await client.auth.setInitialSession(jsonEncode(<String, dynamic>{
          'access_token': 'stub-access-token',
          'token_type': 'bearer',
          'expires_in': 3600,
          'expires_at': DateTime.now()
                  .add(const Duration(hours: 1))
                  .millisecondsSinceEpoch ~/
              1000,
          'refresh_token': 'stub-refresh-token',
          'user': <String, dynamic>{
            'id': 'stub-user-id',
            'aud': 'authenticated',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2026-01-01T00:00:00Z',
          },
        }));
        SupabaseService.clientOverrideForTest = client;
      });
      tearDown(() async {
        SupabaseService.clientOverrideForTest = null;
        await server.close(force: true);
      });

      for (final (sent, shown, stored) in <(Object?, String, String?)>[
        (2, '2', '2'),
        (1.5, '1.5', '1.5'),
        (0, '1 serving', null),
        (null, '1 serving', null),
        (const ['2 eggs'], '1 serving', null),
        ('2 eggs', '2 eggs', '2 eggs'),
      ]) {
        test('$sent: the breakdown still shows, as "$shown"', () async {
          quantity = sent;
          final n = c.read(aiBreakdownProvider.notifier);
          await n.analyse('eggs').timeout(const Duration(seconds: 20));
          final data = c.read(aiBreakdownProvider);
          expect(data?.error, isNull);
          expect(data!.items.single.quantity, shown);
          final r = await n.saveMeal(mealType: 'lunch');
          expect(_amounts(r.logKey!), [stored]);
        });
      }
    });
  });

  test('the coach keeps the amount of each food', () async {
    final items = coachItemsFromParsedMeal({
      'items': [
        {'name': 'Dal', 'quantity': '2 katori', 'calories': 250},
        {'name': 'Chawal', 'calories': 200},
        {'name': 'Egg', 'quantity': 2, 'calories': 155},
      ],
    });
    expect(_amounts(await _log(items)), ['2 katori', null, '2']);
    // No usable item: one from the totals, which has no amount of its own.
    expect(
        coachItemsFromParsedMeal({'food_name': 'Thali', 'total_calories': 500})
            .single
            .amountText,
        isNull);
  });

  test('a searched drink says ml; a searched food keeps its grams', () async {
    Future<String> search(Map<String, dynamic> food, double amount) async =>
        (await c.read(foodLogProvider.notifier).logFood(
                food: food, mealType: 'lunch', quantityG: amount))
            .logKey!;
    final milk = await search(
        {'name': 'Milk', 'weight_unit': 'ml', 'calories_per_100g': 60}, 250);
    final half = await search(
        {'name': 'Oil', 'weight_unit': 'ml', 'calories_per_100g': 900}, 7.5);
    final rice = await search({'name': 'Rice', 'calories_per_100g': 130}, 150);
    // The writer states a unit on every own food, grams too.
    final laddu = await search(
        {'name': 'Laddu', 'weight_unit': 'g', 'calories_per_100g': 450}, 40);
    expect(_amounts(milk), ['250 ml']);
    expect(_amounts(half), ['7.5 ml']);
    expect(_amounts(rice), [null]);
    expect(_amounts(laddu), [null]);
  });

  test('the switch of another marker leaves it alone', () async {
    await HiveService.instance.configBox
        .put('disable_logged_unknown_marker', true);
    expect(_amounts(await _log([_food('Roti', amount: '2 rotis')])),
        ['2 rotis']);
  });

  group('every copier keeps it', () {
    test('a recent food, also one stored with 0 g', () {
      expect(relogItem(_food('Roti', amount: '2 rotis')).amountText, '2 rotis');
      final zero = relogItem(_food('Roti', amount: '2 rotis', grams: 0));
      expect((zero.quantityG, zero.amountText), (100.0, '2 rotis'));
    });

    test('LOG AGAIN TODAY', () async {
      final k = await _log([_food('Roti', amount: '2 rotis'), _food('Dal')]);
      final r = await _svc.relogMeals(logKeys: [k]);
      expect(_amounts(r.result.logKey!), ['2 rotis', null]);
    });

    test('moving one food out of a meal, and the whole meal', () async {
      final k = await _log([
        _food('Roti', amount: '2 rotis'),
        _food('Dal', amount: '1 bowl'),
      ]);
      final moved = await _svc.moveMealItem(
        logKey: k,
        itemIndex: 0,
        newMealType: 'dinner',
        expectedName: 'Roti',
        expectedQuantityG: 100,
        expectedKcal: 100,
      );
      expect(_amounts(moved.logKey!), ['2 rotis']);
      expect(_amounts(k), ['1 bowl']);
      final whole = await _svc.moveMealLog(logKey: k, newMealType: 'snacks');
      expect(_amounts(whole.logKey!), ['1 bowl']);
    });

    test('adding a food to a meal, and changing its foods', () async {
      final k = await _log([_food('Roti', amount: '2 rotis')]);
      await _svc.appendItemsToMeal(
          existingLogKey: k, additionalItems: [_food('Dal', amount: '1 bowl')]);
      expect(_amounts(k), ['2 rotis', '1 bowl']);
      await _svc.editLog(logKey: k, updates: {
        'items': [
          for (final i in (_box.get(k) as Map)['items'] as List)
            {...Map<String, dynamic>.from(i as Map), 'calories': 90},
        ],
      });
      expect(_amounts(k), ['2 rotis', '1 bowl']);
    });

    test('a saved meal, and logging it again', () async {
      final k = await _log([_food('Roti', amount: '2 rotis')]);
      final t = await _svc.saveMealAsTemplate(
          sourceLogKey: k, customName: 'My lunch');
      expect(_amounts(t.logKey!), ['2 rotis']);
      final again = await _svc.relogSavedMeal(
          savedMealKey: t.logKey!, date: DateTime.now(), mealType: 'dinner');
      expect(_amounts(again.logKey!), ['2 rotis']);
    });
  });
}
