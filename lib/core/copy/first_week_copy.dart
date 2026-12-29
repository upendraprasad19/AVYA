// The words of a new account's first week (first month 4, agreed by the founder
// 2026-12-28).

abstract final class FirstWeekCopy {
  static const eyebrow = 'YOUR FIRST WEEK';
  static const allDone = 'ALL DONE';
  static const planMade = 'Plan made';
  static const setTime = 'Set your workout time';
  static const firstWorkout = 'Finish your first workout';
  static const logMeal = 'Log a meal';
  static const askCoach = 'Ask the coach';

  static const timeEyebrow = 'WORKOUT TIME';

  /// [when]: `today`, `tomorrow`, `on Monday`.
  static String firstIs(String workout, String when) =>
      'Your first workout is $workout, $when.';
  static const whenTrain = 'When will you train?';
  static const early = 'Early start';
  static const afterWork = 'After work';
  static const pick = 'Pick a time';
  static const later = 'Later';
  static const remindMe = 'Remind me';
  static const save = 'Save it';
  static const canRemind = 'I can remind you before each workout.';
  static const onHome = "I'll show it on your Home.";

  static String reminded(String clock) =>
      "Set. On workout days I'll remind you at $clock.";
  static String shown(String clock) =>
      "Set. This phone doesn't get my messages, so $clock shows on your Home "
      'instead.';
  static String saved(String clock) => 'Set. $clock shows on your Home.';
  static const notSaved = 'Could not save the time.';

  static const restEyebrow = 'YOUR FIRST WORKOUT';
  static const startNow = 'Want to start today?';
  static const startToday = 'Start today';
  static String keep(String day) => 'Keep $day';
  static String notMoved(String day) => 'Could not move it. It stays on $day.';

  static const howToLog = 'Log — type kg and reps, then tap the LOG button';
  static const howItWorks = 'How this works';
}
