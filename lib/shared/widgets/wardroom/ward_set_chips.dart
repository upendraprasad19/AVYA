import 'package:flutter/material.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/cardio_format.dart';

/// Per-set bracketed chip Wrap — the single source of truth for "what
/// was logged for this exercise" rendering.
///
/// APK Test #12 / Theme E (extracted from
/// `workout_receipt_card._SetChip` 2026-05-06). Used by:
///   - WorkoutReceiptCard (the shareable artifact)
///   - the exercise preview sheet and the LOGGED IN CHAT card
///   - any future surface that shows a logged exercise's per-set detail
///
/// Per-set logging-type rules (single source of truth):
///   weight_reps         : "20 kg × 10 reps" ("× 10 reps" with no weight)
///   bodyweight_reps     : "× 10 reps"
///   weighted_bodyweight : "+10 kg × 8 reps"
///   timed               : "60 secs"
///   cardio              : "20 min · 5.0 km" ("15s" under a minute)
///   distance            : "40 m · 10.0 kg"
/// Cardio / distance chips go through `cardioDistanceDetail` (OI-389 U7):
/// decimal minutes, metres under 1 km, a reps part when the writer kept reps,
/// zero parts omitted, `—` when nothing is left.
///
/// Single-chip fallback: when [perSetBreakdown] is empty (legacy logs
/// or train-screen aggregate), the [fallbackLabel] is rendered as a
/// single chip — preserves visual continuity even when per-set data is
/// missing.
class WardSetChip {
  final double? weightKg;
  final int? reps;
  final int? durationSeconds;
  final double? distanceKm;

  const WardSetChip({
    this.weightKg,
    this.reps,
    this.durationSeconds,
    this.distanceKm,
  });
}

class WardSetChips extends StatelessWidget {
  const WardSetChips({
    super.key,
    required this.loggingType,
    required this.perSetBreakdown,
    this.fallbackLabel,
  });

  final String loggingType;
  final List<WardSetChip> perSetBreakdown;

  /// Used as the chip text when [perSetBreakdown] is empty (legacy
  /// pre-Test-#6 exlogs, Train aggregate cumulative summary, etc.).
  final String? fallbackLabel;

  @override
  Widget build(BuildContext context) {
    final chips = perSetBreakdown.isNotEmpty
        ? perSetBreakdown.map(_perSetLabel).toList()
        : (fallbackLabel != null ? [fallbackLabel!] : const <String>[]);

    if (chips.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: chips.map((label) => _Chip(label: label)).toList(),
    );
  }

  String _perSetLabel(WardSetChip s) {
    final w = s.weightKg;
    final r = s.reps;
    final d = s.durationSeconds;
    final dist = s.distanceKm;

    String fmtKg(double v) =>
        '${v.toStringAsFixed(v.truncateToDouble() == v ? 0 : 1)} kg';

    switch (loggingType) {
      case 'weight_reps':
        // A set with no weight never reads "0 kg".
        if (w == null || w <= 0) return '× ${countLabel(r ?? 0, 'rep')}';
        return '${fmtKg(w)} × ${countLabel(r ?? 0, 'rep')}';
      case 'bodyweight_reps':
        return '× ${countLabel(r ?? 0, 'rep')}';
      case 'weighted_bodyweight':
        if (w == null || w <= 0) return '× ${countLabel(r ?? 0, 'rep')}';
        return '+${fmtKg(w)} × ${countLabel(r ?? 0, 'rep')}';
      case 'timed':
        return countLabel(d ?? 0, 'sec');
      case 'cardio':
      case 'distance':
        return cardioDistanceDetail(
          loggingType: loggingType,
          sets: 0, // a chip is one set: never a count
          durationSec: d ?? 0,
          km: dist ?? 0,
          reps: r ?? 0,
          weightKg: w ?? 0,
        );
      default:
        return r != null && r > 0 ? countLabel(r, 'rep') : '—';
    }
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.line2, width: 1),
        color: Colors.transparent,
      ),
      child: Text(
        label,
        style: AppTypography.bodyS.copyWith(
          color: AppColors.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
