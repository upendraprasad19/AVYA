import 'package:flutter/widgets.dart' show StringCharacters;

/// Title-cases a person's name for storage/display.
///
/// OBS-13 (2026-06-23): `textCapitalization.words` on the identity field is only
/// a mobile-keyboard hint — on web a lowercase-typed name ("test three") is
/// saved verbatim and greets the user as "Recruit test". `completeOnboarding`
/// routes `full_name` through this at the writer so the stored value is canonical.
///
/// Capitalizes the FIRST letter of each whitespace-separated word and leaves the
/// rest untouched (so "McDonald" / "O'Brien" survive). Collapses runs of
/// whitespace and trims. Empty / whitespace-only input → empty string.
String titleCaseName(String input) => plainNameSigns(input)
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

const int kSignUpNameMax = 40;

// A letter may carry signs without end; this many characters in all, signs included.
const int _kNameCodePointsMax = 3 * kSignUpNameMax;

/// [name] with the signs a keyboard or a paste puts in place of the plain ones: any apostrophe is `'`, a hard or a wide
/// space is a space, and the unseen marks (writing direction, a space without width) are left out.
String plainNameSigns(String name) => name
    .replaceAll(RegExp('[\u2018\u2019\u02BC\u00B4\u0060]'), "'")
    .replaceAll(RegExp('[\u00A0\u202F\u3000]'), ' ')
    .replaceAll(RegExp('[\u200E\u200F\u061C\u2066-\u2069\u202A-\u202E\u200B\uFEFF]'), '');

// The two joiners (U+200C, U+200D) are part of how some Indian names are written. The dots and the stroke stand inside
// Chinese, Japanese, Tibetan and Hebrew names.
final RegExp _nameAllowed = RegExp(r"^\p{L}[\p{L}\p{M}\u200C\u200D\u00B7\u30FB\u0F0B\u05F3\u05BE .'\-]*$", unicode: true);

/// Why the sign-up cannot take the name [typed], or null: letters of every script with their signs (OI-758: a Hindi name was
/// refused), spaces, `.`, `-` and an apostrophe; no digit, no emoji (APK-test-1-batch plan, D2); a letter comes first.
/// The length is counted as a person sees it.
String? signUpNameProblem(String typed) {
  final name = plainNameSigns(typed).trim();
  if (name.isEmpty) return 'Tell us your name first.';
  if (name.runes.length < 2) return 'Name must be at least 2 characters.';
  if (name.characters.length > kSignUpNameMax || name.runes.length > _kNameCodePointsMax) return 'Name is too long (max $kSignUpNameMax characters).';
  if (!_nameAllowed.hasMatch(name)) return 'Letters only \u2014 no digits or emoji.';
  return null;
}

/// Whether [name] holds a letter of any script.
bool holdsALetter(String name) => RegExp(r'\p{L}', unicode: true).hasMatch(name);

/// The sign in the round picture of a user without one.
String nameInitial(String name) => name.isEmpty ? 'U' : name.characters.first.toUpperCase();

/// The first word of [fullName], as the confirmation of a deletion shows and reads it; empty without a name.
String firstNameOf(String fullName) => plainNameSigns(fullName).trim().split(RegExp(r'\s+')).first;

/// Whether [typed] is the first name of [fullName] and `DELETE`: the confirmation before an account is deleted. The name in
/// any case and with any apostrophe a keyboard writes; `DELETE` as it stands.
bool deleteConfirmationMatches(String typed, String fullName) {
  final first = firstNameOf(fullName);
  final text = plainNameSigns(typed).trim();
  final space = text.indexOf(' ');
  if (first.isEmpty || space < 0) return false;
  return text.substring(0, space).toLowerCase() == first.toLowerCase() && text.substring(space + 1) == 'DELETE';
}
