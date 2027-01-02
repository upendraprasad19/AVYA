// test/widgets/food_search_unknown_values_test.dart
//
// Programme step 6a (plan docs/plans/custom-food-values.md, R1 and R3): an own
// food with an UNKNOWN protein, carbs or fat says so on its Search row ("some
// values unknown"), and logging it shows a snackbar naming the unknown values
// ("Protein and fat are unknown for X and count as 0.") ABOVE the page once the
// Log sheet has popped. A library row, a food whose only blank is fiber, a log
// that FAILED and a tap the single-flight guard skipped show nothing.
//
// Opened through `showLogFoodSheet` from a Scaffold page: mounting the sheet
// alone cannot prove the snackbar survives the pop (a SnackBar shown inside a
// modal sheet is drawn behind it).
//
// Mutants (each reddens a test below): the subtitle drops the unknown tag / tags
// a library row / counts fiber; the snackbar shown for a failed log, for a skipped
// tap, for a library row, for a fiber-only blank; the snackbar names the wrong
// fields. NOT mutable here: the "capture the messenger before the await" rule
// (the await is a real write inside runAsync; its guard is the analyzer's
// `use_build_context_synchronously`, stated in diagnose 6a7e2c).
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
import 'package:icanbefitter/core/utils/single_flight.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/log_food_modes/search_mode_body.dart'
    show searchTapFlightKey;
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

/// A log that FAILS (the notifier's own result), to prove the snackbar is a
/// claim about a SAVED log.
class _FailingLog extends FoodLogNotifier {
  @override
  Future<({bool success, String? error, String? logKey})> logFood({
    required Map<String, dynamic> food,
    required String mealType,
    required double quantityG,
  }) async =>
      (success: false, error: 'boom', logKey: null);
}

const _uid = 'ffff6666-ffff-ffff-ffff-ffffffffffff';
const _idMystery = 'b1111111-1111-4111-8111-111111111111';
const _idFiber = 'b2222222-2222-4222-8222-222222222222';
const _idFull = 'b3333333-3333-4333-8333-333333333333';

