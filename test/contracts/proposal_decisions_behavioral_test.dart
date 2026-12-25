// AS3a: the decisions notifier and the proposals provider on real Hive (plan
// docs/plans/athlete-state-as3a-proposals.md, D5 and D3).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';
const _fx = ProposalCode.fixture;

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String v) => state = v;
}

class _Week extends CalendarWeekNotifier {
  int builds = 0;
  @override
  List<CalendarDayData> build() {
    builds++;
    // A new list each build, as the real week's is: an identical one would
    // tell no listener.
    return <CalendarDayData>[];
  }
}

void main() {
  late Directory tmp;
  final token = NotifierProvider<_Token, String>(_Token.new);
  late _Week week;

  setUp(() async {
    tmp = await setUpHiveForTests();
    ProposalDecisionStore.resetForTests();
    setTestClockTo(DateTime.utc(2026, 12, 21, 20, 0)); // 01:30 IST on the 22nd
    await CaptainsLogFlag.debugSet(true);
    await ProposalsFlag.debugSet(true);
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  ProviderContainer container() {
    week = _Week();
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      calendarWeekProvider.overrideWith(() => week),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  bool decide(ProviderContainer c, ProposalDecisionKind k,
          {ProposalVariant? variant}) =>
      c.read(proposalDecisionsProvider.notifier)
          .decide(_fx, 'fixture', k, variant: variant);

  test('a decision: the IST day of the test clock, a growing seq, the variant '
      'for an accept only', () {
    final c = container();
    expect(decide(c, ProposalDecisionKind.notNow,
        variant: ProposalVariant.full), isTrue);
    expect(decide(c, ProposalDecisionKind.accepted,
        variant: ProposalVariant.gentle), isTrue);
    final ds = c.read(proposalDecisionsProvider);
    expect([for (final d in ds) (d.kind, d.variant, d.day, d.seq, d.key)], [
      (ProposalDecisionKind.notNow, null, '2026-12-22', 1, 'fixture'),
      (ProposalDecisionKind.accepted, ProposalVariant.gentle, '2026-12-22', 2,
          'fixture'),
    ]);
  });

  test('the fixture shows in a debug build; a decision takes it away; a '
      'rebuild of the calendar keeps it away', () {
    final c = container();
    final sub = c.listen(proposalsProvider, (_, _) {});
    expect(sub.read().map((p) => p.code), [_fx]);
    decide(c, ProposalDecisionKind.tooMuch);
    expect(sub.read(), isEmpty);
    final before = week.builds;
    c.invalidate(calendarWeekProvider);
    expect(sub.read(), isEmpty);
    expect(week.builds, before + 1, reason: 'the provider follows the week');
    // Fourteen IST days later it is back.
    setTestClockTo(DateTime.utc(2027, 1, 4, 20, 0)); // 5 January IST
    c.invalidate(calendarWeekProvider);
    expect(sub.read().map((p) => p.code), [_fx]);
  });

  test('refused: signed out, the flag off, the Captain\'s Log off', () async {
    final c = container();
    c.read(token.notifier).set('<anon>');
    expect(decide(c, ProposalDecisionKind.stop), isFalse);
    expect(c.read(proposalsProvider), isEmpty, reason: 'signed out: nothing');
    c.read(token.notifier).set(kTestUserId);
    await ProposalsFlag.debugSet(false);
    expect(decide(c, ProposalDecisionKind.stop), isFalse);
    await ProposalsFlag.debugSet(true);
    await CaptainsLogFlag.debugSet(false);
    expect(decide(c, ProposalDecisionKind.stop), isFalse);
    await CaptainsLogFlag.debugSet(true);
    expect(decide(c, ProposalDecisionKind.stop), isTrue);
  });

  test('refused: a card still on screen after the token changed', () {
    final c = container();
    final held = c.read(proposalDecisionsProvider.notifier);
    c.read(token.notifier).set('<anon>');
    expect(held.decide(_fx, 'fixture', ProposalDecisionKind.stop), isFalse);
  });

  test('refused: another owner with the token unchanged, and no owner',
      () async {
    final c = container();
    c.read(proposalDecisionsProvider);
    await HiveUserSession.openForUser(_otherUser);
    expect(decide(c, ProposalDecisionKind.stop), isFalse);
    await HiveUserSession.closeAll();
    expect(decide(c, ProposalDecisionKind.stop), isFalse);
    expect(c.read(proposalDecisionsProvider), isEmpty);
  });

  test('refused: no owner from the start, the token still a user', () async {
    await HiveUserSession.closeAll();
    final c = container();
    c.read(proposalDecisionsProvider);
    expect(decide(c, ProposalDecisionKind.stop), isFalse);
    expect(c.read(proposalDecisionsProvider), isEmpty);
  });

  test('another account empties the decisions', () async {
    final c = container();
    final sub = c.listen(proposalsProvider, (_, _) {});
    decide(c, ProposalDecisionKind.stop);
    expect(sub.read(), isEmpty);
    await HiveUserSession.openForUser(_otherUser);
    c.read(token.notifier).set(_otherUser);
    expect(c.read(proposalDecisionsProvider), isEmpty);
    expect(sub.read().map((p) => p.code), [_fx]);
  });

  // ── AS3b-1: the decisions are kept (docs/plans/athlete-state-as3b1-decision-log.md) ──

  bool tap(ProviderContainer c, ProposalDecisionKind k,
          {ProposalCode code = ProposalCode.n1}) =>
      c.read(proposalDecisionsProvider.notifier).decide(code, 'k', k,
          variant: ProposalVariant.full);
  List<(ProposalCode, ProposalDecisionKind)> log(ProviderContainer c) =>
      [for (final d in c.read(proposalDecisionsProvider)) (d.code, d.kind)];
  Future<void> settle() async {
    // The put a tap started is ahead of this flush; then its followers run.
    await HiveService.instance.userBox.flush();
    await Future<void>.delayed(Duration.zero);
  }

  test('kept: a new container (a restart) still has the decision', () async {
    final c = container();
    expect(tap(c, ProposalDecisionKind.stop), isTrue);
    expect(log(c), [(ProposalCode.n1, ProposalDecisionKind.stop)],
        reason: 'at once, before the write');
    await settle();
    ProposalDecisionStore.resetForTests(); // the memory of the run is gone
    expect(log(container()), [(ProposalCode.n1, ProposalDecisionKind.stop)]);
  });

  test('two quick taps: both kept, in order, two seq', () async {
    final c = container();
    tap(c, ProposalDecisionKind.stop);
    tap(c, ProposalDecisionKind.resume);
    const both = [
      (ProposalCode.n1, ProposalDecisionKind.stop),
      (ProposalCode.n1, ProposalDecisionKind.resume),
    ];
    expect(log(c), both);
    await settle();
    expect(log(c), both);
    expect(ProposalDecisionStore.owed().map((e) => e['seq']), [1, 2]);
  });

  test('a decision that is not stored survives a change of the box and a '
      'rebuild of the notifier', () async {
    final c = container();
    final sub = c.listen(proposalDecisionsProvider, (_, _) {});
    decide(c, ProposalDecisionKind.stop); // the fixture: never stored
    tap(c, ProposalDecisionKind.stop);
    await settle();
    expect(sub.read(), hasLength(2));
    c.invalidate(proposalDecisionsProvider);
    expect(sub.read(), hasLength(2));
  });

  Map<String, dynamic> row(String user) => {
        'user_id': user,
        'id': '3f2b8c1e-0a4d-4e6f-9b7a-000000000001',
        'code': 'n1',
        'proposal_key': 'k',
        'kind': 'stop',
        'variant': null,
        'ist_day': '2026-12-22',
        'seq': 1,
        'accept_id': null,
        'payload': <String, dynamic>{},
        'created_at': '2026-12-21T20:00:00+00:00',
        'deleted_at': null,
      };

  test('a decision from the cloud shows without a restart; the first read of '
      'an EMPTY cloud reaches the proposals too', () async {
    final c = container();
    var decisions = 0, proposals = 0;
    c.listen(proposalDecisionsProvider, (_, _) => decisions++);
    c.listen(proposalsProvider, (_, _) => proposals++);
    await ProposalDecisionStore.mergeCloudRows([], expectedOwner: kTestUserId);
    await settle();
    c.read(proposalsProvider);
    expect((decisions, proposals), (1, 1));
    await ProposalDecisionStore.mergeCloudRows([row(kTestUserId)],
        expectedOwner: kTestUserId);
    await settle();
    expect(log(c), [(ProposalCode.n1, ProposalDecisionKind.stop)]);
  });

  test('another account does not see it; coming back does', () async {
    final c = container();
    tap(c, ProposalDecisionKind.stop);
    await settle();
    await HiveUserSession.openForUser(_otherUser);
    c.read(token.notifier).set(_otherUser);
    expect(log(c), isEmpty);
    await HiveUserSession.openForUser(kTestUserId);
    c.read(token.notifier).set('<anon>');
    expect(log(c), isEmpty, reason: 'signed out');
    c.read(token.notifier).set(kTestUserId);
    expect(log(c), hasLength(1));
  });

  test('a real card only after the first read of the cloud; the fixture '
      'always', () {
    Proposal p(ProposalCode c) =>
        Proposal(code: c, key: 'k', reason: 'r', fullChange: 'f');
    final all = [p(ProposalCode.n1), p(_fx)];
    List<ProposalCode> raised({required bool pulled, required bool pro}) => [
          for (final p in raisable(all,
              pulled: pulled,
              rights: (
                pro: pro,
                firstCorrectionFree: false,
                reviewOpen: false
              )))
            p.code,
        ];
    expect(raised(pulled: false, pro: true), [_fx]);
    expect(raised(pulled: true, pro: true), [ProposalCode.n1, _fx]);
    expect(raised(pulled: true, pro: false), [_fx]);
    final src = File('lib/features/profile/providers/proposals_provider.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s+'), ' ');
    expect(src, contains('candidates: raisable('));
    expect(src, contains('pulled: ProposalDecisionStore.pulled,'));
  });
}
