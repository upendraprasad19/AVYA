// OI-686: the invite message (the WRITER) and the code fields' paste rule
// (the READER) agree: whatever code the message carries is the code a field
// keeps when the whole message is pasted into it.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/referral_code_input.dart';
import 'package:icanbefitter/features/profile/screens/invite_friends_sheet.dart'
    show referralInviteMessage, referralPlayLink, referralWhatsAppUri;

const _link = referralPlayLink;

void main() {
  test('the code stands alone on its own line, in WhatsApp bold', () {
    final lines =
        referralInviteMessage(code: 'AVYA-6Z9LLH15', link: _link).split('\n');
    expect(lines, contains('*AVYA-6Z9LLH15*'));
    expect(lines[lines.indexOf('*AVYA-6Z9LLH15*') - 1], 'Your invite code:');
  });

  test('it says the whole message can be pasted, and carries the link', () {
    final m = referralInviteMessage(code: 'AVYA-6Z9LLH15', link: _link);
    expect(m, contains('copy this whole message and paste it'));
    expect(m, contains('within 7 days → 7 days of PRO'));
    expect(m.trimRight().endsWith(_link), isTrue);
  });

  // Diagnose a91d4c, measured on an iPhone: a text holding the Play listing
  // WITH its scheme reaches WhatsApp as the link alone (the code is lost);
  // without the scheme it arrives whole and is still tappable.
  test('the Play link in the message carries no scheme', () {
    expect(referralPlayLink,
        'play.google.com/store/apps/details?id=com.icanbefitter.icanbefitter');
    final m = referralInviteMessage(code: 'AVYA-6Z9LLH15', link: referralPlayLink);
    expect(m.contains('://'), isFalse);
    expect(m.contains('www.'), isFalse);
  });

  // Diagnose 7e3b9d: the WhatsApp link carries the message whole, so every
  // character that means something in a URL (&, #, +, %, newline, *, emoji)
  // must come back out exactly.
  test('the WhatsApp link round-trips the whole message', () {
    for (final m in [
      referralInviteMessage(code: 'AVYA-6Z9LLH15', link: _link),
      'a&b=c#d+e%20f g\n*x* → 🎯 ?text=second',
    ]) {
      final uri = referralWhatsAppUri(m);
      // Not the short wa.me address: its redirect corrupts an emoji (a91d4c).
      expect(uri.toString().startsWith('https://api.whatsapp.com/send?text='),
          isTrue);
      expect(uri.queryParameters, {'text': m});
      expect(uri.toString().contains(' '), isFalse);
      expect(uri.toString().contains('\n'), isFalse);
      expect(uri.fragment, isEmpty);
    }
  });

  test('pasting the message yields exactly its code, for any code', () {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rnd = Random(686);
    final codes = <String>[
      'AVYA-AVYAAVYA',
      'AVYA-00000000',
      'AVYA-PLAYSTOR',
      for (var i = 0; i < 500; i++)
        'AVYA-${List.generate(8, (_) => alphabet[rnd.nextInt(36)]).join()}',
    ];
    const f = ReferralCodeInputFormatter();
    for (final code in codes) {
      final message = referralInviteMessage(code: code, link: _link);
      expect(extractReferralCode(message), code);
      final out = f.formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(text: message),
      );
      expect(out.text, code);
    }
  });
}
