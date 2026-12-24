// AS6b-1b (plan docs/plans/athlete-state-as6b1b-card-under-reply.md, D2): the
// open suggestion's card under the coach's reply that points to it. The real
// ProposalCards over the real decisions; how the reply is recognised:
// test/contracts/coach_captains_log_behavioral_test.dart.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/coach_shown_suggestion_provider.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_reply_suggestion.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';

import '../helpers/hive_test_setup.dart';

Proposal _p(ProposalCode c) => Proposal(
    code: c,
    key: '${c.name}:2026-12-20',
    reason: 'reason ${c.name}',
    fullChange: 'full ${c.name}',
    gentleChange: 'gentle ${c.name}');

final _n1 = _p(ProposalCode.n1), _t1 = _p(ProposalCode.t1);

void main() {
  testWidgets('the fonts of the card', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: ProposalCard(
                proposal: _n1, onDecide: (_, _, _, {variant}) => true))));
  });

  group('on real Hive', () {
    late Directory tmp;
    late ProviderContainer container;
    late List<Proposal> candidates;
    var created = 0;
    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      setTestClockTo(DateTime.utc(2026, 12, 21, 6, 30));
      await CaptainsLogFlag.debugSet(true);
      await ProposalsFlag.debugSet(true);
      await MigratedKey.write('isPro', true); // an accept asks the PRO gate
      candidates = [_n1, _t1];
      created = 0;
    });
    tearDown(() async {
      resetTestClock();
      await tearDownHiveForTests(tmp);
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authUserIdTokenProvider.overrideWithValue(kTestUserId),
          proposalsProvider.overrideWith((ref) {
            created++;
            return openProposals(
                candidates: candidates,
                decisions: ref.watch(proposalDecisionsProvider),
                todayKey: istTodayStr());
          }),
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    // Each as wide as the chat, as the list gives it.
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
          CoachReplySuggestion(
              key: Key('a'), replyKey: 'coach_1', bubble: Text('first')),
          CoachReplySuggestion(
              key: Key('b'), replyKey: 'coach_2', bubble: Text('second')),
          CoachReplySuggestion(
              key: Key('c'), replyKey: null, bubble: Text('mine')),
        ])))),
      ));
      container = ProviderScope.containerOf(tester.element(find.text('first')));
    }

    CoachShownSuggestionNotifier shown() =>
        container.read(coachShownSuggestionProvider.notifier);

    testWidgets('under the reply it names and under no other; the bubble stays '
        'the same; cleared, it goes', (tester) async {
      await pump(tester);
      expect(find.byType(ProposalCard), findsNothing);
      expect(created, 0, reason: 'no suggestion is computed for a plain chat');
      final bubble = tester.getRect(find.text('first'));
      shown().show('coach_1', _n1);
      await tester.pump();
      expect(
          find.descendant(
              of: find.byKey(const Key('a')),
              matching: find.text('reason n1')),
          findsOneWidget);
      expect(find.byType(ProposalCard), findsOneWidget);
      expect(tester.getTopLeft(find.byType(ProposalCard)).dy,
          tester.getBottomLeft(find.text('first')).dy + 8);
      expect(tester.getSize(find.byType(ProposalCard)).width, 800,
          reason: 'as wide as the chat');
      expect(tester.getRect(find.text('first')), bubble);
      shown().show('coach_2', _n1);
      await tester.pump();
      expect(
          find.descendant(
              of: find.byKey(const Key('b')),
              matching: find.text('reason n1')),
          findsOneWidget);
      expect(find.byType(ProposalCard), findsOneWidget);
      shown().clear();
      await tester.pump();
      expect(find.byType(ProposalCard), findsNothing);
      expect(find.text('first'), findsOneWidget);
    });

    testWidgets('answered here it is recorded, and no other card takes its '
        'place', (tester) async {
      await pump(tester);
      shown().show('coach_1', _n1);
      await tester.pump();
      await tester.tap(find.byKey(const Key('proposal_full')));
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        if (await tester.runAsync(() => HiveService.instance.userBox
                .flush()
                .then((_) => true)
                .timeout(const Duration(milliseconds: 100),
                    onTimeout: () => false)) ==
            true) {
          break;
        }
      }
      final d = container.read(proposalDecisionsProvider).single;
      expect((d.code, d.kind, d.variant), (
        ProposalCode.n1,
        ProposalDecisionKind.accepted,
        ProposalVariant.full,
      ));
      expect(container.read(proposalsProvider).first.code, ProposalCode.t1);
      expect(find.byType(ProposalCard), findsNothing);
    });

    testWidgets('no longer the first one, or the same kind with another value: '
        'nothing', (tester) async {
      candidates = [_t1, _p(ProposalCode.t2)];
      await pump(tester);
      shown().show('coach_1', _n1);
      await tester.pump();
      expect(find.byType(ProposalCard), findsNothing);
      shown().show('coach_1', _p(ProposalCode.t2)); // open, but second
      await tester.pump();
      expect(find.byType(ProposalCard), findsNothing);
      shown().show('coach_1',
          const Proposal(code: ProposalCode.t1, key: 't1:other', reason: '', fullChange: ''));
      await tester.pump();
      expect(find.byType(ProposalCard), findsNothing);
      shown().show('coach_1', _t1);
      await tester.pump();
      expect(find.byType(ProposalCard), findsOneWidget);
    });

    testWidgets('the switch off: the bubble alone, nothing computed',
        (tester) async {
      await tester.runAsync(() => ProposalsFlag.debugSet(false));
      await pump(tester);
      expect(container.exists(coachShownSuggestionProvider), isFalse);
      shown().show('coach_1', _n1);
      await tester.pump();
      expect(find.byType(ProposalCard), findsNothing);
      expect(created, 0);
    });

    test('another account starts without it', () {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(_who)),
      ]);
      addTearDown(c.dispose);
      c.listen(coachShownSuggestionProvider, (_, _) {});
      c.read(coachShownSuggestionProvider.notifier).show('coach_1', _n1);
      expect(c.read(coachShownSuggestionProvider), isNotNull);
      c.read(_who.notifier).set('someone else');
      expect(c.read(coachShownSuggestionProvider), isNull);
    });
  });

  test('the chat wraps every bubble in it (the screen cannot be pumped: '
      'coach_chat_restore_invalidation_test.dart)', () {
    final src = File('lib/features/ai_coach/screens/ai_coach/chat_area.dart')
        .readAsStringSync();
    expect('ChatBubble('.allMatches(src), hasLength(1));
    expect(
        RegExp(r'child: CoachReplySuggestion\(\s*'
                r'replyKey: suggestionKeyAt\(messages, row\.index\),\s*'
                r'bubble: ChatBubble\(')
            .allMatches(src),
        hasLength(1));
  });
}

class _Who extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String v) => state = v;
}

final _who = NotifierProvider<_Who, String>(_Who.new);
