import 'package:icanbefitter/core/constants/food_types.dart';

/// One food of the coach card's cheat sheet. [food] is its row in the app's own
/// food list and [grams] the amount meant, so the number here is the one the
/// user gets when they log it (`protein_cheat_sheet_test.dart` holds the two
/// together).
typedef ProteinExample = ({String label, String food, int grams, int protein});

const ProteinExample _chicken = (
  label: '100g chicken',
  food: 'Chicken Breast (grilled)',
  grams: 100,
  protein: 31,
);
const ProteinExample _eggs =
    (label: '2 eggs', food: 'Egg (Whole, boiled)', grams: 100, protein: 13);
const ProteinExample _whey = (
  label: '1 scoop whey',
  food: 'Whey Protein (scoop)',
  grams: 32,
  protein: 24,
);
const ProteinExample _paneer =
    (label: '200g paneer', food: 'Paneer', grams: 200, protein: 36);
const ProteinExample _fish =
    (label: '100g fish tikka', food: 'Fish Tikka', grams: 100, protein: 23);
const ProteinExample _rajma =
    (label: '1 bowl rajma', food: 'Rajma (cooked)', grams: 200, protein: 17);
const ProteinExample _tofu =
    (label: '100g firm tofu', food: 'Tofu (Firm)', grams: 100, protein: 17);
const ProteinExample _soya =
    (label: '1 cup soya chaap', food: 'Soya Chaap', grams: 150, protein: 27);

/// Only foods the user eats: a vegetarian was told to have chicken.
List<ProteinExample> proteinExamplesFor(FoodType type) => switch (type) {
      FoodType.nonVeg => const [_eggs, _chicken, _whey, _paneer],
      FoodType.pescatarian => const [_fish, _eggs, _whey, _paneer],
      FoodType.eggetarian => const [_eggs, _paneer, _whey, _rajma],
      FoodType.veg => const [_paneer, _whey, _rajma],
      FoodType.vegan => const [_soya, _tofu, _rajma],
    };

/// The sheet for the food type of [profile].
String proteinCheatSheetOf(Map<dynamic, dynamic>? profile) =>
    proteinCheatSheet(foodTypeOfProfile(profile));

/// ` · 2 eggs = 13g · …`, after the card's own heading.
String proteinCheatSheet(FoodType type) => [
      for (final e in proteinExamplesFor(type))
        ' \u00B7 ${e.label} = ${e.protein}g',
    ].join();
