// The name of a suggestion: the list of the turned-off ones (AS3b-2) and the
// coach (AS6b-1). Pure.

import 'package:icanbefitter/core/copy/proposal_copy.dart';

import 'proposal_catalogue.dart';

/// What the user reads for [code].
String proposalNameOf(ProposalCode code) => switch (code) {
      ProposalCode.n1 => ProposalCopy.nameN1,
      ProposalCode.n2 => ProposalCopy.nameN2,
      ProposalCode.n5 => ProposalCopy.nameN5,
      ProposalCode.n7 => ProposalCopy.nameN7,
      ProposalCode.n6 => ProposalCopy.nameN6,
      ProposalCode.n3 => ProposalCopy.nameN3,
      ProposalCode.n4 => ProposalCopy.nameN4,
      ProposalCode.t1 => ProposalCopy.nameT1,
      ProposalCode.t2 => ProposalCopy.nameT2,
      ProposalCode.t3 => ProposalCopy.nameT3,
      ProposalCode.t4 => ProposalCopy.nameT4,
      ProposalCode.r1 => ProposalCopy.nameR1,
      ProposalCode.fixture => ProposalCopy.nameFixture,
    };
