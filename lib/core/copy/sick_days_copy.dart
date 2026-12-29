// The words of sick days (first month 3b, agreed by the founder 2026-12-28).

abstract final class SickDaysCopy {
  static const noTraining = 'Then no training for now.';
  static const doctor =
      'If you have a fever or chest pain, see a doctor before you train again.';
  static const imSick = "I'm sick";

  static const eyebrow = 'SICK DAYS';
  static const stillUnwell = 'Still unwell?';
  static const lastDay = 'Today is the last one.';
  static const moreDays = '3 more days';
  static const better = "I'm better";
  static const homeLine = 'Sick day. Rest and get well.';
  static const planEnd = 'Your plan still ends on the same date.';

  static const _weekdays = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
    'Sunday',
  ];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String until(DateTime last) =>
      'Until ${_weekdays[last.weekday - 1]}, ${last.day} ${_months[last.month - 1]}';

  static String _days(int n) => n == 1 ? '1 day' : '$n days';

  /// What one tap does, said before it. [days] are the days it adds, each
  /// protected or not.
  static String offer(Map<String, bool> days) {
    final n = days.length;
    final kept = days.values.where((p) => p).length;
    if (kept == 0) {
      return 'My reminders stop. Your protected days are used up, so your '
          'streak follows the normal rules.';
    }
    if (kept == n) {
      return 'For ${_days(n)} your workouts turn into rest days and my reminders '
          'stop. Your streak is protected. $planEnd';
    }
    return 'My reminders stop for ${_days(n)}. You have ${_days(kept)} of streak '
        'protection left: ${kept == 1 ? 'that workout turns' : 'those workouts turn'} '
        'into rest. On the other ${n - kept == 1 ? 'day' : 'days'} your streak '
        'follows the normal rules. $planEnd';
  }
}

/// The words of a place that hurts (first month 3d).
abstract final class SoreCopy {
  static const hurts = 'Something hurts';
  static const where = 'Where?';
  static const elsewhere = 'Somewhere else';

  /// Asked first; the others stand behind [elsewhere].
  static const first = ['knee', 'lower_back', 'shoulder'];
  static const others = [
    'hip', 'wrist', 'ankle', 'elbow', 'neck', 'hamstring', //
  ];

  static const workAround = 'Work around it from now?';
  static const how =
      'Your next workouts are built again without exercises that load it.';
  static const doctor =
      "If it's sharp, swollen or not getting better, see a doctor before you "
      'train.';
  static const yes = 'Yes, do it';
  static const notNow = 'Not now';
  static const failed = 'Could not change your plan. Please try again.';

  static const eyebrow = 'CHECK-IN';
  static const stillSore = 'Still sore';
  static const fine = "It's fine now";
  static const fineLine =
      'If it is fine now, those exercises come back from tomorrow.';

  /// [part] as in the middle of a sentence.
  static String question(String part) => 'Is your $part still sore?';
}
