// test/widgets/custom_food_unit_sheet_test.dart
//
// Programme step 6b (plan docs/plans/custom-food-unit.md R1): the sheet's `G | ML`
// control. It sits on its own row under the Description / Weight row; the Weight
// field's label and suffix, the heading, the error copy and the share/notice copy
// follow the unit; the macro suffixes stay g; changing the unit moves no field
// text; Save stores the unit through the one writer; an ml food CAN be shared
// since step 6e (the Switch is enabled and there is no hint; a pending food
// shows the same notice for g and ml); the sheet does not overflow at 320 px wide with text scale 1.3.
//
// Mutants (each reddens a check below): the toggle converts the weight number /
// resets it to 100 / clears the fields; the label or suffix ignore the unit; the
// heading ignores it; the error copy is read from only one of its two sources; the
// Switch stays DISABLED for ml (step 6e) / shows its stored value; the notice
// has an ml branch again; Save drops the unit; the toggle is not idempotent.
//
// ⚠ TWO testWidgets, ORDER LOAD-BEARING (root CLAUDE.md section 4.9).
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
import 'package:icanbefitter/features/nutrition/widgets/custom_food_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/your_foods_section.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import '../helpers/large_text.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

const _uid = 'dddd7777-dddd-dddd-dddd-dddddddddddd';
const _gFood = 'a1111111-1111-4111-8111-111111111111';
const _mlFood = 'a2222222-2222-4222-8222-222222222222';
const _pending = 'a3333333-3333-4333-8333-333333333333';

