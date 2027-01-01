// B4 (ai-coach-ux-tool-integrity spec 2026-09-18) — light forms for the
// Compass commands that CANNOT be a plain one-line prefill because a
// placeholder ("[exercise]", "[body part]") used to reach the model
// unfilled. Each form composes a COMPLETE sentence, then hands it to the
// composer via onCompose — the model still owns the conversation; only the
// placeholder-class tokens are eliminated.
//
//   injuryForm  — canonical InjuryVocab token picker (the tokens the injury
//                 tools actually normalize against, NOT free text)
//   scheduleForm— day picker + target date → a complete reschedule ask
//   switchForm  — FitnessGoals.selectableTokens picker (enum parity with switchGoal)
//   historyForm — exercise-name field
import 'package:flutter/material.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

import '../../../core/constants/fitness_goals.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/spacing.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/injury_vocab.dart';
import '../../../core/utils/ist_date.dart';
import '../../../shared/widgets/wardroom/ward_button.dart';

import 'compass_tools_sheet.dart';

Future<void> showCompassFormSheet(
  BuildContext context,
  CompassAction action, {
  required ValueChanged<String> onCompose,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.bg,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    useSafeArea: true,
    builder: (_) => CompassFormSheet(action: action, onCompose: onCompose),
  );
}

/// e8f4a3 B-pass P3a — parse an IST calendar-date string (`YYYY-MM-DD`, the
/// scheduleForm destination-chip value) into a UTC-MIDNIGHT DateTime, so
/// `istDateStr` (toUtc + 5:30) round-trips the SAME calendar day on ANY host
/// timezone. `DateTime.tryParse('YYYY-MM-DD')` yields device-LOCAL midnight
/// instead: on a host east of IST (SGT/JPY/AEST) that instant maps to the
/// PREVIOUS IST date, so the composed ask said "reschedule to the PREVIOUS
/// day" while
/// the user tapped TOMORROW (the Test #11.1 double-shift trap). Mirrors
/// tool_dispatcher._utcDateFromIstDateStr's pattern. Returns null on a
/// malformed string. Public (not a State method) so the UTC-midnight
/// contract is pure-level testable.
DateTime? utcDateFromIstDateStr(String dateStr) {
  final parts = dateStr.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime.utc(y, m, d);
}

/// The chat message the compass Switch-goal form sends (Unit 3B, d73: named as the chip shows it, Build / Cut /
/// Maintain; the server tool's description maps the names to the tokens).
String compassSwitchGoalMessage(String goalToken) => 'Switch my goal to ${FitnessGoals.label(goalToken)}';

class CompassFormSheet extends StatefulWidget {
  final CompassAction action;
  final ValueChanged<String> onCompose;

  const CompassFormSheet({
    super.key,
    required this.action,
    required this.onCompose,
  });

  @override
  State<CompassFormSheet> createState() => _CompassFormSheetState();
}

class _CompassFormSheetState extends State<CompassFormSheet> {
  String? _choice;
  DateTime? _targetDate;
  final _textCtrl = TextEditingController();

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  bool get _ready {
    switch (widget.action) {
      case CompassAction.injuryForm:
        return _choice != null;
      case CompassAction.scheduleForm:
        return _choice != null && _targetDate != null;
      case CompassAction.switchForm:
        return _choice != null;
      case CompassAction.historyForm:
        return _textCtrl.text.trim().isNotEmpty;
      case CompassAction.photo:
      case CompassAction.logWorkout:
      case CompassAction.swap:
      case CompassAction.logMeal:
      case CompassAction.prefill:
        return false; // not forms — launcher/prefill actions only
    }
  }

