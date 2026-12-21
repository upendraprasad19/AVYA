// AS2b1 (OI-299): stored rows for the Captain's Log tests, relative to the real
// IST day (`nutritionHistoryProvider` reads the real clock), with the texts a
// correct log shows for them written out by hand.
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

String get todayKey => istDateStr(DateTime.now());

String daysAgo(int n) =>
    dayKeyOf(parseDayKey(todayKey)!.subtract(Duration(days: n)));

Map<String, dynamic> mealRow(String day, String meal, List<String> foods,
        {double kcal = 700, double protein = 20}) =>
    {
      'date': day,
      'meal_type': meal,
      'total_calories': kcal,
      'total_protein': protein,
      'total_carbs': 0.0,
      'total_fat': 0.0,
      'items': [
        for (final f in foods) {'name': f, 'protein': 1.0, 'calories': 10.0},
      ],
    };

Map<String, dynamic> workoutRow(String day, {String at = '19:10:00'}) => {
      'type': 'workout_log',
      'date': day,
      'completed_at': '$day' 'T$at+05:30',
    };

/// 8 weeks: food on 14 days inside the 28-day window (11 of them with two
/// meals) and training twice a week, on today's weekday and the one 3 days
/// back, the last one 3 days ago.
///
/// Traps: a breakfast food whose habit ended 40 days ago; a dinner food on
/// two of those days whose third day is today; a workout-box row of another type on 3 extra days.
({
  Map<String, Map<String, dynamic>> food,
  Map<String, Map<String, dynamic>> workouts,
}) eightWeeks() {
  final food = <String, Map<String, dynamic>>{};
  for (var n = 40; n <= 50; n++) {
    food['nlog_old_$n'] = mealRow(daysAgo(n), 'breakfast', ['Upma']);
  }
  for (var n = 1; n <= 14; n++) {
    food['nlog_l_$n'] = mealRow(daysAgo(n), 'lunch', ['Rice', 'Rajma']);
    if (n <= 11) {
      food['nlog_d_$n'] = mealRow(
          daysAgo(n), 'dinner', ['Roti', if (n <= 2) 'Dosa'],
          kcal: 1300, protein: 60);
    }
  }
  food['nlog_today'] = mealRow(todayKey, 'dinner', ['Dosa']);
  final workouts = <String, Map<String, dynamic>>{};
  for (var week = 1; week <= 7; week++) {
    workouts['wlog_${daysAgo(7 * week)}'] = workoutRow(daysAgo(7 * week));
    workouts['wlog_${daysAgo(7 * week - 4)}'] =
        workoutRow(daysAgo(7 * week - 4));
  }
  for (final n in [1, 8, 15]) {
    workouts['exlog_x_$n'] = {'type': 'exercise_log', 'date': daysAgo(n)};
  }
  return (food: food, workouts: workouts);
}

/// The weekdays of [eightWeeks]'s sessions, ascending.
List<int> eightWeeksWeekdays() => ([
      parseDayKey(daysAgo(7))!.weekday,
      parseDayKey(daysAgo(3))!.weekday,
    ]..sort());

const kTargets = [
  {
    'from': '2026-01-01',
    'calories': 2000,
    'protein': 120,
    'carbs': 200,
    'fat': 60,
  },
];
