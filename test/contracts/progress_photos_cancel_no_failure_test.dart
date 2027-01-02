// Regression for diagnose 4c1e7b (photo-crop 2b, found by plan review round 4,
// 2026-12-14): the Photos screen showed "Upload failed — try again" for ANY
// null id from `capture`, and a cancelled picker returns null. PRESENCE pin
// only: `_capture` passes `onPickCancelled:` and returns before the failure
// snackbar when it fired. The behaviour is proven in
// progress_photos_lapsed_flow_test.dart ("backing out of the picker is not a
// failure") through the `debugCaptureCancelled` seam.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _stripComments(String s) => s
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'//[^\n]*'), '');

void main() {
  test('_capture passes onPickCancelled and skips the snackbar on a cancel',
      () {
    final src = _stripComments(File(
            'lib/features/profile/screens/progress_photos_screen.dart')
        .readAsStringSync());
    final start = src.indexOf('Future<void> _capture(');
    expect(start, greaterThanOrEqualTo(0));
    final end = src.indexOf('Future<void> _onProRefused', start);
    expect(end, greaterThan(start));
    final body = src.substring(start, end);
    final passes = body.indexOf('onPickCancelled: () => cancelled = true');
    final skip = body.indexOf('if (id == null && cancelled) return;');
    final failure = body.indexOf('if (id == null) {');
    expect(passes, greaterThanOrEqualTo(0));
    expect(skip, greaterThan(passes));
    expect(failure, greaterThan(skip),
        reason: 'the cancel check runs before the failure snackbar');
  });
}
