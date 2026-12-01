// OI-538 Landing 3b (N4): the ONE rule for which slot of TODAY'S MEALS a
// logged meal is shown under. The card (`TodaysMealsCard`) and the coach
// snapshot (`meals_today`) both call it.

/// `breakfast`, `lunch`, `dinner` or `snack`: from `meal_type_label`, else
/// `meal_type`, ignoring case. Anything else (null, empty, `mid_morning`, a
/// typo) is `snack`, so a logged meal always shows somewhere.
String mealCardSlotOf(Map<dynamic, dynamic> meal) {
  final label = meal['meal_type_label'];
  final type = meal['meal_type'];
  final raw = (label is String ? label : (type is String ? type : ''))
      .toLowerCase();
  return switch (raw) {
    'breakfast' => 'breakfast',
    'lunch' => 'lunch',
    'dinner' => 'dinner',
    _ => 'snack',
  };
}
