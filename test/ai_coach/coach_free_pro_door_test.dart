// A free account's door to PRO in the coach header's menu (ADR-0022, OI-348
// walk P4; since 2027-01-01 it is the menu, not a pill). A build that sells
// nothing keeps the door as plain information, without gold.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_pro_tag.dart';
import 'package:icanbefitter/features/ai_coach/widgets/compass_tools_sheet.dart';

void main() {
  tearDown(() => PurchaseMode.debugOverrideForTests = null);

  Future<List<String?>> open(WidgetTester tester, {required bool isPro}) async {
    final chosen = <String?>[];
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      home: Scaffold(
        body: PopupMenuButton<String>(
          onSelected: chosen.add,
          itemBuilder: (_) => coachHeaderMenuItems(isPro: isPro),
        ),
      ),
    ));
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    return chosen;
  }

  for (final (mode, label, ink) in [
    (PurchaseMode.razorpay, 'Upgrade to PRO', AppColors.accent),
    (PurchaseMode.none, PurchaseCopy.seeWhatProIncludes, AppColors.textPrimary),
  ]) {
    testWidgets('$mode: a free account is offered "$label"', (tester) async {
      PurchaseMode.debugOverrideForTests = mode;
      final chosen = await open(tester, isPro: false);
      expect(tester.widget<Text>(find.text(label)).style!.color, ink);
      expect(find.byType(PopupMenuItem<String>), findsNWidgets(2));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(chosen, ['upgrade']);

      await open(tester, isPro: true);
      expect(find.text(label), findsNothing);
      expect(find.byType(PopupMenuItem<String>), findsOneWidget);
    });

    testWidgets('$mode: Photo carries PRO for a free account only', (tester) async {
      PurchaseMode.debugOverrideForTests = mode;
      Future<void> sheet(bool isPro) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: CompassToolsSheet(onSelect: (_, _) {}, isPro: isPro))));
      await sheet(false);
      expect(find.byType(CoachProTag), findsOneWidget);
      expect(
          tester.widget<Text>(find.text(PurchaseCopy.proInfo)).style!.color,
          mode == PurchaseMode.none ? AppColors.textDim : AppColors.accent);
      await sheet(true);
      expect(find.byType(CoachProTag), findsNothing);
    });
  }
}
