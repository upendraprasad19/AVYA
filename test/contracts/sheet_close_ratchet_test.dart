// Every bottom sheet in the app has a way out (founder, 2026-12-31; diagnose
// c58d2e). A new sheet opener fails here until it is classed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/snackbar_persist_lib.dart' show blankStringsAndComments;
import '../../scripts/ui_reuse_lib.dart' show argumentsAt, callsOf;

/// Per file, one entry per `showModalBottomSheet` or `showWardSheet` call, in
/// file order:
/// `own` = the sheet draws its own close, cancel or "not now";
/// `menu` = a short list of choices, a tap outside leaves it;
/// `asks` = a question a tap outside also answers, so no close button;
/// anything else = the shared bar, drawn by that class or method
/// (`call` = inside the call itself).
const _rows = <String, List<String>>{
  'ai_coach/screens/ai_coach/media_picker.dart': ['menu'],
  'ai_coach/widgets/compass_form_sheet.dart': ['class _CompassFormSheetState'],
  'ai_coach/widgets/compass_tools_sheet.dart': ['class CompassToolsSheet'],
  'ai_coach/widgets/log_workout_sheet.dart': ['class _LogWorkoutSheetState'],
  'ai_coach/widgets/swap_exercise_coach_sheet.dart': [
    'class _CoachSwapSheetState'
  ],
  'ai_coach/widgets/tool_confirm_sheet.dart': ['own'],
  'ai_coach/widgets/workout_log_confirm_card.dart': [
    'class _ExerciseEditSheetState'
  ],
  'auth/widgets/forgot_password_sheet.dart': ['own'],
  'home/widgets/day_detail_sheet.dart': ['class DayDetailSheet'],
  'home/widgets/first_week_sheets.dart': ['own'],
  'home/widgets/pr_snapshot.dart': ['call'],
  'home/widgets/pr_trend_sheet.dart': ['class _PrTrendSheetState'],
  'home/widgets/streak_explainer_sheet.dart': ['class StreakExplainerSheet'],
  'home/widgets/water_quick_sheet.dart': [
    'class _WaterQuickSheetState',
    'class _EditWaterTargetSheetState',
  ],
  'home/widgets/weight_log_sheet.dart': ['class _WeightLogSheetState'],
  'nutrition/screens/nutrition_screen.dart': [
    'menu',
    'own',
    'Future<void> _saveAsTemplate(',
  ],
  'nutrition/widgets/ai_breakdown_card.dart': ['call'],
  'nutrition/widgets/barcode_scan_sheet.dart': ['own'],
  'nutrition/widgets/custom_food_sheet.dart': ['own'],
  'nutrition/widgets/diet_plan_food_search_sheet.dart': [
    'class _DietPlanFoodSearchSheetState'
  ],
  'nutrition/widgets/diet_plan_portion_sheet.dart': [
    'class _DietPlanPortionSheetState'
  ],
  'nutrition/widgets/diet_plan_swap_sheet.dart': ['call'],
  'nutrition/widgets/edit_macros_sheet.dart': ['class _EditMacrosSheetState'],
  'nutrition/widgets/history/history_day_sheet.dart': ['class HistoryDaySheet'],
  'nutrition/widgets/hydration_sheet.dart': ['own'],
  'nutrition/widgets/log_food_sheet.dart': ['own'],
  'nutrition/widgets/meal_day_picker_sheet.dart': ['class _MealDayPickerSheetState'],
  'nutrition/widgets/move_meal_sheet.dart': ['class _MoveMealSheetState'],
  'nutrition/widgets/saved_meals_section.dart': ['menu'],
  'nutrition/widgets/scan_meal_section.dart': ['menu'],
  'profile/screens/apply_referral_sheet.dart': ['own'],
  'profile/screens/invite_friends_sheet.dart': ['own'],
  'profile/screens/profile/pace_detail_sheet.dart': ['call'],
  'profile/screens/profile/profile_content.dart': ['call'],
  'profile/screens/profile/screen.dart': ['call'],
  'profile/screens/progress_comparison_screen.dart': [
    'class _BaselineSheet',
    'class _DiffSheet',
  ],
  'profile/screens/progress_photos_screen.dart': ['menu', 'menu'],
  'profile/services/photo_check_in_flow.dart': ['menu'],
  'profile/widgets/badges_grid.dart': ['call', 'class _BadgeShareSheetState'],
  'profile/widgets/biometric_sync_card.dart': ['class _ManualSleepSheetState'],
  'profile/widgets/body_measurements_sheet.dart': [
    'class _BodyMeasurementsSheetState'
  ],
  'profile/widgets/health_sync_sheet.dart': ['call'],
  'profile/widgets/profile_identity.dart': ['menu'],
  'profile/widgets/progress_review/free_review_sheet.dart': ['own'],
  'profile/widgets/proposal_card.dart': ['class ProposalReasonSheet'],
  'profile/widgets/rank_service_record_sheet.dart': [
    'class RankServiceRecordSheet'
  ],
  'profile/widgets/slim_achievements_card.dart': ['call'],
  'train/screens/active_workout/exercise_picker_sheet.dart': [
    'class _CreateCustomExerciseSheetState@'
        'train/widgets/create_custom_exercise_sheet.dart'
  ],
  'train/screens/active_workout/swap_sheets.dart': [
    'class _ExercisePickerSheetState@'
        'train/screens/active_workout/exercise_picker_sheet.dart',
    'own',
    'class _CreateCustomExerciseSheetState@'
        'train/widgets/create_custom_exercise_sheet.dart',
  ],
  'train/screens/phase_roadmap_screen.dart': ['call'],
  'train/screens/template_builder_screen.dart': [
    'class _ExerciseSearchSheetState',
    'class _CreateCustomExerciseSheetState@'
        'train/widgets/create_custom_exercise_sheet.dart',
  ],
  'train/screens/train/exercise_preview_sheet.dart': ['call'],
  'train/screens/train/rest_day_sheet.dart': [
    'call',
    'class _WeightLogSheetState@home/widgets/weight_log_sheet.dart',
  ],
  'train/screens/train/schedule_template.dart': ['call'],
  'train/screens/train/your_exercises_section.dart': [
    'class _CreateCustomExerciseSheetState@'
        'train/widgets/create_custom_exercise_sheet.dart',
    'class _CreateCustomExerciseSheetState@'
        'train/widgets/create_custom_exercise_sheet.dart',
  ],
  'train/widgets/advance_choice_sheet.dart': ['class _AdvanceChoiceSheet'],
  'train/widgets/edit_workout_log_sheet.dart': ['own'],
  'train/widgets/move_day_sheet.dart': ['class _MoveDaySheetState'],
  // Closing it starts the workout, so a close button would too.
  'train/widgets/readiness_sheet.dart': ['asks'],
  'train/widgets/swap_confirm_sheet.dart': ['own'],
  'train/widgets/swap_picker_sheet.dart': ['class _Sheet'],
  'train/widgets/week_selector.dart': [
    'class HoldWeekSheet@train/widgets/hold_chip_group.dart'
  ],
  'train/widgets/workout_receipt_sheet.dart': [
    'class _WorkoutReceiptSheetState'
  ],
  '../shared/widgets/exercise_plate/exercise_plate_sheet.dart': [
    'class ExercisePlateSheet'
  ],
  '../shared/widgets/paywall_sheet.dart': ['class _PaywallSheetState'],
  '../shared/widgets/paywall_sheet_phase_variant.dart': [
    'class _PaywallSheetPhaseBody'
  ],
  '../shared/widgets/workout_time_sheet.dart': ['call'],
};

