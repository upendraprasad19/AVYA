// test/widgets/food_search_own_food_mark_test.dart
//
// OI-212 / OI-557 (diagnose a59977): the Search tab lists the user's OWN foods
// first, tagged "Yours" (the word the Diet chart search sheet already uses), so an
// own food is not confused with a library food of the same name, and tapping it
// logs it. A restored own food has no `type` and no `is_custom` (cloud shape): the
// tag comes from the repository's copy, not from the stored row.
//
// Mutant (reddens the first test): M20 the tag shown on every row.
//
// ⚠ TWO testWidgets, ORDER LOAD-BEARING (same as
// test/widgets/log_food_sheet_search_respects_locked_slot_test.dart's header and
// root CLAUDE.md section 4.9): the first renders the fonts with NO path_provider
// mock so google_fonts caches its silent fallback; the second mocks path_provider
// and opens real Hive.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/nutrition/widgets/log_food_sheet.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

void main() {
  late Directory tempDir;
  const testUserId = 'eeee7777-eeee-eeee-eeee-eeeeeeeeeeee';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('food_search_own_mark_');
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveUserSession.closeAll();
  });

  // ---- FIRST, and Hive-free / path_provider-free by design. ----
  testWidgets('primes google_fonts fallbacks before path_provider is mocked',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        Text('w', style: GoogleFonts.getFont('DM Sans')),
        Text('w',
            style:
                GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w600)),
        Text('w',
            style: GoogleFonts.getFont('JetBrains Mono',
                fontWeight: FontWeight.w600)),
      ]),
    ));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'an own food is listed first with the Yours tag, a library food of the '
      'same name is not tagged, and tapping the own food logs it',
      (tester) async {
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await tester.runAsync(() async {
      Hive.init(tempDir.path);
      GuardedBox.testBypassOwnership = true;
      await HiveService.instance.init();
      await HiveUserSession.openForUser(testUserId);
      await HiveService.instance.nutritionBox.clear();
      // The library food.
      await HiveService.instance.foodBox.put('F9005', {
        'id': 'F9005',
        'name': 'Amla Juice',
        'source': 'icanbefitter_seed',
        'standard_serving_g': 100.0,
        'standard_serving_desc': '100g',
        'calories_std': 30,
        'calories_per_100g': 30.0,
        'protein_per_100g': 0.5,
        'carbs_per_100g': 7.0,
        'fat_per_100g': 0.1,
        'fiber_per_100g': 0.3,
        'category': 'beverages',
      });
      // The user's own food, exactly as the cloud restore writes it: user_id,
      // approved, no type, no is_custom.
      await HiveService.instance.customBox.put('custom_food_u-1', {
        'id': 'u-1',
        'user_id': testUserId,
        'name': 'Amla Juice',
        'calories_per_100g': 55.0,
        'protein_per_100g': 1.0,
        'carbs_per_100g': 12.0,
        'fat_per_100g': 0.2,
        'fiber_per_100g': 0.4,
        'standard_serving_desc': '1 glass',
        'standard_serving_g': 200.0,
        'calories_std': 110,
        'approved': false,
        'submitted_to_db': false,
        'created_at': '2026-11-02T08:00:00+00:00',
      });
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: LogFoodSheet(initial: LogFoodMode.search),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'amla');
    await tester.pumpAndSettle();

    expect(find.byType(ListTile), findsNWidgets(2),
        reason: 'the own food and the library food, both named Amla Juice');
    expect(find.byKey(const ValueKey('food_search_tag_u-1')), findsOneWidget);
    expect(find.text('Yours'), findsOneWidget,
        reason: 'only the own row carries the tag');
    expect(find.byKey(const ValueKey('food_search_tag_F9005')), findsNothing);
    // own first: the first tile holds the tag
    expect(
        find.descendant(
            of: find.byType(ListTile).first, matching: find.text('Yours')),
        findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byType(ListTile).first);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    final box = HiveService.instance.nutritionBox;
    final written = box.keys
        .whereType<String>()
        .where((k) => k.startsWith('nlog_'))
        .map((k) => Map<String, dynamic>.from(box.get(k) as Map))
        .toList();
    expect(written, hasLength(1));
    final item = (written.single['items'] as List).single as Map;
    expect(item['name'], 'Amla Juice');
    expect((item['calories'] as num).round(), 110,
        reason: 'the OWN row\'s macros (55 kcal / 100 g x 200 g), not the '
            'library food\'s (30 kcal / 100 g)');
  });
}
