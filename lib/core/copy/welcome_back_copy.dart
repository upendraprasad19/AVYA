// The words of Home's card for somebody who missed two or more workouts in a row
// (plan docs/plans/2026-12-30-welcome-back.md, agreed by the founder 2026-12-30).

abstract final class WelcomeBackCopy {
  static const eyebrow = 'WELCOME BACK';
  static const start = 'Start today';
  static const why = 'What got in the way?';

  static String title(String name) =>
      'Good to see you${name.isEmpty ? '' : ', $name'}.';

  static String today(String workout) =>
      'No catching up needed. Today is $workout.';

  /// [when]: "tomorrow", "on Monday"; null when nothing is planned.
  static String restDay(String? workout, String? when) =>
      'No catching up needed. Today is a rest day.'
      '${workout == null || when == null ? '' : ' Next is $workout $when.'}';

  static String streak({required bool restDay}) => restDay
      ? 'Your streak starts again with your next workout.'
      : 'Train today and your streak starts again.';

  static String move(String weekday, String workout, {required bool restDay}) =>
      "Do $weekday's $workout ${restDay ? 'today' : 'instead'}";

  static String sure(String workout) => 'Do $workout today?';
  static String leftOut(String today) => 'Then $today is left out this week.';
  static String doIt(String workout) => 'Do $workout';
  static String keep(String today) => 'Keep $today';
}
