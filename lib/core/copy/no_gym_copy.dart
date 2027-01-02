// The words of days without a gym (first month 3c, agreed by the founder
// 2026-12-28).

abstract final class NoGymCopy {
  static const howLong = 'Travelling? How long are you without a gym?';

  /// The choices and their days; null is "from now on".
  static const lengths = <(String, int?)>[
    ('1 day', 1),
    ('3 days', 3),
    ('A week', 7),
    ('From now on', null),
  ];

  static const want = 'Want bodyweight workouts for that time?';
  static const wantForGood = 'Switch to bodyweight workouts?';
  static const comeBack = 'Your gym workouts come back by themselves.';
  static const ownStay = 'Workouts you made yourself stay as they are.';
  static const forGood =
      'Your plan becomes a bodyweight plan, starting with your next workout. '
      'You can switch back any time in Edit Profile.';
  static const yes = 'Yes, switch';
  static const no = 'No, keep my plan';
  static const nothing = 'No workout in that time needs a gym.';
  static const failed = 'Could not switch your plan. Please try again.';

  static const eyebrow = 'NO GYM';
  static const stillNone = 'Still no gym?';
  static const meanwhile = 'Your workouts need no equipment until then.';
  static const lastDay = 'Today is the last day of bodyweight workouts.';
  static const moreDays = '3 more days';
  static const haveGym = 'I have a gym again';

  /// `Wednesday: Push. Push Up, Pike Push Up, Bench Dip.`
  static String day(String weekday, Map<String, dynamic> row) {
    final names = [
      for (final e in row['exercises'] as List)
        if (e is Map && e['exercise_name'] is String) e['exercise_name'],
    ];
    final more = names.length - 3;
    return '$weekday: ${row['workout_name']}. ${names.take(3).join(', ')}'
        '${more > 0 ? ' and $more more' : ''}.';
  }
}
