// OI-758: the sign-up refused a name in Hindi letters with "Letters only".
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/name_format.dart';

void main() {
  test('names of every script are taken', () {
    for (final name in ['Upendra', "O'Brien", 'O\u2019Brien', 'Anne-Marie', 'J. R. Rao', 'José', 'राम', 'श्रीनिवास राव', 'प्रिया', 'தமிழ்செல்வி', 'বিশ্বজিৎ', 'محمد', 'क्\u200dष']) {
      expect(signUpNameProblem(name), isNull, reason: name);
      expect(titleCaseName(name), isNotEmpty);
    }
  });

  test('any apostrophe, a hard space and a mark for the writing direction are taken, and stored plain', () {
    for (final sign in ['\u2018', '\u2019', '\u02BC', '\u00B4', '`']) {
      expect(signUpNameProblem('O${sign}Brien'), isNull, reason: sign);
      expect(titleCaseName('O${sign}Brien'), "O'Brien");
    }
    expect(signUpNameProblem('Asha\u00A0Rao'), isNull);
    expect(titleCaseName('asha\u00A0rao'), 'Asha Rao');
    expect(signUpNameProblem('\u200Fعلی خان\u200E'), isNull);
    expect(titleCaseName('\u200Fعلی خان\u200E'), 'علی خان');
  });

  test('the two joiners are part of a name and stay in it', () {
    for (final name in ['शर्\u200Dमा', 'श्\u200Cरी राव']) {
      expect(signUpNameProblem(name), isNull);
      expect(titleCaseName(name), name);
    }
  });

  test('a digit, an emoji and signs alone are not', () {
    for (final name in ['Ram2', 'राम१', 'Ram😀', 'a@b', '--', "' .", '..a', "'''a", '\u200D\u200Da']) {
      expect(signUpNameProblem(name), 'Letters only — no digits or emoji.', reason: name);
    }
  });

  test('the length is counted as a person sees it', () {
    expect(signUpNameProblem(''), 'Tell us your name first.');
    expect(signUpNameProblem('A'), 'Name must be at least 2 characters.');
    expect(signUpNameProblem('A' * 40), isNull);
    expect(signUpNameProblem('A' * 41), 'Name is too long (max 40 characters).');
    expect(signUpNameProblem('कि' * 40), isNull, reason: '40 letters with their signs, 80 code units');
    expect(signUpNameProblem('कि' * 41), 'Name is too long (max 40 characters).');
  });

  test('a Hindi name stays as it was typed', () => expect(titleCaseName('राम कुमार'), 'राम कुमार'));
}
