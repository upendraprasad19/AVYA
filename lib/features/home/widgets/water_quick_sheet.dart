import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/water_sizes.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/water_day_line.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

/// The one door of [WaterQuickSheet]: as tall as it needs to be, where a plain
/// modal sheet stops at 9/16 of a small screen.
Future<void> showWaterQuickSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const WaterQuickSheet(),
    );

/// Bottom sheet for quickly adding water intake from the home screen.
///
/// Shows current intake vs personal target (from WaterTargetService).
/// Includes quick-add buttons and an EDIT TARGET affordance.
class WaterQuickSheet extends ConsumerStatefulWidget {
  const WaterQuickSheet({super.key});

  @override
  ConsumerState<WaterQuickSheet> createState() => _WaterQuickSheetState();
}

class _WaterQuickSheetState extends ConsumerState<WaterQuickSheet> {
  String? _addedLabel;

  static const Map<String, IconData> _waterSizeIcons = {
    'small_glass': Icons.local_cafe_outlined,
    'glass': Icons.local_drink_outlined,
    'bottle': Icons.water_drop_outlined,
    'large': Icons.sports_bar_outlined,
  };

  void _addWater(int ml, String label) async {
    await ref.read(waterIntakeProvider.notifier).addWater(ml);
    setState(() => _addedLabel = label);
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _addedLabel = null);
    });
  }

  Future<void> _openEditTarget() async {
    // Capture messenger before the await so it's safe to use after async gap.
    final messenger = ScaffoldMessenger.of(context);
    final result = await showModalBottomSheet<({bool reset, int? newMl})>(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      useSafeArea: true,
      builder: (_) => _EditWaterTargetSheet(
        // Without what today's steps add: an own target counts on every day.
        currentMl: ref.read(waterTargetProvider) -
            ref.read(waterTodayProvider).stepsMl,
        stepsMl: ref.read(waterTodayProvider).stepsMl,
        minMl: WaterTargetService.minimumFor(
            ref.read(userProfileProvider)['gender']?.toString()),
        hasOverride: ref.read(waterNumbersProvider).ownMl != null,
      ),
    );
    if (result == null) return; // sheet dismissed
    if (result.reset) {
      await WaterTargetService.instance.setUserOverride(null);
    } else if (result.newMl != null) {
      await WaterTargetService.instance.setUserOverride(result.newMl);
    }
    if (!mounted) return;
    ref.invalidate(waterNumbersProvider);
    messenger.showSnackBar(SnackBar(
      content: Text('Target updated ✓', style: AppTypography.body),
      backgroundColor: AppColors.ok,
      duration: const Duration(seconds: 1),
    ));
    unawaited(HapticFeedback.lightImpact());
  }

  @override
  Widget build(BuildContext context) {
    final currentMl = ref.watch(waterIntakeProvider);
    final targetMl = ref.watch(waterTargetProvider);
    final progress = (currentMl / targetMl).clamp(0.0, 1.0);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        12,
        AppSpacing.gutter,
        24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.line2,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),

            // Title row — mono caps eyebrow + EDIT TARGET link
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'LOG WATER',
                      style: AppTypography.mono.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 3,
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: _openEditTarget,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                    child: Text(
                      'EDIT TARGET',
                      style: AppTypography.monoXs.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Current progress — Fraunces numeric
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: _formatMl(currentMl),
                    style: AppTypography.h1.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                  TextSpan(
                    text: ' / ${_formatMl(targetMl)} ML',
                    style: AppTypography.monoXs.copyWith(
                      color: AppColors.textMute,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Progress bar — WardBar
            WardBar(
              pct: progress,
              height: 6,
              color: AppColors.info,
            ),
            const WaterDayLine(textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(
              'Hot days, pregnancy and breastfeeding need more.',
              key: const Key('water_need_more_line'),
              textAlign: TextAlign.center,
              style: AppTypography.bodySm.copyWith(color: AppColors.textMute),
            ),
            const SizedBox(height: 10),

            // Feedback text
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _addedLabel != null
                  ? Text(
                      '✓ ADDED $_addedLabel',
                      key: ValueKey(_addedLabel),
                      style: AppTypography.mono.copyWith(
                        color: AppColors.ok,
                        letterSpacing: 2,
                      ),
                    )
                  : const SizedBox(height: 16, key: ValueKey('empty')),
            ),
            const SizedBox(height: 12),

            // Quick-add buttons row — sharp 2-px outline tiles
            Row(
              children: [
                // OI-591: the four named sizes come from the one table the
                // coach's prompt line is ported from (kWaterQuickSizes).
                for (var i = 0; i < kWaterQuickSizes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _WaterButton(
                    label: '${kWaterQuickSizes[i].ml}ML',
                    subtitle: kWaterQuickSizes[i].label,
                    icon: _waterSizeIcons[kWaterQuickSizes[i].key]!,
                    onTap: () => _addWater(
                      kWaterQuickSizes[i].ml,
                      '${kWaterQuickSizes[i].ml}ml',
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _formatMl(int ml) {
    if (ml >= 1000) {
      final thousands = ml ~/ 1000;
      final hundreds = (ml % 1000).toString().padLeft(3, '0');
      return '$thousands,$hundreds';
    }
    return ml.toString();
  }
}

class _WaterButton extends StatelessWidget {
  final String label;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _WaterButton({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            color: AppColors.bgRaise,
            borderRadius: BorderRadius.circular(AppRadius.sharp),
            border: Border.all(color: AppColors.line2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: AppColors.accent),
              const SizedBox(height: 6),
              Text(
                label,
                style: AppTypography.mono.copyWith(
                  color: AppColors.textPrimary,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppTypography.monoXs.copyWith(
                  color: AppColors.textMute,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Edit Water Target Sheet ───────────────────────────────────────
//
// Allows the user to override their computed daily water target.
// From [_EditWaterTargetSheet.minMl] (2500 or 2000 ml) to 5000 ml (ceilingMl).
// Stepping in 100 ml increments via +/- buttons or direct text entry.
// Returns ({reset: true, newMl: null}) to clear override,
//         ({reset: false, newMl: <value>}) to apply a new one.
class _EditWaterTargetSheet extends StatefulWidget {
  const _EditWaterTargetSheet({
    required this.currentMl,
    required this.stepsMl,
    required this.minMl,
    required this.hasOverride,
  });

  final int currentMl;

  /// What today's steps put on top of [currentMl].
  final int stepsMl;

  /// The least the user can set: `WaterTargetService.minimumFor`.
  final int minMl;
  final bool hasOverride;

  @override
  State<_EditWaterTargetSheet> createState() => _EditWaterTargetSheetState();
}

class _EditWaterTargetSheetState extends State<_EditWaterTargetSheet> {
  late int _selectedMl;

  /// The user typed or stepped: a number they came back to is one they chose.
  bool _touched = false;
  late TextEditingController _controller;

  static const _step = 100;

  @override
  void initState() {
    super.initState();
    _selectedMl = widget.currentMl;
    _controller = TextEditingController(text: _selectedMl.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The whole number typed in the field, or null when it holds none.
  int? _typedMl() => parseNumberInput(_controller.text)?.round();

  /// Whether the typed value can be saved: inside the floor..ceiling range.
  bool _typedInRange() {
    final typed = _typedMl();
    return typed != null &&
        typed >= widget.minMl &&
        typed <= WaterTargetService.ceilingMl;
  }

  /// Where the steppers start: the typed value brought into the range, else
  /// the last in-range value (never a stale neighbour of a value typed since).
  int _stepBase() => (_typedMl() ?? _selectedMl)
      .clamp(widget.minMl, WaterTargetService.ceilingMl)
      .toInt();

  void _increment() {
    final next = (_stepBase() + _step)
        .clamp(widget.minMl, WaterTargetService.ceilingMl);
    _setMl(next.toInt());
  }

  void _decrement() {
    final next = (_stepBase() - _step)
        .clamp(widget.minMl, WaterTargetService.ceilingMl);
    _setMl(next.toInt());
  }

  void _setMl(int ml) {
    setState(() {
      _touched = true;
      _selectedMl = ml;
      _controller.text = ml.toString();
      _controller.selection = TextSelection.collapsed(
          offset: _controller.text.length);
    });
  }

  /// Typing is never rewritten (it used to be clamped on every keystroke,
  /// so a "3" became the floor at once and no target could be typed;
  /// diagnose 3f8d1c). The value is followed only while it is in range.
  void _onTextChanged(String value) {
    setState(() {
      _touched = true;
      if (_typedInRange()) _selectedMl = _typedMl()!;
    });
  }

  @override
  Widget build(BuildContext context) {
    final base = _stepBase();
    final atFloor = base <= widget.minMl;
    final atCeiling = base >= WaterTargetService.ceilingMl;
    final canSave = _typedInRange();
    final outOfRange = _controller.text.isNotEmpty && !canSave;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.card,
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter, 0, AppSpacing.gutter, 28),
        // Scrolls on a low phone with the keyboard up.
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTopBar(),
            Flexible(
              child: SingleChildScrollView(child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [

                  // Eyebrow
                  Text(
                    'SET WATER TARGET',
                    style: AppTypography.mono.copyWith(
                      color: AppColors.textMute,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${(widget.minMl / 1000).toStringAsFixed(1)} – '
                    '${(WaterTargetService.ceilingMl / 1000).toStringAsFixed(1)} L range',
                    key: const Key('water_target_range_line'),
                    style: AppTypography.monoXs.copyWith(
                      color: outOfRange ? AppColors.warn : AppColors.textGhost,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Your own target counts every day, training or rest.'
                    '${widget.stepsMl > 0 ? " The ${widget.stepsMl} ml for today's steps are not in it." : ""}',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
                  ),
                  const SizedBox(height: 20),

                  // Stepper row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Decrement
                      _StepButton(
                        icon: Icons.remove,
                        onTap: atFloor ? null : _decrement,
                      ),
                      const SizedBox(width: 16),

                      // Editable numeric input
                      SizedBox(
                        width: 110,
                        child: WardNumberInput(
                          controller: _controller,
                          onChanged: _onTextChanged,
                          maxIntDigits: 4,
                          maxDecimals: 0,
                          last: true,
                          textAlign: TextAlign.center,
                          style: AppTypography.h2.copyWith(
                            color: AppColors.accent,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                vertical: 8, horizontal: 4),
                            filled: true,
                            fillColor: AppColors.input,
                            border: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.sharp),
                              borderSide: BorderSide(
                                  color: AppColors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.sharp),
                              borderSide: BorderSide(
                                  color: AppColors.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.sharp),
                              borderSide: BorderSide(
                                  color: AppColors.accent),
                            ),
                            suffixText: 'ML',
                            suffixStyle: AppTypography.monoXs.copyWith(
                              color: AppColors.textMute,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(width: 16),
                      // Increment
                      _StepButton(
                        icon: Icons.add,
                        onTap: atCeiling ? null : _increment,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // SAVE button. The number the sheet opened with, left alone, is no
                  // new target: stored as one it would stop following the weight
                  // (c8e4f1).
                  WardButton(
                    label: 'SAVE TARGET',
                    variant: WardButtonVariant.primary,
                    onPressed: canSave
                        ? () => Navigator.of(context).pop(
                            _touched ? (reset: false, newMl: _typedMl()!) : null)
                        : null,
                  ),

                  // Reset link — only shown when user has an active override
                  if (widget.hasOverride) ...[
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: () =>
                          Navigator.of(context).pop((reset: true, newMl: null)),
                      child: Text(
                        'Reset to recommended',
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.textDim,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.textGhost,
                        ),
                      ),
                    ),
                  ],
                ],
              )),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: enabled ? AppColors.input : AppColors.bgDeep,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(
            color: enabled
                ? AppColors.accent.withValues(alpha: 0.4)
                : AppColors.border,
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 20,
          color: enabled ? AppColors.accent : AppColors.textGhost,
        ),
      ),
    );
  }
}
