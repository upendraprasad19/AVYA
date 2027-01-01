// AS3a: the proposal card (plan docs/plans/athlete-state-as3a-proposals.md,
// D4). Pure widget: no Hive, no provider.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

const _ask = Proposal(
    code: ProposalCode.r1,
    key: 'r1:2027-01-03',
    reason: 'You usually train at 19:00.',
    fullChange: 'the reminder moves to 18:30.');
const _step = Proposal(
    code: ProposalCode.n1,
    key: 'n1:2027-01-03',
    reason: 'Your weight has not moved in four weeks.',
    fullChange: '100 kcal a day less.',
    gentleChange: '50 kcal a day less.');

typedef _Call = (ProposalCode, String, ProposalDecisionKind, ProposalVariant?);

void main() {
  late List<_Call> calls;
  late bool recorded;
  setUp(() {
    calls = [];
    recorded = true;
  });

  Future<void> pump(WidgetTester tester, Proposal p,
      {double scale = 1, bool show = true}) async {
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
        body: SingleChildScrollView(
          child: show
              ? ProposalCard(
                  proposal: p,
                  onDecide: (c, k, kind, {variant}) {
                    calls.add((c, k, kind, variant));
                    return recorded;
                  })
              : const SizedBox(),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('a step: the reason, both changes, FULL, GENTLE, NOT NOW',
      (tester) async {
    await pump(tester, _step);
    for (final t in [
      'SUGGESTION',
      'Your weight has not moved in four weeks.',
      'Full: 100 kcal a day less.',
      'Gentle: 50 kcal a day less.',
      'FULL',
      'GENTLE',
      'NOT NOW',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('an ask has no Gentle', (tester) async {
    await pump(tester, _ask);
    expect(find.byKey(const Key('proposal_gentle')), findsNothing);
    expect(find.textContaining('Gentle'), findsNothing);
    expect(find.byKey(const Key('proposal_full')), findsOneWidget);
  });

  testWidgets('Full and Gentle weigh the same; Not now is quieter',
      (tester) async {
    await pump(tester, _step);
    WardButtonVariant v(String k) =>
        tester.widget<WardButton>(find.byKey(Key(k))).variant;
    expect(v('proposal_full'), WardButtonVariant.outline);
    expect(v('proposal_gentle'), WardButtonVariant.outline);
    expect(v('proposal_not_now'), WardButtonVariant.ghost);
  });

  testWidgets('FULL and GENTLE accept with their variant and the key',
      (tester) async {
    await pump(tester, _step);
    await tester.tap(find.byKey(const Key('proposal_full')));
    expect(calls.single, (ProposalCode.n1, 'n1:2027-01-03',
        ProposalDecisionKind.accepted, ProposalVariant.full));
    await pump(tester, _step, show: false);
    await pump(tester, _step);
    await tester.tap(find.byKey(const Key('proposal_gentle')));
    expect(calls.last, (ProposalCode.n1, 'n1:2027-01-03',
        ProposalDecisionKind.accepted, ProposalVariant.gentle));
  });

  testWidgets('one decision per card: a second tap before it goes is nothing',
      (tester) async {
    await pump(tester, _step);
    await tester.tap(find.byKey(const Key('proposal_full')));
    await tester.tap(find.byKey(const Key('proposal_gentle')));
    await tester.tap(find.byKey(const Key('proposal_not_now')));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(find.text('Why not now?'), findsNothing);
  });

  testWidgets('a refused decision lets the user tap again', (tester) async {
    recorded = false;
    await pump(tester, _step);
    await tester.tap(find.byKey(const Key('proposal_full')));
    recorded = true;
    await tester.tap(find.byKey(const Key('proposal_full')));
    await tester.tap(find.byKey(const Key('proposal_full')));
    expect(calls, hasLength(2));
  });

  testWidgets('NOT NOW asks why: each row is one tap and one decision',
      (tester) async {
    await pump(tester, _step);
    for (final kind in [
      ProposalDecisionKind.notNow,
      ProposalDecisionKind.tooMuch,
      ProposalDecisionKind.stop,
    ]) {
      await pump(tester, _step, show: false);
      await pump(tester, _step);
      await tester.tap(find.byKey(const Key('proposal_not_now')));
      await tester.pumpAndSettle();
      expect(find.text('Why not now?'), findsOneWidget);
      await tester.tap(find.byKey(Key('proposal_reason_${kind.name}')));
      await tester.pumpAndSettle();
      expect(find.text('Why not now?'), findsNothing);
      expect(calls.last, (ProposalCode.n1, 'n1:2027-01-03', kind, null));
    }
    expect(calls, hasLength(3));
    expect(find.text('Not now'), findsNothing);
  });

  testWidgets('the sheet closed without a reason decides nothing',
      (tester) async {
    await pump(tester, _step);
    await tester.tap(find.byKey(const Key('proposal_not_now')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10)); // the barrier
    await tester.pumpAndSettle();
    expect(find.text('Why not now?'), findsNothing);
    expect(calls, isEmpty);
  });

  testWidgets('an answer after the card is gone decides nothing',
      (tester) async {
    await pump(tester, _step);
    await tester.tap(find.byKey(const Key('proposal_not_now')));
    await tester.pumpAndSettle();
    final sheet = tester.element(find.byType(ProposalReasonSheet));
    // The card leaves while the sheet is up; then the user answers.
    await pump(tester, _step, show: false);
    Navigator.of(sheet).pop(ProposalDecisionKind.notNow);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });

  testWidgets('the height on a 360 px phone at text scale 1.0', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, _step);
    // 354 in the test font (each letter a full square, wider than DM Sans,
    // so lines wrap sooner); a ceiling, so a growing card is noticed.
    expect(tester.getSize(find.byType(ProposalCard)).height, lessThan(380));
  });

  testWidgets('320 px at text scale 2.0: no overflow, 48 dp buttons and '
      'rows, one node per button', (tester) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await pump(tester, _step, scale: 2);
    expect(tester.takeException(), isNull);
    for (final k in ['proposal_full', 'proposal_gentle', 'proposal_not_now']) {
      expect(tester.getSize(find.byKey(Key(k))).height,
          greaterThanOrEqualTo(48), reason: k);
    }
    for (final t in ['FULL', 'GENTLE', 'NOT NOW']) {
      expect(find.bySemanticsLabel(t), findsOneWidget, reason: t);
    }
    await tester.tap(find.byKey(const Key('proposal_not_now')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
        tester.getSemantics(find.text('Why not now?')),
        isSemantics(label: 'Why not now?', isHeader: true));
    for (final (_, label) in ProposalReasonSheet.reasons) {
      expect(
          tester.getSemantics(find.text(label)),
          isSemantics(label: label, isButton: true, hasTapAction: true));
    }
    for (final k in ProposalReasonSheet.reasons) {
      expect(
          tester.getSize(find.byKey(Key('proposal_reason_${k.$1.name}'))).height,
          greaterThanOrEqualTo(48));
    }
    handle.dispose();
  });
}
