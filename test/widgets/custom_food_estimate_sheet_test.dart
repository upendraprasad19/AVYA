// test/widgets/custom_food_estimate_sheet_test.dart
//
// Programme step 6c (plan docs/plans/custom-food-ai-estimate.md, E3): the custom
// food sheet's "ESTIMATE WITH AI". A Completer-driven fake caller stands in for
// ai-proxy; the counter tick is recorded through `aiTextLogTickProvider`.
//
// Mutants (each reddens a check below): the button enabled with no name; the
// result written into a field the user typed during the call; a filled field
// stored dirty (a weight edit leaves it behind, Save converts rounded text); no
// in-flight flag (double tap = two calls); the result landing after the name
// changed; no tick on success / a tick on failure; no notice after a failure;
// the in-flight flag not cleared after a failure; a SnackBar used; the tick
// behind a mounted check.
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
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/custom_food_estimator.dart';
import 'package:icanbefitter/features/nutrition/widgets/custom_food_sheet.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, FunctionResponse;

import '../helpers/pump_until.dart';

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

Map<String, Object?> _reply() => {
      'items': [
        {
          'name': 'Dal',
          'calories': 300,
          'protein': 10,
          'carbs': 40,
          'fat': 10,
          'fiber': 5,
        }
      ],
    };

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('custom_food_estimate_sheet_');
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
      'estimate: fills only blanks as CLEAN fields, follows the weight, ticks '
      'once per success, discards a changed food, one call per tap',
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
      await HiveService.instance.customBox.clear();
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

    var calls = 0;
    var ticks = 0;
    final bodies = <Map<String, dynamic>>[];
    var pending = Completer<FunctionResponse>();
    final estimator = CustomFoodEstimator(caller: (body) {
      calls++;
      bodies.add(body);
      return pending.future;
    });

    var remainingBuilds = 0;
    final container = ProviderContainer(overrides: [
      aiTextLogRemainingProvider.overrideWith((ref) {
        remainingBuilds++;
        return 5;
      }),
      customFoodEstimatorProvider.overrideWithValue(estimator),
      aiTextLogTickProvider.overrideWithValue((isPro) async => ticks++),
    ]);
    addTearDown(container.dispose);
    container.listen(aiTextLogRemainingProvider, (_, __) {},
        fireImmediately: true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showCustomFoodSheet(ctx),
                child: const Text('ADD NEW'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder keyed(String k) => find.byKey(Key(k));
    String text(String k) =>
        tester.widget<TextField>(keyed(k)).controller!.text;
    Future<void> openSheet() async {
      await tester.tap(find.text('ADD NEW'));
      await tester.pumpAndSettle();
    }

    Future<void> closeSheet() async {
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
    }

    Future<void> tapEstimate() async {
      await tester.ensureVisible(keyed('custom_food_estimate'));
      await tester.tap(keyed('custom_food_estimate'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }

    bool enabled() =>
        tester.widget<InkWell>(keyed('custom_food_estimate')).onTap != null;
    Finder noticeF() => keyed('custom_food_estimate_notice');
    Future<void> settle() async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    // ── Disabled until there is a name ──────────────────────────────────
    await openSheet();
    expect(keyed('custom_food_estimate_cost'), findsOneWidget);
    expect(enabled(), isFalse, reason: 'M: enabled with no name');
    await tester.enterText(find.byType(TextField).first, 'Dal');
    await tester.enterText(keyed('custom_food_serving_g'), '150');
    await tester.pump();
    expect(enabled(), isTrue);

    // ── A field typed DURING the call is never overwritten ──────────────
    pending = Completer<FunctionResponse>();
    await tapEstimate();
    expect(calls, 1);
    expect(bodies.single['type'], 'food_text_analysis');
    expect(bodies.single['text'], contains('Dal'));
    expect(enabled(), isFalse, reason: 'busy: the button is inert');
    // A second tap during the call starts nothing (M: no in-flight guard).
    await tester.tap(keyed('custom_food_estimate'), warnIfMissed: false);
    await tester.pump();
    expect(calls, 1);
    await tester.enterText(keyed('custom_food_protein'), '99');
    pending.complete(FunctionResponse(status: 200, data: _reply()));
    await settle();
    expect(ticks, 1, reason: 'one tick per succeeded call');
    expect(remainingBuilds, 2,
        reason: 'M: the remaining chip was not invalidated after a success');
    expect(text('custom_food_protein'), '99',
        reason: 'M: the AI overwrote a field typed during the call');
    expect(text('custom_food_calories'), '300');
    expect(text('custom_food_carbs'), '40');
    expect(text('custom_food_fat'), '10');
    expect(text('custom_food_fiber'), '5');
    expect(keyed('custom_food_estimate_note'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    // ── Filled fields are CLEAN: they follow the weight (150 -> 300) ────
    await tester.enterText(keyed('custom_food_serving_g'), '300');
    await tester.pump();
    expect(text('custom_food_calories'), '600',
        reason: 'M: the filled value was stored dirty and stayed at 300');
    expect(text('custom_food_protein'), '99', reason: 'a typed value stays');

    // ── Save keeps the exact per-100 value (300 kcal / 150 g = 200) ─────
    await tester.ensureVisible(find.text('Save Custom Food'));
    await tester.tap(find.text('Save Custom Food'));
    await pumpUntil(
        tester, () => find.text('Save Custom Food').evaluate().isEmpty,
        what: 'the save');
    final saved = HiveService.instance.customBox.values
        .map((v) => Map<String, dynamic>.from(v as Map))
        .where((m) => m['name'] == 'Dal')
        .single;
    expect((saved['calories_per_100g'] as num).toDouble(), closeTo(200, 1e-6));
    expect((saved['carbs_per_100g'] as num).toDouble(),
        closeTo(40 * 100 / 150, 1e-3));

    // ── A name change mid-call discards the result but still ticks ──────
    await openSheet();
    await tester.enterText(find.byType(TextField).first, 'Rice');
    await tester.pump();
    pending = Completer<FunctionResponse>();
    final before = ticks;
    await tapEstimate();
    await tester.enterText(find.byType(TextField).first, 'Rice bowl');
    pending.complete(FunctionResponse(status: 200, data: _reply()));
    await settle();
    expect(ticks, before + 1, reason: 'the server counted it either way');
    expect(text('custom_food_calories'), isEmpty,
        reason: 'M: the result landed on a different food');
    expect(tester.widget<Text>(noticeF()).data, contains('food changed'));

    // ── A failure: inline notice, NO tick, the button is usable again ───
    pending = Completer<FunctionResponse>();
    final beforeFail = ticks;
    await tapEstimate();
    pending.completeError(FunctionException(status: 503, details: 'down'));
    await settle();
    expect(ticks, beforeFail, reason: 'M: a failed call ticked the counter');
    expect(tester.widget<Text>(noticeF()).data, contains('not available'));
    expect(enabled(), isTrue, reason: 'M: the in-flight flag stayed set');
    // (the Save above left its own "saved" snackbar on the page: the notice
    // itself is the inline Text asserted above, not a new SnackBar)

    // ── The sheet closed mid-call still ticks ───────────────────────────
    pending = Completer<FunctionResponse>();
    final beforeClose = ticks;
    await tapEstimate();
    await closeSheet();
    pending.complete(FunctionResponse(status: 200, data: _reply()));
    await settle();
    expect(ticks, beforeClose + 1,
        reason: 'M: the tick sat behind a mounted check');
    expect(remainingBuilds, 4,
        reason: 'M: the invalidate sat behind a mounted check (also the '
            'name-change success above invalidated once)');

    // ── The same-frame double tap: the SECOND call is silent. The in-flight
    // flag, not SingleFlight, must stop it (SingleFlight would answer with
    // "Still estimating."). M: the flag set after the awaited gate. ──────
    await openSheet();
    await tester.enterText(find.byType(TextField).first, 'Soup');
    await tester.enterText(keyed('custom_food_serving_g'), '150');
    await tester.pump();
    pending = Completer<FunctionResponse>();
    final onTap = tester.widget<InkWell>(keyed('custom_food_estimate')).onTap!;
    final callsBefore = calls;
    onTap();
    onTap();
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(calls, callsBefore + 1);
    expect(noticeF(), findsNothing,
        reason: 'M: the second tap reached SingleFlight ("Still estimating.")');

    // ── The weight changes to ANOTHER valid value mid-call: stored per 100
    // uses the REQUEST's 150 g (300 kcal -> 200), the text the CURRENT 300 g
    // (600). M: either side swapped. ─────────────────────────────────────
    await tester.enterText(keyed('custom_food_serving_g'), '300');
    pending.complete(FunctionResponse(status: 200, data: _reply()));
    await settle();
    expect(text('custom_food_calories'), '600');
    expect(text('custom_food_protein'), '20');
    await closeSheet();

    // ── Typed calories far from the AI's: nothing filled, a notice, and
    // the request carried the typed number. ──────────────────────────────
    await openSheet();
    await tester.enterText(find.byType(TextField).first, 'Kheer');
    await tester.enterText(keyed('custom_food_serving_g'), '150');
    await tester.enterText(keyed('custom_food_calories'), '100');
    await tester.pump();
    pending = Completer<FunctionResponse>();
    await tapEstimate();
    expect(bodies.last['text'], contains('about 100 kcal'));
    pending.complete(FunctionResponse(status: 200, data: _reply()));
    await settle();
    expect(text('custom_food_calories'), '100');
    expect(text('custom_food_protein'), isEmpty,
        reason: 'M: macros filled around calories 3x the typed ones');
    expect(tester.widget<Text>(noticeF()).data, contains('differ a lot'));
    await closeSheet();
    // The upload and the summary wait for the writes to stop (scale 2b).
    SyncService.instance.cancelDelayedPushes();
  });
}
