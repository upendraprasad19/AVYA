// AS6e-3a (plan docs/plans/athlete-state-as6e3-review-opens.md, D1 to D7): the
// written review of a user without PRO opens the diet plan suggestions, on the
// real notifier, store, providers, cards and gate; the server's answers are
// given.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/card_rights_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_review_repository.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/free_review_window.dart';
import 'package:icanbefitter/features/profile/services/progress_review_answer.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart';
import 'package:icanbefitter/features/profile/services/progress_review_flag.dart';
import 'package:icanbefitter/features/profile/services/progress_review_view.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/profile/widgets/progress_review/review_cards.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_cards.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/hive_test_setup.dart';

const _n1 = ProposalCode.n1, _n3 = ProposalCode.n3, _n4 = ProposalCode.n4;
const _n5 = ProposalCode.n5, _t1 = ProposalCode.t1, _r1 = ProposalCode.r1;
const _accepted = ProposalDecisionKind.accepted;
const _other = '7a1b2c3d-1111-2222-3333-444444444444';

class _Week extends CalendarWeekNotifier {
  @override
  List<CalendarDayData> build() => <CalendarDayData>[];
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

class _Server extends ProgressReviewRepository {
  ReviewAnswer answer = const ReviewStanding();
  @override
  Future<ReviewAnswer> send(Map<String, Object> request) async => answer;
}

const _inputs = ReviewInputsRead(
    owner: kTestUserId,
    material: (
      findings: [],
      parts: {ReviewPart.goal, ReviewPart.lifts, ReviewPart.protein},
      strong: false
    ),
    flags: [],
    profileGap: false,
    partFailed: false);

ReviewDoc _doc(
        {String? period = 'free_lifetime',
        String? at = '2026-12-23T19:00:00+00:00', // 24 December in India
        bool reduced = false}) =>
    ReviewDoc(
        reduced: reduced,
        wins: const [(code: 'goal_held', text: 'Good.', values: {})],
        watchouts: const [],
        notes: const [],
        next: const [],
        periodKey: period,
        createdAt: at == null ? null : DateTime.parse(at));

void main() {
  // First on purpose: the fonts before the Hive helper mocks path_provider.
  testWidgets('the fonts of the cards and the paywall', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: SingleChildScrollView(
            child: Column(children: [
      for (final s in [
        AppTypography.h1, AppTypography.h3, AppTypography.body, //
        AppTypography.bodyM, AppTypography.bodySm, AppTypography.mono,
        AppTypography.monoXs, AppTypography.titleS, AppTypography.titleM,
      ])
        for (final w in [
          FontWeight.w400, FontWeight.w600, FontWeight.w700, //
          FontWeight.w800, FontWeight.w900,
        ])
          Text('a', style: s.copyWith(fontWeight: w)),
    ]))));
    await tester.pump(const Duration(seconds: 1));
  });

  group('on real Hive', () {
    late Directory tmp;
    final token = NotifierProvider<_Token, String>(_Token.new);
    late _Server server;
    late List<ProposalCode> codes;
    late ProviderContainer c;

    void onDay(String key) {
      final d = DateTime.parse('${key}T06:30:00Z');
      setTestClockTo(d);
      c.invalidate(calendarWeekProvider); // the rollover
    }

    setUp(() async {
      tmp = await setUpHiveForTests();
      ProposalDecisionStore.resetForTests();
      setTestClockTo(DateTime.utc(2026, 12, 24, 6, 30));
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      await CaptainsLogFlag.debugSet(true);
      await ProposalsFlag.debugSet(true);
      await ProgressReviewFlag.debugSet(true);
      await MigratedKey.write('isPro', false);
      await ProposalDecisionStore.mergeCloudRows(const [],
          expectedOwner: kTestUserId);
      server = _Server();
      codes = [_n1, _n3, _n4, _t1];
      c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        calendarWeekProvider.overrideWith(_Week.new),
        progressReviewRepositoryProvider.overrideWithValue(server),
        proposalCandidatesProvider.overrideWith((ref) => [
              for (final code in codes)
                Proposal(
                    code: code,
                    key: code == _n3 ? 'n3:dinner' : code.name,
                    reason: 'reason ${code.name}',
                    fullChange: 'full ${code.name}',
                    askLabel: 'ASK ${code.name}'),
            ]),
      ]);
      c.listen(proposalsProvider, (_, _) {});
    });
    tearDown(() async {
      c.dispose();
      SyncService.pausedForSimulation = false;
      resetTestClock();
      HiveUserSession.debugCurrentUidResolverForTests = null;
      await tearDownHiveForTests(tmp);
    });

    List<ProposalCode> open() =>
        [for (final p in c.read(proposalsProvider)) p.code];
    Future<void> say(ReviewAnswer answer) async {
      server.answer = answer;
      await c.read(progressReviewProvider.notifier).open(_inputs);
    }

    Object? day() => HiveService.instance.userBox.get(FreeReviewDay.key);

    test('the server names the free review: the two food suggestions are open '
        'until the fourteenth day, then closed again', () async {
      expect(open(), [_n1], reason: 'the first calorie card is free anyway');
      await say(ReviewStanding(done: true, review: _doc()));
      expect(day(), '2026-12-24', reason: 'the day in India');
      expect(open(), [_n1, _n3, _n4]);
      onDay('2027-01-06');
      expect(open(), [_n1, _n3, _n4]);
      onDay('2027-01-07');
      expect(open(), [_n1]);
      // The same answer again opens nothing a second time.
      await say(ReviewStanding(done: true, review: _doc()));
      expect(open(), [_n1]);
    });

    test('a review written now does the same; the notifier of the next run '
        'reads the day', () async {
      server.answer = ReviewWritten(_doc(), stored: true);
      await say(const ReviewStanding());
      server.answer = ReviewWritten(_doc(), stored: true);
      await c.read(progressReviewProvider.notifier).ask(_inputs,
          yes: (
            owner: kTestUserId,
            parts: readyPartsOf(
                reviewViewOf(_inputs, c.read(progressReviewProvider)))
          ));
      expect(open(), [_n1, _n3, _n4]);
      c.invalidate(freeReviewOnProvider);
      expect(c.read(freeReviewOnProvider), '2026-12-24');
      expect(open(), [_n1, _n3, _n4]);
    });

    test('nothing opens for a PRO review, an unsaved or a reduced one, one '
        'without its day, or a user who has none', () async {
      for (final a in <ReviewAnswer>[
        const ReviewStanding(),
        ReviewStanding(review: _doc(period: 'pro_2026-11')),
        ReviewStanding(done: true, review: _doc(at: null)),
        ReviewWritten(_doc(), stored: false),
        ReviewWritten(_doc(period: null, reduced: true), stored: false),
        const ReviewStanding(reduced: true),
        const ReviewNone(ReviewProblem.unreachable),
      ]) {
        await say(a);
        expect(day(), isNull, reason: '$a');
        expect(open(), [_n1], reason: '$a');
      }
    });

    test('another account sees none of it; an old day in the shared box is '
        'nobody\'s; the switch off: closed', () async {
      await say(ReviewStanding(done: true, review: _doc()));
      expect(open(), [_n1, _n3, _n4]);
      await HiveService.instance.userBox.flush();
      await HiveUserSession.openForUser(_other);
      await ProposalDecisionStore.mergeCloudRows(const [],
          expectedOwner: _other);
      await HiveService.instance.configBox.put(FreeReviewDay.key, '2026-12-24');
      c.read(token.notifier).set(_other);
      expect(c.read(freeReviewOnProvider), isNull);
      expect(open(), [_n1]);
      await HiveUserSession.openForUser(kTestUserId);
      c.read(token.notifier).set(kTestUserId);
      expect(open(), [_n1, _n3, _n4]);
      await ProgressReviewFlag.debugSet(false);
      c.invalidate(freeReviewOnProvider);
      expect(open(), [_n1]);
    });

    test('no open box, or a day that is none: closed', () async {
      await HiveService.instance.userBox.put(FreeReviewDay.key, 'soon');
      c.invalidate(freeReviewOnProvider);
      expect(c.read(freeReviewOnProvider), isNull);
      // Signed out a moment ago: the boxes are open, the day in them is good.
      await HiveService.instance.userBox
          .put(FreeReviewDay.key, istTodayStr());
      c.invalidate(freeReviewOnProvider);
      expect(c.read(cardRightsProvider).reviewOpen, isTrue);
      c.read(token.notifier).set('<anon>');
      expect(c.read(freeReviewOnProvider), isNull);
      expect(c.read(cardRightsProvider).reviewOpen, isFalse);
    });

    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
            routerConfig: GoRouter(routes: [
          GoRoute(
              path: '/',
              builder: (_, _) =>
                  Scaffold(body: SingleChildScrollView(child: child))),
          GoRoute(
              path: '/nutrition',
              builder: (_, _) => const Text('NUTRITION'),
              routes: [
                GoRoute(
                    path: 'diet-plan',
                    builder: (_, _) => const Text('A NEW PLAN')),
              ]),
        ])),
      ));
      await tester.pump();
    }

    Future<void> cards(WidgetTester tester, List<ProposalCode> now) async {
      codes = now;
      c.invalidate(proposalCandidatesProvider);
      expect(open(), isNot(contains(_t1)));
      await tester.pumpAndSettle();
    }

    /// Lets the box finish its writes, or closing it hangs: the disk and the
    /// fake clock take turns.
    Future<void> settle(WidgetTester tester) async {
      await tester.pumpAndSettle();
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

    Finder on(ProposalCode code) => find.descendant(
        of: find.byKey(ValueKey('proposal_${code.name}')),
        matching: find.byKey(const Key('proposal_full')));
    List<(ProposalCode, ProposalDecisionKind)> log() =>
        [for (final d in c.read(proposalDecisionsProvider)) (d.code, d.kind)];
    final paywall =
        find.text(paywallLetterheadTitle(ProposalCopy.paywallFeature));
    final line = find.byKey(const Key('review_opened'));

    testWidgets('under the review: the line only where a card stands that the '
        'review opened', (tester) async {
      await tester
          .runAsync(() => say(ReviewStanding(done: true, review: _doc())));
      await pump(tester, const ReviewCards());
      expect(tester.widget<Text>(line).data,
          'Your review keeps the diet plan suggestions open until the end of '
          '6 Jan 2027.');
      expect(find.byKey(const ValueKey('proposal_n4')), findsOneWidget);
      for (final (now, why) in [
        ([_n1, _n5, _r1], 'cards anybody gets'),
        ([_n1, _n5, _t1], 'one of PRO'),
        (<ProposalCode>[], 'none'),
      ]) {
        await cards(tester, now);
        expect(line, findsNothing, reason: why);
      }
      await cards(tester, [_n4]);
      expect(line, findsOneWidget);
      await tester.runAsync(() => MigratedKey.write('isPro', true));
      c.invalidate(subscriptionInfoProvider);
      expect(c.read(cardRightsProvider).pro, isTrue);
      await tester.pumpAndSettle();
      expect(line, findsNothing, reason: 'a PRO user has them anyway');
      expect(find.byKey(const ValueKey('proposal_n4')), findsOneWidget);
    });

    testWidgets('taken without a paywall, also a moment after the last day',
        (tester) async {
      await tester
          .runAsync(() => say(ReviewStanding(done: true, review: _doc())));
      codes = [_n4];
      c.invalidate(proposalCandidatesProvider);
      await pump(tester, const ProposalCards(limit: 3));
      setTestClockTo(DateTime.utc(2027, 1, 6, 18, 31)); // 00:01, day 15
      c.invalidate(calendarWeekProvider); // the rollover, before the next frame
      await tester.tap(on(_n4));
      await settle(tester);
      expect(paywall, findsNothing);
      expect(find.text('A NEW PLAN'), findsOneWidget);
      expect(log(), [(_n4, _accepted)]);
      await settle(tester);
    });

    testWidgets('two cards of the one free calorie correction: the second tap '
        'meets the paywall, window or not', (tester) async {
      await tester
          .runAsync(() => say(ReviewStanding(done: true, review: _doc())));
      codes = [ProposalCode.n6];
      c.invalidate(proposalCandidatesProvider);
      await pump(tester, const ProposalCards(limit: 3));
      // The other place took the correction; this card is of the frame before.
      c.read(proposalDecisionsProvider.notifier).decide(_n1, 'n1', _accepted);
      await tester.tap(on(ProposalCode.n6));
      await settle(tester);
      expect(paywall, findsOneWidget);
      expect(log(), [(_n1, _accepted)]);
      await settle(tester);
    });
  });
}
