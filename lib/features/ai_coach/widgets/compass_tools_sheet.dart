// "Give an order": everything the coach can do, behind the + of the composer.
//
// A LAUNCHER (C6/B4, spec 2026-09-18): commands with a form open it (log
// workout, swap, injury, move a day, change goal, history); the others put one
// line in the composer. No PR or target command: both are derived by the app
// (ADR-0012). NO prefill contains a [placeholder] token, so an unfilled
// "[exercise]" can never reach the model. Plain words, no "/SLASH" codes, and
// every label once (founder 2027-01-01).

import 'package:flutter/material.dart';

import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

import 'coach_pro_tag.dart';

/// What tapping a command does. Exported because the AI coach screen's
/// input bar routes on it (structured capture lives there — it needs the
/// composer's WidgetRef for pending intents).
enum CompassAction {
  photo, // the camera or the gallery (PRO), else the PRO sheet
  logWorkout, // B1 — opens the structured log-workout sheet
  swap, // B2 — opens the structured swap sheet
  logMeal, // B3 — conversational prefill (canonical logMealByText writer)
  injuryForm, // B4 — light form (InjuryVocab picker)
  scheduleForm, // B4 — light form (day + date picker)
  switchForm, // B4 — light form (FitnessGoals picker)
  historyForm, // B4 — light form (exercise name)
  prefill, // plain one-line composer prefill
}

/// One command of a family.
class _Cmd {
  final String label;
  final String prefill;
  final CompassAction action;
  const _Cmd(this.label, this.prefill, {this.action = CompassAction.prefill});
}

/// One family of commands.
class _Family {
  final String name;
  final List<_Cmd> commands;
  const _Family(this.name, this.commands);
}

/// The four used most, as large buttons.
const List<(IconData, _Cmd)> _main = [
  (Icons.photo_camera_outlined, _Cmd('Photo', '', action: CompassAction.photo)),
  (
    Icons.restaurant_outlined,
    _Cmd('Log meal', 'Log meal: ', action: CompassAction.logMeal),
  ),
  (
    Icons.fitness_center,
    _Cmd('Log workout', '', action: CompassAction.logWorkout),
  ),
  (Icons.swap_horiz, _Cmd('Swap exercise', '', action: CompassAction.swap)),
];

/// The others, two families beside each other.
const List<(_Family, _Family)> _rows = [
  (
    _Family('Drill', [
      _Cmd('Shorten today', 'Cut today\'s workout to 30 min'),
      _Cmd('Travel workout', 'I\'m travelling — give me a hotel-room workout'),
      _Cmd('Work around an injury', '', action: CompassAction.injuryForm),
    ]),
    _Family('Orders', [
      _Cmd('Move a day', '', action: CompassAction.scheduleForm),
      _Cmd('Change my goal', '', action: CompassAction.switchForm),
      _Cmd('Rebuild this week', 'Regenerate this week\'s plan'),
    ]),
  ),
  (
    _Family('Intel', [
      _Cmd('My progress', 'Show my progress this month'),
      _Cmd('Exercise history', '', action: CompassAction.historyForm),
    ]),
    _Family('Galley', [
      _Cmd('Meal idea', 'Suggest a 600 kcal high-protein meal'),
    ]),
  ),
];

class CompassToolsSheet extends StatelessWidget {
  const CompassToolsSheet({
    super.key,
    required this.onSelect,
    this.isPro = true,
  });

  /// The sheet's name, and what the + says to a screen reader.
  static const String title = 'Give an order';

  /// Caller receives the command's action + prefill. The sheet pops itself
  /// before the callback fires so the caller can immediately act (open a
  /// capture sheet, or prefill + focus the composer).
  final void Function(String prefill, CompassAction action) onSelect;

  /// A free account sees PRO on Photo.
  final bool isPro;

  static Future<void> show(
    BuildContext context, {
    required void Function(String prefill, CompassAction action) onSelect,
    bool isPro = true,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      useSafeArea: true,
      builder: (_) => CompassToolsSheet(onSelect: onSelect, isPro: isPro),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      maxChildSize: 0.85,
      minChildSize: 0.4,
      expand: false,
      builder: (ctx, scrollCtrl) {
        void select(_Cmd cmd) {
          Navigator.of(ctx).pop();
          onSelect(cmd.prefill, cmd.action);
        }

        return CustomScrollView(
          controller: scrollCtrl,
          slivers: [
            const SliverPersistentHeader(
              pinned: true,
              delegate: SheetBarHeader(background: AppColors.card),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: AppTypography.h3),
                    const SizedBox(height: 16),
                    // Four beside each other; with large text two and two,
                    // so no word breaks.
                    LayoutBuilder(
                      builder: (context, box) {
                        final large =
                            MediaQuery.textScalerOf(context).scale(13) > 17;
                        return Wrap(
                          runSpacing: 10,
                          children: [
                            for (final (icon, cmd) in _main)
                              SizedBox(
                                width: box.maxWidth / (large ? 2 : 4),
                                child: _MainButton(
                                  icon: icon,
                                  cmd: cmd,
                                  proTag:
                                      cmd.action == CompassAction.photo &&
                                      !isPro,
                                  onTap: () => select(cmd),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    Container(height: 1, color: AppColors.line2),
                    for (final (left, right) in _rows)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _FamilyBlock(
                                family: left,
                                onSelect: select,
                              ),
                            ),
                            const SizedBox(width: 18),
                            Expanded(
                              child: _FamilyBlock(
                                family: right,
                                onSelect: select,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MainButton extends StatelessWidget {
  const _MainButton({
    required this.icon,
    required this.cmd,
    required this.proTag,
    required this.onTap,
  });

  final IconData icon;
  final _Cmd cmd;
  final bool proTag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.card),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Column(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.accent.withValues(alpha: 0.10),
                    border: Border.all(
                      color: AppColors.accent.withValues(alpha: 0.33),
                    ),
                  ),
                  child: Icon(icon, color: AppColors.accent, size: 25),
                ),
                const SizedBox(height: 7),
                Text(
                  cmd.label,
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(
                    fontSize: 13,
                    height: 1.25,
                  ),
                ),
                if (proTag) ...[
                  const SizedBox(height: 4),
                  // Grey, as plain information, in a build that sells nothing.
                  CoachProTag(width: 36, quiet: !showsUpgradeAffordance()),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FamilyBlock extends StatelessWidget {
  const _FamilyBlock({required this.family, required this.onSelect});

  final _Family family;
  final ValueChanged<_Cmd> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            family.name,
            style: AppTypography.h3.copyWith(
              fontSize: 14,
              height: 1.3,
              color: AppColors.accent,
            ),
          ),
        ),
        for (final cmd in family.commands)
          Semantics(
            button: true,
            child: InkWell(
              onTap: () => onSelect(cmd),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    cmd.label,
                    style: AppTypography.body.copyWith(
                      fontSize: 15,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
