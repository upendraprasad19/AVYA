// OI-646 (diagnose a7c3d1): the card in Home's today slot. One
// PhaseGeneratingCard serves "preparing" and "generate", so a build that
// starts or ends keeps the SAME card State: a tap that started the build is
// still mounted when its result arrives.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/services/home_today_slot.dart';
import 'package:icanbefitter/features/home/widgets/home_phase_slot_card.dart';
import 'package:icanbefitter/features/train/widgets/phase_generating_card.dart';
import 'package:icanbefitter/features/train/widgets/plan_expired_card.dart';

void main() {
  final slot = ValueNotifier<HomeTodaySlot>(HomeTodaySlot.generate);

  Future<void> pump(WidgetTester tester, HomeTodaySlot first) async {
    slot.value = first;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ValueListenableBuilder<HomeTodaySlot>(
              valueListenable: slot,
              builder: (_, s, __) =>
                  HomePhaseSlotCard(slot: s, onChanged: () {}),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('preparing: the PRO card in its preparing state', (tester) async {
    await pump(tester, HomeTodaySlot.preparing);
    expect(find.byType(PhaseGeneratingCard), findsOneWidget);
    expect(find.text('Preparing your next phase, Officer.'), findsOneWidget);
    expect(find.byType(PlanExpiredCard), findsNothing);
  });

  testWidgets('generate: the PRO one-tap card', (tester) async {
    await pump(tester, HomeTodaySlot.generate);
    expect(find.byType(PhaseGeneratingCard), findsOneWidget);
    expect(find.textContaining('Generate next phase'), findsOneWidget);
    expect(find.byType(PlanExpiredCard), findsNothing);
  });

  testWidgets('planExpired: the free-tier card, never the PRO card',
      (tester) async {
    // The free card reads the user's Hive session when it is mounted; what
    // this widget RETURNS is the rule under test, so its build is called
    // directly and the result is not mounted.
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    var changed = 0;
    final built = HomePhaseSlotCard(
      slot: HomeTodaySlot.planExpired,
      onChanged: () => changed++,
    ).build(tester.element(find.byType(Scaffold)));
    expect(built, isA<PlanExpiredCard>());
    (built as PlanExpiredCard).onRedoComplete?.call();
    expect(changed, 1, reason: 'the free card refreshes the host too');
  });

  testWidgets('generate -> preparing -> generate keeps ONE card State',
      (tester) async {
    await pump(tester, HomeTodaySlot.generate);
    final before = tester.state(find.byType(PhaseGeneratingCard));

    slot.value = HomeTodaySlot.preparing;
    await tester.pump();
    expect(find.text('Preparing your next phase, Officer.'), findsOneWidget);
    expect(identical(tester.state(find.byType(PhaseGeneratingCard)), before),
        isTrue,
        reason: 'a tap in flight must still find its State mounted');
    expect(before.mounted, isTrue);

    slot.value = HomeTodaySlot.generate;
    await tester.pump();
    expect(find.textContaining('Generate next phase'), findsOneWidget);
    expect(identical(tester.state(find.byType(PhaseGeneratingCard)), before),
        isTrue);
  });
}
