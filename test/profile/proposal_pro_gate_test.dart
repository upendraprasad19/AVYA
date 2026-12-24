// AS3b-2 (plan docs/plans/athlete-state-as3b2-pro-key.md): who gets which
// suggestion, the tap when PRO ran out, and the list of stopped ones, on the
// real providers, the real log, the real gate and the real PaywallSheet.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposal_name.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/features/profile/widgets/stopped_proposals.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/hive_test_setup.dart';

const _n1 = ProposalCode.n1, _n3 = ProposalCode.n3, _n5 = ProposalCode.n5;
const _t1 = ProposalCode.t1, _r1 = ProposalCode.r1;
const _accepted = ProposalDecisionKind.accepted;
const _stop = ProposalDecisionKind.stop, _resume = ProposalDecisionKind.resume;

Proposal _p(ProposalCode c) => Proposal(
    code: c,
    key: '${c.name}:k',
    reason: 'reason ${c.name}',
    fullChange: 'full ${c.name}',
    gentleChange: 'gentle ${c.name}');

class _Week extends CalendarWeekNotifier {
  @override
  List<CalendarDayData> build() => <CalendarDayData>[];
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

void main() {
  // First on purpose: the fonts before the Hive helper mocks path_provider.
  testWidgets('the fonts of the cards, the list and the paywall',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        stoppedProposalsProvider.overrideWith((ref) => const [
              ProposalDecision(
                  code: _n5, key: 'k', kind: _stop, day: '2026-12-01', seq: 1)
            ]),
      ],
      child: MaterialApp(
          home: Material(
              child: SingleChildScrollView(
                  child: Column(children: [
        ProposalCard(
            proposal: _p(_n1), onDecide: (_, _, _, {variant}) => true),
        const StoppedProposals(),
        Text('a', style: AppTypography.h1),
        Text('b', style: AppTypography.h3),
        Text('c', style: AppTypography.bodySm),
        Text('d', style: AppTypography.monoXs),
      ])))),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('proposal_not_now')));
    await tester.pumpAndSettle();
  });

  test('the key is a PRO feature the server does not verify', () {
    expect(AppConstants.featureWeeklyCheck, 'weekly_check');
    expect(SubscriptionService.allProFeatures,
        contains(AppConstants.featureWeeklyCheck));
    final src = File('lib/core/services/subscription_service.dart')
        .readAsStringSync();
    final set = RegExp(r'_highValueFeatures = \{([^}]*)\}').firstMatch(src)!;
    expect(set.group(1), contains('featurePhases2To12'), reason: 'control');
    expect(set.group(1), isNot(contains('featureWeeklyCheck')));
  });

  group('on real Hive', () {
    late Directory tmp;
    final token = NotifierProvider<_Token, String>(_Token.new);
    late List<Proposal> candidates;
    late List<String> events;
    late ProviderContainer c;

    Future<void> setPro(bool on) => MigratedKey.write('isPro', on);

    setUp(() async {
      events = [];
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {message}) => events.add('$op ${message ?? ''}');
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      setTestClockTo(DateTime.utc(2026, 12, 21, 6, 30));
      await CaptainsLogFlag.debugSet(true);
      await ProposalsFlag.debugSet(true);
      await setPro(true);
      // The first read of an empty cloud: real cards may be raised.
      expect(
          await ProposalDecisionStore.mergeCloudRows(const [],
              expectedOwner: kTestUserId),
          isTrue);
      expect(ProposalDecisionStore.pulled, isTrue);
      candidates = [_n1, _n3, _t1, _n5, _r1].map(_p).toList();
      c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
        proposalCandidatesProvider.overrideWith((ref) => candidates),
      ]);
    });
    tearDown(() async {
      c.dispose();
      resetTestClock();
      ErrorTelemetry.debugOnLogEventForTests = null;
      await tearDownHiveForTests(tmp);
    });

    List<ProposalCode> open() => [for (final p in c.read(proposalsProvider)) p.code];
    List<ProposalCode> stopped() =>
        [for (final d in c.read(stoppedProposalsProvider)) d.code];
    void decide(ProposalCode code, ProposalDecisionKind kind) => expect(
        c.read(proposalDecisionsProvider.notifier)
            .decide(code, '${code.name}:k', kind),
        isTrue);

    test('PRO gets every card, three at once; free only the open ones, which '
        'the others do not push out; a purchase or a lapse redraws', () async {
      c.listen(proposalsProvider, (_, _) {});
      expect(open(), [_n1, _n5, _n3]);
      await setPro(false);
      expect(open(), [_n1, _n5, _n3], reason: 'nothing told the app yet');
      c.invalidate(subscriptionInfoProvider);
      expect(open(), [_n1, _n5, _r1], reason: 'the first calorie card is free');
      decide(_n1, _accepted);
      expect(open(), [_n5, _r1]);
      await setPro(true);
      c.invalidate(subscriptionInfoProvider);
      expect(open(), [_n5, _n3, _t1]);
      c.read(token.notifier).set('<anon>');
      expect(open(), isEmpty);
    });

    test('stopped: listed in catalogue order, gone when turned back on and '
        'open again at once; a free user sees only what they can get',
        () async {
      c.listen(stoppedProposalsProvider, (_, _) {});
      c.listen(proposalsProvider, (_, _) {});
      expect(stopped(), isEmpty);
      decide(_r1, _stop);
      decide(_n1, _stop);
      expect(stopped(), [_n1, _r1]);
      expect(open(), [_n5, _n3, _t1]);
      decide(_t1, _stop);
      await setPro(false);
      c.invalidate(subscriptionInfoProvider);
      expect(stopped(), [_n1, _r1], reason: 'their first one is still to come');
      decide(_t1, _resume);
      await setPro(true);
      c.invalidate(subscriptionInfoProvider);
      expect(stopped(), [_n1, _r1]);
      decide(_n1, _resume);
      expect(stopped(), [_r1]);
      expect(open(), [_n1, _n5, _n3]);
      c.read(token.notifier).set('<anon>');
      expect(stopped(), isEmpty);
    });

    test('an account switch: nothing of the first user in the second, the '
        'tier of the second, and all of it on the way back', () async {
      const other = '7a1b2c3d-1111-2222-3333-444444444444';
      c.listen(stoppedProposalsProvider, (_, _) {});
      c.listen(proposalsProvider, (_, _) {});
      decide(_r1, _stop);
      await HiveService.instance.userBox.flush();
      await HiveUserSession.openForUser(other);
      expect(stopped(), [_r1], reason: 'the token has not changed yet');
      c.read(token.notifier).set(other);
      expect(stopped(), isEmpty);
      expect(open(), isEmpty, reason: 'the second box never read its cloud');
      await ProposalDecisionStore.mergeCloudRows(const [],
          expectedOwner: other);
      await Future<void>.delayed(Duration.zero);
      expect(open(), [_n1, _n5, _r1], reason: 'the second user is free');
      await HiveUserSession.openForUser(kTestUserId);
      c.read(token.notifier).set(kTestUserId);
      expect(stopped(), [_r1]);
      expect(open(), [_n1, _n5, _n3]);
    });

    Future<void> pump(WidgetTester tester, Widget child,
        {double scale = 1}) async {
      // Tall: a card with a note puts its buttons below the usual 600.
      if (scale == 1) {
        tester.view.physicalSize = const Size(800, 4000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: w!),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ));
      await tester.pump();
    }

    /// A decision writes the log: let the disk and the fake clock take turns.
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

    List<(ProposalCode, ProposalDecisionKind)> log() =>
        [for (final d in c.read(proposalDecisionsProvider)) (d.code, d.kind)];
    Finder on(ProposalCode code, String key) => find.descendant(
        of: find.byKey(ValueKey('proposal_${code.name}')),
        matching: find.byKey(Key(key)));
    final paywall =
        find.text(paywallLetterheadTitle(ProposalCopy.paywallFeature));
    bool gated() => events.any((e) =>
        e.startsWith('subscription_gate_routed') && e.contains('weekly_check'));

    testWidgets('FULL with PRO is recorded once and opens nothing',
        (tester) async {
      await pump(tester, const ProposalCards(limit: 3));
      await tester.tap(on(_n1, 'proposal_full'));
      await tester.tap(on(_n1, 'proposal_full'), warnIfMissed: false);
      await written(tester);
      expect(log(), [(_n1, _accepted)]);
      expect(paywall, findsNothing);
      expect(find.text(ProposalCopy.stopped), findsNothing);
    });

    testWidgets('PRO ran out after the card was drawn: the paywall, nothing '
        'recorded, and the card can be tapped again; a no is still free',
        (tester) async {
      await pump(tester, const ProposalCards(limit: 3));
      await tester.runAsync(() => setPro(false));
      for (var i = 0; i < 2; i++) {
        await tester.tap(on(_n3, 'proposal_full'));
        await tester.pumpAndSettle();
        expect(paywall, findsOneWidget, reason: 'tap ${i + 1}');
        expect(find.text(ProposalCopy.paywallSubtitle), findsOneWidget);
        expect(log(), isEmpty);
        Navigator.of(tester.element(paywall)).pop();
        await tester.pumpAndSettle();
      }
      expect(gated(), isTrue);
      await tester.tap(on(_n3, 'proposal_not_now'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proposal_reason_stop')));
      await tester.pumpAndSettle();
      await written(tester);
      expect(log(), [(_n3, _stop)]);
      expect(paywall, findsNothing);
      expect(find.text(ProposalCopy.stopped), findsOneWidget);
    });

    testWidgets('PRO passed its end date after the card was drawn: the same, '
        'and the app is told', (tester) async {
      var told = 0;
      final hook = SubscriptionService.onStateChanged;
      SubscriptionService.onStateChanged = () {
        told++;
        c.invalidate(subscriptionInfoProvider);
      };
      addTearDown(() => SubscriptionService.onStateChanged = hook);
      await pump(tester, const ProposalCards(limit: 3));
      expect(find.byKey(const ValueKey('proposal_n3')), findsOneWidget);
      await tester.runAsync(() => MigratedKey.write(
          'expiresAt',
          DateTime.now().subtract(const Duration(days: 1)).toIso8601String()));
      await tester.tap(on(_n3, 'proposal_full'));
      await written(tester);
      await tester.pumpAndSettle();
      expect(paywall, findsOneWidget);
      expect(log(), isEmpty);
      expect(told, greaterThan(0));
      Navigator.of(tester.element(paywall)).pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('proposal_n3')), findsNothing);
      expect(find.byKey(const ValueKey('proposal_n5')), findsOneWidget);
    });

    testWidgets('a card open to everyone never asks the gate', (tester) async {
      await tester.runAsync(() => setPro(false));
      candidates = [
        for (final p in candidates)
          p.code == _r1
              ? Proposal(
                  code: _r1,
                  key: 'r1:18:45',
                  reason: p.reason,
                  fullChange: p.fullChange,
                  payload: const {'value': '18:45', 'was': null})
              : p,
      ];
      c.invalidate(proposalCandidatesProvider);
      await pump(tester, const ProposalCards(limit: 3));
      expect(find.byType(ProposalCard), findsNWidgets(3));
      await tester.tap(on(_r1, 'proposal_full'));
      await written(tester);
      // Nor does the first calorie card.
      await tester.tap(on(_n1, 'proposal_full'));
      await written(tester);
      expect(log(), [(_r1, _accepted), (_n1, _accepted)]);
      expect(gated(), isFalse);
      expect(paywall, findsNothing);
    });

    testWidgets('a stop that was not recorded says nothing', (tester) async {
      await pump(tester, const ProposalCards(limit: 3));
      await tester.runAsync(() => ProposalsFlag.debugSet(false));
      await tester.tap(on(_n5, 'proposal_not_now'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('proposal_reason_stop')));
      await tester.pumpAndSettle();
      expect(log(), isEmpty);
      expect(find.text(ProposalCopy.stopped), findsNothing);
    });

    testWidgets('the list: nothing while empty; names, one button each; two '
        'taps are one event, the row goes and a line says so', (tester) async {
      await pump(tester, const StoppedProposals());
      expect(find.text(ProposalCopy.stoppedTitle), findsNothing);
      decide(_n1, _stop);
      decide(_t1, _stop);
      await written(tester);
      expect(find.text(ProposalCopy.stoppedTitle), findsOneWidget);
      expect(find.text(ProposalCopy.stoppedLine), findsOneWidget);
      expect(find.text(ProposalCopy.nameN1), findsOneWidget);
      expect(find.text(ProposalCopy.nameT1), findsOneWidget);
      final button = find.byKey(const Key('proposal_resume_n1'));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      await tester.tap(button);
      await written(tester);
      expect(log(), [(_n1, _stop), (_t1, _stop), (_n1, _resume)]);
      expect(c.read(proposalDecisionsProvider).last.key, 'n1:k');
      expect(find.text(ProposalCopy.nameN1), findsNothing);
      expect(find.text(ProposalCopy.nameT1), findsOneWidget);
      expect(find.text(ProposalCopy.backOn), findsOneWidget);
    });

    testWidgets('a screen reader hears which one, and can turn it on; the '
        'largest text fits a narrow phone', (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      decide(_n1, _stop);
      await written(tester);
      await pump(tester, const StoppedProposals(), scale: 2);
      expect(tester.takeException(), isNull);
      final label = ProposalCopy.turnBackOnLabel(ProposalCopy.nameN1);
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(node, matchesSemantics(
          label: label, isButton: true, hasTapAction: true));
      expect(find.semantics.byLabel(RegExp('^${ProposalCopy.turnBackOn}\$')),
          findsNothing, reason: 'one button, not two');
      tester.semantics.tap(find.semantics.byLabel(label));
      await written(tester);
      expect(log().last, (_n1, _resume));
      handle.dispose();
    });

    testWidgets('refused (the flag went off): no line, the row stays',
        (tester) async {
      decide(_n1, _stop);
      await written(tester);
      await pump(tester, const StoppedProposals());
      await tester.runAsync(() => ProposalsFlag.debugSet(false));
      await tester.tap(find.byKey(const Key('proposal_resume_n1')));
      await written(tester);
      expect(log(), [(_n1, _stop)]);
      expect(find.text(ProposalCopy.backOn), findsNothing);
      expect(find.text(ProposalCopy.nameN1), findsOneWidget);
    });
  });

  test('every code has its own name', () {
    final names = {for (final c in ProposalCode.values) proposalNameOf(c)};
    expect(names, hasLength(ProposalCode.values.length));
    expect(names, everyElement(isNotEmpty));
    expect([_n1, _n5, _t1, _r1].map(proposalNameOf), [
      ProposalCopy.nameN1,
      ProposalCopy.nameN5,
      ProposalCopy.nameT1,
      ProposalCopy.nameR1,
    ]);
  });
}
