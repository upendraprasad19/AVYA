/// The in-app privacy copy tells the truth about voice input (plan
/// `docs/plans/voice-input-unified.md`, D9, T8/T9 and the website policy row 3.6
/// of `docs/operations/GO_LIVE_CHECKLIST.md`).
///
/// The recognizer is the phone's or the browser's own speech service. On
/// Android that is usually Google's, and Chrome sends the audio to its provider.
/// So no user-facing string may promise the audio stays on the device, and the
/// privacy dialog must carry a `Microphone:` line that says the audio may be
/// sent. Presence-only: the copy is a const string, there is no behaviour to run.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test(
    'the privacy dialog lists the microphone and says the audio may be sent',
    () {
      final src = _read(
        'lib/features/profile/screens/profile/privacy_dialog.dart',
      );
      expect(
        src,
        contains('Microphone:'),
        reason:
            'voice input needs RECORD_AUDIO; the permission list must say so',
      );
      final line = RegExp(r'Microphone:[^\n]*').firstMatch(src)!.group(0)!;
      expect(
        line.toLowerCase(),
        contains('may send the audio'),
        reason: 'the recognizer is the device or browser service, not ours',
      );
    },
  );

  test('the privacy dialog says where a Progress Review is kept', () {
    expect(
      _read('lib/features/profile/screens/profile/privacy_dialog.dart'),
      contains('A Progress Review you ask for is kept in your account on our '
          'server.'),
      reason: 'the line before it says that the data is stored on the device',
    );
  });

  test('the privacy dialog says that answers about a missed workout are kept on the server', () {
    expect(
      _read('lib/features/profile/screens/profile/privacy_dialog.dart'),
      contains('in your account on our server. So is what you answer about a '
          'missed workout: the reason, sick days, what hurts, and words you type.'),
      reason: 'missed_workout_questions, user_sick_days, the injuries of the profile',
    );
  });

  test('no user-facing speech string promises on-device processing', () {
    const files = [
      'lib/core/copy/speech_input_copy.dart',
      'lib/features/profile/screens/profile/privacy_dialog.dart',
      'lib/shared/widgets/paywall_sheet.dart',
      // Comments that justify "voice is free" once said on-device (B-pass 2026-11-14).
      'lib/core/constants/app_constants.dart',
      'test/subscription/voice_is_free_test.dart',
      '.claude/memory/feature_decisions.md',
    ];
    final banned = RegExp(
      r'on[- ]device|stays on your (phone|device)|never leaves|offline (speech|recogni)',
      caseSensitive: false,
    );
    for (final f in files) {
      final hits = banned.allMatches(_read(f)).map((m) => m.group(0)).toList();
      expect(hits, isEmpty, reason: '$f must not promise on-device speech');
    }
  });

  test('the documented behaviour says the audio may reach the provider', () {
    for (final f in const [
      'docs/architecture/business-rules.md',
      'docs/architecture/functionality-flow.md',
    ]) {
      expect(
        RegExp(
          r'may send the audio|may leave the device',
          caseSensitive: false,
        ).hasMatch(_read(f)),
        isTrue,
        reason: '$f must keep the provider-transfer wording for voice input',
      );
    }
  });
}
