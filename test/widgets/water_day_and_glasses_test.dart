// AS4b-1 landing 2 (plan docs/plans/athlete-state-as4b1-water-target.md, D3):
// what the hydration card and the LOG WATER sheet say about today's target, and
// as many glasses as it needs, on a narrow phone.
//
// Run: TZ=Asia/Kolkata flutter test test/widgets/water_day_and_glasses_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/water_quick_sheet.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/hydration_card.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import '../helpers/large_text.dart';

class _Drunk extends WaterIntakeNotifier {
  _Drunk(this.start);
  final int start;
  @override
  int build() => start;
  @override
  Future<void> addWater(int ml) async => state = state + ml;
}

class _Steps extends TodayStepsNotifier {
  _Steps(this.count);
  final int count;
  @override
  int build() => count;
  void walk(int to) => state = to;
}

class _NoColour extends UrineColorNotifier {
  @override
  int build() => -1;
}

void main() {
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    required int target,
    bool? training,
    int drunk = 0,
    int steps = 0,
    int stepsMl = 0,
  }) async {
    // Wide: the test font is far wider than the app's.
    tester.view.physicalSize = const Size(760, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          waterTodayProvider.overrideWithValue(
              (ml: target, training: training, stepsMl: stepsMl)),
          todayStepsProvider.overrideWith(() => _Steps(steps)),
          waterIntakeProvider.overrideWith(() => _Drunk(drunk)),
          urineColorProvider.overrideWith(_NoColour.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: child,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  (int, int) glasses(WidgetTester tester) {
    final g = tester.widget<WardGlassGrid>(find.byType(WardGlassGrid));
    return (g.filled, g.slots);
  }

  testWidgets('as many glasses as the target needs, all full at the target, '
      'none too many before it', (tester) async {
    for (final (target, slots) in const [
      (2000, 6),
      (2600, 7),
      (3000, 8),
      (3500, 10),
      (4900, 14),
    ]) {
      const card = HydrationCard();
      await show(tester, card, target: target);
      expect(glasses(tester), (0, slots), reason: '$target');
      for (var i = 1; i <= slots; i++) {
        expect(find.text('$i'), findsOneWidget, reason: '$target: $i');
      }
      await show(tester, card, target: target, drunk: target - 1);
      expect(glasses(tester), (slots - 1, slots), reason: '$target');
      await show(tester, card, target: target, drunk: target);
      expect(glasses(tester), (slots, slots), reason: '$target');
      await show(tester, card, target: target, drunk: 760);
      expect(glasses(tester), (2, slots));
      await show(tester, card, target: target, drunk: target + 2000);
      expect(glasses(tester), (slots, slots));
    }
  });

  testWidgets('on a narrow phone: one size of glass whatever the target; the '
      'ninth starts a second row; a tap adds or takes one', (tester) async {
    // 320 points less the screen's and the card's padding.
    const width = 260.0;
    var added = 0, taken = 0;
    Future<void> grid(int slots, int filled) => tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SingleChildScrollView(
            child: SizedBox(
              width: width,
              child: WardGlassGrid(
                slots: slots,
                filled: filled,
                onAdd: () => added++,
                onDecrement: () => taken++,
              ),
            ),
          ),
        ),
      ),
    );
    Offset at(int n) => tester.getCenter(find.text('$n'));
    await grid(8, 0);
    final (one, eight) = (at(1), at(8));
    final eightHigh = tester.getSize(find.byType(WardGlassGrid)).height;
    expect(eight.dy, one.dy);
    expect(eight.dx, lessThan(width));
    for (final slots in [6, 14]) {
      await grid(slots, 3);
      expect(at(1), one, reason: '$slots');
      expect(tester.takeException(), isNull);
    }
    expect(at(8), eight);
    expect(at(9).dx, moreOrLessEquals(one.dx, epsilon: 0.01));
    expect(at(9).dy, moreOrLessEquals(at(14).dy, epsilon: 0.01));
    expect(at(9).dy, greaterThan(one.dy + eightHigh / 2));
    expect(
      tester.getSize(find.byType(WardGlassGrid)).height,
      moreOrLessEquals(2 * eightHigh + 6, epsilon: 0.01),
    );
    expect(
      tester.getSize(find.text('14')).height,
      tester.getSize(find.text('1')).height,
      reason: 'two digits stay on one line',
    );
    await tester.tap(find.text('3'));
    expect((added, taken), (0, 1));
    await tester.tap(find.text('4'));
    await tester.tap(find.text('14'));
    expect((added, taken), (2, 1));
  });

  testWidgets('a two-digit number stays on one line in a narrow glass at a '
      'large text size', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 288, child: WardGlassGrid(filled: 0, slots: 14)),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.text('14')).height,
        tester.getSize(find.text('1')).height);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the LOG WATER sheet shows all of itself on a low screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(760, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          waterTodayProvider.overrideWithValue((ml: 3500, training: true, stepsMl: 0)),
          waterIntakeProvider.overrideWith(() => _Drunk(0)),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showWaterQuickSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final sheet = tester.getRect(find.byType(WaterQuickSheet));
    expect(sheet.height, greaterThan(480 * 9 / 16),
        reason: 'where a plain modal sheet stops');
    final scroll = tester.state<ScrollableState>(find.descendant(
        of: find.byType(WaterQuickSheet), matching: find.byType(Scrollable)));
    expect(scroll.position.maxScrollExtent, 0);
  });

  for (final (name, child) in [
    ('the hydration card', const HydrationCard() as Widget),
    ('the LOG WATER sheet', const WaterQuickSheet()),
  ]) {
    testWidgets('$name says why today has its target', (tester) async {
      const training = 'Training day: 500 ml more than a rest day.';
      const rest = 'Rest day: 500 ml less than a training day.';
      await show(tester, child, target: 3500, training: true);
      expect(find.text(training), findsOneWidget);
      expect(find.text(rest), findsNothing);
      await show(tester, child, target: 3000, training: false);
      expect(find.text(rest), findsOneWidget);
      expect(find.text(training), findsNothing);
      await show(tester, child, target: 3000);
      expect(find.byKey(const Key('water_day_line')), findsNothing);
      await show(tester, child,
          target: 4700, training: false, steps: 25000, stepsMl: 300);
      expect(find.textContaining('Rest day: 300 ml less than a training day.'),
          findsOneWidget,
          reason: 'a training day stops at 5,000');
      const many = '12,400 steps today: 300 ml more.';
      await show(tester, child, target: 3300, steps: 12400, stepsMl: 300);
      expect(find.text(many), findsOneWidget);
      await show(tester, child,
          target: 3800, training: true, steps: 12400, stepsMl: 300);
      expect(find.text('$training\n$many'), findsOneWidget);
      await show(tester, child, target: 3000, steps: 9000);
      expect(find.byKey(const Key('water_day_line')), findsNothing);
      expect(
        find.text('Hot days, pregnancy and breastfeeding need more.'),
        child is WaterQuickSheet ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('the line counts on with the steps, between two borders too',
      (tester) async {
    await show(tester, const HydrationCard(),
        target: 3300, steps: 10100, stepsMl: 300);
    expect(find.text('10,100 steps today: 300 ml more.'), findsOneWidget);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(HydrationCard)));
    (container.read(todayStepsProvider.notifier) as _Steps).walk(10900);
    await tester.pump();
    expect(find.text('10,900 steps today: 300 ml more.'), findsOneWidget);
  });

  testWidgets(
      'large text on a 320-wide phone: the LOG WATER title stays inside the sheet (scale 1.3)',
      (tester) async {
    await show(tester, const WaterQuickSheet(), target: 2500);
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pump();
    });
    expect(reports, isEmpty);
    final title = find.text('LOG WATER');
    expect(title, findsOneWidget);
    expect(tester.getBottomRight(title).dx, lessThanOrEqualTo(320));
  });
}
