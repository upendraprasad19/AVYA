// AS3a: the words of the proposal card. Plan
// docs/plans/athlete-state-as3a-proposals.md, D4. Plain values in, text out;
// nothing from lib/features. The button and reason words are founder decision
// 17's; the founder confirmed the rest on the page "Captain's Log Switch-On".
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
  static const String nameN7 = 'A slower pace';
  static const String nameN6 = 'Logging more days';
  static const String nameN3 = 'Protein at your short meal';
  static const String nameN4 = 'Diet plans from foods you eat often';
  static const String nameT1 = 'Training days';
  static const String nameT2 = 'Session length';
  static const String nameT3 = 'Sets for a muscle';
  static const String nameT4 = 'Exercises you keep swapping';
  static const String nameR1 = 'Usual training time';
  static const String nameFixture = 'Test suggestion';

  // ── After "Don't suggest this" ──
  static const String stopped =
      "Turned off. You can turn it on again in the Captain's Log.";

  // ── T1: training days (AS5b-2) ──
  static const String t1Ask = 'MOVE MY DAYS';

  /// [usual] and [planned] are day lists as the Captain's Log says them.
  static String t1Reason(int weeks, String usual, String planned) =>
      'In the last $weeks weeks you mostly trained on $usual. '
      'Your plan has $planned.';

  /// [monday] is the Monday of the first week that changes, an IST date.
  static String t1Change(String usual, String monday,
          {required bool leavesWeeks}) =>
      'Your sessions move to $usual from Monday ${_dayMonth(monday)}, and later '
      'phases use those days. The exercises stay the same.'
      '${leavesWeeks ? ' A week with another number of sessions stays as it is.' : ''}';

  static const String moving = 'MOVING...';
  static const String movedPartly = 'Some weeks are moved. Tap again to finish.';
  static const String movedNone = 'Nothing was moved. Tap again to try again.';
  static const String moveBusy =
      'Your plan is being updated. Try again in a moment.';

  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// `2026-12-28` as `28 Dec`.
  static String _dayMonth(String date) =>
      '${int.parse(date.substring(8, 10))} '
      '${_months[int.parse(date.substring(5, 7)) - 1]}';

  // ── T2: shorter workouts (AS5b-3) ──
  static String t2Ask(int minutes) => 'PLAN $minutes MINUTES';

  static String t2Reason(int workouts,
          {required int planned, required int done}) =>
      'In $workouts workouts of this phase ${planned - done} of $planned '
      'planned sets were not done, most of them at the end.';

  static String t2Change({required int from, required int to}) =>
      'From your next phase workouts are planned for about $to minutes instead '
      'of $from: fewer sets, so that you reach the last ones. The exercises and '
      'the split of your days may change. You can set it back in Edit Profile. '
      'Your current plan does not change now.';

  static const String saving = 'SAVING...';
  /// True whether or not the length was stored before the failure.
  static const String notSaved =
      'That went wrong. Check your session length in Edit Profile.';

  // ── T4: a lift that is always swapped out (AS5c-1) ──
  static const String t4Ask = 'PLAN IT LAST';

  /// [swaps] days it was swapped out, [done] days it was done, both in the
  /// last [weeks] weeks.
  static String t4Reason(String lift, int weeks,
          {required int swaps, required int done}) =>
      'In the last $weeks weeks you swapped out $lift on $swaps days and '
      '${done == 0 ? 'did not do it' : 'did it on $done ${done == 1 ? 'day' : 'days'}'}.';

  /// [versions]: a loaded version of the lift is planned last with it.
  static String t4Change(String lift, {required bool versions}) =>
      'From your next phase $lift '
      '${versions ? 'and its loaded versions are picked last for their place in the workout' : 'is picked last for its place in the workout'}'
      ', for a year. It is still used when nothing else fits, and when you '
      'repeat a phase. This plan stays as it is.';

  // ── T3: a muscle whose planned sets are not done (AS5c-2) ──
  static const String t3Ask = 'ONE SET FEWER';

  /// The last [weeks] weeks, counted per set.
  static String t3Reason(String muscle, int weeks,
          {required int planned, required int done}) =>
      'In the last $weeks weeks you did $done of $planned planned sets for '
      '${muscle.toLowerCase()}.';

  static String t3Change(String muscle, int weeks) =>
      'For the next $weeks weeks, each new phase plans one set a week less for '
      '${muscle.toLowerCase()} than it normally would, if the week can spare it. '
      'This plan, the easy weeks and a repeated phase stay as they are.';

  // ── N3: diet plans with more protein at the short meal (AS4b-3) ──
  static const String n3Ask = 'PLAN MORE PROTEIN';
  static String n3Reason(String slot, int grams) =>
      'Over your full days, $slot gives you the least protein: about $grams g '
      'when you eat it.';
  /// [insteadOf]: the meal the plans aim for now, when it is another one.
  static String n3Change(String slot, {String? insteadOf}) =>
      'Your next diet plans put more protein at $slot'
      '${insteadOf == null ? '' : ' instead of $insteadOf'}, as far as your '
      'targets and foods allow. A plan you saved stays as it is.';
  static String n3Done(String slot) =>
      'A new plan that aims for more protein at $slot. Save it to keep it.';

  // The line on the Diet Plan screen while it is on.
  static String proteinMealLine(String slot) =>
      'New plans aim for more protein at $slot.';
  static const String proteinMealOff =
      'Turned off. The refresh arrow makes a plan without it.';

  // ── N4: diet plans from the usual foods (AS4b-2) ──
  static const String n4Ask = 'USE MY FOODS';
  static const int _foodLetters = 24;

  /// [foods]: one to three, the most frequent first.
  static String n4Reason(List<String> foods) {
    final f = [
      for (final n in foods)
        n.length <= _foodLetters
            ? n
            : '${n.substring(0, _foodLetters - 1).trimRight()}…',
    ];
    final first = f.take(f.length - 1).join(', ');
    return 'You often eat ${f.length < 2 ? f.join() : '$first and ${f.last}'}.';
  }

  static const String n4Change =
      'Your next diet plans use foods you eat often, as far as your targets '
      'allow. A plan you saved stays as it is.';
  static const String n4Done =
      'A new plan with foods you eat often. Save it to keep it.';

  // The line on the Diet Plan screen while they are on.
  static const String usualFoodsLine = 'New plans use foods you eat often.';

  /// What the star at a food says to a screen reader.
  static const String usualFoodMark = 'You often eat this';
  static String usualFoodsHere(int usual, int all) =>
      '$usual of the $all foods in this plan '
      '${usual == 1 ? 'is one' : 'are ones'} you eat often, marked with a star.';
  static const String usualFoodsNone =
      'New plans will use foods you eat often once your log shows some.';
  static const String turnOff = 'TURN OFF';
  static const String usualFoodsOff =
      'Turned off. The refresh arrow makes a plan without them.';

  // ── R1: the usual training time ──
  // The times are words already (`clockWords`). No word on when the reminder
  // comes: that is the server's rule, and for some there is no early one.
  static String r1Reason(String start) =>
      'You usually start training around $start.';

  /// [stored]: null for none, and for a text that is no time.
  static String r1Change(String? stored) =>
      '${stored == null ? 'Your profile has no set time for it.' : 'Your profile says $stored.'} '
      'Your coach reads it, and so does the workout reminder.';
  static String r1Ask(String start) => 'SET IT TO $start';
  static String r1Done(String start) =>
      'Your usual training time is $start now. You can change it in Edit '
      'Profile.';
  static const String r1NotSaved =
      'That went wrong. Your training time stays as it was.';

  // ── N2, N5: the calorie target (AS4a-4) ──
  // The number is in logged calories, so "by your logs", never "you burn".

  /// [higher]: the weight came out over the plan, so the target goes down.
  /// [burn] and [assumed] in kcal, each null when it is under the least the app
  /// plans: the app never prints such a number beside a target.
  static String calorieReason(
      {required int weeks,
      required bool higher,
      required int? burn,
      required int? assumed}) {
    final logs = burn != null && assumed != null
        ? 'By your logs it holds at about ${_kcal(burn)} kcal a day; your '
            'target assumes ${_kcal(assumed)}.'
        : 'By your logs it holds '
            '${burn == null ? 'on' : 'at about ${_kcal(burn)} kcal a day,'} '
            '${higher ? 'less' : 'more'} than '
            '${assumed == null ? '' : 'the ${_kcal(assumed)} kcal a day '}'
            'your target assumes.';
    return 'Over the last $weeks weeks your weight came out '
        '${higher ? 'higher' : 'lower'} than planned. $logs';
  }

  static const String calorieNotForThem =
      'Your calorie target stands under the formula. The app asks that only of '
      'adults whose weight, and target weight, are not low for their height.';

  /// [least]: the least the app plans decides [to].
  static String calorieChange(int from, int to, {required bool least}) =>
      '${_kcal(to)} kcal a day${least ? ', the lowest the app plans' : ''} '
      '(now ${_kcal(from)})';

  /// [free]: the one card a user without PRO gets.
  static String calorieNote({required bool lower, required bool free}) => [
        'Your goal and pace settings stay. Carbs and fat follow; a saved diet '
            'plan stays as it is.',
        if (lower)
          'Not for pregnancy or breastfeeding, or if a doctor set your food.',
        if (free) 'Your first one is free.',
      ].join(' ');
  static String calorieAsk(int to) => 'SET ${_kcal(to)} KCAL';
  static String calorieSet(int to) =>
      'Your target is now ${_kcal(to)} kcal a day.';
  static String calorieDone(int to, {required bool onFormula}) => onFormula
      ? calorieSet(to)
      : "${calorieSet(to)} The way back is in the Captain's Log.";
  static const String calorieChanged =
      'Your target changed in the meantime. Look at the suggestion again.';
  static const String calorieNotSaved =
      'That went wrong. Your target stays as it was.';

  // ── N7: a slower pace when the lifts fall (AS8b) ──
  static const String n7Ask = 'GO SLOWER';

  static String n7Reason({required int fell, required int of}) =>
      'Your weight goes down, but in the last 4 weeks $fell of $of lifts were '
      'weaker than in the 4 weeks before. Your pace may be too fast for you.';

  /// [pace]: the names of Edit Profile.
  static String n7Change(
          {required String pace, required String was, required int from, required int to}) =>
      '$pace pace instead of $was: ${calorieChange(from, to, least: false)}.';
  static const String n7Note =
      'Your weight will go down more slowly. Sleep and protein matter for your '
      'lifts too, and a break, an injury or an illness can make them weaker. '
      'Carbs and fat follow; a saved diet plan stays as it is.';
  static String n7Done(String pace, int kcal) =>
      'Your pace is $pace now. ${calorieSet(kcal)} You can change it in Edit '
      'Profile.';
  static const String n7NotSaved =
      'That went wrong. Your pace stays as it was.';

  // ── N6: food in the log on a few days a week (AS4a-5) ──
  static const String n6Reason =
      'Your weight has not moved toward your goal lately, and your food log '
      'cannot show why yet.';

  /// [weeks]: after how many of them a first reading comes.
  static String n6Change({required int days, required int weeks}) =>
      'Log food in two or more meals, on $days days a week, one of them at a '
      'weekend. After about $weeks weeks of that, your logs can show about how '
      'many calories keep your weight level.';
  static const String n6Note = 'Nothing in your plan changes.';
  static String n6Ask(int days) => 'LOG $days DAYS A WEEK';
  static const String n6Done =
      "Noted. Your Captain's Log counts the days, under What's coming.";

  // The line in the Captain's Log while a correction is stored, and the way
  // back (AS4a-4).
  static String burnLine(int pct) => pct == 0
      ? 'Your calorie target follows your own logs. At the moment they say the '
          'same as the formula.'
      : 'Your calorie target follows your own logs: it is made for a burn '
          '${pct.abs()}% ${pct < 0 ? 'under' : 'over'} the formula.';
  static String burnLineAtRest(int pct) =>
      'You changed your job answer, so your calorie target is on the formula. '
      'The ${pct.abs()}% learned before counts again if you change it back.';
  static const String useFormula = 'USE THE FORMULA';
  static const String formulaTitle = 'Back to the formula?';
  static String targetMoves(int from, int to) => from == to
      ? 'Your target stays at ${_kcal(to)} kcal a day.'
      : 'Your target goes from ${_kcal(from)} to ${_kcal(to)} kcal a day.';

  /// In the dialog while the correction is at rest.
  static String formulaForgets(int pct) =>
      'The ${pct.abs()}% learned before is given up.';
  static const String keepIt = 'KEEP IT';

  /// `1,843`.
  static String _kcal(int n) => n < 1000
      ? '$n'
      : '${n ~/ 1000},${(n % 1000).toString().padLeft(3, '0')}';
}
