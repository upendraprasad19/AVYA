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
String titleCaseName(String input) => input
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

const int kSignUpNameMax = 40;

// The two joiners (U+200C, U+200D) are part of how some Indian names are written.
final RegExp _nameAllowed = RegExp(r"^[\p{L}\p{M}\u200C\u200D .'\u2019\-]+$", unicode: true);
final RegExp _letter = RegExp(r'\p{L}', unicode: true);

/// Why the sign-up cannot take [name], or null: letters of every script with their signs (OI-758: a Hindi name was
/// refused), spaces, `.`, `-` and an apostrophe; no digit, no emoji (APK-test-1-batch plan, D2), and one letter at
/// least. The length is counted as a person sees it.
String? signUpNameProblem(String name) {
  if (name.isEmpty) return 'Tell us your name first.';
  if (name.runes.length < 2) return 'Name must be at least 2 characters.';
  if (name.characters.length > kSignUpNameMax) return 'Name is too long (max $kSignUpNameMax characters).';
  if (!_nameAllowed.hasMatch(name) || !_letter.hasMatch(name)) return 'Letters only \u2014 no digits or emoji.';
  return null;
}
