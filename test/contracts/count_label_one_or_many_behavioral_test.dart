// OI-381: "1 sets", "1 exercises", "NEXT IN 1 DAYS". A number and its word are written by one function; the scan keeps a new
// text from writing the plural by hand.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart' show PatternDetector;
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

  test('the server counts as the app does: one fixture', () {
    final cases = (jsonDecode(File('supabase/functions/_shared/testdata/count_label_fixture.json').readAsStringSync()) as Map)['cases'] as List;
    expect(cases.length, greaterThan(8));
    for (final c in cases.cast<Map>()) {
      expect(countLabel(c['n'], c['word'] as String), c['text'], reason: '$c');
    }
  });

  test('the coach near a round number of workouts', () {
    expect(PatternDetector.milestoneInsight(49)!.userMessage, startsWith('Just 1 more workout to hit 50!'));
    expect(PatternDetector.milestoneInsight(48)!.userMessage, startsWith('Just 2 more workouts to hit 50!'));
    expect(PatternDetector.milestoneInsight(49)!.coachNotice, '1 workout from 50 total.');
    expect([PatternDetector.milestoneInsight(0), PatternDetector.milestoneInsight(46), PatternDetector.milestoneInsight(50)], [null, null, null]);
  });

  test('the screens say it', () {
    expect(roadmapNextTag(1), 'NEXT · 1 DAY TO GO');
    expect(roadmapNextTag(12), 'NEXT · 12 DAYS TO GO');
    expect(journeyPhaseOneMilestone(holdOrdinal: null, weekInPhase: 3), '1 week to complete Phase 1');
    expect(journeyPhaseOneMilestone(holdOrdinal: null, weekInPhase: 4), 'Last week of Phase 1');
    expect(logSetCardSummary('Squat', {'weightKg': 60, 'reps': 5, 'sets': 1}), endsWith('× 1 set'));
    expect(logSetCardSummary('Push Up', {'reps': 1, 'sets': 3}), endsWith('1 rep × 3 sets'));
  });

  // Days, weeks, workouts and so on stand behind many numbers that are never 1 (a window of 28 days), so no scan can judge
  // them. Each place that was put right is counted instead: one taken back is one less.
  test('the places that count with countLabel still do', () {
    const inFile = {
      'core/services/stat_snapshot_service.dart': 1,
      'core/utils/hold_week_labels.dart': 1,
      'features/ai_coach/services/pattern_detector.dart': 1,
      'features/ai_coach/widgets/diff_preview/custom_template_diff.dart': 3,
      'features/ai_coach/widgets/diff_preview/injury_modify_diff.dart': 1,
      'features/ai_coach/widgets/diff_preview/regenerate_plan_diff.dart': 1,
      'features/ai_coach/widgets/diff_preview/switch_goal_diff.dart': 1,
      'features/ai_coach/widgets/tool_confirm_card.dart': 3,
      'features/ai_coach/widgets/workout_log_confirm_card.dart': 2,
      'features/home/providers/home_provider.dart': 2,
      'features/home/widgets/day_detail_sheet.dart': 2,
      'features/home/widgets/pr_snapshot.dart': 1,
      'features/nutrition/widgets/history/history_sections.dart': 2,
      'features/profile/widgets/rank_chip_full_width.dart': 1,
      'features/profile/widgets/service_record_section.dart': 1,
      'features/train/screens/phase_roadmap_screen.dart': 3,
      'features/train/widgets/workout_receipt_card.dart': 7,
      'shared/widgets/wardroom/ward_set_chips.dart': 4,
    };
    inFile.forEach((path, n) {
      final code = File('lib/$path').readAsLinesSync().where((l) => !l.trimLeft().startsWith('//')).join('\n');
      expect('countLabel('.allMatches(code).length, greaterThanOrEqualTo(n), reason: path);
    });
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
