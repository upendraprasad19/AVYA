// AS2b1 (OI-299): the words of the Captain's Log. Plan
// docs/plans/athlete-state-as2b-captains-log-screen.md, D9 (psychology pass
// there). Plain values in, text out; nothing from lib/features. Every line
// states what the rule behind it counts, with its window.
class CaptainsLogCopy {
  CaptainsLogCopy._();

  static const String title = "Captain's Log";
  static const String rowSubtitle = 'What your own logs say about you';

  static const String introKnown =
      'What your logs show so far. More logging means surer entries.';
  static const String introEmpty =
      'Your log opens here. Each entry fills in as you log.';

  /// Nothing known while the account's rows may not be on this phone yet.
  static const String introWaiting =
      'Each entry fills in as you log. If you logged on another phone, that '
      'may not be here yet.';

  static const String chipGood = 'GOOD READING';
  static const String chipStrong = 'STRONG READING';
  static const String chipRough = 'ROUGH READING';

  // ── What's coming (AS4a-2) ──
  // An entry the log cannot show yet: what it will tell, true whatever it ends
  // up saying, and how far it is. The needs are handed in from the rules.
  static const String comingTitle = "WHAT'S COMING";

  static const String trainingTells = 'Which days you usually train.';
  static String trainingProgress(
          int sessions, int sessionsNeed, int span, int spanNeed) =>
      '$sessions of $sessionsNeed training days, covering $span of $spanNeed '
      'days.';
  static const String trainingStart = 'Starts with your next session.';

  static const String liftsTells = 'How your main lifts are moving.';
  static const String weightTells =
      'Which way your weight is moving, over weeks instead of days.';
  static const String burnTells =
      'About how many calories keep your weight level, by your own logs.';
  static const String loggingTells = 'How many days you log your food.';

  static const String proteinTells =
      'How your protein spreads over your meals.';
  static String proteinProgress(int have, int need) =>
      '$have of $need full days of food.';
  static const String proteinStart = 'Starts with your next full day of food.';

  static const String foodsTells = 'What you eat most often at each meal.';
  static String foodsProgress(int have, int need, String slot) =>
      '$have of $need days with ${slot == 'snacks' ? 'snack' : slot} foods '
      'logged.';
  // Today's meals count from tomorrow.
  static const String foodsStart =
      'Starts the day after you log the foods of a meal.';

  static const String sleepTells = 'How long you usually sleep.';
  static String sleepProgress(int have, int need) => '$have of $need nights.';
  static const String stepsTells = 'How much you usually walk.';
  static String stepsProgress(int have, int need) =>
      '$have of $need days with steps.';

  // ── Home's one word about a log that is still empty (AS4a-2) ──
  static const String introTitle = "YOUR CAPTAIN'S LOG";
  static const String introLine =
      'It learns from what you log. Open it to see what is coming and how far '
      'it is.';

  // ── Home's notice (AS2c): which entries are new, never a value ──
  static const String newsTitle = "NEW IN YOUR CAPTAIN'S LOG";
  static const String newsDismiss = 'Dismiss';

  /// [titles] are entry titles; the sentence says them in lower case.
  static String newsLine(List<String> titles) => 'Your logs now show: '
      '${_and([for (final t in titles) t.toLowerCase()])}.';

  static const String failed = 'This entry could not be read.';
  static const String tryAgain = 'TRY AGAIN';

  // ── Training days ──
  static const String trainingTitle = 'TRAINING DAYS';
  static const String trainingNoPattern =
      'No fixed days so far. Your sessions move around the week.';
  static const String trainingIdle =
      'No session in the last two weeks. This entry reads your recent weeks, '
      'so it fills in again as you train.';
  static const String trainingNeedsMore =
      'Shows from 6 training days spread over three weeks.';

