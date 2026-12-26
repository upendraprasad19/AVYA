/// A count with its word: `1 exercise`, `4 exercises`, `0 sets`. [n] may be the stored text of a count ("1"); a range
/// ("8-12") and anything that is not exactly 1 take the plural: [word] plus an s (an S after a word in capitals).
String countLabel(Object? n, String word) {
  if (num.tryParse('$n'.trim()) == 1) return '$n $word';
  return '$n $word${word == word.toUpperCase() ? 'S' : 's'}';
}
