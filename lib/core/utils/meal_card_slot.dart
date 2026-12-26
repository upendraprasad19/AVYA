// OI-538 Landing 3b (N4): the ONE rule for which slot of TODAY'S MEALS a
// logged meal is shown under. The Nutrition provider's meal groups
// (`DailyNutritionNotifier`), the card (`TodaysMealsCard`) and the coach
// snapshot (`meals_today`) all call it.

/// `breakfast`, `lunch`, `dinner` or `snack`: from the row's `meal_type`,
/// ignoring case. Anything else (null, empty, not a String, `snacks`,
/// `mid_morning`, a typo) is `snack`, so a logged meal always shows somewhere.
/// The stored row is the only input: no writer stores a `meal_type_label`
/// (the provider's `allMeals` adds one for display, from this same rule).
String mealCardSlotOf(Map<dynamic, dynamic> meal) {
  final type = meal['meal_type'];
  final raw = (type is String ? type : '').toLowerCase();
  return switch (raw) {
    'breakfast' => 'breakfast',
    'lunch' => 'lunch',
    'dinner' => 'dinner',
    _ => 'snack',
  };
}
