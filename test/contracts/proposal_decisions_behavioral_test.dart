// AS3a: the decisions notifier and the proposals provider on real Hive (plan
// docs/plans/athlete-state-as3a-proposals.md, D5 and D3).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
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
}
