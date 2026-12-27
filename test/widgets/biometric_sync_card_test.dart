// OI-776: what the health card says in each state, and what its button does.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/widgets/biometric_sync_card.dart';

void main() {
  Future<void> card(
    WidgetTester tester, {
    bool on = false,
    bool lapsed = false,
    int? steps,
    double? sleep,
    double? kg,
    String? kgOn,
    DateTime? readAt,
    Future<HealthToggle> Function(bool on)? toggle,
  }) =>
      tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BiometricSyncCard(
              isSyncEnabled: on,
              lapsed: lapsed,
              stepsToday: steps,
              sleepHours: sleep,
              phoneWeightKg: kg,
              phoneWeightOn: kgOn,
              readAt: readAt,
              onToggleSync: toggle ?? (_) async => HealthToggle.on,
            ),
          ),
        ),
      ));

  testWidgets('off: what is read and why, and one button', (tester) async {
    await card(tester);
    expect(find.text('Let your phone fill in the log'), findsOneWidget);
    expect(find.textContaining("your day's count on Home", findRichText: true), findsOneWidget);
    expect(find.text('AVYA only reads. You can stop it at any time.'), findsOneWidget);
    expect(find.text('CONNECT'), findsOneWidget);
    expect(find.text('SYNCED'), findsNothing);
  });

  testWidgets('after a new install it says so', (tester) async {
    await card(tester, lapsed: true);
    expect(find.text('Get your steps back'), findsOneWidget);
    expect(find.text('You had this on before. Your phone needs your yes again.'), findsOneWidget);
    expect(find.text('CONNECT AGAIN'), findsOneWidget);
    // Connected here and turned off here: that is no lapse any more.
    await tester.tap(find.text('CONNECT AGAIN'));
    await tester.pumpAndSettle();
    await card(tester, on: true, lapsed: true);
    await card(tester, lapsed: true);
    expect(find.text('Get your steps back'), findsNothing);
    expect(find.text('CONNECT'), findsOneWidget);
  });

  testWidgets('on: the numbers, and when they were read', (tester) async {
    await card(tester,
        on: true, steps: 12345, sleep: 7.25, kg: 74.36, readAt: DateTime(2036, 1, 2, 9, 5));
    expect(find.text('Read today at 9:05 AM'), findsOneWidget);
    expect(find.text('12,345'), findsOneWidget);
    expect(find.text('7.3 h'), findsOneWidget);
    expect(find.text('74.4 kg'), findsOneWidget);
    expect(find.text('SYNCED'), findsOneWidget);
    expect(find.text('CONNECT'), findsNothing);
  });

  testWidgets('a weight of an earlier day names the day', (tester) async {
    await card(tester, on: true, kg: 74, kgOn: '2026-12-21');
    expect(find.textContaining('from another app, 21 Dec', findRichText: true), findsOneWidget);
    await card(tester, on: true, kg: 74);
    expect(find.textContaining('21 Dec', findRichText: true), findsNothing);
  });

  testWidgets('on, before the first read: no number is made up', (tester) async {
    await card(tester, on: true);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('--'), findsNWidgets(3));
  });

  testWidgets('SYNCED asks once; KEEP IT ON leaves it, TURN OFF turns it off', (tester) async {
    final asked = <bool>[];
    await card(tester, on: true, toggle: (v) async {
      asked.add(v);
      return HealthToggle.off;
    });
    await tester.tap(find.text('SYNCED'));
    await tester.pumpAndSettle();
    expect(find.text('Stop reading steps, sleep and weight?'), findsOneWidget);
    expect(find.text('What is saved stays.'), findsOneWidget);
    expect(find.text('SYNCED'), findsNothing);
    await tester.tap(find.text('KEEP IT ON'));
    await tester.pumpAndSettle();
    expect([asked, find.text('SYNCED').evaluate().length], [isEmpty, 1]);
    await tester.tap(find.text('SYNCED'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TURN OFF'));
    await tester.pumpAndSettle();
    expect(asked, [false]);
  });

  testWidgets('a refusal says what to do, and TRY AGAIN asks again', (tester) async {
    final asked = <bool>[];
    await card(tester, toggle: (v) async {
      asked.add(v);
      return HealthToggle.refused;
    });
    await tester.tap(find.text('CONNECT'));
    await tester.pumpAndSettle();
    expect(find.text('Your phone did not allow it'), findsOneWidget);
    await tester.tap(find.text('TRY AGAIN'));
    await tester.pumpAndSettle();
    expect(asked, [true, true]);
    // Allowed in the phone's settings meanwhile: the old words are gone.
    await card(tester, on: true, steps: 5);
    expect(find.text('Your phone did not allow it'), findsNothing);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('a phone without Health Connect is told where it is', (tester) async {
    await card(tester, toggle: (_) async => HealthToggle.missing);
    await tester.tap(find.text('CONNECT'));
    await tester.pumpAndSettle();
    expect(find.text('This phone needs Health Connect'), findsOneWidget);
    expect(find.text('GET HEALTH CONNECT'), findsOneWidget);
    expect(find.text('TRY AGAIN'), findsOneWidget);
  });
}
