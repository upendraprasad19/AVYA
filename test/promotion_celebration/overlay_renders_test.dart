import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/stat_snapshot_service.dart';
import 'package:icanbefitter/features/profile/screens/promotion_celebration_screen.dart';

import '../helpers/large_text.dart';

/// Plan F F-15 — promotion celebration overlay smoke tests.
void main() {
  testWidgets('PromotionCelebrationScreen renders header + insignia + ceremonial line + share button', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PromotionCelebrationScreen(newRankCode: 'SD1'),
      ),
    );
    await tester.pump();

    expect(find.text('PROMOTION DAY'), findsOneWidget);
    expect(find.text('Seaman 1st Class'), findsOneWidget);
    expect(find.textContaining('By order of the Captain'), findsOneWidget);
    expect(find.text('Share this moment'), findsOneWidget);
    expect(find.text('Tap anywhere to dismiss'), findsOneWidget);
  });

  testWidgets('Tap on background dismisses the screen', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () => Navigator.of(ctx).push(MaterialPageRoute(
                builder: (_) => const PromotionCelebrationScreen(newRankCode: 'LS'),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('PROMOTION DAY'), findsOneWidget);

    // Tap "Tap anywhere to dismiss" hint area (in the GestureDetector)
    await tester.tap(find.text('Tap anywhere to dismiss'));
    await tester.pumpAndSettle();
    expect(find.text('PROMOTION DAY'), findsNothing);
  });

  testWidgets('Renders for unknown rank code without crashing (falls back to first rank)', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PromotionCelebrationScreen(newRankCode: 'INVALID_CODE'),
      ),
    );
    await tester.pump();
    // Falls back to first ladder entry (SD2)
    expect(find.text('PROMOTION DAY'), findsOneWidget);
  });

  testWidgets(
      'large text on a 320-wide phone: the three stat tiles stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    UserStatSnapshot snap(double kg, int protein) => UserStatSnapshot(
          id: 'x',
          userId: 'u',
          snapshotAt: DateTime(2031, 1, 1),
          source: 'promotion',
          weightKg: kg,
          avgProtein7d: protein,
        );
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(MaterialApp(
        home: PromotionCelebrationScreen(
          newRankCode: 'SD1',
          baseline: snap(92.5, 85),
          now: snap(84.1, 140),
        ),
      ));
      await tester.pump(const Duration(seconds: 2));
    });
    final mine = reportsIn(reports, ['promotion_celebration_screen.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    for (final w in [
      'WEIGHT',
      '92.5 \u2192 84.1 kg',
      '-8.4 kg',
      'PROTEIN',
      '85 \u2192 140 g',
      'STREAK',
      'PEAK',
    ]) {
      final f = find.text(w);
      expect(f, findsOneWidget, reason: '$w is still there');
      final r = tester.getRect(f);
      expect(r.right, lessThanOrEqualTo(320), reason: w);
      expect(r.left, greaterThanOrEqualTo(0), reason: w);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
