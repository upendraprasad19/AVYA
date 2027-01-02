// AS6e-1d (OI-300): the words around a Progress Review (its sentences are the
// server's). Plan docs/plans/athlete-state-as6e1b-review-app.md, section 5
// (psychology pass there). Plain values in, text out.
class ProgressReviewCopy {
  ProgressReviewCopy._();

  static const String title = 'Progress Review';
  static const String rowSubtitle = 'Your last eight weeks, written up';

  // ── Home's notice ──
  static const String newsTitle = 'PROGRESS REVIEW';
  static const String newsLine =
      'Your logs are enough for a review. Open it to see what is ready.';

  static const String waiting =
      'Your logs have not finished loading on this phone. The review opens when '
      'they have.';
  static const String failed = 'Part of your log could not be read.';
  static const String tryAgain = 'TRY AGAIN';
  static const String checking = 'Looking up your review';

  // ── The parts ──
  static const String partsTitle = 'WHAT A REVIEW READS';
  static const String goal = 'Goal';
  static const String lifts = 'Lifts';
  static const String trainingDays = 'Training days';
  static const String foodLog = 'Food logging';
  static const String protein = 'Protein by meal';
  static const String ready = 'READY';
  static const String liftsNotMoved =
      'Steady so far. A review speaks of your lifts once one has moved.';
  static const String goalNeeds =
      'Needs two weigh-ins close together, the last one from this week.';
  static const String foodNeeds =
      'Needs one week with two or more meals logged on three days.';
  static const String bar =
      'A review opens when three of these are ready, or two when one of them is '
      "a strong reading in your Captain's Log.";
  static String readyOf(int ready, int all) =>
      '$ready of $all parts are ready. What is not ready is left out.';
  static const String openLog = "OPEN CAPTAIN'S LOG";
  static const String write = 'WRITE MY REVIEW';
  static const String writing = 'WRITING';

  /// The photo list is on its way; nothing is written yet.
  static const String preparing = 'ONE MOMENT';

  // ── The one review of a free user ──
  static const String freeTitle = 'Your one free review';
  static String freeLine(int ready, int all) =>
      'This is your one free review. $ready of $all parts are ready today; what '
      'is not ready is left out.';
  static String freeSections(int have, int all) => have == 0
      ? 'Below the summary come sections about training, strength, muscles, '
          'body and food. None of them has enough data yet.'
      : 'Below the summary, $have of $all sections about training, strength, '
          'muscles, body and food can be filled today.';
  static String freeOpens(int days) =>
      'For $days days it also opens the diet plan suggestions of PRO, when your '
      'food log supports one.';
  static const String freeYes = 'WRITE IT';
  static const String freeNo = 'NOT YET';

  // ── Reduced for safety: the same words for every reason ──
  static const String reducedIntro =
      'A review can say how your training is going.';
  static const String reduced =
      'This review does not cover goal, weight or food. It reads only what you '
      'log: on a day you log food, log every meal. For questions about your '
      'weight or your eating, ask a doctor.';
  static const String profileGap =
      'Your date of birth, height or weight is missing in your profile. Add it '
      'and ask again.';
  static const String editProfile = 'EDIT PROFILE';

  // ── No review ──
  static const String unreachable = 'The review could not be reached just now.';
  static const String refused = 'This review cannot be written right now.';
  static const String update = 'Update the app to get your review.';
  static const String signIn = 'Sign in again to get your review.';
  static const String paused = 'Reviews are paused for now.';

  // ── A review ──
  static String written(String day) => 'Written on $day, from your logs.';
  static const String unreadable =
      'This version of the app cannot show your review. Update the app to read '
      'it.';
  static String since(String day) =>
      'SINCE YOUR REVIEW OF ${day.toUpperCase()}';
  static const String wins = 'WHAT WENT WELL';
  static const String watchouts = 'WHAT TO WATCH';
  static const String notes = 'ALSO NOTED';
  static const String next = 'NEXT FOUR WEEKS';

  // ── The six sections under it (their sentences are the server's) ──
  static const Map<String, String> sections = {
    'training': 'TRAINING',
    'strength': 'STRENGTH',
    'muscles': 'MUSCLE BALANCE',
    'body': 'BODY',
    'food': 'FOOD',
    'next': 'WHAT TO DO NEXT',
  };
  static const String musclesHelp =
      'Sets a week: what you logged, beside what your plan had. All logged sets '
      'count.';
  static String musclesOf(int done, int planned) => '$done of $planned';
  static String musclesSpoken(String group, int done, int planned) =>
      '$group: $done of $planned planned sets a week';
  static const String photoGone = 'This photo is not on this phone.';
  static const String photoFailed = 'This photo could not be loaded.';
  static String photoOf(String day) => 'Your photo of $day';
  static String weeks(int n) => n == 1 ? 'week' : '$n weeks';
  static const List<String> weekdays = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
    'Sunday',
  ];
  static String kcal(String n) => '$n kcal';
  static String grams(int n) => '$n g';
  static String percent(String n) => '$n%';
  static const Map<String, String> bodyFatFrom = {
    'photo': 'from a photo',
    'tape': 'from the tape',
    'typed': 'entered by you',
  };
  static const String notSaved =
      'Part of this review was left out, so it was not saved.';
  static const String freeDone =
      'This was your one free review. It stays here.';
  static String proNext(String day) =>
      'With PRO, the next one can be written from $day.';
  static String opened(String lastDay) =>
      'Your review keeps the diet plan suggestions open until the end of '
      '$lastDay.';
  static const String older =
      'This is your last review. Below is what the next one would read.';

  // ── The stored ones ──
  static const String all = 'ALL REVIEWS';
  static const String listTitle = 'Your reviews';
  static const String listEmpty = 'No review of yours is stored yet.';
  static const String listUnreachable =
      'Your reviews could not be reached just now.';
  static const String listRefused = 'Your reviews cannot be shown right now.';
  static const String listUpdate = 'Update the app to read your reviews.';
  static const String listSignIn = 'Sign in again to read your reviews.';
  static const String listReduced =
      'Your stored reviews are not shown right now.';

  /// What a screen reader says of a row of the list.
  static String listRow(String day) => 'Review of $day';

  static const String standing =
      'This is no medical advice. If you are pregnant, have a condition or take '
      'medicine, ask your doctor before you change how you eat or train.';
}
