import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// The line that parts two years of the phase roadmap: the year between two
/// thin rules.
class RoadmapYearBand extends StatelessWidget {
  const RoadmapYearBand({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(child: Container(height: 1, color: AppColors.line2)),
          const SizedBox(width: 12),
          Text(
            label,
            style: AppTypography.mono.copyWith(
              fontSize: 10,
              letterSpacing: 2.0,
              color: AppColors.textMute,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Container(height: 1, color: AppColors.line2)),
        ],
      ),
    );
  }
}
