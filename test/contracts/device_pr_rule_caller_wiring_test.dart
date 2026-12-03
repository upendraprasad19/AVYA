// OI-538 Landing 4e-i-b2a-i: source pins (PRESENCE ONLY) for the two receipt
// callers no widget test can pump: Home's Today row (`_buildTodayRow`; no
// test in the repo pumps HomeScreen) and the Active Workout completion
// sheet's SHARE YOUR SESSION receipt (a part of the active-workout screen).
// What the receipt does with the flags is behavioural in
// device_pr_rule_readers_behavioral_test.dart; the day sheet's getter in
// device_pr_rule_widget_readers_behavioral_test.dart.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/read_screen_source.dart';

String _bodyFrom(String src, String start, String end) {
  final a = src.indexOf(start);
  expect(a, greaterThanOrEqualTo(0), reason: 'anchor "$start" exists');
  final b = src.indexOf(end, a + start.length);
  expect(b, greaterThan(a), reason: 'anchor "$end" exists after "$start"');
  return src.substring(a, b);
}

void main() {
  test('Home: the Today row WATCHES the device rule into its receipt', () {
    final src = readSourceFileStripped(
        'lib/features/home/screens/home_screen.dart');
    final body =
        _bodyFrom(src, 'Widget _buildTodayRow(', 'onViewCard: receiptData');
    expect(
        body,
        matches(RegExp(r'fromExerciseLogs\(\s*DateTime\.now\(\),\s*'
            r'prFlags:\s*ref\.watch\(devicePrFlagsProvider\)\s*\)')));
  });

  test('Home: the day sheet gets a getter guarded by mounted', () {
    final src = readSourceFileStripped(
        'lib/features/home/screens/home_screen.dart');
    expect(
        src,
        matches(RegExp(r'prFlags:\s*\(\)\s*=>\s*mounted\s*\?\s*'
            r'ref\.read\(devicePrFlagsProvider\)\s*:\s*null')));
  });

  test('the completion sheet passes the flags read at the tap', () {
    final src = readSourceFileStripped(
        'lib/features/train/screens/active_workout/completion_sheet.dart');
    expect(
        src,
        matches(RegExp(r'_showWorkoutReceipt\(context,\s*data,\s*'
            r'prFlags:\s*ref\.read\(devicePrFlagsProvider\)\)')));
    final show = _bodyFrom(src, 'void _showWorkoutReceipt(', 'receiptData ??=');
    expect(show, contains('fromExerciseLogs(workoutDate, prFlags: prFlags)'));
  });

  test('every early stop of a chat draft submit goes through the one '
      'refreshing tail (B-pass seat C F2: the behavioral case reaches one of '
      'the three sites)', () {
    final src = readSourceFileStripped(
        'lib/features/ai_coach/services/conversational_log_handler.dart');
    final body = _bodyFrom(src, 'Future<DraftSubmitOutcome> submitWorkoutDraft(',
        'final savedNames =');
    expect(RegExp(r'return stopEarly\(\);').allMatches(body).length, 3,
        reason: 'the loop stop, the post-gate stop and the owner stop');
    expect(
        RegExp(r'return DraftSubmitOutcome\(savedIndices: saved, '
                r'failedIndices: failed\);')
            .allMatches(body)
            .length,
        1,
        reason: 'only inside stopEarly itself');
    final tail = _bodyFrom(body, 'DraftSubmitOutcome stopEarly()', 'try {');
    expect(tail, contains('_refreshAfterEarlyStop(container, saved);'));
  });

  test('no UI reader still reads the stored flag directly', () {
    for (final path in [
      'lib/features/train/widgets/workout_receipt_card.dart',
      'lib/features/train/screens/train/expanded_exercises.dart',
      'lib/features/train/screens/train/exercise_preview_sheet.dart',
    ]) {
      final src = readSourceFileStripped(path);
      final reads = RegExp(r"\['is_pr'\]").allMatches(src).length;
      // The receipt keeps ONE stored read: today's per-row flag, which the
      // rule's fallback and the OFF path both use.
      expect(reads, path.endsWith('workout_receipt_card.dart') ? 1 : 0,
          reason: '$path: stored-flag reads');
    }
    expect(File('lib/features/home/providers/device_pr_flags_provider.dart')
        .existsSync(), isTrue);
  });
}
