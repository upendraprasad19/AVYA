// OI-538 4e-ii-a2-ii-a: the Progress Comparison screen's weight change is the
// app's ONE weight-change text (weightChangeText / roundChange), through the
// pure weightDeltaView. Stated visible changes: +0.0 / -0.0 read "0.0 kg"
// (neutral colour), a negative change uses U+2212, a .x5 case follows the
// app's rounding.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/screens/progress_comparison_screen.dart';

void main() {
  const minus = '−';

  test('a rounded zero reads 0.0 kg with a neutral sign', () {
    for (final kg in [-0.04, 0.04, 0.0]) {
      final v = weightDeltaView(kg);
      expect(v.text, '0.0 kg', reason: '$kg');
      expect(v.sign, 0.0, reason: '$kg');
      expect(v.sign!.isNegative, isFalse, reason: 'never -0.0 ($kg)');
    }
  });

  test('null stays null', () {
    final v = weightDeltaView(null);
    expect(v.text, isNull);
    expect(v.sign, isNull);
  });

  test('signs, the U+2212 minus and the app rounding', () {
    expect(weightDeltaView(1.25).text, '+1.3 kg');
    expect(weightDeltaView(1.25).sign, 1.3);
    expect(weightDeltaView(-5.0).text, '${minus}5.0 kg');
    expect(weightDeltaView(-5.0).sign, -5.0);
    expect(weightDeltaView(0.15).text, '+0.2 kg');
  });

  test('the Weight line calls weightDeltaView and formats nothing itself', () {
    final src = File('lib/features/profile/screens/progress_comparison_screen.dart')
        .readAsStringSync();
    final start = src.indexOf("_DiffLine(\n            label: 'Weight',");
    expect(start, greaterThanOrEqualTo(0), reason: 'the Weight line exists');
    final end = src.indexOf('_DiffLine(', start + 1);
    expect(end, greaterThan(start));
    // Comment lines stripped, so a commented-out call cannot satisfy the pin.
    final block = src
        .substring(start, end)
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .map((l) => l.trim())
        .toList();
    expect(block, contains('delta: weightDeltaView(diff.weightDeltaKg).text,'));
    expect(block,
        contains('deltaSign: weightDeltaView(diff.weightDeltaKg).sign,'));
    final joined = block.join('\n');
    expect(joined.contains('toStringAsFixed'), isFalse);
    expect(joined.contains('weightDeltaKg!'), isFalse);
  });
}