  static const List<String> _days = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
  ];

  /// ISO weekdays, ascending: `Mon, Wed and Fri`; all seven: `Every day`.
  static String trainingDays(List<int> weekdays) {
    if (weekdays.length == 7) return 'Every day';
    return _and([for (final w in weekdays) _days[w - 1]]);
  }

  /// `a`; `a and b`; `a, b and c`.
  static String _and(List<String> names) => names.length < 2
      ? names.join()
      : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

  /// [hour] 0 to 23, IST.
  static String trainingHour(int hour) =>
      'You usually log the finish around ${hour % 12 == 0 ? 12 : hour % 12} '
      '${hour < 12 ? 'am' : 'pm'}.';

  // ── Lift progress ──
  // Two sets the user logged and one word: no percentage (it misleads for
  // added weight, bands and light dumbbells), no praise, no verdict. The
  // numbers of the bar are those of lift_progress.dart.
  static const String liftsTitle = 'LIFT PROGRESS';
  static const String liftsNeedsMore =
      'Shows once you log a weighted lift about as often in each of the last '
      'two four-week blocks, two days or more in each.';
  static const String liftsDetail =
      'Up to three lifts. Your best set, weight and reps together, of the last '
      'four weeks beside the four weeks before.';

  /// After [liftsDetail], only while a line says "down".
  static const String liftsDownDetail =
      'An easy week, a break or eating less can do this.';
  static String liftUp(String name, String from, String to) =>
      '$name: up, from $from to $to';
  static String liftDown(String name, String from, String to) =>
      '$name: down, from $from to $to';
  static String liftSteady(String name, String from, String to) =>
      from == to ? '$name: steady at $to' : '$name: steady, $from then $to';

  /// `62.5 kg × 10`; the weight alone for a set without reps.
  static String liftSet(double kg, int reps) =>
      '${kg.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')} kg'
      '${reps > 0 ? ' × $reps' : ''}';

  // ── Weight direction ──
  // The rate alone: no target, no date, no verdict.
  static const String weightTitle = 'WEIGHT DIRECTION';
  static const String weightSteady = 'Holding steady';
  static String weightDown(double perWeek, {required bool metric}) =>
      'Going down about ${weightOf(perWeek, metric)} a week';
  static String weightUp(double perWeek, {required bool metric}) =>
      'Going up about ${weightOf(perWeek, metric)} a week';
  /// [weight] in the user's unit already.
  static String weightOf(double weight, bool metric) =>
      '${weight.toStringAsFixed(1)} ${metric ? 'kg' : 'lbs'}';
  static String weightDetail(int windowDays) =>
      'The middle of your later weigh-ins against the middle of your earlier '
      'ones, over the last $windowDays days.';
  // A fast reading rests on eight weigh-in days or more, so no line guesses at
  // a harmless cause.
  static const String weightFastDown =
      'Down more than 1.5% of your weight a week.';
  static const String weightFastDownDetail =
      'If it goes on, check that you are eating enough.';
  static const String weightFastUp = 'Up more than 1.5% of your weight a week.';
  static const String weightFastUpDetail =
      'Weigh-ins on the same scale, at the same time of day, compare best.';
  static const String weightNeedsTime =
      'Counts from the day your goal was last set. Shows after about three '
      'weeks of regular weigh-ins.';
  static String weightNeedsMore(int windowDays) =>
      'Needs weigh-ins spread well over the last $windowDays days: at least '
      'four days in the first half, four in the second, one in the last week.';

  // ── Daily burn ──
  // What the logs say holds the weight, as a range: never advice, never "you
  // burn" (it is in logged calories), and the line itself says what the number
  // is. Never a number under the app's calorie floor. The needs
  // are handed in from daily_burn.dart.
  static const String burnTitle = 'DAILY BURN';
  static String burnRange(int from, int to) =>
      'By your logs, your weight holds at about ${grouped(from)} to '
      '${grouped(to)} kcal a day';
  static String burnAtMost(int to) =>
      'By your logs, your weight holds at about ${grouped(to)} kcal a day or '
      'less';
  static String burnDetail({
    required int foodDays,
    required int weighInDays,
    required int windowDays,
    required String asOfKey,
    required bool atMost,
  }) =>
      'Worked out from '
      '$foodDays good logging days and $weighInDays weigh-in days in the '
      '$windowDays days up to ${dayMonth(asOfKey)}. '
      '${atMost ? 'This is not your calorie target, and not a limit on what to eat.' : 'This is not your calorie target.'}';
  static const String burnUnlogged =
      'Food or drinks that were not logged make this number too low.';
  static const String burnEarly =
      'The first weeks are rough; more logging narrows it.';
  static const String burnWide =
      'Uneven days keep this wide; steady logging and weigh-ins narrow it.';
  static const String burnLowDays =
      'Some of those days hold under half of your usual food. If food is '
      'missing there, logging it narrows this.';
  static String burnProgress(int food, int foodNeeded, int ins, int insNeeded) =>
      '$food of $foodNeeded food days and $ins of '
      '$insNeeded weigh-ins.';
  /// Under a coming burn: what the app plans with until then, and the calorie
  /// target beside it. [direction]: see `PlannedTarget`.
  static String burnPlanned(int kcal,
      {bool learned = false, int? target, int direction = 0}) {
    final from = learned ? ', learned from your earlier logs' : '';
    final beside = target == null
        ? 'This is not your calorie target.'
        : 'Your target is ${grouped(target)}${switch (direction) {
            -1 => ', lower so that you lose weight',
            1 => ', higher so that you gain',
            _ => '',
          }}.';
    return 'For now the app plans with about ${grouped(kcal)} kcal a day '
        '(an estimate)$from. $beside';
  }
  /// Over the bar of the coming burn: what the bar counts towards.
  static const String burnBarHeading =
      'Getting your own number from your logs';
  static const String burnFoodDay =
      'A food day has food at two or more different meals.';
  static const String burnFromGoal =
      'Counts from the day your goal was last set.';
  static const String burnNeedsWeighIn =
      'Needs a weigh-in from the last 7 days.';
  static const String burnNeedsAnswers =
      'Answer for your low days to get your own number.';
  static const String burnTooLow =
      'Your logged days are too low to read a number from.';

  /// About a day logged under half of what the body needs at rest.
  static String lowDayQuestion(int kcal, String dayKey) =>
      'Only ${grouped(kcal)} kcal logged on ${dayMonth(dayKey)}. '
      'Was that all you ate?';
  static const String lowDayAll = 'THAT WAS ALL';
  static const String lowDayMissed = 'I MISSED SOME';
  static String lowDaysMore(int n) => n == 1
      ? '1 more low day waits for your answer.'
      : '$n more low days wait for your answer.';
  static const String lowDayNotSaved =
      'Your answer could not be saved. Please try again.';
  static const String burnNeedsWeekend =
      'Needs food from two weekend days.';
  static const String burnNeedsSpread =
      'Enough days, but they need to be spread over more weeks.';
  static const String burnUneven =
      'Your days differ too much for a number yet.';
  static const String burnUnevenDetail =
      'Whole days of food and steady weigh-ins bring it.';
  static const String burnTooFast =
      'Your weight is moving too fast to read a number from your logs.';
  static const String burnTooFastDetail =
      'It reads again when the weeks are steadier.';
  static const String burnDoesNotFit =
      'Your logs and your weight do not add up to a number.';
  static const String burnDoesNotFitDetail =
      'The usual causes are food or drinks that were not logged, or a meal '
      'logged twice.';

  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// `2026-12-21` as `21 Dec`.
  static String dayMonth(String dayKey) =>
      '${int.parse(dayKey.substring(8, 10))} '
      '${_months[int.parse(dayKey.substring(5, 7)) - 1]}';

  /// `2026-12-21` as `21 Dec 2026`.
  static String dayMonthYear(String dayKey) =>
      '${dayMonth(dayKey)} ${dayKey.substring(0, 4)}';

  // ── Food logging ──
  static const String loggingTitle = 'FOOD LOGGING';
  static const String loggingDetail =
      'A good day has food at two or more different meals. Counted up to '
      'yesterday.';
  static const String loggingNeedsMore =
      'Shows once you have two weeks of history.';
  static String loggingDays(int goodDays, int windowDays) =>
      '$goodDays good ${goodDays == 1 ? 'day' : 'days'} out of $windowDays';
  static String loggingNone(int windowDays) =>
      'No good days in the $windowDays days before today. Food at two '
      'different meals makes one.';

  // ── Protein by meal ──
  static const String proteinTitle = 'PROTEIN BY MEAL';
  static const String proteinNoneShort =
      'Across your full days, protein is close to target or above.';
  static String proteinDetail(int windowDays) =>
      'From the full days of food in the $windowDays days before today.';
  static const String proteinNeedsMore =
      'Needs three full days of food and a protein target.';

  // ── Usual foods ──
  static const String foodsTitle = 'USUAL FOODS';
  static const String foodsNoPattern = 'No usual foods so far. Your meals vary.';
  static const String foodsNeedsMore =
      'Shows once one meal has a week of days with its foods logged.';
  static String foodsMeal(String slot, List<String> foods) =>
      '${slot[0].toUpperCase()}${slot.substring(1)}: ${foods.join(', ')}';
  static String foodsDetail(int windowDays) =>
      'Each logged on three or more of the $windowDays days before today.';

  // ── Usual sleep, usual steps ──
  // Counts and middles: no target and no verdict. The numbers of the bars are
  // those of health_habits.dart.
  static const String sleepTitle = 'USUAL SLEEP';
  static const String sleepNeedsMore =
      'Shows from 14 nights in four weeks, one of them in the last 7 days.';
  static String sleepUsual(int minutes) => 'About ${duration(minutes)}';

  /// `7h 10m`; `7h`; `45m`.
  static String duration(int minutes) {
    final h = minutes ~/ 60, m = minutes % 60;
    if (h == 0) return '${m}m';
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }
  static String sleepDetail(int nights) =>
      'The middle of $nights nights in the last 28 days.';

  static String sleepSoFar(int minutes, int nights) =>
      'So far about ${duration(minutes)} a night, from $nights '
      '${nights == 1 ? 'night' : 'nights'}.';

  static const String stepsTitle = 'USUAL STEPS';
  static const String stepsNeedsMore =
      'Shows from 10 days with steps in two weeks, one of them in the last 7 '
      'days, checked against your phone.';
  static String stepsUsual(int steps) => 'About ${grouped(steps)} a day';
  static String stepsDetail(int days) =>
      'The middle of $days days with steps, out of 14.';
  static String stepsSoFar(int steps, int days) =>
      'So far about ${grouped(steps)} a day, from $days '
      '${days == 1 ? 'day' : 'days'}.';
  /// `8,200`.
  static String grouped(int n) => n < 1000
      ? '$n'
      : '${grouped(n ~/ 1000)},${(n % 1000).toString().padLeft(3, '0')}';
}
