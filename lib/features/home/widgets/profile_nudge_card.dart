import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/profile/providers/profile_completeness_provider.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import 'session_length_question.dart';

/// Slim dismissible card showing the highest-impact missing profile field. The
/// session length is asked in the card itself (web check O14).
/// Positioned between Quick Actions and AI Coach Insight on the home screen.
class ProfileNudgeCard extends ConsumerWidget {
  const ProfileNudgeCard({super.key});

  static const _dismissKey = 'profile_nudge_dismissed_at';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final completeness = ref.watch(profileCompletenessProvider);

    // Don't show if complete
    if (completeness.isComplete) return const SizedBox.shrink();

    // F14: the top-of-home CompletenessNudge owns the <80% band (it hides at
    // >=80%). Below 80% this card stays hidden so the user never sees TWO
    // "finish your profile" cards at once; ProfileNudgeCard covers only the
    // 80–99% "almost done" tail.
    if (completeness.percentage < 80) return const SizedBox.shrink();

    // Don't show if dismissed < 3 days ago
    final dismissedAt = MigratedKey.read<String>(_dismissKey);
    if (dismissedAt != null) {
      final dismissed = DateTime.tryParse(dismissedAt);
      if (dismissed != null && DateTime.now().difference(dismissed).inDays < 3) {
        return const SizedBox.shrink();
      }
    }

    final field = completeness.highestImpactMissing;
    if (field == null) return const SizedBox.shrink();

    void dismiss() {
      MigratedKey.write(_dismissKey, DateTime.now().toIso8601String());
      ref.invalidate(profileCompletenessProvider);
    }

    if (field.key == 'session_duration_minutes') {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        child: WardCard(
          variant: WardCardVariant.inset,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: SessionLengthQuestion(onNotNow: dismiss),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: WardCard(
        variant: WardCardVariant.inset,
        padding: const EdgeInsets.only(left: 14),
        onTap: () => openEditProfile(GoRouter.of(context), field.key),
        child: Row(
          children: [
            Icon(Icons.auto_awesome,
                size: 16, color: AppColors.accent.withValues(alpha: 0.7)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${field.benefit} \u2192',
                style: AppTypography.bodySm.copyWith(
                  color: AppColors.textDim,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // 48 px: a tap beside a small x opened the form.
            IconButton(
              key: const Key('profile_nudge_dismiss'),
              tooltip: 'Not now',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.close, size: 18, color: AppColors.textDim),
              onPressed: dismiss,
            ),
          ],
        ),
      ),
    );
  }
}
