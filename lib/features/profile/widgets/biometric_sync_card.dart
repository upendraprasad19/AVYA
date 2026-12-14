import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/number_input.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// Biometric sync card displaying steps and sleep from Health Connect.
///
/// FREE for all users. Display-only for now — adaptive workouts = Phase 2.
class BiometricSyncCard extends StatelessWidget {
  final int? stepsToday;
  final double? sleepHours;
  final bool isSyncEnabled;
  final VoidCallback onToggleSync;
  final void Function(double hours, String quality)? onLogSleep;

  const BiometricSyncCard({
    super.key,
    this.stepsToday,
    this.sleepHours,
    required this.isSyncEnabled,
    required this.onToggleSync,
    this.onLogSleep,
  });

  @override
  Widget build(BuildContext context) {
    return WardCard(
      variant: WardCardVariant.inset,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              // Status dot
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: isSyncEnabled ? AppColors.ok : AppColors.textMute,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'HEALTH CONNECT',
                      style: AppTypography.mono.copyWith(
                        color: AppColors.textMute,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      kIsWeb
                          ? 'Available in the mobile app'
                          : isSyncEnabled
                              ? 'Google Fit / Health Connect'
                              : 'Tap to enable',
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.textDim,
                      ),
                    ),
                  ],
                ),
              ),
              // Sharp slab CONNECT / SYNCED toggle. On web there is no Health
              // Connect / HealthKit binding (Unit 3 obs 2b) — disable the tap
              // and render a dimmed "APP ONLY" chip so it never dead-ends.
              GestureDetector(
                onTap: kIsWeb ? null : onToggleSync,
                behavior: HitTestBehavior.opaque,
                child: Opacity(
                  opacity: kIsWeb ? 0.4 : 1.0,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      // On web the chip is always the dimmed "APP ONLY" state
                      // (gold-fill + dark text), regardless of a returning
                      // mobile user's isSyncEnabled (B-pass Finding 8).
                      color: (isSyncEnabled && !kIsWeb)
                          ? Colors.transparent
                          : AppColors.accent,
                      border: Border.all(color: AppColors.accent),
                      borderRadius: BorderRadius.circular(AppRadius.sharp),
                    ),
                    child: Text(
                      kIsWeb
                          ? 'APP ONLY'
                          : isSyncEnabled
                              ? 'SYNCED'
                              : 'CONNECT',
                      style: AppTypography.monoXs.copyWith(
                        color: (isSyncEnabled && !kIsWeb)
                            ? AppColors.accent
                            : AppColors.bgDeep,
                        letterSpacing: 2.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          if (isSyncEnabled) ...[
            const SizedBox(height: 14),
            const WardRule(margin: EdgeInsets.zero),
            const SizedBox(height: 14),

            // Stats row
            Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    icon: Icons.directions_walk,
                    iconColor: AppColors.accent,
                    label: 'STEPS TODAY',
                    value: stepsToday != null
                        ? _formatNumber(stepsToday!)
                        : '--',
                  ),
                ),
                Container(
                  width: 1,
                  height: 40,
                  color: AppColors.line2,
                ),
                // Sleep (with manual entry pencil)
                Expanded(
                  child: GestureDetector(
                    onTap: () => _showSleepSheet(context),
                    child: _MetricTile(
                      icon: Icons.bedtime_outlined,
                      iconColor: AppColors.info,
                      label: 'SLEEP',
                      value: sleepHours != null
                          ? '${sleepHours!.toStringAsFixed(1)}h'
                          : '--',
                      trailing: const Icon(Icons.edit,
                          size: 12, color: AppColors.textMute),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _formatNumber(int n) {
    if (n >= 1000) {
      return '${(n / 1000).toStringAsFixed(1)}k';
    }
    return n.toString();
  }

  void _showSleepSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      builder: (_) => ManualSleepSheet(
        initialHours: sleepHours,
        onSave: onLogSleep,
      ),
    );
  }
}

/// The hours a sleep text states, or null when Save must stay disabled: no
/// number, or outside 0 < h <= 24 (number-field 3b, diagnose 8b2e6d; a comma
/// reads as a dot).
double? manualSleepHoursOf(String text) {
  final h = parseNumberInput(text);
  if (h == null || h <= 0 || h > 24) return null;
  return h;
}

/// Bottom sheet for manual sleep entry. Public for its tests only.
@visibleForTesting
class ManualSleepSheet extends StatefulWidget {
  final double? initialHours;
  final void Function(double hours, String quality)? onSave;

  const ManualSleepSheet({super.key, this.initialHours, this.onSave});

  @override
  State<ManualSleepSheet> createState() => _ManualSleepSheetState();
}

class _ManualSleepSheetState extends State<ManualSleepSheet> {
  late TextEditingController _hoursController;
  String _quality = 'Good';
  static const _qualities = ['Poor', 'Fair', 'Good', 'Excellent'];

  @override
  void initState() {
    super.initState();
    _hoursController = TextEditingController(
      text: widget.initialHours?.toStringAsFixed(1) ?? '',
    );
  }

  @override
  void dispose() {
    _hoursController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hours = manualSleepHoursOf(_hoursController.text);
    // The range line warns only for a typed value that is not a valid number
    // of hours; an empty field disables Save without a warning.
    final warn = hours == null && _hoursController.text.trim().isNotEmpty;
    return Padding(
      padding:
          EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.line2,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'LOG SLEEP',
            style: AppTypography.mono.copyWith(
              color: AppColors.textMute,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Log Sleep',
            style: AppTypography.h2,
          ),
          const SizedBox(height: 14),

          // Duration
          Text(
            'Duration (hours)',
            style: AppTypography.bodySm.copyWith(
              color: AppColors.textDim,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          // number-field 3b: the shared field (2 whole digits, 1 decimal; a
          // comma reads as a dot). The range line is a helper (the hint shows
          // only while the field is empty, so it cannot carry the warning).
          WardNumberInput(
            fieldKey: const ValueKey('manual_sleep_hours'),
            controller: _hoursController,
            maxIntDigits: 2,
            maxDecimals: 1,
            last: true,
            onChanged: (_) => setState(() {}),
            style: AppTypography.body
                .copyWith(fontSize: 16, color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: 'e.g. 7.5',
              hintStyle: AppTypography.body.copyWith(color: AppColors.textDim),
              helperText: '0 to 24 hours',
              helperStyle: AppTypography.bodySm.copyWith(
                  color: warn ? AppColors.warn : AppColors.textDim),
              filled: true,
              fillColor: AppColors.bgRaise,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
                borderSide: const BorderSide(color: AppColors.line2),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
                borderSide: const BorderSide(color: AppColors.line2),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
          const SizedBox(height: 14),

          // Quality
          Text(
            'Quality',
            style: AppTypography.bodySm.copyWith(
              color: AppColors.textDim,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: _qualities.map((q) {
              final isActive = _quality == q;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: q != _qualities.last ? 6 : 0),
                  child: GestureDetector(
                    onTap: () => setState(() => _quality = q),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: isActive ? AppColors.info : AppColors.bgRaise,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        border: Border.all(
                          color: isActive ? AppColors.info : AppColors.line2,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          q,
                          style: AppTypography.bodySm.copyWith(
                            fontWeight: FontWeight.w700,
                            color: isActive
                                ? AppColors.bgDeep
                                : AppColors.textDim,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),

          // Save button — sharp 2-px gold slab
          // Disabled (not a silent no-op) while the hours are missing or out
          // of range.
          WardButton(
            key: const ValueKey('manual_sleep_save'),
            label: 'Save',
            onPressed: hours == null
                ? null
                : () {
                    widget.onSave?.call(hours, _quality.toLowerCase());
                    Navigator.of(context).pop();
                  },
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Widget? trailing;

  const _MetricTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: iconColor, size: 20),
            if (trailing != null) ...[
              const SizedBox(width: 4),
              trailing!,
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: AppTypography.h3.copyWith(
            color: AppColors.textPrimary,
            height: 1,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTypography.monoXs.copyWith(
            color: AppColors.textMute,
            letterSpacing: 2,
          ),
        ),
      ],
    );
  }
}
