// AS3a: the cards wired to the real decisions notifier (code review of
// PR 595, finding 1: no test tapped through ProposalCards). Plan
// docs/plans/athlete-state-as3a-proposals.md, D5.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/coach_block.dart';
import 'package:icanbefitter/features/profile/services/proposal_name.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';

import '../helpers/hive_test_setup.dart';

Proposal _p(ProposalCode c) => Proposal(
    code: c,
    key: '${c.name}:2026-12-20',
    reason: 'reason ${c.name}',
    fullChange: 'full ${c.name}',
    gentleChange: 'gentle ${c.name}');

/// Only n1 is accepted here: its accept is the record alone. n5, t1 and r1 first
/// change something, which their own tests cover.
final _four = [ProposalCode.r1, ProposalCode.t1, ProposalCode.n5, ProposalCode.n1]
    .map(_p)
    .toList();

void main() {
  // First on purpose: the fonts before the Hive helper mocks path_provider.
  testWidgets('the fonts of the card', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: ProposalCard(
                proposal: _p(ProposalCode.n1),
                onDecide: (_, _, _, {variant}) => true))));
    await tester.pump();
    // The reason sheet draws weights the card does not.
    await tester.tap(find.byKey(const Key('proposal_not_now')));
    await tester.pumpAndSettle();
  });

  // AS6b-1: the coach repeats the card, so every line it is told must be a line
  // the user can read on it. A field of openSuggestionOf that the card draws
  // otherwise, or not at all, fails here.
  testWidgets('what the coach is told about a suggestion is what its card '
      'draws, line by line', (tester) async {
    for (final code in ProposalCode.values) {
      for (var bits = 0; bits < 8; bits++) {
        final p = Proposal(
            code: code,
            key: '${code.name}:2026-12-20',
            reason: 'reason ${code.name}',
            fullChange: 'full ${code.name}',
            gentleChange: bits & 1 == 0 ? null : 'gentle ${code.name}',
            askLabel: bits & 2 == 0 ? null : 'ASK ${code.name.toUpperCase()}',
            note: bits & 4 == 0 ? null : 'note ${code.name}');
        await tester.pumpWidget(MaterialApp(
            home: Material(
                child: SingleChildScrollView(
                    child: ProposalCard(
                        key: ValueKey('${code.name}$bits'),
                        proposal: p,
                        onDecide: (_, _, _, {variant}) => true)))));
        final told = {...openSuggestionOf(p)!};
        // The name is the log's own word for the suggestion, not on the card.
        expect(told.remove('about'), proposalNameOf(code));
        expect(told.keys, {
          'why',
          'change',
          if (bits & 1 != 0) 'gentler',
          if (bits & 2 != 0) 'button',
          if (bits & 4 != 0) 'note',
        });
        for (final MapEntry(:key, :value) in told.entries) {
          expect(find.text(value), findsOneWidget,
              reason: '${code.name} $bits: $key');
        }
      }
    }
  });

  group('on real Hive', () {
    late Directory tmp;
    late ProviderContainer container;
    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      setTestClockTo(DateTime.utc(2026, 12, 21, 6, 30));
      await MigratedKey.write('isPro', true); // an accept asks the PRO gate
    });
    tearDown(() async {
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    Future<void> pump(WidgetTester tester, int limit,
        {bool oneADay = false}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authUserIdTokenProvider.overrideWithValue(kTestUserId),
          // The real engine over four candidates and the real decisions.
          proposalsProvider.overrideWith((ref) => openProposals(
              candidates: _four,
              decisions: ref.watch(proposalDecisionsProvider),
              todayKey: istTodayStr())),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: ProposalCards(
                        limit: limit,
                        oneADay: oneADay,
                        padding: const EdgeInsets.all(7))))),
      ));
      await tester.pump();
      container = ProviderScope.containerOf(
          tester.element(find.byType(ProposalCards)));
    }

    /// A decision writes the log: real disk work, started inside the widget
    /// test's fake clock (the reason sheet answers there). Let the disk and the
    /// fake clock take turns until the write is done: a flush waits for it.
    Future<void> written(WidgetTester tester) async {
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        final done = await tester.runAsync(() => HiveService.instance.userBox
            .flush()
            .then((_) => true)
            .timeout(const Duration(milliseconds: 100), onTimeout: () => false));
        if (done == true) return;
      }
      fail('the write never finished');
    }

    List<String> shown() => [
          for (final c in ProposalCode.values)
            if (find.text('reason ${c.name}').evaluate().isNotEmpty) c.name,
        ];

    testWidgets('limit 1: the first in catalogue order; FULL records it and '
        'the next one takes its place', (tester) async {
      await pump(tester, 1);
      expect(shown(), ['n1']);
      await tester.tap(find.byKey(const Key('proposal_full')));
      await written(tester);
      final d = container.read(proposalDecisionsProvider).single;
      expect([d.code, d.key, d.kind, d.variant, d.day], [
        ProposalCode.n1,
        'n1:2026-12-20',
        ProposalDecisionKind.accepted,
        ProposalVariant.full,
        '2026-12-21',
      ]);
      expect(shown(), ['n5']);
    });

    testWidgets('one a day (Home): after an answer nothing more until the next '
        'day', (tester) async {
      await pump(tester, 1, oneADay: true);
      expect(shown(), ['n1']);
      await tester.tap(find.byKey(const Key('proposal_full')));
      await written(tester);
      expect(shown(), isEmpty);
      // The day rollover rebuilds the list; read here, because the disk work of
      // `written` leaves the container's own refresh outside the fake clock.
      Future<void> at(DateTime now) async {
        setTestClockTo(now);
        container
          ..invalidate(proposalsProvider)
          ..read(homeProposalProvider);
        await tester.pump();
      }

      await at(DateTime.utc(2026, 12, 21, 18, 29)); // 23:59 IST
      expect(shown(), isEmpty);
      await at(DateTime.utc(2026, 12, 21, 18, 30));
      expect(shown(), ['n5']);
    });

    testWidgets('limit 3: three cards; GENTLE and a reason each record their '
        'own kind', (tester) async {
      await pump(tester, 3);
      expect(shown(), ['n1', 'n5', 't1']);
      expect(tester.widget<Padding>(find.byType(Padding).first).padding,
          const EdgeInsets.all(7));
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('proposal_n1')),
          matching: find.byKey(const Key('proposal_gentle'))));
      await written(tester);
      expect(shown(), ['n5', 't1', 'r1']);
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('proposal_t1')),
          matching: find.byKey(const Key('proposal_not_now'))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proposal_reason_tooMuch')));
      await tester.pumpAndSettle();
      await written(tester);
      expect(
          [
            for (final d in container.read(proposalDecisionsProvider))
              (d.code, d.kind, d.variant)
          ],
          [
            (ProposalCode.n1, ProposalDecisionKind.accepted,
                ProposalVariant.gentle),
            (ProposalCode.t1, ProposalDecisionKind.tooMuch, null),
          ]);
      expect(shown(), ['n5', 'r1']);
    });
  });
}
