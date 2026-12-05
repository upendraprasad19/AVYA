import 'dart:async';

import 'package:flutter/material.dart';
import '../../../../core/services/error_telemetry.dart';
import '../../../../core/theme/colors.dart';
import '../../models/tool_intent.dart';
import '../../services/schedule_template_planner.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// Diff preview for a `schedule_template` intent (Phase D.7).
///
/// Reads the request's (date, template) pairs through
/// [scheduleTemplatePairsOf], plans them in [initState]
/// ([ScheduleTemplatePlanner.plan]) and caches both the display rows AND the
/// pairs the dispatcher will write. It caches in EVERY case, also when no
/// date will be written, so APPLY answers with the plan's own
/// `nothingToScheduleText`.
///
/// Renders a gold header card (the template's name, or `N templates`, and
/// how many of the dates will be scheduled), then one row per date: weekday,
/// that date's template, and a badge. A row that will not be written says
/// why: SKIP (DONE), NOT FOUND or PAST.
class ScheduleTemplateDiff extends StatefulWidget {
  final ToolIntent intent;
  const ScheduleTemplateDiff({super.key, required this.intent});

  @override
  State<ScheduleTemplateDiff> createState() => _ScheduleTemplateDiffState();
}

class _ScheduleTemplateDiffState extends State<ScheduleTemplateDiff> {
  ScheduleTemplateResult? _plan;
  String? _error;

  @override
  void initState() {
    super.initState();
    _compute();
  }

  Future<void> _compute() async {
    try {
      final read = scheduleTemplatePairsOf(widget.intent.payload);
      if (read.dropped > 0) {
        unawaited(ErrorTelemetry.logEvent('schedule_template_pairs_dropped',
            message: '${read.dropped} of '
                '${read.dropped + read.pairs.length} entries left out'));
      }

      final result = await ScheduleTemplatePlanner.instance.plan(
        pairs: read.pairs,
        droppedCount: read.dropped,
      );

      ScheduleTemplatePlanner.instance.cache(
        widget.intent.id,
        result.plan,
        result.assignments,
      );

      if (mounted) setState(() => _plan = result.plan);
    } catch (e) {
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent(
          'diff_preview_schedule_template_load_failed',
          message: clipped));
      if (mounted) setState(() => _error = errStr);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Could not compute schedule: $_error',
          style: AppTypography.bodyM.copyWith(color: AppColors.red),
        ),
      );
    }
    if (_plan == null) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final p = _plan!;
    if (p.assignments.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          kScheduleTemplateUnreadable,
          style: AppTypography.bodyM.copyWith(color: AppColors.red),
        ),
      );
    }
    String days(int n) => n == 1 ? '1 day' : '$n days';
    Widget note(String text) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            text,
            style: AppTypography.body.copyWith(fontSize: 11, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header summary card.
        Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppColors.proGold.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.proGold.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.title,
                style: AppTypography.body.copyWith(fontWeight: FontWeight.w800, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                '${p.willScheduleCount} of ${p.assignments.length} '
                'date${p.assignments.length == 1 ? '' : 's'} will be scheduled',
                style: AppTypography.body.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.proGold),
              ),
              if (p.skipCompletedCount > 0)
                note('${p.skipCompletedCount} completed day${p.skipCompletedCount == 1 ? '' : 's'} skipped'),
              if (p.skipMissingCount > 0)
                note('${days(p.skipMissingCount)} left out: the template is no longer in your library'),
              if (p.skipPastCount > 0)
                note('${days(p.skipPastCount)} left out: already passed'),
              if (p.droppedCount > 0)
                note('${p.droppedCount} ${p.droppedCount == 1 ? 'entry was' : 'entries were'} left out '
                    '(not readable, or a date listed twice)'),
            ],
          ),
        ),
        // Per-date assignment rows.
        ...p.assignments.map(_buildAssignmentRow),
      ],
    );
  }

  Widget _buildAssignmentRow(ScheduleTemplateAssignment a) {
    Color color;
    String badge;
    // The badge and the line under the name follow the row's OWN reason: a
    // template that is gone or a day that has passed is not "done".
    String? subtitle;
    if (a.willSkip) {
      color = AppColors.textSecondary;
      switch (a.skipReason) {
        case ScheduleTemplateSkip.templateMissing:
          badge = 'NOT FOUND';
          subtitle = 'this template is no longer in your library';
        case ScheduleTemplateSkip.past:
          badge = 'PAST';
          subtitle = 'this day has passed';
        default:
          badge = 'SKIP (DONE)';
          subtitle = a.currentWorkoutName == null
              ? null
              : 'completed: ${a.currentWorkoutName}';
      }
    } else if (a.willReplace) {
      color = AppColors.proGold;
      badge = 'REPLACES';
    } else {
      color = AppColors.green;
      badge = 'ASSIGN';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              _dayLabel(a.date),
              style: AppTypography.body.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.accent),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.templateName.isEmpty ? 'Template not found' : a.templateName,
                  style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
                if (a.currentWorkoutName != null && a.willReplace)
                  Text(
                    'was: ${a.currentWorkoutName}',
                    style: AppTypography.body.copyWith(fontSize: 10, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
                  )
                else if (subtitle != null)
                  Text(
                    subtitle,
                    style: AppTypography.body.copyWith(fontSize: 10, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              badge,
              style: AppTypography.body.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: color),
            ),
          ),
        ],
      ),
    );
  }

  String _dayLabel(String date) {
    // Every row's date came through scheduleTemplatePairsOf, so it parses;
    // the fallback only keeps a future caller from crashing the preview.
    final d = DateTime.tryParse(date);
    if (d == null) return date;
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${names[d.weekday - 1]} ${d.day}';
  }
}
