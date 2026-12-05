// Programme step 7 (docs/plans/saved-food-values.md, SoT `saved_food_resolution`).
//
// WRITER: `supabase/functions/_shared/saved_foods.ts` `resolveSavedFoodItems`
//   (the ONLY producer of `saved_food_id` / `quantity_g` / `unknown` on an item)
//   through `ai-proxy` food_text_analysis and the coach `logMealByText` intent.
// READERS (this file, the app's own code, end to end):
//   `AiBreakdownNotifier.analyse` (`savedFoodExtrasOf` -> `AiFoodItem`)
//   -> `updateItem` (typed field clears its marker)
//   -> `_saveMealOnce` (real grams, `unknown` on the item and the entry)
//   -> a REAL Hive `nlog_` row; and `coachItemsFromParsedMeal` (the coach door).
//
// Mutants (each reddens a test below): the `use_saved_foods` body key dropped or
// not strictly true; `analyse` reading `quantity_g` / `unknown` without a
// `saved_food_id`; `_saveMealOnce` back to the 100.0 sentinel or the `unknown`
// mapping dropped; `updateItem` clearing every marker (or none) for a typed
// field; `coachItemsFromParsedMeal` ignoring the extras or trusting a stray key.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_meal_log.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../nutrition_write_service/helpers/nws_test_setup.dart';

const _savedId = '11111111-1111-4111-8111-111111111111';

Map<String, dynamic> _row() {
  final box = HiveService.instance.nutritionBox;
  final rows = box.keys
      .where((k) => k.toString().startsWith('nlog_'))
      .map((k) => Map<String, dynamic>.from(box.get(k) as Map))
      .toList();
  expect(rows, hasLength(1));
  return rows.single;
}

