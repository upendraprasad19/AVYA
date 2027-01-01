---
paths:
  - "providers/diet_serving_view_provider.dart"
  - "screens/diet_plan_screen.dart"
  - "services/diet_serving_label.dart"
  - "services/diet_serving_view_actions.dart"
  - "widgets/diet_plan_food_search_sheet.dart"
  - "widgets/diet_plan_macro_cards.dart"
  - "widgets/diet_plan_portion_sheet.dart"
  - "widgets/diet_plan_swap_sheet.dart"
  - "widgets/diet_serving_view_toggle.dart"
---

# Portions or grams in the diet plan

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `diet_serving_view` (OI-517, 2026-11-18, `docs/plans/diet-grams-toggle.md`) | `setDietServingView` (`services/diet_serving_view_actions.dart`, the toggle's one door: `updateProfile({'diet_serving_view': 'portions' \| 'grams'})`, no-op on an equal stored value) and `completeOnboarding`'s profile map (a NEW user gets `'grams'`; an account onboarded before reads Portions because the key is absent). LOCAL ONLY: the profile push is a column whitelist, so a reinstall or second device falls back to the default (accepted, founder 2026-11-18). | `dietServingViewProvider` (reads Hive, rebuilt on the restore tick) -> `servingLabelFor(foodId, desc, grams, view)` -> the pure `servingLabel` (`services/diet_serving_label.dart`): Portions returns the description UNCHANGED; Grams returns `"{g} g ({portion})"`, `ml` for an audited liquid (`weight_unit: "ml"`, `isLiquidFood`, seed v8) or an ml description, with the label table (leading gram figure shows once, gram brackets stripped, non-gram brackets moved inside, bare numbers and unparseable text grams only). Readers: the meal rows and the PDF rows (labelled at share time) in `diet_plan_screen.dart`, the swap sheet, the portion sheet (Weight suffix g / ml), the Search any food rows (unscaled row desc + the row's own `standard_serving_g`). The switch is `DietServingViewToggle`, at the right end of the BMR / TDEE / TARGET card (`diet_plan_macro_cards.dart`, one tap target, one Semantics node; the calorie figures sit in a scale-down FittedBox, calorie card only). DISPLAY ONLY: plan items, the saved-plan JSON and every macro are unchanged; `standard_serving_g` is never edited by the audit. Log Food, barcode, coach and Home are NOT covered. Tests `test/contracts/diet_serving_view_writer_to_reader_test.dart`, `test/nutrition/diet_serving_label_test.dart` (all 1444 rows x 5 multipliers), `diet_serving_view_toggle_test.dart`, `diet_serving_view_sheets_test.dart`, `test/contracts/food_weight_unit_asset_test.dart`. Diagnose `2d9f4b` (a scaled serving printed "1. cups"). |

## Tests pinning the rules here

- `test/contracts/diet_serving_view_writer_to_reader_test.dart`, `test/contracts/food_weight_unit_asset_test.dart`, `test/contracts/serving_qty_format_test.dart`, `test/nutrition/diet_serving_label_test.dart`, `test/nutrition/diet_serving_view_toggle_test.dart`, `test/nutrition/diet_serving_view_sheets_test.dart` (OI-517 Portions / Grams view)
