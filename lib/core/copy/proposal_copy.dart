// AS3a: the words of the proposal card. Plan
// docs/plans/athlete-state-as3a-proposals.md, D4. Plain values in, text out;
// nothing from lib/features. The button and reason words are founder decision
// 17's; every word here is on the list the founder confirms before
// `enable_proposals` flips.
class ProposalCopy {
  ProposalCopy._();

  static const String title = 'SUGGESTION';
  static const String full = 'FULL';
  static const String gentle = 'GENTLE';
  static const String notNow = 'NOT NOW';

  static String fullLine(String change) => 'Full: $change';
  static String gentleLine(String change) => 'Gentle: $change';

  // ── The reason sheet: one tap, no typing ──
  static const String reasonTitle = 'Why not now?';
  static const String reasonNotNow = 'Not now';
  static const String reasonTooMuch = 'Too much';
  static const String reasonStop = "Don't suggest this";

  // ── The debug fixture (never in a release build) ──
  static const String fixtureReason =
      'A test suggestion, shown only in a debug build.';
  static const String fixtureFull = 'changes nothing.';
}
