import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('YourFoodsSection mirrors Train YOUR EXERCISES pattern', () {
    final source = File(
      'lib/features/nutrition/widgets/your_foods_section.dart',
    ).readAsStringSync();

    expect(source.contains('class YourFoodsSection'), isTrue,
        reason: 'YourFoodsSection widget must exist');

    // Reactive Hive read
    expect(source.contains('ValueListenableBuilder'), isTrue,
        reason: 'Must use ValueListenableBuilder<customBox> so a newly '
            'created custom food appears immediately as a chip.');
    expect(source.contains('customBox.listenable()'), isTrue,
        reason: 'Listenable must come from HiveService.instance.customBox');
    // Step 4a: the strip no longer filters keys itself; it reads through the
    // ONE own-food reader, which selects by the custom_food_ prefix alone.
    expect(source.contains('FoodRepository.instance.getCustomFoods()'), isTrue,
        reason: 'Must read the own foods through FoodRepository');
    expect(source.contains("startsWith('custom_food_')"), isFalse,
        reason: 'no second hand-rolled reader of the custom_food_ keys');

    // Three status states required
    expect(source.contains("'DRAFT'"), isTrue,
        reason: 'DRAFT pill required for non-submitted entries');
    expect(source.contains("'PENDING'"), isTrue,
        reason: 'PENDING pill required for submitted-but-not-approved');
    expect(source.contains("'APPROVED'"), isTrue,
        reason: 'APPROVED pill required for community-approved entries');

    // Empty-state hint + + ADD CUSTOM affordance
    expect(source.contains('No custom foods yet'), isTrue,
        reason: 'Empty state copy must read "No custom foods yet"');
    expect(source.contains('+ ADD CUSTOM'), isTrue,
        reason: '+ ADD CUSTOM pill must be present in both header and '
            'empty-state.');

    // Tap chip → CustomFoodSheet
    expect(source.contains('showCustomFoodSheet'), isTrue,
        reason: 'Tap on chip / + ADD CUSTOM must call '
            'showCustomFoodSheet(context) — the existing sheet is the '
            'single edit/create surface.');
    expect(source.contains('showCustomFoodSheet(context, existing: food)'),
        isTrue,
        reason: 'a chip tap must open the sheet PREFILLED with that food');
  });
}
