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

  // ── The PaywallSheet, when PRO ran out before the tap ──
  static const String paywallFeature = 'Advice From Your Log';
  static const String paywallSubtitle =
      'Suggestions from your own log, with a change to accept only when it is worth making.';

  // ── The suggestions turned off (Captain's Log) ──
  static const String stoppedTitle = 'TURNED OFF';
  static const String stoppedLine = 'You asked not to be shown these again.';
  static const String turnBackOn = 'TURN ON';
  static String turnBackOnLabel(String name) => 'Turn on: $name';
  static const String backOn =
      'Back on. It comes up again when your log gives a reason.';

  // ── The suggestions by name, in that list ──
  static const String nameN1 = 'Calories, from your weight';
  static const String nameN2 = 'Calories, from your food log';
  static const String nameN5 = 'Calories, back toward the formula';
  static const String nameN6 = 'Logging more days';
  static const String nameN3 = 'Protein at your short meal';
  static const String nameN4 = 'A diet plan from your own foods';
  static const String nameT1 = 'Training days';
  static const String nameT2 = 'Session length';
  static const String nameT3 = 'Sets for a muscle';
  static const String nameT4 = 'Exercises you keep swapping';
  static const String nameR1 = 'Workout reminder time';
  static const String nameFixture = 'Test suggestion';

  // ── After "Don't suggest this" ──
  static const String stopped =
      "Turned off. You can turn it on again in the Captain's Log.";

  // ── The debug fixture (never in a release build) ──
  static const String fixtureReason =
      'A test suggestion, shown only in a debug build.';
  static const String fixtureFull = 'changes nothing.';
}
