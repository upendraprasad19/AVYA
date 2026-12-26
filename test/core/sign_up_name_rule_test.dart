// OI-758: the sign-up refused a name in Hindi letters with "Letters only".
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/name_format.dart';

void main() {
  test('names of every script are taken', () {
    for (final name in ['Upendra', "O'Brien", 'O\u2019Brien', 'Anne-Marie', 'J. R. Rao', 'José', 'राम', 'श्रीनिवास राव', 'प्रिया', 'தமிழ்செல்வி', 'বিশ্বজিৎ', 'محمد', 'क्\u200dष', '王·明', 'ヴィクトル・ユーゴー', 'བསྟན་འཛིན', 'ג׳ורג׳']) {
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
    for (final mark in ['\u200E', '\u061C', '\u2066', '\u2069', '\u202A', '\u202E', '\uFEFF']) {
      expect(titleCaseName('${mark}Asha$mark'), 'Asha', reason: mark.codeUnits.toString());
    }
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

  test('two letters outside the first plane are two; signs without end are refused', () {
    expect(signUpNameProblem('\u{1E900}'), 'Name must be at least 2 characters.', reason: 'one letter, two code units');
    expect(signUpNameProblem('\u{1E900}\u{1E901}'), isNull);
    expect(signUpNameProblem('a${'\u0301' * 119}'), isNull);
    expect(signUpNameProblem('a${'\u0301' * 120}'), 'Name is too long (max 40 characters).');
  });

  test('the confirmation of a deletion: the first name in any case and with any apostrophe, and DELETE', () {
    for (final typed in ["D'Souza DELETE", 'd\u2019souza DELETE', ' D\u2018Souza\u00A0DELETE ']) {
      expect(deleteConfirmationMatches(typed, "D'Souza Rao"), isTrue, reason: typed);
    }
    expect(deleteConfirmationMatches('D\u2019Souza DELETE', 'D\u2019Souza Rao'), isTrue, reason: 'stored before the plain signs');
    for (final typed in ["D'Souza delete", "D'Souza", 'DELETE', "D'Souza Rao DELETE", 'Rao DELETE', ' DELETE', '']) {
      expect(deleteConfirmationMatches(typed, "D'Souza Rao"), isFalse, reason: typed);
    }
    expect(deleteConfirmationMatches(' DELETE', ''), isFalse);
  });

  test('a Hindi name stays as it was typed', () => expect(titleCaseName('राम कुमार'), 'राम कुमार'));
}