Map<String, dynamic> _own(String id, String name,
        {num? protein = 5, num? carbs = 10, num? fat = 2, num? fiber = 1}) =>
    {
      'id': id,
      'user_id': _uid,
      'name': name,
      'calories_per_100g': 120,
      'protein_per_100g': protein,
      'carbs_per_100g': carbs,
      'fat_per_100g': fat,
      'fiber_per_100g': fiber,
      'standard_serving_desc': '1 bowl',
      'standard_serving_g': 100,
      'calories_std': 120,
      'protein_std': protein,
      'carbs_std': carbs,
      'fat_std': fat,
      'created_at': '2026-11-02T08:00:00+00:00',
    };

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('food_search_unknown_');
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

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
      'the Search row says "some values unknown" for an own food with an '
      'unknown protein / carbs / fat; the log tap names them above the page',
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
      await HiveService.instance.customBox.clear();
      final box = HiveService.instance.customBox;
      await box.put('custom_food_$_idMystery',
          _own(_idMystery, 'Mystery Dal', protein: null, fat: null));
      await box.put('custom_food_$_idFiber',
          _own(_idFiber, 'Fiberless Dal', fiber: null));
      await box.put('custom_food_$_idFull', _own(_idFull, 'Complete Dal'));
      await HiveService.instance.foodBox.put('lib_oats', {
        'id': 'lib_oats',
        'name': 'Library Oats',
        'standard_serving_g': 40.0,
        'standard_serving_desc': '40g',
        'calories_std': 150,
        'calories_per_100g': 375.0,
        'protein_per_100g': null, // a library row never gets the tag
        'carbs_per_100g': 68.0,
        'fat_per_100g': 7.0,
        'category': 'grains',
      });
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

    Future<ProviderContainer> pumpPage({bool failingLog = false}) async {
      final container = ProviderContainer(overrides: [
        if (failingLog) foodLogProvider.overrideWith(_FailingLog.new),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () =>
                      showLogFoodSheet(ctx, initial: LogFoodMode.search),
                  child: const Text('OPEN SHEET'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> openAndSearch(String query) async {
      await tester.tap(find.text('OPEN SHEET'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
    }

    Future<void> tapFirstResult() async {
      await tester.runAsync(() async {
        await tester.tap(find.byType(ListTile).first);
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pumpAndSettle();
    }

    // The log is a real disk write: on a loaded machine it can outlast the
    // tap's 80 ms, so wait for the pop itself, for up to 4 seconds.
    Future<void> sheetPopped() async {
      for (var i = 0;
          i < 50 && find.byType(LogFoodSheet).evaluate().isNotEmpty;
          i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pumpAndSettle();
      }
    }

    String subtitleOf(String name) {
      final tile = tester.widget<ListTile>(
          find.ancestor(of: find.text(name), matching: find.byType(ListTile)));
      return (tile.subtitle! as Text).data!;
    }

    final notice = find.byKey(const Key('food_search_unknown_notice'));

    // ── R1: the row ──────────────────────────────────────────────────────
    var container = await pumpPage();
    await openAndSearch('dal');
    expect(subtitleOf('Mystery Dal'), '120 kcal · 1 bowl · some values unknown');
    expect(subtitleOf('Fiberless Dal'), '120 kcal · 1 bowl',
        reason: 'an unknown FIBER is optional and never tagged (M: fiber counted)');
    expect(subtitleOf('Complete Dal'), '120 kcal · 1 bowl');
    await tester.enterText(find.byType(TextField), 'library');
    await tester.pumpAndSettle();
    expect(subtitleOf('Library Oats'), '150 kcal · 40g',
        reason: 'a library row is never tagged (M: tag on every row)');

    // ── R3: no snackbar for a library row, a fiber-only blank, a full food ──
    for (final (query, name) in [
      ('library', 'Library Oats'),
      ('fiberless', 'Fiberless Dal'),
      ('complete', 'Complete Dal'),
    ]) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      await tapFirstResult();
      await sheetPopped();
      expect(find.byType(LogFoodSheet), findsNothing, reason: 'the sheet popped');
      expect(notice, findsNothing, reason: '$name: nothing to say');
      await tester.tap(find.text('OPEN SHEET'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    // ── R3: a log that FAILED shows nothing ──
    container = await pumpPage(failingLog: true);
    await openAndSearch('mystery');
    await tapFirstResult();
    expect(notice, findsNothing,
        reason: 'M: the snackbar claims a log the notifier says failed');

    // ── R3: a tap the single-flight guard skips shows nothing and keeps the
    // sheet ──
    container = await pumpPage();
    await openAndSearch('mystery');
    final gate = Completer<void>();
    final slot = container.read(mealTypeProvider);
    final key = searchTapFlightKey(
        {'id': _idMystery, 'name': 'Mystery Dal'}, 100.0, slot);
    unawaited(SingleFlight.run<void>(key, () => gate.future));
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    expect(notice, findsNothing);
    expect(find.byType(LogFoodSheet), findsOneWidget,
        reason: 'a skipped tap changes nothing');
    gate.complete();
    await tester.pumpAndSettle();

    // ── R3: the real thing: names the unknown values, above the page ──
    await tapFirstResult();
    await sheetPopped();
    expect(find.byType(LogFoodSheet), findsNothing);
    expect(notice, findsOneWidget,
        reason: 'the snackbar is on screen once the sheet has popped');
    expect(tester.widget<Text>(find.descendant(of: notice, matching: find.byType(Text))).data,
        'Protein and fat are unknown for Mystery Dal and count as 0.');
    final logged = HiveService.instance.nutritionBox.keys
        .whereType<String>()
        .where((k) => k.startsWith('nlog_'))
        .toList();
    expect(logged, isNotEmpty, reason: 'the log itself still saved');
  });
}
