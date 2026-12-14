// OI-686: a pasted invite message is reduced to its referral code; typing by
// hand is untouched. Pure rules of `lib/core/utils/referral_code_input.dart`.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/referral_code_input.dart';
import 'package:icanbefitter/features/profile/screens/invite_friends_sheet.dart'
    show referralInviteMessage;

const _code = 'AVYA-6Z9LLH15';
const _other = 'AVYA-ABCDEFGH';
const _link =
    'https://play.google.com/store/apps/details?id=com.icanbefitter.icanbefitter';
final _message = referralInviteMessage(code: _code, link: _link);

/// One edit as the framework reports it: [old] with [selStart, selEnd)
/// replaced by [insert].
TextEditingValue _apply(String old, int selStart, int selEnd, String insert) {
  const f = ReferralCodeInputFormatter();
  final oldValue = TextEditingValue(
    text: old,
    selection: TextSelection(baseOffset: selStart, extentOffset: selEnd),
  );
  final text = old.substring(0, selStart) + insert + old.substring(selEnd);
  final newValue = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: selStart + insert.length),
  );
  return f.formatEditUpdate(oldValue, newValue);
}

/// The same edit when the old selection says nothing useful (a test's
/// `enterText`, a platform that reports no selection).
TextEditingValue _applyBlind(String old, String next) =>
    const ReferralCodeInputFormatter().formatEditUpdate(
      TextEditingValue(text: old),
      TextEditingValue(
          text: next, selection: TextSelection.collapsed(offset: next.length)),
    );

