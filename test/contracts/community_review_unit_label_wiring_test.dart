// test/contracts/community_review_unit_label_wiring_test.dart
//
// Programme step 6e (OI-590, plan docs/plans/custom-food-ml-share.md 2.3 / T3):
// the community review list prints a food's subtitle through the ONE rule
// `customFoodReviewSubtitle`, never its own "kcal/100g" literal.
//
// PRESENCE ONLY (labelled): `_CommunityReviewBody` is private and
// `SubmissionsRepository` is a singleton with no seam, so no widget test renders
// the list. The behaviour of the label is
// test/contracts/custom_food_ml_share_behavioral_test.dart.
//
// Mutants (each reddens a test below): the screen goes back to its own
// `kcal/100g` string; the call is over another map than the item; the import
// of the rule is dropped.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _stripComments(String src) => src
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

void main() {
  final screen = _stripComments(
      File('lib/features/profile/screens/submissions_screen.dart')
          .readAsStringSync());

  test('the food review row calls customFoodReviewSubtitle(item) and has no '
      'literal kcal/100g of its own (presence only)', () {
    expect(screen.contains('customFoodReviewSubtitle(item)'), isTrue);
    expect(screen.contains('kcal/100g'), isFalse,
        reason: 'a literal gram label would print grams for an ml drink');
    expect(screen.contains("custom_food_rules.dart'"), isTrue);
  });

  test('the food branch of the subtitle calls the rule over the item and the '
      'exercise branch still prints its own category line (presence only)', () {
    final food = RegExp(
            r"item\['kind'\] == 'food'\s*\?\s*customFoodReviewSubtitle\(item\)")
        .hasMatch(screen);
    expect(food, isTrue);
    expect(screen.contains("item['category']"), isTrue);
  });

  test('the computed subtitle is the string the row renders, and the food item '
      'map spreads the whole cloud row (B-pass seat 2: presence only)', () {
    final decl = RegExp(
            r"final subtitle = item\['kind'\] == 'food'\s*\?\s*customFoodReviewSubtitle\(item\)")
        .hasMatch(screen);
    expect(decl, isTrue);
    expect(RegExp(r'Text\(\s*subtitle,').hasMatch(screen), isTrue,
        reason: 'the subtitle variable must be what the row draws');
    expect(RegExp(
            r"reviewedKeys\.contains\('food:\$\{f\['id'\]\}'\)\)\s*\{\s*\.\.\.f,\s*'kind': 'food'").hasMatch(screen), isTrue,
        reason: 'the item must carry the row as fetched, weight_unit included');
  });
}
