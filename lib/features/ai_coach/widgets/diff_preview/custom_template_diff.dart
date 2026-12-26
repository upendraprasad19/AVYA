import 'package:flutter/material.dart';
import '../../../../core/theme/colors.dart';
import '../../models/tool_intent.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart'
    show plannedRepsText, plannedTypeAndReps;
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

/// Diff preview for a `create_custom_template` intent (Phase D.6).
///
/// Renders a gold-bordered header card with the template name, optional
/// description, totals (days × exercises), and any suggested weekday
/// assignments. Each day below is a collapsible `ExpansionTile` — the first
/// day expands by default for instant scan, subsequent days collapse to keep
/// the bottom sheet readable when the AI proposes a 5- or 6-day split.
///
/// Pure presentation, no async: the intent payload carries the full template
/// structure (name + days[] with per-exercise rows). Only what an exercise is
/// logged by is asked (`WorkoutRepository.templateExerciseTypeOf`, the answer
/// the save will take), so a hold shows the seconds that will be stored and not
/// the reps sent beside them (OI-759). Asked once for a card and only for an
/// exercise sent with seconds: each answer walks the whole library.
class CustomTemplateDiff extends StatefulWidget {
  final ToolIntent intent;
  const CustomTemplateDiff({super.key, required this.intent});

  @override
  State<CustomTemplateDiff> createState() => _CustomTemplateDiffState();
}

class _CustomTemplateDiffState extends State<CustomTemplateDiff> {
  ToolIntent get intent => widget.intent;

  /// The type of each exercise that was sent with seconds.
  late Map<(String?, String?), String?> _types = _typesOf(intent);

  @override
  void didUpdateWidget(CustomTemplateDiff old) {
    super.didUpdateWidget(old);
    if (!identical(old.intent, intent)) _types = _typesOf(intent);
  }

  static (String?, String?) _keyOf(Map ex) =>
      (ex['exerciseId']?.toString(), ex['exerciseName']?.toString());

  static Map<(String?, String?), String?> _typesOf(ToolIntent intent) {
    final types = <(String?, String?), String?>{};
    for (final day in ((intent.payload['days'] as List?) ?? const []).whereType<Map>()) {
      for (final ex in ((day['exercises'] as List?) ?? const []).whereType<Map>()) {
        final seconds = ex['durationSeconds'];
        // Only these are said another way for another type.
        final timed = seconds is num && seconds > 0;
        final reps = '${ex['reps'] ?? ''}'.toLowerCase();
        if (!timed && !reps.contains('km') && reps.contains(RegExp('[a-z]'))) continue;
        types.putIfAbsent(
            _keyOf(ex),
            () => WorkoutRepository.templateExerciseTypeOf(
                Map<String, dynamic>.from(ex)));
      }
    }
    return types;
  }

  @override
  Widget build(BuildContext context) {
    final p = intent.payload;
    final name = p['name'] as String? ?? 'Custom Template';
    final description = p['description'] as String?;
    final days = ((p['days'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final assignedDays = ((p['assigned_days'] as List?) ?? const [])
        .whereType<num>()
        .map((n) => n.toInt())
        .where((n) => n >= 1 && n <= 7)
        .toList();

    if (days.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Empty template — no days to save.',
          style: AppTypography.bodyM.copyWith(color: AppColors.red),
        ),
      );
    }

    final totalExercises = days.fold<int>(
      0,
      (s, d) => s + ((d['exercises'] as List?)?.length ?? 0),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header card — gold accent so the "new template" intent reads as
        // important without competing with destructive-class red.
        Container(
          padding: const EdgeInsets.all(14),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppColors.proGold.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.proGold.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: AppTypography.body.copyWith(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
              ),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  description,
                  style: AppTypography.bodySm.copyWith(color: AppColors.textSecondary),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                '${countLabel(days.length, 'day')} \u2022 '
                '${countLabel(totalExercises, 'exercise')} total',
                style: AppTypography.body.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.proGold),
              ),
              if (assignedDays.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Suggested weekdays: ${_formatAssignedDays(assignedDays)}',
                  style: AppTypography.body.copyWith(fontSize: 11, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                'Saved to your templates library — not auto-scheduled. Each exercise is '
                'matched to your library when it is saved.',
                style: AppTypography.body.copyWith(fontSize: 10, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        // Each day collapsible.
        ...days.asMap().entries.map(
              (e) => _DayExpansionTile(
                index: e.key,
                day: e.value,
                typeOf: (ex) => _types[_keyOf(ex)],
                initiallyExpanded: e.key == 0,
              ),
            ),
      ],
    );
  }

  static String _formatAssignedDays(List<int> days) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days.map((d) => names[d - 1]).join(', ');
  }
}

/// One day's collapsible card. Extracted to its own widget so each tile gets
/// a clean Theme override (transparent divider) without relying on
/// `Theme.of(context)` from a parent's build closure.
class _DayExpansionTile extends StatelessWidget {
  final int index;
  final Map<String, dynamic> day;
  final String? Function(Map ex) typeOf;
  final bool initiallyExpanded;

  const _DayExpansionTile({
    required this.index,
    required this.day,
    required this.typeOf,
    required this.initiallyExpanded,
  });

  @override
  Widget build(BuildContext context) {
    final dayName = (day['dayName'] as String?) ?? 'Day ${index + 1}';
    final exercises = ((day['exercises'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.input,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          initiallyExpanded: initiallyExpanded,
          title: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'DAY ${index + 1}',
                  style: AppTypography.body.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.accent),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dayName,
                  style: AppTypography.body.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
              Text(
                '${exercises.length} ex',
                style: AppTypography.body.copyWith(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
          ),
          children: exercises.map(_buildExerciseRow).toList(),
        ),
      ),
    );
  }

  Widget _buildExerciseRow(Map<String, dynamic> ex) {
    final name = (ex['exerciseName'] ?? ex['exercise_name'] ?? 'Exercise')
        .toString();
    final sets = ex['sets']?.toString() ?? '?';
    final reps = ex['reps']?.toString();
    final duration = (ex['durationSeconds'] as num?)?.toInt();
    final rest = (ex['restSeconds'] as num?)?.toInt();

    final planned = plannedTypeAndReps(
      type: typeOf(ex),
      reps: reps ?? '',
      seconds: duration,
    );
    final isTime = (duration ?? 0) > 0 &&
        (planned.type == 'timed' || planned.type == 'cardio');
    final volumeLabel = isTime
        ? '$sets \u00d7 ${planned.reps}${planned.type == 'cardio' ? ' min' : 's'}'
        : (planned.reps.isNotEmpty
            ? '$sets \u00d7 ${plannedRepsText(planned.type, planned.reps)}'
            : countLabel(sets, 'set'));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 5),
            width: 4,
            height: 4,
            decoration: const BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: AppTypography.bodySm.copyWith(color: AppColors.textPrimary, height: 1.3),
                children: [
                  TextSpan(
                    text: name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: '  $volumeLabel',
                    style: AppTypography.body.copyWith(fontSize: 11, color: AppColors.textSecondary),
                  ),
                  if (rest != null)
                    TextSpan(
                      text: '  \u2022 ${rest}s rest',
                      style: AppTypography.body.copyWith(fontSize: 10, color: AppColors.textSecondary),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