  void _compose() {
    if (!_ready) return;
    final String message;
    switch (widget.action) {
      case CompassAction.injuryForm:
        message = 'Modify my plan — my $_choice hurts';
        break;
      case CompassAction.scheduleForm:
        message = 'Reschedule my $_choice workout to '
            '${istDateStr(_targetDate!)}';
        break;
      case CompassAction.switchForm:
        message = compassSwitchGoalMessage(_choice!);
        break;
      case CompassAction.historyForm:
        message = 'Show my ${_textCtrl.text.trim()} history';
        break;
      default:
        return;
    }
    widget.onCompose(message);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppSpacing.gutter, 0, AppSpacing.gutter,
            18 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTopBar(),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(),
                    const SizedBox(height: 12),
                    _buildFields(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            WardButton(
              label: 'USE THIS',
              onPressed: _ready ? _compose : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final (title, subtitle) = switch (widget.action) {
      CompassAction.injuryForm => (
          'MODIFY FOR INJURY',
          'Pick the body part — the coach adjusts the plan around it.'
        ),
      CompassAction.scheduleForm => (
          'RESCHEDULE A DAY',
          'Which session, and to when?'
        ),
      CompassAction.switchForm => (
          'CHANGE GOAL',
          'Your plan regenerates around the new goal.'
        ),
      CompassAction.historyForm => (
          'EXERCISE HISTORY',
          'Which exercise?'
        ),
      _ => ('COMPASS', null),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: AppTypography.mono.copyWith(
              fontSize: 11,
              letterSpacing: 2,
              fontWeight: FontWeight.w800,
              color: AppColors.accent,
            )),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle,
              style: AppTypography.bodyS.copyWith(color: AppColors.textMute)),
        ],
      ],
    );
  }

  Widget _buildFields() {
    switch (widget.action) {
      case CompassAction.injuryForm:
        return _wrapChips(InjuryVocab.chipTokens
            .where((t) => t != 'none')
            .map((t) => (value: t, label: InjuryVocab.chipLabel(t)))
            .toList());
      case CompassAction.scheduleForm:
        final days = <(String, DateTime)>[];
        final today = nowWall();
        const weekdayNames = [
          'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
          'Sunday',
        ];
        for (var i = 0; i < 7; i++) {
          final d = today.add(Duration(days: i));
          days.add((weekdayNames[d.weekday - 1], d));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _wrapChips(days
                .map((d) => (value: d.$1, label: d.$1))
                .toList(growable: false)),
            const SizedBox(height: 12),
            Text('MOVE IT TO',
                style: AppTypography.bodyS
                    .copyWith(fontSize: 10, color: AppColors.textMute)),
            const SizedBox(height: 6),
            _wrapChips(days
                .map((d) => (
                      value: istDateStr(d.$2),
                      // Review round 1 (e8f4a3) finding 8 — label by the
                      // ACTUAL date, not by the source choice: the chip
                      // for today+1 is TOMORROW. The old `d.$1 == _choice`
                      // mislabeled whichever destination chip matched the
                      // selected SOURCE weekday.
                      label: istDateStr(d.$2) == istDateStr(today
                              .add(const Duration(days: 1)))
                          ? 'TOMORROW'
                          : d.$1
                    ))
                .toList(growable: false))
          ],
        );
      case CompassAction.switchForm:
        // Unit 3B (d69 / d73): the goals a user can choose, named from FitnessGoals
        // (the legacy strength / recompose are stored values only).
        return _wrapChips(FitnessGoals.selectableTokens
            .map((t) => (value: t, label: FitnessGoals.label(t)))
            .toList(growable: false));
      case CompassAction.historyForm:
        return TextField(
          controller: _textCtrl,
          onChanged: (_) => setState(() {}),
          style: AppTypography.body.copyWith(fontSize: 13),
          decoration: InputDecoration(
            hintText: 'e.g. Bench Press',
            hintStyle:
                AppTypography.bodyS.copyWith(color: AppColors.textMute),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.line2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: AppColors.accent),
            ),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _wrapChips(List<({String value, String label})> chips) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: chips.map((c) {
        final selected = _choice == c.value ||
            (widget.action == CompassAction.scheduleForm &&
                _targetDate != null &&
                _targetDate == utcDateFromIstDateStr(c.value));
        return InkWell(
          onTap: () => setState(() {
            if (widget.action == CompassAction.scheduleForm &&
                _isWeekday(c.value)) {
              _choice = c.value;
            } else if (widget.action == CompassAction.scheduleForm) {
              _targetDate = utcDateFromIstDateStr(c.value);
            } else {
              _choice = c.value;
            }
          }),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? AppColors.input : AppColors.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? AppColors.accent : AppColors.line2,
              ),
            ),
            child: Text(
              selected ? '✓ ${c.label}' : c.label,
              style: AppTypography.body.copyWith(
                fontSize: 12,
                color: selected ? AppColors.accent : AppColors.textDim,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  bool _isWeekday(String value) =>
      const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
          .contains(value);
}
