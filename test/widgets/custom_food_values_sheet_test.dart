// test/widgets/custom_food_values_sheet_test.dart
//
// Programme step 6a (plan docs/plans/custom-food-values.md): the sheet takes the
// serving weight FIRST and the nutrition FOR ONE SERVING; a blank is unknown; a
// field the user did not touch keeps its STORED per-100 g value (a seed text,
// not a sticky flag, decides: typing and deleting stays clean); a valid weight
// change re-derives the clean fields and moves every seed; an invalid weight
// converts nothing.
//
// Mutants (each reddens a test below): the dirty rule compares to the first seed
// not the current one; a sticky onChanged flag; the weight change re-derives
// from the TEXT; the seeds not rewritten on a weight change; the weight not
// validated first (NaN); a blank saved as 0; the lone `.` parsed; 0 treated as
// unknown; calories always converted; the share toggle shown while a macro is
// blank; the hint missing; the order swapped; the placeholder `0`.
//
// ⚠ TWO testWidgets, ORDER LOAD-BEARING (root CLAUDE.md section 4.9): the first
// renders the fonts with NO path_provider mock; the second mocks path_provider and
// opens real Hive, awaiting the writer inside `runAsync`.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/nutrition/widgets/your_foods_section.dart';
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

const _uid = 'eeee8888-eeee-eeee-eeee-eeeeeeeeeeee';
const _u1 = 'a1111111-1111-4111-8111-111111111111';
const _u2 = 'a2222222-2222-4222-8222-222222222222';
const _u3 = 'a3333333-3333-4333-8333-333333333333';
const _u4 = 'a4444444-4444-4444-8444-444444444444';

