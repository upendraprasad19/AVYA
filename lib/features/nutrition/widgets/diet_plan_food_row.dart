import 'package:flutter/material.dart';

import '../../../core/copy/proposal_copy.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';

/// One food of a meal on the Diet Plan screen: name, amount and macros,
/// calories, and the swap button ([onSwap] null: a food without alternatives).
/// [usual]: a star says it matches a food the user often eats (OI-783).
class DietPlanFoodRow extends StatelessWidget {
  const DietPlanFoodRow({
    super.key,
    required this.name,
    required this.detail,
    required this.calories,
    required this.usual,
    required this.onSwap,
  });

  final String name;
  final String detail;
  final int calories;
  final bool usual;
  final VoidCallback? onSwap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          style: AppTypography.body.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                              color: AppColors.textPrimary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (usual) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.star,
                            size: 12,
                            color: AppColors.accent,
                            semanticLabel: ProposalCopy.usualFoodMark),
                      ],
                    ],
                  ),
                  Text(
                    detail,
                    style:
                        AppTypography.monoXs.copyWith(color: AppColors.textDim),
                  ),
                ],
              ),
            ),
            Text(
              '$calories kcal',
              style: AppTypography.bodySm.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.warn),
            ),
            if (onSwap != null) ...[
              const SizedBox(width: 6),
              GestureDetector(
                onTap: onSwap,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: AppColors.input,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Icon(
                    Icons.swap_horiz,
                    size: 12,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
}
