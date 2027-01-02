// Low food days (founder 2026-12-31, plan docs/plans/web-check-coach-food-home.md,
// A): a day logged under half of what the body needs at rest was a real fast or
// a day nobody finished logging, and only the user can tell which. PURE.

import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';

/// Under this share of the calories the body needs at rest a day is asked about.
const double kLowFoodDayShare = 0.5;

/// What the user said about one day, for the calories it was said about: [all]
/// is "That was all", false "I missed some".
typedef LowDayAnswer = ({int kcal, bool all});

/// A day to ask about.
typedef LowFoodDay = ({String date, int kcal});

/// How a food day stands: `normal`, or low with the answer that holds for it.
enum FoodDayStand { normal, confirmed, unfinished, unanswered }

/// [d] must be a good logging day. [restingKcal] null: no day is low. An answer
/// given for other calories holds no more: something was added or taken away.
FoodDayStand foodDayStandOf(NutritionDay d,
    {required double? restingKcal,
    required Map<String, LowDayAnswer> answers}) {
  if (restingKcal == null || d.calories >= kLowFoodDayShare * restingKcal) {
    return FoodDayStand.normal;
  }
  final answer = answers[d.date];
  if (answer == null || answer.kcal != d.calories.round()) {
    return FoodDayStand.unanswered;
  }
  return answer.all ? FoodDayStand.confirmed : FoodDayStand.unfinished;
}

/// The unanswered low days from [fromKey] on and before [todayKey], the newest
/// first. Today is still being eaten.
List<LowFoodDay> lowDaysToAsk(
  List<NutritionDay> days, {
  required String fromKey,
  required String todayKey,
  required double? restingKcal,
  required Map<String, LowDayAnswer> answers,
}) =>
    [
      for (final d in days)
        if (d.date.compareTo(fromKey) >= 0 &&
            d.date.compareTo(todayKey) < 0 &&
            isGoodLoggingDay(d) &&
            d.calories.isFinite &&
            d.calories > 0 &&
            foodDayStandOf(d, restingKcal: restingKcal, answers: answers) ==
                FoodDayStand.unanswered)
          (date: d.date, kcal: d.calories.round()),
    ]..sort((a, b) => b.date.compareTo(a.date));

/// The stored answers; whatever is not one is left out.
Map<String, LowDayAnswer> lowDayAnswersOf(Object? stored) => {
      if (stored is Map)
        for (final MapEntry(:key, :value) in stored.entries)
          if (key is String &&
              parseDayKey(key) != null &&
              value is Map &&
              value['kcal'] is int &&
              value['all'] is bool)
            key: (kcal: value['kcal'] as int, all: value['all'] as bool),
    };

/// What is stored after [answer] about [date]; days before [keepFromKey] go.
Map<String, Map<String, Object>> lowDayAnswersWith(
        Map<String, LowDayAnswer> old, String date, LowDayAnswer answer,
        {required String keepFromKey}) =>
    {
      for (final MapEntry(:key, :value) in {...old, date: answer}.entries)
        if (key.compareTo(keepFromKey) >= 0)
          key: {'kcal': value.kcal, 'all': value.all},
    };