Map<String, dynamic> _food(String id, String name,
        {num cal = 100,
        num? protein = 6,
        num carbs = 10,
        num fat = 2,
        num? fiber = 1,
        num servingG = 150,
        bool submitted = false}) =>
    {
      'id': id,
      'user_id': _uid,
      'name': name,
      'calories_per_100g': cal,
      'protein_per_100g': protein,
      'carbs_per_100g': carbs,
      'fat_per_100g': fat,
      'fiber_per_100g': fiber,
      'standard_serving_desc': '1 bowl',
      'standard_serving_g': servingG,
      'approved': false,
      'submitted_to_db': submitted,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('custom_food_values_sheet_');
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  // ---- FIRST, and Hive-free / path_provider-free by design. ----
  testWidgets('primes google_fonts fallbacks before path_provider is mocked',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        Text('w', style: GoogleFonts.getFont('DM Sans')),
        Text('w',
            style: GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w600)),
        Text('w',
            style: GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w800)),
        Text('w',
            style: GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w900)),
        Text('w',
            style: GoogleFonts.getFont('JetBrains Mono',
                fontWeight: FontWeight.w600)),
        Text('w',
            style: GoogleFonts.getFont('JetBrains Mono',
                fontWeight: FontWeight.w700)),
      ]),
    ));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'per-serving entry: order, placeholders, prefill, re-derive, validation, '
      'the dirty rule and what Save stores', (tester) async {
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    tester.view.physicalSize = const Size(1200, 2800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      Hive.init(tempDir.path);
      GuardedBox.testBypassOwnership = true;
      await HiveService.instance.init();
      await HiveUserSession.openForUser(_uid);
      final box = HiveService.instance.customBox;
      await box.clear();
      // 33.37 per 100 g at 150 g shows 50.1 and cannot round trip through it.
      await box.put(
          'custom_food_$_u1',
          _food(_u1, 'Shared Cal',
              cal: 33.37, protein: 5, carbs: 7, fat: 1, fiber: null,
              submitted: true));
      // A legacy 12.3 per 100 g at 30 g shows 3.7 (3.69 rounded).
      await box.put(
          'custom_food_$_u2',
          _food(_u2, 'Legacy Protein',
              protein: 12.3, servingG: 30, submitted: true));
      await box.put('custom_food_$_u3', _food(_u3, 'Density'));
      await box.put('custom_food_$_u4',
          _food(_u4, 'Blank Me', submitted: true));
    });

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      final closing = HiveUserSession.closeAll();
      var done = false;
      unawaited(closing.whenComplete(() => done = true));
      for (var i = 0; i < 40 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await closing;
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: YourFoodsSection())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder keyed(String k) => find.byKey(Key(k));
    TextField tf(String k) => tester.widget<TextField>(keyed(k));
    String text(String k) => tf(k).controller!.text;
    final box = HiveService.instance.customBox;
    Map<String, dynamic> row(String id) =>
        Map<String, dynamic>.from(box.get('custom_food_$id') as Map);

    Future<void> save(String label) async {
      await tester.tap(find.text(label));
      // Save writes to the disk in real time, then closes the sheet; a refusal
      // shows its line at once. Wait for one of the two: with 150 ms alone a
      // busy machine closed the NEXT sheet (load 25, 2026-12-24, twice).
      for (var i = 0; i < 200; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pumpAndSettle();
        if (keyed('custom_food_serving_g').evaluate().isEmpty ||
            keyed('custom_food_error').evaluate().isNotEmpty) {
          return;
        }
      }
      fail('"$label" neither closed the sheet nor showed an error');
    }

    Future<void> open(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    // ── Layout, copy, placeholders (the sheet opened on a food) ──────────
    await open('Shared Cal');
    expect(
        tester.getTopLeft(keyed('custom_food_serving_g')).dy,
        lessThan(tester.getTopLeft(keyed('custom_food_calories')).dy),
        reason: 'the serving comes FIRST: the nutrition is for that serving '
            '(M: order swapped)');
    expect(tester.getTopLeft(keyed('custom_food_serving_desc')).dy,
        lessThan(tester.getTopLeft(keyed('custom_food_calories')).dy));
    expect(
        tester.widget<Text>(keyed('custom_food_nutrition_heading')).data,
        'NUTRITION FOR 1 BOWL · 150 g');
    expect(tf('custom_food_protein').decoration!.hintText, 'unknown');
    expect(tf('custom_food_carbs').decoration!.hintText, 'unknown');
    expect(tf('custom_food_fat').decoration!.hintText, 'unknown');
    expect(tf('custom_food_fiber').decoration!.hintText, 'optional');
    expect(tf('custom_food_calories').decoration!.hintText, '0',
        reason: 'calories keeps 0; no macro placeholder is 0 (M: placeholder 0)');
    expect(keyed('custom_food_unknown_help'), findsOneWidget);
    // Prefill: 33.37 per 100 g at 150 g is 50.055 -> "50.1"; unknown fiber blank.
    expect(text('custom_food_calories'), '50.1');
    expect(text('custom_food_protein'), '7.5');
    expect(text('custom_food_fiber'), '');

    // ── A valid weight change re-derives the CLEAN fields from the stored
    // per-100 g (not from the text); a dirty field keeps what was typed ──
    await tester.enterText(keyed('custom_food_protein'), '10');
    await tester.enterText(keyed('custom_food_serving_g'), '200');
    await tester.pumpAndSettle();
    expect(text('custom_food_calories'), '66.7',
        reason: '33.37 x 200 / 100 = 66.74 (M: re-derived from the text 50.1)');
    expect(text('custom_food_carbs'), '14');
    expect(text('custom_food_protein'), '10',
        reason: 'a typed value is not overwritten by a weight change');
    expect(tester.widget<Text>(keyed('custom_food_nutrition_heading')).data,
        'NUTRITION FOR 1 BOWL · 200 g');

    // ── An INVALID weight converts and re-derives nothing, shows no NaN ──
    await tester.enterText(keyed('custom_food_serving_g'), '0');
    await tester.pumpAndSettle();
    expect(text('custom_food_calories'), '66.7');
    expect(tester.widget<Text>(keyed('custom_food_nutrition_heading')).data,
        'NUTRITION FOR 1 BOWL');
    await save('Save changes');
    expect(tester.widget<Text>(keyed('custom_food_error')).data,
        'Serving weight must be 1–10,000 g',
        reason: 'the weight is validated BEFORE any division (M: NaN passes)');
    expect(row(_u1)['calories_per_100g'], 33.37, reason: 'nothing was written');
    for (final bad in ['', '.', '20000']) {
      await tester.enterText(keyed('custom_food_serving_g'), bad);
      await tester.pumpAndSettle();
      await save('Save changes');
      expect(tester.widget<Text>(keyed('custom_food_error')).data,
          'Serving weight must be 1–10,000 g',
          reason: 'weight "$bad"');
      expect(row(_u1)['calories_per_100g'], 33.37);
    }
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // ── Untouched save: stored values, serving weight and the shared status
    // are exactly what they were (no round trip through "50.1") ──
    await open('Shared Cal');
    await save('Save changes');
    var r = row(_u1);
    expect(r['calories_per_100g'], 33.37,
        reason: 'a clean field keeps the STORED value (M: converted back from '
            'the shown text 50.1 gives 33.4)');
    expect(r['protein_per_100g'], 5);
    expect(r['fiber_per_100g'], isNull);
    expect(r.containsKey('fiber_per_100g'), isTrue);
    expect(r['standard_serving_g'], 150);
    expect(r['submitted_to_db'], isTrue,
        reason: 'a no-op save does not withdraw a shared food from review');

    await open('Legacy Protein');
    expect(text('custom_food_protein'), '3.7');
    await save('Save changes');
    r = row(_u2);
    expect(r['protein_per_100g'], 12.3);
    expect(r['submitted_to_db'], isTrue);

    // ── Type and delete, and clear and retype the seed, stay CLEAN ───────
    await open('Legacy Protein');
    // number-field 3b: a second decimal is REFUSED (the field keeps 3.7;
    // it used to be cut to 3.7), so the field stays clean either way.
    await tester.enterText(keyed('custom_food_protein'), '3.71');
    expect(text('custom_food_protein'), '3.7');
    await tester.enterText(keyed('custom_food_protein'), '3.7');
    await tester.enterText(keyed('custom_food_carbs'), '');
    await tester.enterText(keyed('custom_food_carbs'), '3');
    await tester.pumpAndSettle();
    // carbs: 10 per 100 g at 30 g is 3: retyping the seed is clean.
    await save('Save changes');
    r = row(_u2);
    expect(r['protein_per_100g'], 12.3,
        reason: 'M: a sticky onChanged flag converts 3.7 and stores 12.3333');
    expect(r['carbs_per_100g'], 10);
    expect(r['submitted_to_db'], isTrue);

    // ── number-field 3b (diagnose 6a1c4f): a decimal COMMA keeps its decimal.
    // The old `allow(^\d*\.?\d{0,1})` kept only its match, so `1,5` was
    // saved as 1 with no sign to the user.
    await open('Legacy Protein'); // 30 g serving
    await tester.enterText(keyed('custom_food_fat'), '1,5');
    await tester.pumpAndSettle();
    expect(text('custom_food_fat'), '1.5');
    await save('Save changes');
    r = row(_u2);
    expect(r['fat_per_100g'], closeTo(5.0, 1e-9),
        reason: '1.5 g per 30 g serving is 5 per 100 g (cut: 1 g, 3.33)');

    // ── Weight-only edit keeps the density; the serving weight IS content ──
    await open('Density');
    await tester.enterText(keyed('custom_food_serving_g'), '300');
    await tester.pumpAndSettle();
    expect(text('custom_food_protein'), '18',
        reason: '6 per 100 g at 300 g (clean fields follow the weight)');
    await save('Save changes');
    r = row(_u3);
    expect(r['protein_per_100g'], 6);
    expect(r['calories_per_100g'], 100,
        reason: 'calories obeys the same clean rule');
    expect(r['standard_serving_g'], 300);

    // ── A typed value, then a weight change: converted with the NEW weight ──
    await open('Density'); // now 300 g: protein 18 shown
    await tester.enterText(keyed('custom_food_protein'), '12');
    await tester.enterText(keyed('custom_food_serving_g'), '200');
    await tester.pumpAndSettle();
    await save('Save changes');
    expect(row(_u3)['protein_per_100g'], 6,
        reason: '12 for a 200 g serving is 6 per 100 g');

    // ── A dirty field typed back to its OLD seed after a weight change is
    // still dirty: what the screen shows is what Save stores ──
    await open('Density'); // 200 g, protein shows 12
    await tester.enterText(keyed('custom_food_protein'), '10'); // dirty
    await tester.enterText(keyed('custom_food_serving_g'), '100'); // new seed 6
    await tester.pumpAndSettle();
    await tester.enterText(keyed('custom_food_protein'), '12'); // the OLD seed
    await tester.pumpAndSettle();
    await save('Save changes');
    expect(row(_u3)['protein_per_100g'], 12,
        reason: '12 for a 100 g serving is 12 per 100 g, not the stored 6 '
            '(M: seeds not rewritten on a weight change)');

    // ── Blank over a known value: stored null, key present; the shared food
    // is withdrawn ──
    await open('Blank Me');
    await tester.enterText(keyed('custom_food_protein'), '');
    await tester.pumpAndSettle();
    expect(keyed('custom_food_share_hint'), findsNothing,
        reason: 'a SUBMITTED food shows neither the toggle nor the hint');
    await save('Save changes');
    r = row(_u4);
    expect(r.containsKey('protein_per_100g'), isTrue);
    expect(r['protein_per_100g'], isNull, reason: 'M: a blank saved as 0');
    expect(r['protein_std'], isNull);
    expect(r['submitted_to_db'], isFalse);

    // ── A description-only edit keeps every stored value, null included ──
    await open('Blank Me');
    expect(text('custom_food_protein'), '');
    await tester.enterText(keyed('custom_food_serving_desc'), '1 cup');
    await tester.pumpAndSettle();
    await save('Save changes');
    r = row(_u4);
    expect(r['standard_serving_desc'], '1 cup');
    expect(r['protein_per_100g'], isNull);
    expect(r['carbs_per_100g'], 10);

    // ── CREATE: typed for a 150 g serving, stored per 100 g; blank and a
    // lone dot are unknown; a typed 0 is a KNOWN zero ──
    await tester.tap(find.text('+ ADD CUSTOM'));
    await tester.pumpAndSettle();
    expect(find.text('Add Custom Food'), findsOneWidget);
    expect(keyed('custom_food_share_hint'), findsOneWidget,
        reason: 'a new food has blanks: no toggle, one hint line (M: toggle '
            'shown while a macro is blank)');
    expect(find.byType(Switch), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), 'Brand New');
    await tester.enterText(keyed('custom_food_serving_g'), '150');
    await tester.enterText(keyed('custom_food_calories'), '120');
    await tester.enterText(keyed('custom_food_protein'), '.');
    await tester.enterText(keyed('custom_food_fat'), '0');
    await tester.enterText(keyed('custom_food_carbs'), '30');
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNothing,
        reason: 'protein is still blank (a lone dot)');
    await save('Save Custom Food');
    final created = box.keys
        .whereType<String>()
        .map((k) => Map<String, dynamic>.from(box.get(k) as Map))
        .firstWhere((x) => x['name'] == 'Brand New');
    expect(created['calories_per_100g'], 80.0, reason: '120 / 150 x 100');
    expect(created['carbs_per_100g'], 20.0);
    expect(created['fat_per_100g'], 0.0, reason: 'a typed 0 is KNOWN');
    expect(created['protein_per_100g'], isNull);
    expect(created['fiber_per_100g'], isNull);
    expect(created['calories_std'], 120);
    expect(created['protein_std'], isNull);
    expect(created['submitted_to_db'], isFalse);

    // ── The toggle appears once calories, protein, carbs and fat are known ──
    await tester.tap(find.text('+ ADD CUSTOM'));
    await tester.pumpAndSettle();
    await tester.enterText(keyed('custom_food_calories'), '100');
    await tester.enterText(keyed('custom_food_protein'), '5');
    await tester.enterText(keyed('custom_food_carbs'), '5');
    await tester.enterText(keyed('custom_food_fat'), '5');
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsOneWidget);
    expect(keyed('custom_food_share_hint'), findsNothing,
        reason: 'fiber is optional: it does not hold the toggle back');
    // The upload and the summary wait for the writes to stop (scale 2b).
    SyncService.instance.cancelDelayedPushes();
  });
}