/// The bar drawn by a part of a sheet that no opener names.
const _parts = <String>[
  '../shared/widgets/paywall_play_body.dart',
  '../shared/widgets/paywall_unavailable_body.dart',
];

final _bar = RegExp(r'\bSheet(Frame|TopBar|BarHeader)\(');

/// The index of the bracket closing the one at [open] (strings, comments and
/// `${}` skipped).
int _close(String s, int open) {
  var depth = 0;
  for (var k = open; k < s.length; k++) {
    if (s.startsWith('//', k)) {
      k = s.indexOf('\n', k);
      continue;
    }
    final c = s[k];
    if (c == "'" || c == '"') {
      for (k++; s[k] != c; k++) {
        if (s.startsWith(r'${', k)) {
          k = _close(s, k + 1);
        } else if (s[k] == r'\') {
          k++;
        }
      }
    } else if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      if (--depth == 0) return k;
    }
  }
  throw StateError('unbalanced');
}

String _path(String key) => key.startsWith('../')
    ? 'lib/${key.substring(3)}'
    : 'lib/features/$key';

String _body(String file, String marker) {
  final s = File(file).readAsStringSync();
  final at = s.indexOf(RegExp('${RegExp.escape(marker)}(?![A-Za-z0-9_])'));
  expect(at, isNonNegative, reason: '$file has no $marker');
  final brace = RegExp(r'\{\s*\n').firstMatch(s.substring(at))!.start + at;
  return s.substring(at, _close(s, brace));
}

