/// The rules every number field shares (plan `docs/plans/number-field-3a.md`,
/// founder 2026-12-14: one number field for every screen).
///
/// Pure: no widgets. The field itself is `WardNumberInput`
/// (`lib/shared/widgets/wardroom/ward_number_input.dart`).
library;

import 'package:flutter/services.dart';

/// Accepts a number typed key by key, never rewrites a value into a range.
///
/// - Every `,` becomes `.` (Indian and European keypads), length-preserving,
///   so the selection and composing range are kept as given.
/// - The new value must be digits with at most ONE `.`; at most
///   [maxIntDigits] before it and [maxDecimals] after it, but never stricter
///   than the OLD value: a prefilled `72.55` in a 1-decimal field can still
///   be edited to `62.55`, while a NEW third decimal is refused.
/// - `""`, `"."`, `"72."` and `".5"` are accepted while typing.
/// - Anything else (a letter, a sign, a second separator, a pasted `72 kg`)
///   is refused: the old value stays, with its selection. Nothing is cut or
///   clamped, so the field never shows a number the user did not enter.
///
/// Two edits pass that the rule above alone would refuse (number-field 3c-1):
/// - an edit that leaves the text unchanged (a selection or composing range
///   only) is returned as given;
/// - a pure DELETION from an old text that is itself malformed (a coach draft
///   of `-5.0`, a `1.2.3` from elsewhere), so such a value can be backspaced
///   away. A shape-valid result of that deletion must still pass the rule
///   above (never beyond the old text's own digit counts nor, where the old
///   text was within them, the field's limits); a still-malformed result is
///   accepted here and refused at save, because [parseNumberInput] reads it
///   as null.
///
/// Formatters run only on edits: text set by code is never judged.
class NumberInputFormatter extends TextInputFormatter {
  NumberInputFormatter({required this.maxIntDigits, required this.maxDecimals})
      : assert(maxIntDigits > 0),
        assert(maxDecimals >= 0);

  final int maxIntDigits;
  final int maxDecimals;

  static final RegExp _shape = RegExp(r'^\d*(\.\d*)?$');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text == oldValue.text) return newValue;
    if (!_shape.hasMatch(oldValue.text) &&
        _isDeletion(oldValue.text, newValue.text)) {
      final ok = !_shape.hasMatch(newValue.text) ||
          numberInputAccepts(
            newValue.text,
            oldText: oldValue.text,
            maxIntDigits: maxIntDigits,
            maxDecimals: maxDecimals,
          );
      return ok ? newValue : oldValue;
    }
    final text = newValue.text.replaceAll(',', '.');
    final value = text == newValue.text
        ? newValue
        : newValue.copyWith(text: text);
    return numberInputAccepts(
      text,
      oldText: oldValue.text,
      maxIntDigits: maxIntDigits,
      maxDecimals: maxDecimals,
    )
        ? value
        : oldValue;
  }

  /// [next] is [prev] with one contiguous range removed (and nothing added).
  static bool _isDeletion(String prev, String next) {
    if (next.length >= prev.length) return false;
    var start = 0;
    while (start < next.length && prev[start] == next[start]) {
      start++;
    }
    return prev.substring(start + prev.length - next.length) ==
        next.substring(start);
  }

  static ({int ints, int decimals}) _parts(String text) {
    final dot = text.indexOf('.');
    String digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');
    if (dot < 0) return (ints: digits(text).length, decimals: 0);
    return (
      ints: digits(text.substring(0, dot)).length,
      decimals: digits(text.substring(dot + 1)).length,
    );
  }
}

/// Whether [text] (commas already turned into dots) is an acceptable value
/// for a field with these limits, given the field's [oldText]. The limits are
/// never stricter than [oldText]'s own digit counts (digits before / after
/// its FIRST `.`).
bool numberInputAccepts(
  String text, {
  required String oldText,
  required int maxIntDigits,
  required int maxDecimals,
}) {
  if (!NumberInputFormatter._shape.hasMatch(text)) return false;
  final old = NumberInputFormatter._parts(oldText.replaceAll(',', '.'));
  final intLimit = old.ints > maxIntDigits ? old.ints : maxIntDigits;
  final decLimit = old.decimals > maxDecimals ? old.decimals : maxDecimals;
  final now = NumberInputFormatter._parts(text);
  if (decLimit == 0 && text.contains('.')) return false;
  return now.ints <= intLimit && now.decimals <= decLimit;
}

/// The number in a field's text, or null when there is none: trims, turns
/// `,` into `.`; `""` and `"."` are null, `".5"` is 0.5, `"72."` is 72.0.
/// Only digits and one `.`: a sign, an exponent (`1e5`), `NaN` or any other
/// text is null.
double? parseNumberInput(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty || t == '.') return null;
  if (!NumberInputFormatter._shape.hasMatch(t)) return null;
  final v = double.tryParse(t);
  if (v == null || !v.isFinite) return null;
  return v;
}
