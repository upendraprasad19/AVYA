// AS4b-2 (plan docs/plans/athlete-state-as4b2-usual-foods.md, D1): which
// catalog foods a food name of the user's log stands for. PURE: no Hive, no
// clock. The names are the Captain's Log's own fold (`topFoods`).

import 'nutrition_history.dart';

/// Words that say how a food was cooked or served, not which food it is.
const Set<String> _notTheFood = {
  'cooked', 'boiled', 'steamed', 'grilled', 'roasted', 'raw', //
  'whole', 'wheat', 'plain', 'fresh', 'homemade',
  'bowl', 'cup', 'plate', 'katori', 'piece', 'small', 'medium', 'large',
};

const Map<String, String> _sameWord = {
  'chapati': 'roti', 'chapathi': 'roti', //
  'omelette': 'egg', 'omelet': 'egg', 'chaas': 'buttermilk',
};

/// The words of [name] that say which food it is, each without a plural s, in
/// order.
List<String> _wordsOf(String name) => [
      for (final t in foodTokens(foodNameKey(name)))
        if (!_notTheFood.contains(_singular(t)))
          _sameWord[t] ?? _sameWord[_singular(t)] ?? _singular(t),
    ];

/// Plain mixed vegetables in any spelling: nothing but these words ("mixed veg
/// omelette" is another food).
bool _isMixedVegetables(List<String> words) =>
    words.any(const {'mix', 'mixed'}.contains) &&
    words.any(const {
      'veg', 'veggie', 'vegetable', 'sabzi', 'sabji', 'subzi', //
    }.contains) &&
    words.every(const {
      'mix', 'mixed', 'veg', 'veggie', 'vegetable', 'sabzi', 'sabji', //
      'subzi', 'curry', 'frozen',
    }.contains);

String _singular(String t) =>
    t.length >= 3 && t.endsWith('s') ? t.substring(0, t.length - 1) : t;

/// The ids of [catalog] (id to name) that [name] stands for:
/// 1. a name with a family is every catalog food of that family; one without
///    never matches a food that has one (the vegetable drumstick is no chicken);
/// 2. else the foods with the same words;
/// 3. else those with all its words and the same last word ("rice" is every
///    rice, "onion" is no onion dosa).
/// Mixed vegetables also stand for every other food that is nothing else.
/// Never a guess: a name that fits none of them is not used.
Set<String> usualCatalogFoods(String name, Map<String, String> catalog) {
  final words = _wordsOf(name);
  // Its words too: an omelette is an egg.
  final family = foodFamilyOf(name).$2 ?? foodFamilyOf(words.join(' ')).$2;
  final mixed = _isMixedVegetables(words);
  final same = <String>{}, wider = <String>{}, spelled = <String>{};
  for (final MapEntry(key: id, value: food) in catalog.entries) {
    final (_, foodFamily) = foodFamilyOf(food);
    if (foodFamily != family) continue;
    if (family != null) {
      same.add(id);
      continue;
    }
    final foodWords = _wordsOf(food);
    if (mixed && _isMixedVegetables(foodWords)) spelled.add(id);
    if (words.isEmpty || foodWords.isEmpty || foodWords.last != words.last) {
      continue;
    }
    if (!foodWords.toSet().containsAll(words)) continue;
    (words.toSet().containsAll(foodWords) ? same : wider).add(id);
  }
  return {...same.isNotEmpty ? same : wider, ...spelled};
}
