import 'package:flutter/services.dart';

/// Referral code entry (OI-686, `docs/plans/referral-invite-message-paste.md`).
///
/// A friend receives the invite message, long-presses it (WhatsApp copies the
/// WHOLE message) and pastes it into a code field. The field then keeps only
/// the code. Typing a code by hand is untouched.

// No lookbehind / lookahead: Safari before 16.4 throws on a lookbehind. The
// neighbour characters are checked in code.
final RegExp _codeShape = RegExp(r'AVYA-[A-Z0-9]{8}', caseSensitive: false);
final RegExp _letterOrDigit = RegExp(r'[A-Za-z0-9]');

/// PURE. The first referral code in [text], uppercased, or null.
///
/// A code is `AVYA-` plus exactly 8 letters or digits (any case) that is not
/// glued to a letter or digit on either side: `*AVYA-6Z9LLH15*` and a whole
/// invite message give the code; `XAVYA-6Z9LLH15` and a 9-character tail give
/// null. The server (`redeem-referral`) stays the only judge of the code.
String? extractReferralCode(String text) {
  var from = 0;
  while (from < text.length) {
    final m = _firstMatchFrom(text, from);
    if (m == null) return null;
    final before = m.start == 0 ? '' : text[m.start - 1];
    final after = m.end == text.length ? '' : text[m.end];
    if (!_letterOrDigit.hasMatch(before) && !_letterOrDigit.hasMatch(after)) {
      return m.group(0)!.toUpperCase();
    }
    from = m.start + 1;
  }
  return null;
}

Match? _firstMatchFrom(String text, int from) {
  for (final m in _codeShape.allMatches(text, from)) {
    return m;
  }
  return null;
}

/// PURE. The readings of the edit [oldText] -> [newText] as "one stretch was
/// replaced by an inserted stretch", returned as the inserted stretches.
///
/// Several readings exist when the inserted text shares characters with its
/// neighbours (a pasted code shares `AVYA-` with a code already in the field),
/// so up to three are returned: the one the old selection states (when it is a
/// consistent reading), prefix-first, and suffix-first. A pure deletion gives
/// only empty stretches.
List<String> referralInsertedCandidates({
  required String oldText,
  required String newText,
  TextSelection? oldSelection,
}) {
  final maxShared =
      oldText.length < newText.length ? oldText.length : newText.length;

  var lcp = 0;
  while (lcp < maxShared && oldText[lcp] == newText[lcp]) {
    lcp++;
  }
  var lcs = 0;
  while (lcs < maxShared &&
      oldText[oldText.length - 1 - lcs] == newText[newText.length - 1 - lcs]) {
    lcs++;
  }

  String between(int prefix, int suffix) =>
      newText.substring(prefix, newText.length - suffix);

  final out = <String>[];

  // 1. What the field itself says was replaced: the old selection.
  if (oldSelection != null &&
      oldSelection.isValid &&
      oldSelection.end <= oldText.length) {
    final p = oldSelection.start;
    final s = oldText.length - oldSelection.end;
    if (p <= lcp && s <= lcs && p + s <= newText.length) {
      out.add(between(p, s));
    }
  }

  // 2. Prefix first, then the suffix of what is left.
  final sAfterP = lcs < maxShared - lcp ? lcs : maxShared - lcp;
  out.add(between(lcp, sAfterP));

  // 3. Suffix first, then the prefix of what is left.
  final pAfterS = lcp < maxShared - lcs ? lcp : maxShared - lcs;
  out.add(between(pAfterS, lcs));

  return out;
}

/// Reduces a pasted invite message to its referral code.
///
/// The rule: only text that was just INSERTED is ever reduced to a code.
/// Nothing is extracted from text the field already held, so typing (one
/// character at a time), deleting, a selection move and a composing commit
/// all pass through untouched. When an inserted stretch does hold a code,
/// the WHOLE field text becomes that code (text already there is replaced).
/// Put it FIRST in `inputFormatters`, before any filter or length limit, so
/// it sees the whole paste.
class ReferralCodeInputFormatter extends TextInputFormatter {
  const ReferralCodeInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text == oldValue.text) return newValue;
    String? code;
    for (final inserted in referralInsertedCandidates(
      oldText: oldValue.text,
      newText: newValue.text,
      oldSelection: oldValue.selection,
    )) {
      code = extractReferralCode(inserted);
      if (code != null) break;
    }
    if (code == null) return newValue;
    return TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
  }
}
