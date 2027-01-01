// The amount of a logged food in words, as the AI gave it ("2 rotis", "1 bowl",
// "250 ml"); plan docs/plans/food-amount-text.md. No Hive, no Flutter.
//
// A LABEL: no total, key, hash or sync signature reads it. The AI tab, the scan
// and the coach name an amount but no grams, so the item stores the 100 g
// placeholder; without this text the app would never know it was two rotis.

/// The key on a stored item, present only when there is a text (every other
/// item stays byte-identical).
const String kItemAmountKey = 'amount_text';

/// The optional key the slot sync stores on a cloud ENTRY
/// (`nutrition_logs.entries`): the texts of its items by position within the
/// entry, null where there is none. Sender and receiver both use this constant.
/// Rows in the cloud hold the literal: never change it.
const String kEntryCloudItemAmountKey = 'qi';

const int kAmountTextMaxRunes = 40;

final RegExp _spaces = RegExp(r'\s+');
final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// `1 serving` is what the app itself shows when the AI named no amount; the
/// rest is what a model writes when it has none.
const Set<String> _saysNothing = {
  '1 serving', '1 serving (estimated)', '1.0 serving', 'one serving', 'serving',
  '0', 'n/a', 'na', 'none', 'null', 'unknown', 'not specified',
};

/// The `quantity` of a parsed food (the AI tab's, the scan's or the coach's):
/// asked for as text, but a model also answers with a bare number.
String? amountTextOf(Object? quantity) => cleanAmountText(
    quantity is num && quantity.isFinite && quantity > 0
        ? amountNumber(quantity)
        : quantity);

/// `2`, `7.5`, `0.25`: at most two decimals, no zeros at the end.
String amountNumber(num n) =>
    n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// [v] as an amount to store and to show, or null. Never throws. The one rule,
/// asked on every write and on every read.
String? cleanAmountText(Object? v) {
  if (v is! String) return null;
  final text = v.replaceAll(_spaces, ' ').trim();
  final runes = text.runes;
  // A control character or half a surrogate pair: Postgres refuses it inside a
  // jsonb value, and the whole meal slot would then never be backed up.
  if (runes.any((r) =>
      r < 0x20 || (r >= 0x7F && r < 0xA0) || (r >= 0xD800 && r < 0xE000))) {
    return null;
  }
  // Only invisible or drawing characters: an empty line on the screen.
  if (!_letterOrDigit.hasMatch(text)) return null;
  if (runes.length > kAmountTextMaxRunes) return null;
  final said = text.toLowerCase();
  if (_saysNothing
      .contains(said.endsWith('.') ? said.substring(0, said.length - 1) : said)) {
    return null;
  }
  return text;
}
