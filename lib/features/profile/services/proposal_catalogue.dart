// AS3a (design §4): the closed catalogue of proposals. Plan
// docs/plans/athlete-state-as3a-proposals.md, D2. PURE: no Flutter, no clock.

/// Every proposal the app can make, in the design's §4 order, plus the debug
/// fixture. Each real code arrives with its landing (N1, N2, N5, N6: AS4a;
/// N3, N4: AS4b; T1 to T4: AS5; R1: AS7). `fixture` exists in debug builds only.
enum ProposalCode { n1, n2, n5, n6, n3, n4, t1, t2, t3, t4, r1, fixture }

/// IST days a declined (or accepted) proposal stays away (founder decision
/// 17): 28 for the calorie steps and those of the training volume, 14 for the
/// rest.
int returnDaysOf(ProposalCode code) => switch (code) {
      ProposalCode.n1 ||
      ProposalCode.n2 ||
      ProposalCode.n5 ||
      ProposalCode.t2 ||
      ProposalCode.t3 =>
        28,
      _ => 14,
    };

/// One open proposal, as its rule raises it.
class Proposal {
  const Proposal({
    required this.code,
    required this.key,
    required this.reason,
    required this.fullChange,
    this.gentleChange,
    this.askLabel,
    this.note,
    this.payload = const {},
    this.gentlePayload,
  });

  final ProposalCode code;

  /// Built by the proposing rule (the code and its evidence window). Carried
  /// into the decision and stored with it.
  final String key;

  /// The one line that says why.
  final String reason;

  /// What Full changes, in one sentence.
  final String fullChange;

  /// What Gentle changes; null for an ask (no step to halve).
  final String? gentleChange;

  /// An ask's own button text (no step to halve, so no FULL): the card then
  /// shows [fullChange] without the "Full:" in front.
  final String? askLabel;

  /// What holds for every answer: what else moves, who it is not for.
  final String? note;

  /// What an accept sets and what was there before, stored with it.
  final Map<String, dynamic> payload;

  /// The same for Gentle, where that sets another value.
  final Map<String, dynamic>? gentlePayload;
}

/// True for a card of the PRO weekly check. Open to everyone: `n5` (a move back
/// toward the formula is never locked) and `r1` (founder decisions 14 and 21),
/// and the debug fixture. A rule that moves the correction back toward 0 must
/// raise it as `n5`, whatever found it, or a free user is locked out of it.
bool needsWeeklyCheck(ProposalCode code) => switch (code) {
      ProposalCode.n5 || ProposalCode.r1 || ProposalCode.fixture => false,
      ProposalCode.n1 ||
      ProposalCode.n2 ||
      ProposalCode.n6 ||
      ProposalCode.n3 ||
      ProposalCode.n4 ||
      ProposalCode.t1 ||
      ProposalCode.t2 ||
      ProposalCode.t3 ||
      ProposalCode.t4 =>
        true,
    };

/// What decides which suggestions a user can get (`cardRightsProvider`).
typedef CardRights = ({
  bool pro,

  /// `firstCorrectionIsFree` (burn_correction_accepts.dart): a user without PRO
  /// gets their first calorie correction too, once (founder, 2026-12-23), and
  /// until then the ask that leads to it (N6, AS4a-5).
  bool firstCorrectionFree,

  /// The free Progress Review was written less than `kReviewOpensDays` ago.
  bool reviewOpen,
});

/// What the one free Progress Review opens (AS6e-3a): the diet plan suggestions.
const Set<ProposalCode> kReviewOpens = {ProposalCode.n3, ProposalCode.n4};

/// Whether a user can get [code] at all.
bool availableTo(ProposalCode code, CardRights rights) =>
    rights.pro ||
    !needsWeeklyCheck(code) ||
    rights.reviewOpen && kReviewOpens.contains(code) ||
    rights.firstCorrectionFree &&
        (code == ProposalCode.n1 ||
            code == ProposalCode.n2 ||
            code == ProposalCode.n6);

/// Whether they get it through the review alone.
bool openedByReview(ProposalCode code, CardRights rights) =>
    availableTo(code, rights) &&
    !availableTo(code, (
      pro: rights.pro,
      firstCorrectionFree: rights.firstCorrectionFree,
      reviewOpen: false,
    ));

/// The [candidates] that may be raised: one this user can get ([rights]), and a
/// real one only once the user's own decisions have been read from the cloud
/// ([pulled]), so on a new phone a declined card does not flash up before its
/// decision arrives.
List<Proposal> raisable(List<Proposal> candidates,
        {required bool pulled, required CardRights rights}) =>
    [
      for (final p in candidates)
        if (availableTo(p.code, rights) &&
            (pulled || p.code == ProposalCode.fixture))
          p,
    ];

/// The debug fixture: changes nothing. Raised only when [debug] (the provider
/// passes `kDebugMode`), so a release build never shows it.
List<Proposal> fixtureProposals({required bool debug, required String reason,
        required String fullChange}) =>
    debug
        ? [
            Proposal(
                code: ProposalCode.fixture,
                key: 'fixture',
                reason: reason,
                fullChange: fullChange),
          ]
        : const [];
