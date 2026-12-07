// OI-646 (diagnose a7c3d1): the PRO phase card's "preparing" state.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/app_events_service.dart';
import 'package:icanbefitter/features/train/widgets/phase_generating_card.dart';

void main() {
  late List<({String event, Map<String, dynamic>? metadata})> events;
  setUp(() {
    events = [];
    AppEventsService.debugCapture = events;
  });
  tearDown(() => AppEventsService.debugCapture = null);

  Future<void> pump(WidgetTester tester, {required bool preparing}) =>
      tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: PhaseGeneratingCard(preparing: preparing)),
        ),
      ));

  testWidgets('preparing: its two lines and a PREPARING row; no generate '
      'button, and a tap anywhere on the card starts nothing', (tester) async {
    await pump(tester, preparing: true);
    await tester.pump();

    expect(find.text('Preparing your next phase, Officer.'), findsOneWidget);
    expect(
        find.text('Your new orders are being drawn up. This takes a moment.'),
        findsOneWidget);
    expect(find.byKey(const Key('phase_card_preparing')), findsOneWidget);
    expect(find.text('PREPARING'), findsOneWidget);
    expect(find.textContaining('Generate next phase'), findsNothing);
    expect(find.text('Phase complete, Officer.'), findsNothing);

    await tester.tap(find.text('PREPARING'), warnIfMissed: false);
    await tester.tap(find.text('Preparing your next phase, Officer.'),
        warnIfMissed: false);
    await tester.tap(find.byType(PhaseGeneratingCard), warnIfMissed: false);
    await tester.pump();
    expect(events.where((e) => e.event == 'pro_phase_generate_tapped'),
        isEmpty);
  });

  testWidgets('not preparing: the one-tap card exactly as before',
      (tester) async {
    await pump(tester, preparing: false);
    await tester.pump();

    expect(find.text('Phase complete, Officer.'), findsOneWidget);
    expect(
        find.text(
            'Your next phase is ready. Generate it now to get fresh orders.'),
        findsOneWidget);
    expect(find.textContaining('Generate next phase'), findsOneWidget);
    expect(find.byKey(const Key('phase_card_preparing')), findsNothing);
    expect(find.text('PREPARING'), findsNothing);
  });
}