void main() {
  group('extractReferralCode', () {
    final cases = <String, String?>{
      _code: _code,
      'avya-6z9llh15': _code,
      '*$_code*': _code,
      '_${_code}_': _code,
      '`$_code`': _code,
      'code: $_code.': _code,
      '$_code\n': _code,
      '  $_code  ': _code,
      'AVYA-6Z9LLH1': null, // 7 characters
      'AVYA-6Z9LLH155': null, // 9 characters
      'X$_code': null,
      '${_code}X': null,
      'Try AVYA — premium fitness': null,
      '': null,
      '$_other then $_code': _other, // the first one
      'X$_other $_code': _code, // a glued one is skipped
    };
    cases.forEach((input, want) {
      test('"${input.replaceAll('\n', r'\n')}" -> $want', () {
        expect(extractReferralCode(input), want);
      });
    });

    test('the whole invite message gives its code', () {
      expect(extractReferralCode(_message), _code);
    });
  });

  group('ReferralCodeInputFormatter: typing is untouched', () {
    for (final typed in [_code, 'avya-6z9llh15', 'AVYA-55555555']) {
      test('"$typed" one character at a time', () {
        var text = '';
        for (var i = 0; i < typed.length; i++) {
          final out = _apply(text, i, i, typed[i]);
          expect(out.text, text + typed[i], reason: 'step $i');
          text = out.text;
        }
      });
    }

    test('a space, a hyphen, a newline or a letter after a full code', () {
      for (final ch in [' ', '-', '\n', 'x']) {
        expect(_apply(_code, 13, 13, ch).text, '$_code$ch');
      }
    });

    test('the character that completes a code next to a symbol', () {
      expect(_apply('*AVYA-6Z9LLH1', 13, 13, '5').text, '*$_code');
      expect(_apply(' AVYA-6Z9LLH1', 13, 13, '5').text, ' $_code');
    });

    test('a deletion never extracts, even when a code is left', () {
      // Backspace at every position of a full code.
      for (var i = 1; i <= _code.length; i++) {
        final next = _code.substring(0, i - 1) + _code.substring(i);
        expect(_apply(_code, i - 1, i, '').text, next);
        expect(_applyBlind(_code, next).text, next);
      }
      // Deleting the stray text beside a code leaves exactly what is left.
      expect(_apply('$_code ab', 15, 16, '').text, '$_code a');
      expect(_apply('x $_code', 0, 2, '').text, _code);
      const two = '$_code $_other';
      expect(_apply(two, 13, 14, '').text, '$_code$_other');
    });

    test('same text, only the composing region or selection changed', () {
      const f = ReferralCodeInputFormatter();
      const old = TextEditingValue(
        text: '$_code ab',
        selection: TextSelection.collapsed(offset: 16),
        composing: TextRange(start: 14, end: 16),
      );
      const next = TextEditingValue(
        text: '$_code ab',
        selection: TextSelection.collapsed(offset: 16),
      );
      expect(f.formatEditUpdate(old, next), same(next));
    });

    test('same text while a code is SELECTED (selection-only change): the '
        'text beside it is not wiped', () {
      const f = ReferralCodeInputFormatter();
      const old = TextEditingValue(
        text: '$_code ab',
        selection: TextSelection(baseOffset: 0, extentOffset: 13),
      );
      const next = TextEditingValue(
        text: '$_code ab',
        selection: TextSelection.collapsed(offset: 16),
      );
      expect(f.formatEditUpdate(old, next).text, '$_code ab');
    });

    test('one character replaced inside a full code', () {
      expect(_apply(_code, 6, 7, 'Q').text, 'AVYA-6Q9LLH15');
    });

    test('a paste with no code in it passes through', () {
      expect(_apply('', 0, 0, 'hello there').text, 'hello there');
      expect(_applyBlind('', 'Try AVYA — premium').text, 'Try AVYA — premium');
    });
  });

  group('ReferralCodeInputFormatter: a paste holding a code leaves the code',
      () {
    void expectCode(TextEditingValue out, String code) {
      expect(out.text, code);
      expect(out.selection, TextSelection.collapsed(offset: code.length));
      expect(out.composing, TextRange.empty);
    }

    test('the whole message into an empty field', () {
      expectCode(_apply('', 0, 0, _message), _code);
      expectCode(_applyBlind('', _message), _code);
    });

    test('the message, a bare code, a lower-case code and *code* at every '
        'caret of existing text', () {
      for (final old in ['hello', 'AVYA-6Z9LLH1', _other, 'A']) {
        for (var caret = 0; caret <= old.length; caret++) {
          for (final paste in [_message, _code, 'avya-6z9llh15', '*$_code*']) {
            expectCode(_apply(old, caret, caret, paste), _code);
          }
        }
      }
    });

    test('a new code pasted in FRONT of an old one, selection unknown '
        '(needs the suffix-first reading)', () {
      expectCode(_applyBlind(_code, '$_other$_code'), _other);
      expectCode(_applyBlind('A', 'A$_code'), _code);
    });

    test('a paste over any selection of an old code', () {
      for (var a = 0; a <= _code.length; a++) {
        for (var b = a; b <= _code.length; b++) {
          expectCode(_apply(_code, a, b, _other), _other);
          expectCode(_apply(_code, a, b, _message.replaceAll(_code, _other)),
              _other);
        }
      }
    });

    test('select all, paste the same code in lower case (needs the reading '
        'the old selection states)', () {
      expectCode(_apply(_code, 0, 13, 'avya-6z9llh15'), _code);
    });

    test('the message after other text, selection unknown', () {
      expectCode(_applyBlind('abc', 'abc$_message'), _code);
    });
  });

  group('referralInsertedCandidates', () {
    test('a pure deletion gives only empty stretches', () {
      expect(
        referralInsertedCandidates(oldText: _code, newText: 'AVYA-6Z9LLH1')
            .every((c) => c.isEmpty),
        isTrue,
      );
    });

    test('an old selection that cannot be the edit is ignored', () {
      final c = referralInsertedCandidates(
        oldText: 'abc',
        newText: 'xyz $_code',
        oldSelection: const TextSelection.collapsed(offset: 3),
      );
      // Caret 3 of 'abc' would mean 'abc' is still the prefix: it is not, so
      // only the two computed readings are returned, both the whole new text.
      expect(c, ['xyz $_code', 'xyz $_code']);
    });
  });
}
