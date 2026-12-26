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

  test('a digit, an emoji and signs alone are not', () {
    for (final name in ['Ram2', 'राम१', 'Ram😀', 'a@b', '--', "' ."]) {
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
