// Seven templates for a free user (docs/plans/2026-12-30-free-template-limit.md):
// at each door of the Template Builder and at SAVE. Also d4b7e2: a restore's
// templates are on Train's list, and counted, at once.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/screens/template_builder_screen.dart';
import 'package:icanbefitter/features/train/services/template_limit_gate.dart';
import 'package:icanbefitter/features/train/widgets/plan_expired_card.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import 'log_exercise/card_harness.dart';

/// The app's own gate for one answer; [asked] = the features it was asked for.
class _Gate implements SubscriptionService {
  _Gate(this.pro);
  final bool pro;
  final asked = <String>[];

  @override
  Future<void> gateAndVerify(String feature,
      {required VoidCallback onPro, required VoidCallback onFree}) async {
    asked.add(feature);
    // Past a real await, as a slow answer is.
    await Future<void>.value();
    pro ? onPro() : onFree();
  }

  @override
  dynamic noSuchMethod(Invocation i) => i.memberName == #isPro ? pro : null;
}

const _exercises = <Map<String, dynamic>>[
  {'exercise_id': 'E1', 'exercise_name': 'Barbell Bench Press', 'sets': 3, 'reps': '8'},
];

Map<String, dynamic> _row(int i) => {
      'id': 'tmpl_$i',
      'type': 'template',
      'name': 'Day $i',
      'exercises': _exercises,
      'exercise_count': 1,
    };

Future<void> _hold(WidgetTester tester, int n) async {
  await ensureHive(tester);
  await tester.runAsync(() async {
    await HiveService.instance.workoutBox.clear();
    for (var i = 0; i < n; i++) {
      await HiveService.instance.workoutBox.put('tmpl_$i', _row(i));
    }
  });
}

int _held() => HiveService.instance.workoutBox.values
    .where((v) => v is Map && v['type'] == 'template')
    .length;

Future<void> _pump(WidgetTester tester, _Gate gate, Widget home) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: '/train', routes: [
    GoRoute(path: '/train', builder: (_, _) => Scaffold(body: home), routes: [
      GoRoute(
          path: 'template-builder', builder: (_, _) => const Text('BUILDER')),
    ]),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [subscriptionServiceProvider.overrideWithValue(gate)],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pump();
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The sheet's own animation has no owner that ends it: close, then drop all.
Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

Widget _door() => Consumer(
    builder: (context, ref, _) => TextButton(
        onPressed: () => openNewTemplate(context, ref),
        child: const Text('CREATE')));

Widget _builder({String? editing}) => TemplateBuilderScreen(editData: {
      'templateId': ?editing,
      'templateData': {'name': editing == null ? 'Mine' : 'Day 0', 'exercises': _exercises},
    });

void main() {
  tearDownAll(closeHive);
  setUp(() => PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay);
  tearDown(() => PurchaseMode.debugOverrideForTests = null);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('the door: open at six, the PRO sheet at seven', (tester) async {
    final gate = _Gate(false);
    await _hold(tester, 6);
    await _pump(tester, gate, _door());
    await tester.tap(find.text('CREATE'));
    await _frames(tester);
    expect(find.text('BUILDER'), findsOneWidget);
    expect(gate.asked, isEmpty);
    await _end(tester);

    await _hold(tester, 7);
    await _pump(tester, gate, _door());
    await tester.tap(find.text('CREATE'));
    await _frames(tester);
    expect(find.text('BUILDER'), findsNothing);
    expect(find.byType(PaywallSheet), findsOneWidget);
    expect(find.text(PurchaseCopy.templateLimit(purchaseUi: true)),
        findsOneWidget);
    expect(gate.asked, [AppConstants.featureTemplatesPro]);
    await _end(tester);
  });

  testWidgets('the door: PRO opens at any number', (tester) async {
    await _hold(tester, 12);
    await _pump(tester, _Gate(true), _door());
    await tester.tap(find.text('CREATE'));
    await _frames(tester);
    expect(find.text('BUILDER'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('the expired plan\'s card is such a door', (tester) async {
    await _hold(tester, 7);
    await _pump(tester, _Gate(false),
        const SingleChildScrollView(child: PlanExpiredCard()));
    await tester.tap(find.textContaining('MY TEMPLATES', findRichText: true));
    await _frames(tester);
    expect(find.text('BUILDER'), findsNothing);
    expect(find.byType(PaywallSheet), findsOneWidget);
    await _end(tester);
  });

  testWidgets('SAVE of a new one at seven: nothing written, the draft stays',
      (tester) async {
    await _hold(tester, 7);
    await _pump(tester, _Gate(false), _builder());
    await tapWithRealIo(tester, find.text('SAVE'));
    await _frames(tester);
    expect(_held(), 7);
    expect(find.byType(PaywallSheet), findsOneWidget);
    expect(find.text('Mine'), findsWidgets);
    expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'SAVE'))
            .onPressed,
        isNotNull);
    await _end(tester);
  });

  testWidgets('SAVE: free at six, PRO at seven, an edit at nine',
      (tester) async {
    for (final (held, pro, editing, after) in [
      (6, false, null, 7),
      (7, true, null, 8),
      (9, false, 'tmpl_0', 9),
    ]) {
      final gate = _Gate(pro);
      await _hold(tester, held);
      await _pump(tester, gate, _builder(editing: editing));
      await tapWithRealIo(tester, find.text('SAVE'));
      await _frames(tester);
      expect(_held(), after, reason: 'held $held, pro $pro, editing $editing');
      expect(find.byType(PaywallSheet), findsNothing);
      if (editing != null) expect(gate.asked, isEmpty);
      await _end(tester);
    }
  });

  testWidgets('deleting one of seven frees a place', (tester) async {
    await _hold(tester, 7);
    await _pump(tester, _Gate(false), _door());
    final ref = ProviderScope.containerOf(tester.element(find.text('CREATE')));
    expect(ref.read(templatesProvider), hasLength(7));
    await tester.runAsync(() =>
        ref.read(templatesProvider.notifier).deleteTemplate('tmpl_3'));
    expect(_held(), 6);
    await tester.tap(find.text('CREATE'));
    await _frames(tester);
    expect(find.text('BUILDER'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('a restore\'s templates are listed and counted at once (d4b7e2)',
      (tester) async {
    await _hold(tester, 3);
    var tick = 0;
    final c = ProviderContainer(overrides: [
      restoreCompletedTickProvider.overrideWith((ref) => tick),
    ]);
    addTearDown(c.dispose);
    c.listen(templatesProvider, (_, _) {});
    expect(c.read(templatesProvider), hasLength(3));
    await tester.runAsync(() async {
      for (var i = 3; i < 9; i++) {
        await HiveService.instance.workoutBox.put('tmpl_$i', _row(i));
      }
    });
    expect(c.read(templatesProvider), hasLength(3), reason: 'not told yet');
    tick++;
    c.invalidate(restoreCompletedTickProvider);
    expect(c.read(templatesProvider), hasLength(9));
    await tester.pump(const Duration(milliseconds: 1)); // riverpod's own timer
  });

  test('without a purchase UI the words sell nothing', () {
    final words = PurchaseCopy.templateLimit(purchaseUi: false);
    expect(words, contains('Free keeps 7 templates'));
    expect(words, isNot(contains('PRO')));
  });
}
