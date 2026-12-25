// OI-646 (diagnose a7c3d1): the PRO phase card's "preparing" state.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/app_events_service.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/train/widgets/phase_generating_card.dart';

import '../../helpers/hive_test_setup.dart';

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

  group('the button and the accepted suggestions of a new phone', () {
    // The two cases above have loaded the fonts before the helper mocks
    // path_provider.
    late Directory tmp;
    setUp(() async {
      tmp = await setUpHiveForTests();
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    });
    tearDown(() async {
      HiveUserSession.debugCurrentUidResolverForTests = null;
      ErrorTelemetry.debugOnRecordNonFatalForTests = null;
      ProposalsSync.debugFirstRead = null;
      ProposalDecisionStore.resetForTests();
      await tearDownHiveForTests(tmp);
    });
    for (final gone in [false, true]) {
      testWidgets(
          'waits for the answers to be read, then '
          '${gone ? 'nothing, for the card has gone' : 'asks for the phase'}',
          (tester) async {
        ProposalDecisionStore.resetForTests();
        final read = Completer<void>();
        final asked = <String>[], reported = <String>[];
        ErrorTelemetry.debugOnRecordNonFatalForTests =
            (_, _, {required reason, extra}) => reported.add(reason);
        ProposalsSync.debugFirstRead = (userId) {
          asked.add(userId);
          return read.future;
        };
        await pump(tester, preparing: false);
        await tester.tap(find.textContaining('Generate next phase'));
        await tester.pump(const Duration(seconds: 1));
        expect(asked, [kTestUserId]);
        expect(find.byType(SnackBar), findsNothing, reason: 'still waiting');
        if (gone) {
          await tester.pumpWidget(
              const MaterialApp(home: Scaffold(body: SizedBox())));
        }
        read.complete();
        await tester.pump();
        await tester.pump();
        // Nobody has PRO here: the advance says "not now".
        expect(find.byType(SnackBar), gone ? findsNothing : findsOneWidget);
        expect(reported, isEmpty, reason: 'no advance from a card that is gone');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
