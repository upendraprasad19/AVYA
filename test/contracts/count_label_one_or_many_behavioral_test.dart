// OI-381: "1 sets", "1 exercises", "NEXT IN 1 DAYS". A number and its word are written by one function; the scan keeps a new
// text from writing the plural by hand.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart' show logSetCardSummary;
import 'package:icanbefitter/features/train/screens/phase_roadmap_screen.dart' show roadmapNextTag;

void main() {
  test('one is one, everything else is many', () {
    expect(countLabel(1, 'set'), '1 set');
    expect(countLabel(0, 'set'), '0 sets');
    expect(countLabel(4, 'exercise'), '4 exercises');
    expect(countLabel('1', 'rep'), '1 rep');
    expect(countLabel(' 1 ', 'rep').trim(), endsWith('rep'));
    expect(countLabel('8-12', 'rep'), '8-12 reps');
    expect(countLabel('?', 'REP'), '? REPS');
    expect(countLabel(1, 'DAY'), '1 DAY');
    expect(countLabel(2, 'DAY'), '2 DAYS');
  });

  test('the screens say it', () {
    expect(roadmapNextTag(1), 'NEXT · 1 DAY TO GO');
    expect(roadmapNextTag(12), 'NEXT · 12 DAYS TO GO');
    expect(journeyPhaseOneMilestone(holdOrdinal: null, weekInPhase: 3), '1 week to complete Phase 1');
    expect(journeyPhaseOneMilestone(holdOrdinal: null, weekInPhase: 4), 'Last week of Phase 1');
    expect(logSetCardSummary('Squat', {'weightKg': 60, 'reps': 5, 'sets': 1}), endsWith('× 1 set'));
    expect(logSetCardSummary('Push Up', {'reps': 1, 'sets': 3}), endsWith('1 rep × 3 sets'));
  });

  test('no text writes sets, reps or exercises behind a number by hand', () {
    final byHand = RegExp(r"(?<!=)\$(?:\{[^}]*\}|\w+) (?:sets|reps|exercises)\b(?!=)", caseSensitive: false);
    // A fraction ("3/9 sets logged", "3 / 9 SETS"), and a limit that is never 1.
    const allowed = {
      'features/train/screens/active_workout/finish_dialog.dart',
      'features/train/screens/active_workout/header.dart',
      'features/train/services/log_exercise_logic.dart',
    };
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/').replaceFirst('lib/', '');
      if (!path.endsWith('.dart') || path.startsWith('features/dev/') || allowed.contains(path)) continue;
      for (final line in f.readAsLinesSync()) {
        final t = line.trim();
        if (t.startsWith('//') || t.contains('debugPrint')) continue;
        if (byHand.hasMatch(t)) found.add('$path: $t');
      }
    }
    expect(found, isEmpty, reason: 'write it with countLabel (lib/core/utils/count_label.dart)');
  });
}