List<Map<String, dynamic>> _items(Map<String, dynamic> row) => [
      for (final i in row['items'] as List) Map<String, dynamic>.from(i as Map),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('coachItemsFromParsedMeal (the coach door)', () {
    test('a resolved item keeps its grams and marker; others keep the sentinel',
        () {
      final items = coachItemsFromParsedMeal({
        'items': [
          {
            'name': 'Amul Shake',
            'calories': 150,
            'protein_g': 0,
            'carbs_g': 12,
            'fat_g': 2,
            'fiber_g': 0,
            'quantity_g': 250,
            'unknown': ['protein'],
            'saved_food_id': _savedId,
          },
          {'name': 'Dal', 'calories': 120, 'protein_g': 6},
        ],
      });
      expect(items[0].quantityG, 250.0);
      expect(items[0].unknown, ['protein']);
      expect(items[1].quantityG, 100.0);
      expect(items[1].unknown, isEmpty);
    });

    test('a stray quantity_g / unknown with no saved_food_id is not trusted',
        () {
      final items = coachItemsFromParsedMeal({
        'items': [
          {
            'name': 'Dal',
            'calories': 120,
            'quantity_g': 2,
            'unknown': ['fat'],
          },
        ],
      });
      expect(items.single.quantityG, 100.0);
      expect(items.single.unknown, isEmpty);
    });
  });

  group('AiBreakdownNotifier over real HTTP and real Hive', () {
    late HttpServer server;
    late List<Map<String, dynamic>> bodies;
    late Map<String, dynamic> reply;

    setUp(() async {
      await nwsTestSetup();
      HttpOverrides.global = null;
      bodies = [];
      ErrorTelemetry.debugOnLogEventForTests = (opType, {message}) {};
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final raw = await utf8.decoder.bind(req).join();
        if (req.uri.path.endsWith('/functions/v1/ai-proxy')) {
          bodies.add(jsonDecode(raw) as Map<String, dynamic>);
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(reply));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
      final client =
          SupabaseClient('http://127.0.0.1:${server.port}', 'stub-anon-key');
      final expiresAt =
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000;
      await client.auth.setInitialSession(jsonEncode(<String, dynamic>{
        'access_token': 'stub-access-token',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': expiresAt,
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
      AiBreakdownNotifier.resetCircuitBreakerForTests();
    });

    tearDown(() async {
      SupabaseService.clientOverrideForTest = null;
      ErrorTelemetry.debugOnLogEventForTests = null;
      await server.close(force: true);
      await nwsTestTeardown();
    });

    Future<AiBreakdownNotifier> analyse(ProviderContainer c) async {
      final n = c.read(aiBreakdownProvider.notifier);
      await n.analyse('amul shake and a stray dal').timeout(
            const Duration(seconds: 20),
          );
      return n;
    }

    Map<String, dynamic> shakeReply() => {
          'meal_name': 'Shake and dal',
          'items': [
            {
              'name': 'Amul Shake',
              'quantity': '250 ml',
              'calories': 150,
              'protein': 0,
              'carbs': 12,
              'fat': 2,
              'fiber': 0,
              'quantity_g': 250,
              'unknown': ['protein'],
              'saved_food_id': _savedId,
            },
            {
              // a stray key on a model item: no saved_food_id, so not trusted
              'name': 'Dal',
              'quantity': '1 katori',
              'calories': 120,
              'protein': 6,
              'carbs': 15,
              'fat': 3,
              'fiber': 4,
              'quantity_g': 2,
              'unknown': ['fat'],
            },
          ],
        };

    test('the AI tab asks for the lookup with the exact opt-in key', () async {
      reply = shakeReply();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await analyse(c);
      expect(bodies, hasLength(1));
      expect(bodies.single['type'], 'food_text_analysis');
      expect(bodies.single['use_saved_foods'], true,
          reason: 'strictly the boolean true: the server reads === true');
    });

    test('analyse reads the extras only for the saved item', () async {
      reply = shakeReply();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await analyse(c);
      final items = c.read(aiBreakdownProvider)!.items;
      expect(items[0].quantityG, 250.0);
      expect(items[0].unknown, ['protein']);
      expect(items[1].quantityG, isNull, reason: 'stray key is not trusted');
      expect(items[1].unknown, isEmpty);
    });

    test('save: real grams and the marker reach the item, the entry and Hive',
        () async {
      reply = shakeReply();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = await analyse(c);
      final r = await n.saveMeal(mealType: 'snacks');
      expect(r.success, isTrue);
      final row = _row();
      final items = _items(row);
      expect(items[0]['quantity_g'], 250.0);
      expect(items[0]['unknown'], ['protein']);
      expect(items[1]['quantity_g'], 100.0,
          reason: 'an unresolved item keeps the sentinel');
      expect(items[1].containsKey('unknown'), isFalse);
      expect(row['unknown_fields'], ['protein'],
          reason: 'the entry remembers what its items do');
    });

    test('a typed number clears ONLY its own marker; an untouched save keeps it',
        () async {
      reply = {
        'meal_name': 'Shake',
        'items': [
          {
            'name': 'Amul Shake',
            'quantity': '250 ml',
            'calories': 150,
            'protein': 0,
            'carbs': 0,
            'fat': 2,
            'fiber': 0,
            'quantity_g': 250,
            'unknown': ['protein', 'carbs'],
            'saved_food_id': _savedId,
          },
        ],
      };
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = await analyse(c);

      // untouched save of the sheet: no field stated, both markers stay
      n.updateItem(0, calories: 150, protein: 0, carbs: 0, fat: 2);
      expect(c.read(aiBreakdownProvider)!.items.single.unknown,
          ['protein', 'carbs']);

      // the user types a protein number: protein leaves, carbs stays
      n.updateItem(0,
          calories: 150, protein: 8, carbs: 0, fat: 2, stated: {'protein'});
      final item = c.read(aiBreakdownProvider)!.items.single;
      expect(item.unknown, ['carbs']);
      expect(item.quantityG, 250.0, reason: 'an edit never loses the grams');

      final r = await n.saveMeal(mealType: 'snacks');
      expect(r.success, isTrue);
      expect(_row()['unknown_fields'], ['carbs']);
    });
  });
}
