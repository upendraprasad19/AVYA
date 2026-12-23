// AS3a: the catalogue against design §4 (plan
// docs/plans/athlete-state-as3a-proposals.md, D2).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';

void main() {
  test("the design's order and return days (decision 17)", () {
    expect(ProposalCode.values.map((c) => c.name).toList(),
        ['n1', 'n2', 'n5', 'n6', 'n3', 'n4', 't1', 't2', 't3', 't4', 'r1', 'fixture']);
    const days = {
      ProposalCode.n1: 28, ProposalCode.n2: 28, ProposalCode.n5: 28,
      ProposalCode.n6: 14, ProposalCode.n3: 14, ProposalCode.n4: 14,
      ProposalCode.t1: 14, ProposalCode.t2: 28, ProposalCode.t3: 28,
      ProposalCode.t4: 14, ProposalCode.r1: 14, ProposalCode.fixture: 14,
    };
    for (final c in ProposalCode.values) {
      expect(returnDaysOf(c), days[c], reason: c.name);
    }
  });

  test('the fixture: only in a debug build, an ask with no Gentle', () {
    expect(fixtureProposals(debug: false, reason: 'r', fullChange: 'f'), isEmpty);
    final p = fixtureProposals(debug: true, reason: 'r', fullChange: 'f').single;
    expect([p.code, p.key, p.reason, p.fullChange, p.gentleChange],
        [ProposalCode.fixture, 'fixture', 'r', 'f', null]);
  });
}
