// First month, piece 7: the small labels are readable, and the tab bar glows in
// Campaign Gold.
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/theme/colors.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  test('the muted label colour is readable at a small size on every surface', () {
    for (final surface in [
      AppColors.bg, AppColors.bgDeep, AppColors.bgRaise, AppColors.card, AppColors.cardHi, AppColors.cardTop, //
      AppColors.input, AppColors.header,
    ]) {
      expect(_contrast(AppColors.textMute, surface), greaterThanOrEqualTo(4.5), reason: '$surface');
    }
    expect(AppColors.textMute.computeLuminance(), lessThan(AppColors.textDim.computeLuminance()),
        reason: 'still under the body text');
  });

  test('the tab bar glow is gold', () async {
    final recorder = ui.PictureRecorder();
    const StreetlightBeamShape().paint(Canvas(recorder), const Rect.fromLTWH(0, 0, 64, 36));
    final image = await recorder.endRecording().toImage(64, 36);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
    const centre = (18 * 64 + 32) * 4;
    final (r, g, b) = (bytes.getUint8(centre), bytes.getUint8(centre + 1), bytes.getUint8(centre + 2));
    expect(bytes.getUint8(centre + 3), greaterThan(0));
    expect(r > g && g > b, isTrue, reason: '$r $g $b');
  });

  test('no emoji beside the greeting or the rest day label', () {
    for (final (file, emoji) in [
      ('lib/features/home/screens/home_screen.dart', '1F44B'),
      ('lib/features/home/widgets/today_workout_card.dart', '1F4A4'),
    ]) {
      final source = File(file).readAsStringSync();
      expect(source, isNot(contains('\\u{$emoji}')));
      expect(source, isNot(contains(String.fromCharCode(int.parse(emoji, radix: 16)))));
    }
  });
}