Map<String, dynamic> _food(String id, String name,
        {num servingG = 250, String? unit, bool submitted = false}) =>
    {
      'id': id,
      'user_id': _uid,
      'name': name,
      'calories_per_100g': 40,
      'protein_per_100g': 2,
      'carbs_per_100g': 5,
      'fat_per_100g': 1,
      'fiber_per_100g': 0,
      'standard_serving_desc': '1 cup',
      'standard_serving_g': servingG,
      'approved': false,
      'submitted_to_db': submitted,
      'created_at': '2026-11-02T08:00:00+00:00',
      if (unit != null) 'weight_unit': unit,
    };

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('custom_food_unit_sheet_');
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
      'the unit control: labels, suffix, heading, errors, share and notice '
      'follow it; no field text moves; Save stores it; 320 px fits',
      (tester) async {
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
      await box.put('custom_food_$_gFood', _food(_gFood, 'Plain Dal'));
      await box.put('custom_food_$_mlFood',
          _food(_mlFood, 'Cold Coffee', unit: 'ml'));
      await box.put('custom_food_$_pending',
          _food(_pending, 'Shared Soup', submitted: true));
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
        child: MaterialApp(
          home: Scaffold(
            body: Column(children: [
              Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showCustomFoodSheet(ctx),
                  child: const Text('ADD NEW'),
                ),
              ),
              const Expanded(
                  child: SingleChildScrollView(child: YourFoodsSection())),
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder keyed(String k) => find.byKey(Key(k));
    TextField tf(String k) => tester.widget<TextField>(keyed(k));
    String text(String k) => tf(k).controller!.text;
    String heading() =>
        tester.widget<Text>(keyed('custom_food_nutrition_heading')).data!;
    final box = HiveService.instance.customBox;
    Map<String, dynamic> row(String id) =>
        Map<String, dynamic>.from(box.get('custom_food_$id') as Map);
    Switch theSwitch() => tester.widget<Switch>(find.byType(Switch));
    String? hint() {
      final f = keyed('custom_food_share_hint');
      return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
    }

    Future<void> open(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    Future<void> save(String label) async {
      await tester.tap(find.text(label));
      // A save ends with the sheet gone or an error on it. Its disk writes take
      // as long as they take: a fixed 150 ms was too short on a busy machine
      // (the next tap then met the sheet still open).
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
        if (find.text(label).evaluate().isEmpty ||
            keyed('custom_food_error').evaluate().isNotEmpty) {
          return;
        }
      }
      fail('"$label" neither closed the sheet nor showed an error');
    }

    Future<void> close() async {
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
    }

    // ── An ml food opens in ml: label, suffix, heading, share ──────────
    await open('Cold Coffee');
    expect(keyed('custom_food_unit_toggle'), findsOneWidget);
    expect(find.text('Volume'), findsOneWidget, reason: 'M: label ignores unit');
    expect(find.text('Weight'), findsNothing);
    expect(find.text('ml'), findsOneWidget,
        reason: 'the Weight field suffix is ml (the toggle option reads ML)');
    expect(find.text('g'), findsNWidgets(4),
        reason: 'protein, carbs, fat and fiber STAY g (they are macros in grams)');
    expect(heading(), 'NUTRITION FOR 1 CUP · 250 ml');
    expect(theSwitch().onChanged, isNotNull,
        reason: 'an ml food can be shared (M: the Switch stays disabled)');
    expect(theSwitch().value, isFalse, reason: 'the stored row is not shared');
    expect(hint(), isNull,
        reason: 'M: the old "can\'t be shared yet" hint is still shown for ml');

    // ── Changing the unit moves NO field text, after a dirty field and a
    // weight change (M: the toggle converts the number / resets it to 100 /
    // clears the fields) ──
    await tester.enterText(keyed('custom_food_protein'), '10');
    await tester.enterText(keyed('custom_food_serving_g'), '200');
    await tester.pumpAndSettle();
    const fields = [
      'custom_food_serving_g',
      'custom_food_calories',
      'custom_food_protein',
      'custom_food_carbs',
      'custom_food_fat',
      'custom_food_fiber',
    ];
    final before = {for (final k in fields) k: text(k)};
    expect(before['custom_food_serving_g'], '200');
    expect(before['custom_food_protein'], '10');
    await tester.tap(keyed('custom_food_unit_g'));
    await tester.pumpAndSettle();
    expect({for (final k in fields) k: text(k)}, before,
        reason: 'no g/ml conversion: labels and what is saved change, no text');
    expect(find.text('Weight'), findsOneWidget);
    expect(find.text('Volume'), findsNothing);
    expect(heading(), 'NUTRITION FOR 1 CUP · 200 g');
    expect(theSwitch().onChanged, isNotNull,
        reason: 'g restores the share switch (its earlier value comes back)');
    expect(hint(), isNull, reason: 'all values are known: no hint for g');
    // Tapping the SELECTED unit again changes nothing (idempotent).
    await tester.tap(keyed('custom_food_unit_g'));
    await tester.pumpAndSettle();
    expect({for (final k in fields) k: text(k)}, before);
    await tester.tap(keyed('custom_food_unit_ml'));
    await tester.pumpAndSettle();
    expect({for (final k in fields) k: text(k)}, before);

    // ── The serving error has ONE copy in the unit, on the INLINE path ──
    await tester.enterText(keyed('custom_food_serving_g'), '0');
    await tester.pumpAndSettle();
    await save('Save changes');
    expect(tester.widget<Text>(keyed('custom_food_error')).data,
        'Serving volume must be 1–10,000 ml',
        reason: 'M: the inline copy in _save still says g');
    await tester.tap(keyed('custom_food_unit_g'));
    await tester.pumpAndSettle();
    await save('Save changes');
    expect(tester.widget<Text>(keyed('custom_food_error')).data,
        'Serving weight must be 1–10,000 g');
    expect(row(_mlFood)['weight_unit'], 'ml', reason: 'nothing was written');
    await close();

    // ── Save stores the chosen unit (g food -> ml, and back) ──
    await open('Plain Dal');
    expect(find.text('Weight'), findsOneWidget);
    expect(theSwitch().onChanged, isNotNull);
    await tester.tap(keyed('custom_food_unit_ml'));
    await tester.pumpAndSettle();
    await save('Save changes');
    expect(row(_gFood)['weight_unit'], 'ml', reason: 'M: Save drops the unit');
    expect(row(_gFood)['submitted_to_db'], isFalse);
    // ── Step 6e: the same ml food, Switch turned ON, Save: stored SUBMITTED
    // through the real writer (M: the ml term is back in customFoodShareable;
    // M: the sheet still disables the Switch for ml) ──
    await open('Plain Dal');
    expect(theSwitch().onChanged, isNotNull);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(theSwitch().value, isTrue);
    await save('Save changes');
    expect(row(_gFood)['submitted_to_db'], isTrue,
        reason: 'an ml food with the Switch on is shared');
    expect(row(_gFood)['weight_unit'], 'ml');
    await open('Plain Dal');
    expect(find.text('Volume'), findsOneWidget, reason: 'reopens in ml');
    await tester.tap(keyed('custom_food_unit_g'));
    await tester.pumpAndSettle();
    await save('Save changes');
    expect(row(_gFood)['weight_unit'], 'g',
        reason: 'an ml-to-g edit states g, so the push overwrites the cloud ml');

    // ── A PENDING shared food: the same notice for g and ml ──
    await open('Shared Soup');
    var notice =
        tester.widget<Text>(keyed('custom_food_review_notice')).data!;
    expect(notice, contains('until you share it again'));
    await tester.tap(keyed('custom_food_unit_ml'));
    await tester.pumpAndSettle();
    notice = tester.widget<Text>(keyed('custom_food_review_notice')).data!;
    expect(notice, contains('until you share it again'),
        reason: 'one notice for g and ml since step 6e (M: the ml branch is back)');
    expect(notice, isNot(contains("can't be shared yet")));
    expect(find.byType(Switch), findsNothing,
        reason: 'a submitted food hides the share switch entirely');
    await save('Save changes');
    expect(row(_pending)['weight_unit'], 'ml');
    expect(row(_pending)['submitted_to_db'], isFalse,
        reason: 'the food left the review queue');

    // ── The create path: an ml drink is stored ml ──
    await tester.tap(find.text('ADD NEW'));
    await tester.pumpAndSettle();
    expect(find.text('Weight'), findsOneWidget, reason: 'a new food is grams');
    await tester.enterText(find.byType(TextField).first, 'Fresh Latte');
    await tester.enterText(keyed('custom_food_calories'), '90');
    await tester.tap(keyed('custom_food_unit_ml'));
    await tester.pumpAndSettle();
    await tester.enterText(keyed('custom_food_serving_g'), '300');
    await tester.pumpAndSettle();
    await save('Save Custom Food');
    final created = box.keys
        .whereType<String>()
        .map((k) => Map<String, dynamic>.from(box.get(k) as Map))
        .singleWhere((r) => r['name'] == 'Fresh Latte');
    expect(created['weight_unit'], 'ml');
    expect(created['standard_serving_g'], 300);
    expect(created['submitted_to_db'], isFalse);

    // ── 320 px wide, text scale 1.3: the sheet lays out with no exception ──
    tester.view.physicalSize = const Size(320, 2400);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: Column(children: [
              Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showCustomFoodSheet(ctx,
                      existing: Map<String, dynamic>.from(
                          box.get('custom_food_$_mlFood') as Map)),
                  child: const Text('OPEN ML'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN ML'));
    await tester.pumpAndSettle();
    expect(keyed('custom_food_unit_toggle'), findsOneWidget);
    expect(tester.takeException(), isNull,
        reason: 'M: a fixed-width label row overflows a 320 px column at 1.3x');
    // The upload and the summary wait for the writes to stop (scale 2b).
    SyncService.instance.cancelDelayedPushes();
  });

  testWidgets(
      'large text on a 320-wide phone: the YOUR FOODS chips keep their two lines inside the strip (scale 1.3)',
      (tester) async {
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await tester.runAsync(() async {
      Hive.init(tempDir.path);
      GuardedBox.testBypassOwnership = true;
      await HiveService.instance.init();
      await HiveUserSession.openForUser(_uid);
      final box = HiveService.instance.customBox;
      await box.clear();
      await box.put('custom_food_$_gFood', _food(_gFood, 'Plain Dal'));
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
    useLargeTextPhone(tester, textScale: 1.3);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: YourFoodsSection()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(find.text('Plain Dal'), findsOneWidget);
    expect(find.text('DRAFT'), findsOneWidget);
    // the status line is inside the chip: its bottom is not past the chip's
    final chip = tester.getRect(find.ancestor(
        of: find.text('DRAFT'), matching: find.byType(Container)).first);
    expect(tester.getBottomRight(find.text('DRAFT')).dy,
        lessThanOrEqualTo(chip.bottom + 0.5));
    expect(textsPastTheEdge(tester), isEmpty);
  });
}
