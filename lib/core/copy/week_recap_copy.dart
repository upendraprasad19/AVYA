// The words of the Sunday recap and its weekly aim (first month 5, agreed by
// the founder 2026-12-28).

import '../utils/count_label.dart';

abstract final class WeekRecapCopy {
  static const eyebrow = 'Weekly dispatch';
  static const seal = 'RECAP';

  // The headline: a sentence of numbers, and the gold one.
  static String counts(int done, int planned) => '$done of $planned.';
  static const firstFull = 'That is how it starts.';
  static const full = 'A full week.';
  static const oneOpen = 'One is still open today.';
  static const partial = 'You are still in it.';
  static const quiet = 'A quiet week.';
  static const rest = 'A rest week.';
  static const planHere = 'Your plan is still here.';

  static const bestLift = 'BEST LIFT';
  static const bestSet = 'BEST SET';
  static const meals = 'MEALS';
  static const protein = 'PROTEIN';
  static const daysSoFar = 'days so far';
  static const days = 'days';
  static const workouts = 'WORKOUTS';
  static const waiting = 'still waiting';
  static const toRestart = 'TO RESTART';
  static const workout = 'workout';
  static const noRankYet = 'Your first workout starts the count.';

  static const nextWeek = 'ONE THING FOR NEXT WEEK';
  static const thisWeek = 'ONE THING FOR THIS WEEK';
  static String proteinAim(int days) => 'Protein on ${countLabel(days, 'day')}';
  static String proteinNow(int days, {required bool running}) => running
      ? 'You are at $days so far this week.'
      : 'You had $days last week.';
  static String gramsStay(int grams) =>
      'Your daily $grams g stays the same.';
  static const allIAsk = "That's all I'm asking for.";
  static String restartAim(String day) => 'One workout, $day';
  static const restartShort = 'One workout';
  static String workoutAim(String day, String workout) => "$day's $workout";

  /// `Push at 6:00 PM, 48 minutes.`
  static String workoutLine(String workout, {String? clock, int? minutes}) =>
      '$workout${clock == null ? '' : ' at $clock'}'
      '${minutes == null ? '' : ', ${countLabel(minutes, 'minute')}'}.';
  static String oneToRank(String rank) =>
      'One more streak day, and $rank is yours.';
  static const aimForIt = "I'll aim for this";
  static const imIn = "I'm in";
  static const notThisWeek = 'Not this week';
  static const noAim = 'Fine. No aim this week.';

  static const isSet = "It's set";
  static String seeYou(String day) => 'See you $day';
  static const onHomeTomorrow = 'It sits on your Home from tomorrow.';
  static const onHome = 'It sits on your Home.';
  static String remindAt(String clock) => "I'll remind you at $clock.";
  static String finishForRank(String day, String rank) =>
      'Finish $day and $rank is yours.';
  static const seeOnHome = 'See it on Home';
  static const backHome = 'Back to Home';

  // The week after.
  static String saidDays(int days) => 'You said ${countLabel(days, 'day')}.';
  static String haveDays(int days, {required bool soFar}) =>
      'You have $days${soFar ? ' so far' : ''}.';
  static String saidWorkout(String aim) => 'You said $aim.';
  static const saidOne = 'You said one workout.';
  static const didIt = 'You did it.';
  static String did(int workouts) => 'You did $workouts.';
  static const stillWaiting = 'It is still waiting.';
  static const met = 'AIM MET';
  static const lastAim = 'LAST AIM';

  static const homeEyebrow = "THIS WEEK'S AIM";
  static String gramsMore(int grams, int days) =>
      '$grams g more today makes it $days.';
  static const todayThere = 'Today is there. It counts once the day is over.';
  static const homeMet = 'Done. Well kept.';
  static String isToday(String workout) => '$workout is today.';
  static String isWhen(String workout, String when) => '$workout is $when.';
  static const nonePlanned = 'No more workouts are planned this week.';

  static const noneTitle = 'Your week is in Reports';
  static const noneText = 'Open Reports in your profile to see it.';
  static const openReports = 'OPEN REPORTS';
  static const emptyTitle = 'Your first recap comes on Sunday';
  static const emptyText = 'It shows your workouts, meals and protein.';
  static const loadFailed = 'Could not read your week.';
  static const reportsRow = 'YOUR WEEK';
  static const reportsOpen = 'See the recap';
}