/// The shared opener itself; its sheets are classed where they are opened.
bool _isOpener(String path) =>
    path.replaceAll(r'\', '/') == 'lib/shared/widgets/wardroom/ward_sheet.dart';

/// An argument of the call itself, not of a widget inside it.
String? _ownArgument(String call, String name) {
  final code = blankStringsAndComments(call);
  return argumentsAt(code, callsOf(['showWardSheet'], code).first)[name];
}

/// Whether an opener may grow past 9/16 of the screen: said in the call, and
/// for `showWardSheet` said only to refuse it.
bool _isTall(String call) {
  if (!call.startsWith('showWardSheet')) {
    return call.contains('isScrollControlled: true');
  }
  final said = _ownArgument(call, 'tall');
  expect(said, anyOf(isNull, 'false', 'true'),
      reason: 'write tall: as true or false, so this list can read it:\n$call');
  return said != 'false';
}

Map<String, List<String>> _calls() {
  final found = <String, List<String>>{};
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart') || _isOpener(f.path)) continue;
    final s = f.readAsStringSync();
    for (final m in RegExp(r'\bshow(?:ModalBottom|Ward)Sheet(<\(\{[^}]*\}\)>|<[^(]*)?\(')
        .allMatches(s)) {
      final lineStart = s.lastIndexOf('\n', m.start) + 1;
      if (s.substring(lineStart, m.start).contains('//')) continue;
      final path = f.path.replaceAll(r'\', '/');
      final key = path.startsWith('lib/features/')
          ? path.substring('lib/features/'.length)
          : '../${path.substring('lib/'.length)}';
      found
          .putIfAbsent(key, () => [])
          .add(s.substring(m.start, _close(s, m.end - 1) + 1));
    }
  }
  return found;
}

void main() {
  test('tall is read from the opener, not from what it opens', () {
    expect(_isTall('showWardSheet(c, builder: (_) => X(tall: false))'), isTrue);
    expect(_isTall('showWardSheet<int>(c, tall: false, builder: b)'), isFalse);
    expect(() => _isTall('showWardSheet(c, tall: short, builder: b)'),
        throwsA(isA<TestFailure>()));
  });

  test('every sheet opener is classed', () {
    expect({
      for (final e in _calls().entries) e.key: e.value.length,
    }, {
      for (final e in _rows.entries) e.key: e.value.length,
    });
  });

  test('every sheet classed with the bar draws it', () {
    final calls = _calls();
    for (final e in _rows.entries) {
      for (var i = 0; i < e.value.length; i++) {
        final row = e.value[i];
        if (row == 'own' || row == 'menu' || row == 'asks') continue;
        final String source;
        if (row == 'call') {
          source = calls[e.key]![i];
        } else {
          final parts = row.split('@');
          source = _body(
              parts.length > 1 ? _path(parts[1]) : _path(e.key), parts[0]);
        }
        expect(source, matches(_bar), reason: '${e.key} $row');
      }
    }
    for (final part in _parts) {
      expect(File(_path(part)).readAsStringSync(), matches(_bar), reason: part);
    }
  });

  test('only the listed sheets stay under the 9/16 cap', () {
    // Every other opener is scroll-controlled: dropping that would squeeze
    // the sheet back under the cap without any other test failing.
    const capped = {
      'ai_coach/screens/ai_coach/media_picker.dart#0',
      'home/widgets/streak_explainer_sheet.dart#0',
      'nutrition/screens/nutrition_screen.dart#0',
      'nutrition/screens/nutrition_screen.dart#1',
      'nutrition/widgets/saved_meals_section.dart#0',
      'nutrition/widgets/scan_meal_section.dart#0',
      'profile/screens/profile/pace_detail_sheet.dart#0',
      'profile/screens/progress_comparison_screen.dart#0',
      'profile/screens/progress_photos_screen.dart#0',
      'profile/screens/progress_photos_screen.dart#1',
      'profile/services/photo_check_in_flow.dart#0',
      'profile/widgets/badges_grid.dart#0',
      'profile/widgets/profile_identity.dart#0',
      'profile/widgets/proposal_card.dart#0',
      'train/screens/phase_roadmap_screen.dart#0',
      '../shared/widgets/workout_time_sheet.dart#0',
    };
    expect({
      for (final e in _calls().entries)
        for (var i = 0; i < e.value.length; i++)
          if (!_isTall(e.value[i])) '${e.key}#$i',
    }, capped);
  });

  // Ways out that no sheet opener shows: presence only.
  test('invite friends while loading, and the photo viewer, keep one', () {
    final invite = File(
            'lib/features/profile/screens/invite_friends_sheet.dart')
        .readAsStringSync();
    final loading = invite.substring(invite.indexOf('child: _loading'));
    expect(loading.substring(0, loading.indexOf('CircularProgressIndicator')),
        contains('SheetTopBar()'));
    final viewer = _body('lib/features/profile/widgets/profile_identity.dart',
        'void _openFullScreen');
    expect(viewer, contains("tooltip: 'Close'"));
    expect(viewer, contains('maybePop()'));
  });

  test('a sheet that can fill the screen starts below the status bar', () {
    // showWardSheet does it for every tall sheet: ward_sheet_test.dart.
    for (final e in _calls().entries) {
      for (final call in e.value) {
        if (call.contains('isScrollControlled: true')) {
          expect(call, contains('useSafeArea: true'), reason: e.key);
        }
      }
    }
  });
}
