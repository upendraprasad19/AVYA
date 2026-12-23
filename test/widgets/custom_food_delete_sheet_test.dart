// test/widgets/custom_food_delete_sheet_test.dart
//
// Programme step 4b (OI-577, docs/plans/custom-food-delete.md): the edit sheet
// offers "DELETE FOOD" (edit mode only), a confirm dialog with the one neutral
// copy, a delete that closes the sheet and removes the chip, a second tap that
// cannot start a second delete, a food that vanished under the open sheet
// ("no longer in your list", the sheet stays), and the `disable_custom_food_delete`
// switch that removes the action.
//
// Mutants (each reddens a test below): the action shown in create mode; the
// action shown with the switch set; no confirm dialog; CANCEL deleting; the
// `_deleting` flag missing (the button stays live under the dialog); the sheet
// staying open after a delete; the not_found branch showing the generic text.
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
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/pending_custom_food_deletes.dart';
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

Map<String, dynamic> _cloudRow(String id, String name) => {
      'id': id,
      'user_id': _uid,
      'name': name,
      'calories_per_100g': 55,
      'protein_per_100g': 1,
      'carbs_per_100g': 12,
      'fat_per_100g': 0.2,
      'fiber_per_100g': 0.4,
      'standard_serving_desc': '1 glass',
      'standard_serving_g': 200,
      'calories_std': 110,
      'approved': false,
      'submitted_to_db': false,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

/// Real time for the writer's Hive I/O, then the frames the sheet's
/// continuation needs (it resumes in a later real-zone turn than the write).
Future<void> settleReal(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('custom_food_delete_sheet_');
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
        // The confirm dialog's title is AppTypography.h3 (Fraunces w600).
        Text('w',
            style: GoogleFonts.getFont('Fraunces',
                fontWeight: FontWeight.w600)),
      ]),
    ));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'DELETE FOOD: edit mode only, confirm first, CANCEL keeps the food, '
      'DELETE closes the sheet and removes the chip, the second tap is dead '
      'while the dialog is open, a vanished food keeps the sheet open, the '
      'switch removes the action', (tester) async {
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
      await box.put('custom_food_$_u1', _cloudRow(_u1, 'Amla Juice'));
      await box.put('custom_food_$_u2', _cloudRow(_u2, 'Mango Lassi'));
      await box.put('custom_food_$_u3', _cloudRow(_u3, 'Guava Shake'));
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

    final deleteButton = find.byKey(const Key('custom_food_delete'));
    final box = HiveService.instance.customBox;

    // 1. CREATE mode has no delete action (M: shown in create mode).
    await tester.tap(find.text('+ ADD CUSTOM'));
    await tester.pumpAndSettle();
    expect(find.text('Add Custom Food'), findsOneWidget);
    expect(deleteButton, findsNothing);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // 2. EDIT mode: the action shows; the tap asks first, with the one copy.
    await tester.tap(find.text('Amla Juice'));
    await tester.pumpAndSettle();
    expect(deleteButton, findsOneWidget);
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    expect(find.text('Delete this food?'), findsOneWidget,
        reason: 'a delete must be confirmed (M: no dialog)');
    final text = tester
        .widget<Text>(find.byKey(const Key('custom_food_delete_text')))
        .data!;
    expect(text, contains('Delete "Amla Juice"?'));
    expect(text, contains('removed from your foods'));
    expect(text, contains('Votes already cast'));
    expect(text, contains('Meals you logged keep their numbers.'));
    // The flag: while the dialog is open the action is dead (M: no _deleting).
    expect(tester.widget<TextButton>(deleteButton).onPressed, isNull);

    // 3. CANCEL keeps the food and re-enables the action (M: CANCEL deletes).
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Custom Food'), findsOneWidget);
    expect(box.containsKey('custom_food_$_u1'), isTrue);
    expect(PendingCustomFoodDeletes.read(), isEmpty);
    expect(tester.widget<TextButton>(deleteButton).onPressed, isNotNull);

    // 4. DELETE: the sheet closes, the chip is gone, the entry is queued.
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('custom_food_delete_confirm')));
    await settleReal(tester);
    expect(find.text('Edit Custom Food'), findsNothing,
        reason: 'the sheet closes (M: stays open)');
    expect(find.text('Amla Juice'), findsNothing,
        reason: 'the chip disappears');
    expect(find.text('Deleted "Amla Juice"'), findsOneWidget);
    expect(box.containsKey('custom_food_$_u1'), isFalse);
    expect(PendingCustomFoodDeletes.isQueuedId(_u1), isTrue);

    // 4b. While a delete is IN FLIGHT the sheet's Save is dead too (the
    // writer is parked at its hook): an edit must not race the delete
    // (M: no `!_deleting` on Save).
    final gate = Completer<void>();
    final parked = Completer<void>();
    NutritionWriteService.debugAfterCustomFoodDeleteQueuedForTests = () async {
      parked.complete();
      await gate.future;
    };
    addTearDown(() => NutritionWriteService
        .debugAfterCustomFoodDeleteQueuedForTests = null);
    await tester.tap(find.text('Guava Shake'));
    await tester.pumpAndSettle();
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('custom_food_delete_confirm')));
    // The writer's continuations live in the fake-async zone: they need a pump
    // between each stretch of real time, or the park is never reached.
    for (var i = 0; i < 40 && !parked.isCompleted; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(parked.isCompleted, isTrue, reason: 'the writer reached its hook');
    await tester.pump();
    expect(
        tester
            .widget<ElevatedButton>(
                find.widgetWithText(ElevatedButton, 'Save changes'))
            .onPressed,
        isNull,
        reason: 'the delete is in flight: Save must not start an edit');
    gate.complete();
    await settleReal(tester);
    expect(find.text('Edit Custom Food'), findsNothing);

    // 5. A food that vanished under the open sheet: the sheet says so and
    // stays (M: the generic text).
    await tester.tap(find.text('Mango Lassi'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => box.delete('custom_food_$_u2'));
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('custom_food_delete_confirm')));
    await settleReal(tester);
    expect(
        tester
            .widget<Text>(find.byKey(const Key('custom_food_error')))
            .data,
        contains('no longer in your list'));
    expect(find.text('Edit Custom Food'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // 6. The switch removes the action (M: shown with the switch set).
    await tester.runAsync(() => box.put('custom_food_$_u2', _cloudRow(_u2, 'Mango Lassi')));
    await tester.runAsync(() => HiveService.instance.configBox
        .put('disable_custom_food_delete', true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mango Lassi'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Custom Food'), findsOneWidget);
    expect(deleteButton, findsNothing);
    // The upload and the summary wait for the writes to stop (scale 2b).
    SyncService.instance.cancelDelayedPushes();
  });
}
