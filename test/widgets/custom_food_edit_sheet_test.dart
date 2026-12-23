// test/widgets/custom_food_edit_sheet_test.dart
//
// Programme step 4a (OI-558 item 1, docs/plans/custom-food-manage.md): tapping a
// chip under YOUR FOODS opens the sheet PREFILLED with that food, saving edits
// the SAME food (it used to open a blank "Add Custom Food" form that added a
// second entry), a name another food holds is refused inline, and the review
// notice shows only for a food that is submitted and not approved.
//
// Mutants (each reddens a test below): the chip passes no food (blank form); the
// sheet saves through create instead of edit; the duplicate refusal closes the
// sheet; the notice shown for every food / for none.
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

Map<String, dynamic> _cloudRow(String id, String name,
        {bool submitted = false, bool approved = false, num cal = 55}) =>
    {
      'id': id,
      'user_id': _uid,
      'name': name,
      'calories_per_100g': cal,
      'protein_per_100g': 1,
      'carbs_per_100g': 12,
      'fat_per_100g': 0.2,
      'fiber_per_100g': 0.4,
      'standard_serving_desc': '1 glass',
      'standard_serving_g': 200,
      'calories_std': (cal * 2).round(),
      'approved': approved,
      'submitted_to_db': submitted,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('custom_food_edit_sheet_');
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
      'a chip opens the PREFILLED sheet; saving edits the same food; a taken '
      'name is refused inline and the sheet stays; the review notice follows '
      'the food\'s status', (tester) async {
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      Hive.init(tempDir.path);
      GuardedBox.testBypassOwnership = true;
      await HiveService.instance.init();
      await HiveUserSession.openForUser(_uid);
      final box = HiveService.instance.customBox;
      await box.clear();
      // Restored shape: uuid key, no type, no is_custom.
      await box.put('custom_food_$_u1', _cloudRow(_u1, 'Amla Juice'));
      await box.put('custom_food_$_u2', _cloudRow(_u2, 'Mango Lassi'));
      await box.put('custom_food_$_u3',
          _cloudRow(_u3, 'Shared Dal', submitted: true));
      await box.put('custom_food_$_u4',
          _cloudRow(_u4, 'Approved Dal', submitted: true, approved: true));
    });

    // A successful Save leaves Hive done-events in the fake-async zone: close
    // the session here, pumping and draining real time (memory
    // feedback_testwidgets_save_leaves_hive_close_hang), or tearDownAll hangs.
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

    // Programme step 6a: the fields are found by KEY (the sheet's order is now
    // name, serving description, serving weight, then the nutrition for ONE
    // serving), and the numbers are per serving.
    TextField field(int i) => tester.widget<TextField>(find.byType(TextField).at(i));
    TextField byKey(String k) => tester.widget<TextField>(find.byKey(Key(k)));
    Finder keyed(String k) => find.byKey(Key(k));

    // 1. Open Amla Juice: PREFILLED, titled Edit.
    await tester.tap(find.text('Amla Juice'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Custom Food'), findsOneWidget,
        reason: 'a chip tap must not open the blank "Add Custom Food" form');
    expect(find.text('Save changes'), findsOneWidget);
    expect(field(0).controller!.text, 'Amla Juice');
    // 55 per 100 g at a 200 g serving is 110 for ONE serving.
    expect(byKey('custom_food_calories').controller!.text, '110');
    expect(byKey('custom_food_serving_desc').controller!.text, '1 glass');
    expect(byKey('custom_food_serving_g').controller!.text, '200');
    expect(find.byKey(const Key('custom_food_review_notice')), findsNothing,
        reason: 'a plain food has no review to leave');
    expect(find.text('Share with AVYA community'), findsOneWidget,
        reason: 'an unshared food can be shared from the edit sheet '
            '(M: toggle hidden for every edit)');

    // 2. Edit the calories and save: the SAME food changes, the count holds.
    await tester.enterText(keyed('custom_food_calories'), '120'); // per serving
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
    final box = HiveService.instance.customBox;
    final foodKeys = box.keys
        .whereType<String>()
        .where((k) => k.startsWith('custom_food_'))
        .toList();
    expect(foodKeys, hasLength(4), reason: 'saving added no second entry');
    final edited = Map<String, dynamic>.from(box.get('custom_food_$_u1') as Map);
    expect(edited['id'], _u1);
    expect(edited['calories_per_100g'], 60,
        reason: '120 for a 200 g serving is 60 per 100 g');
    expect(edited['calories_std'], 120, reason: '60 per 100 g x 200 g');
    // Every other field survives the save (M: a dropped argument in the
    // notifier or the sheet zeroes or resets it).
    expect(edited['fiber_per_100g'], 0.4,
        reason: 'a field the user did not touch keeps its STORED per-100 g value');
    expect(edited['protein_per_100g'], 1);
    expect(edited['standard_serving_desc'], '1 glass');
    expect(edited['standard_serving_g'], 200);
    expect(find.text('Edit Custom Food'), findsNothing, reason: 'sheet closed');

    // 3. A name another food holds: refused inline, the sheet stays, no write.
    await tester.tap(find.text('Mango Lassi'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), ' amla juice ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('custom_food_error')), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const Key('custom_food_error')))
            .data,
        contains('You already have a food named "amla juice"'),
        reason: 'the duplicate text, not the generic one '
            '(M: the code check replaced by false)');
    expect(find.text('Edit Custom Food'), findsOneWidget,
        reason: 'the sheet stays open on a refusal');
    expect((box.get('custom_food_$_u2') as Map)['name'], 'Mango Lassi');
    // The user can fix the name and save again (M: _saving never reset).
    await tester.enterText(find.byType(TextField).at(0), 'Mango Lassi Sweet');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
    expect((box.get('custom_food_$_u2') as Map)['name'], 'Mango Lassi Sweet',
        reason: 'the second Save went through');
    expect(find.text('Edit Custom Food'), findsNothing);

    // 4. The review notice: submitted and not approved only.
    await tester.tap(find.text('Shared Dal'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('custom_food_review_notice')), findsOneWidget,
        reason: 'a shared, not yet approved food: a change withdraws it');
    expect(find.text('Share with AVYA community'), findsNothing,
        reason: 'a submitted food shows no toggle the writer would ignore '
            '(M: toggle always shown)');
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Approved Dal'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('custom_food_review_notice')), findsNothing,
        reason: 'an approved food shows no review notice: it is locked '
            '(step 4c, the read-only sheet is pinned in '
            'custom_food_lock_sheet_test.dart)');
    expect(find.text('Save changes'), findsNothing,
        reason: 'an approved food offers no Save');
    await tester.tap(find.byKey(const Key('custom_food_locked_close')));
    await tester.pumpAndSettle();

    // 5. The food vanishes under the open sheet (a sign-out wipe): the save
    // says so, it does not offer a retry that can never work.
    await tester.tap(find.text('Shared Dal'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => box.delete('custom_food_$_u3'));
    await tester.tap(find.text('Save changes'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<Text>(find.byKey(const Key('custom_food_error')))
            .data,
        contains('no longer in your list'));
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // 6. CREATE through the same sheet: every field the sheet collects reaches
    // the stored row (M: a dropped argument in addCustomFood or the sheet).
    await tester.tap(find.text('+ ADD CUSTOM'));
    await tester.pumpAndSettle();
    expect(find.text('Add Custom Food'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'Brand New Food');
    await tester.enterText(keyed('custom_food_calories'), '101');
    await tester.enterText(keyed('custom_food_protein'), '5');
    await tester.enterText(keyed('custom_food_carbs'), '10');
    await tester.enterText(keyed('custom_food_fat'), '2');
    await tester.enterText(keyed('custom_food_fiber'), '2.5');
    await tester.enterText(keyed('custom_food_serving_desc'), '1 bowl');
    await tester.enterText(keyed('custom_food_serving_g'), '55');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Custom Food'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
    final created = box.keys
        .whereType<String>()
        .map((k) => Map<String, dynamic>.from(box.get(k) as Map))
        .firstWhere((r) => r['name'] == 'Brand New Food');
    expect(created['submitted_to_db'], isTrue, reason: 'the share toggle');
    // Typed for ONE 55 g serving, stored per 100 g (x 100 / 55, 4 decimals).
    expect(created['fiber_per_100g'], 4.5455);
    expect(created['calories_per_100g'], 183.6364);
    expect(created['standard_serving_desc'], '1 bowl');
    expect(created['standard_serving_g'], 55);
    expect(created['calories_std'], 101,
        reason: 'the serving value is the number typed for the serving');
    // The upload and the summary wait for the writes to stop (scale 2b).
    SyncService.instance.cancelDelayedPushes();
  });
}
