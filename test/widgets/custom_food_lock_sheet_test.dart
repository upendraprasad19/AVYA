// test/widgets/custom_food_lock_sheet_test.dart
//
// Programme step 4c (OI-588, docs/plans/custom-food-lock.md 2.5): a
// community-approved food opens READ-ONLY. Every input is disabled (name,
// serving description, serving weight, the five values, the g/ml toggle),
// there is no Save, no DELETE FOOD, no Estimate, no share switch and no review
// notice; one note line and one Close button. An unapproved food is unchanged.
// A sheet opened BEFORE the food was approved still holds a snapshot: its Save
// and its delete are refused by the writer and answered with the `food_locked`
// copy (the writer is the authority; the sheet has no guard of its own).
//
// Mutants (each reddens a test below): the sheet ignores the lock; the name
// field (key `custom_food_name`), the description, the weight, a value field or
// the unit toggle left live; Save, Delete or Estimate still shown; the save
// path or the delete path without a `food_locked` arm (falls to the generic
// copy); the switch ignored by the notifier.
//
// ⚠ TWO testWidgets, ORDER LOAD-BEARING (root CLAUDE.md section 4.9): the first
// renders the fonts with NO path_provider mock; the second mocks path_provider
// and opens real Hive, awaiting the writer inside `runAsync`.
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
import 'package:icanbefitter/core/theme/colors.dart';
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
        {bool submitted = false, bool approved = false}) =>
    {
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
      'approved': approved,
      'submitted_to_db': submitted,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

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
    tempDir = Directory.systemTemp.createTempSync('custom_food_lock_sheet_');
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
        Text('w',
            style: GoogleFonts.getFont('Fraunces',
                fontWeight: FontWeight.w600)),
      ]),
    ));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'an approved food opens read-only; an unapproved one is unchanged; a '
      'sheet opened before the approval has Save and Delete refused with the '
      'locked copy; the switch opens the approved food editable',
      (tester) async {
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
      await box.put('custom_food_$_u1',
          _cloudRow(_u1, 'Approved Dal', submitted: true, approved: true));
      await box.put('custom_food_$_u2', _cloudRow(_u2, 'Plain Juice'));
      await box.put('custom_food_$_u3', _cloudRow(_u3, 'Late Lassi'));
      // Approved but not (any longer) submitted: the share switch must still
      // be hidden on a locked sheet.
      await box.put('custom_food_$_u4',
          _cloudRow(_u4, 'Approved Draft', submitted: false, approved: true));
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

    final box = HiveService.instance.customBox;
    Finder key(String k) => find.byKey(Key(k));
    bool enabled(String k) =>
        tester.widget<TextField>(key(k)).enabled ?? true;

    // 1. The approved food: read-only.
    await tester.tap(find.text('Approved Dal'));
    await tester.pumpAndSettle();
    expect(find.text('Custom Food'), findsOneWidget);
    expect(find.text('Edit Custom Food'), findsNothing);
    for (final k in const [
      'custom_food_name',
      'custom_food_serving_desc',
      'custom_food_serving_g',
      'custom_food_calories',
      'custom_food_protein',
      'custom_food_carbs',
      'custom_food_fat',
      'custom_food_fiber',
    ]) {
      expect(enabled(k), isFalse,
          reason: '$k must be read-only (M: a field left live)');
    }
    // The prefilled values are still shown (seeded exactly as an edit would).
    expect(tester.widget<TextField>(key('custom_food_name')).controller!.text,
        'Approved Dal');
    expect(
        tester.widget<TextField>(key('custom_food_calories')).controller!.text,
        '110');
    expect(key('custom_food_locked_note'), findsOneWidget);
    expect(key('custom_food_locked_close'), findsOneWidget);
    expect(find.text('Save changes'), findsNothing);
    expect(key('custom_food_delete'), findsNothing);
    expect(find.text('Share with AVYA community'), findsNothing);
    expect(key('custom_food_review_notice'), findsNothing);
    expect(key('custom_food_unknown_help'), findsNothing);
    expect(find.text('ESTIMATE WITH AI'), findsNothing,
        reason: 'no Estimate control on a locked food');
    // The unit toggle is dead: tapping ML changes nothing.
    await tester.tap(key('custom_food_unit_ml'));
    await tester.pumpAndSettle();
    expect(find.text('Volume'), findsNothing,
        reason: 'the weight label would read Volume after a switch to ml');
    // A locked field keeps a LEGIBLE hint (the only sign that a value is unknown).
    expect(
        tester
            .widget<TextField>(key('custom_food_protein'))
            .decoration!
            .hintStyle!
            .color,
        AppColors.textDim,
        reason: 'M: the disabled-grey hint on a locked field');
    expect(
        tester
            .widget<TextField>(key('custom_food_name'))
            .decoration!
            .hintStyle!
            .color,
        AppColors.textDim,
        reason: 'M: the disabled-grey hint on a locked TEXT field (_buildField)');
    // The toggle is announced as disabled, not as a live button that does nothing.
    final toggleSemantics = tester.widget<Semantics>(find
        .ancestor(
            of: key('custom_food_unit_ml'), matching: find.byType(Semantics))
        .first);
    expect(toggleSemantics.properties.enabled, isFalse,
        reason: 'M: Semantics enabled on a null onChanged');
    // Close pops with no write.
    final before = Map<String, dynamic>.from(
        box.get('custom_food_$_u1') as Map);
    await tester.tap(key('custom_food_locked_close'));
    await tester.pumpAndSettle();
    expect(find.text('Custom Food'), findsNothing);
    expect(Map<String, dynamic>.from(box.get('custom_food_$_u1') as Map),
        before);

    // 1a. A narrow phone (320 px): the note, the fields and Close lay out with no overflow.
    tester.view.physicalSize = const Size(320, 2600);
    await tester.tap(find.text('Approved Dal'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'M: the locked layout overflows at 320 px');
    expect(key('custom_food_locked_close'), findsOneWidget);
    await tester.tap(key('custom_food_locked_close'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1200, 2600);
    await tester.pumpAndSettle();

    // 1b. Approved and not submitted: still no share switch, no hint line.
    await tester.tap(find.text('Approved Draft'));
    await tester.pumpAndSettle();
    expect(key('custom_food_locked_note'), findsOneWidget);
    expect(find.text('Share with AVYA community'), findsNothing,
        reason: 'M: the share switch shown on a locked sheet');
    expect(key('custom_food_share_hint'), findsNothing);
    await tester.tap(key('custom_food_locked_close'));
    await tester.pumpAndSettle();

    // 2. An UNAPPROVED food is unchanged: editable, Save, DELETE.
    await tester.tap(find.text('Plain Juice'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Custom Food'), findsOneWidget);
    expect(enabled('custom_food_name'), isTrue);
    expect(enabled('custom_food_calories'), isTrue);
    expect(find.text('Save changes'), findsOneWidget);
    expect(key('custom_food_delete'), findsOneWidget);
    expect(key('custom_food_locked_note'), findsNothing);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // 3. A sheet opened BEFORE the approval: the food becomes approved under
    // it. Save is refused by the writer and answered with the locked copy.
    await tester.tap(find.text('Late Lassi'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Custom Food'), findsOneWidget);
    await tester.runAsync(() => box.put('custom_food_$_u3',
        _cloudRow(_u3, 'Late Lassi', submitted: true, approved: true)));
    await tester.enterText(key('custom_food_calories'), '999');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await settleReal(tester);
    expect(find.text('Edit Custom Food'), findsOneWidget,
        reason: 'a refused save keeps the sheet open');
    expect(tester.widget<Text>(key('custom_food_error')).data,
        contains('approved by the community'),
        reason: 'M: the save path has no food_locked arm (generic copy)');
    expect((box.get('custom_food_$_u3') as Map)['calories_per_100g'], 55);

    // 3b. The same snapshot sheet, DELETE: refused with the same copy.
    await tester.tap(key('custom_food_delete'));
    await tester.pumpAndSettle();
    await tester.tap(key('custom_food_delete_confirm'));
    await settleReal(tester);
    expect(tester.widget<Text>(key('custom_food_error')).data,
        contains('approved by the community'),
        reason: 'M: the delete path has no food_locked arm');
    expect(box.containsKey('custom_food_$_u3'), isTrue);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // 4. The switch SET: the approved food opens editable (old behaviour).
    await tester.runAsync(() => HiveService.instance.configBox
        .put('disable_custom_food_lock', true));
    await tester.tap(find.text('Approved Dal'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Custom Food'), findsOneWidget,
        reason: 'M: the notifier ignores the switch');
    expect(enabled('custom_food_name'), isTrue);
    expect(find.text('Save changes'), findsOneWidget);
  });
}
