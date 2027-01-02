import 'package:icanbefitter/core/router/tab_reset.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/goal_reached_copy.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/profile/providers/goal_reached_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/screens/photo_then_vs_now_screen.dart';
import 'package:icanbefitter/features/profile/services/goal_reached.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_view.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';

/// The Home slot for the "target reached" card (weight photo timeline, slice
/// 3b; founder decision D14: ONE celebration card with the first and the
/// latest photo when the user reaches the target weight).
///
/// A slot owns its state check: it renders nothing unless
/// [goalReachedProvider] holds a reached target. With two or more progress
/// photos the card shows the first and the latest and a tap opens then vs
/// now; the X dismisses it. Either way it is remembered as seen. Not a modal,
/// no push, no sound, free for everyone.
class GoalReachedSlot extends ConsumerWidget {
  const GoalReachedSlot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reached = ref.watch(goalReachedProvider);
    if (reached == null) return const SizedBox.shrink();
    final photos = ref.watch(photoTimelineProvider);
    final hasPair = photos.length >= 2;
    final weights = GoalReachedCopy.weights(reached.startKg, reached.nowKg);
    final change = _changeLine(reached);
    final notifier = ref.read(goalReachedProvider.notifier);

    final body = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.emoji_events_outlined,
              size: 20, color: AppColors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(GoalReachedCopy.title,
                      style: AppTypography.titleS
                          .copyWith(color: AppColors.textPrimary)),
                  const SizedBox(height: 4),
                  Text(weights,
                      key: const ValueKey('goal-reached-weights'),
                      style: AppTypography.body
                          .copyWith(color: AppColors.accent)),
                  if (change != null) ...[
                    const SizedBox(height: 2),
                    Text(change,
                        key: const ValueKey('goal-reached-change'),
                        style: AppTypography.bodySm
                            .copyWith(color: AppColors.textDim)),
                  ],
                  if (hasPair) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _PhotoTile(
                            key: const ValueKey('goal-reached-photo-first'),
                            photo: photos.first),
                        const SizedBox(width: 8),
                        _PhotoTile(
                            key: const ValueKey('goal-reached-photo-latest'),
                            photo: photos.last),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      key: const ValueKey('goal-reached-card'),
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.33)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              button: hasPair,
              label: [GoalReachedCopy.title, weights, ?change].join('. '),
              hint: hasPair ? GoalReachedCopy.openHint : null,
              child: hasPair
                  ? InkWell(
                      key: const ValueKey('goal-reached-open'),
                      borderRadius: BorderRadius.circular(AppRadius.cardM),
                      onTap: () {
                        // The navigator first: the dismiss removes this card
                        // from the tree on the next frame.
                        final navigator = Navigator.of(context);
                        if (!notifier.dismiss()) return;
                        navigator.push(MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (_) => ViewOnlyRoute(child: const PhotoThenVsNowScreen()),
                        ));
                      },
                      child: body,
                    )
                  : body,
            ),
          ),
          Semantics(
            label: GoalReachedCopy.dismissLabel,
            button: true,
            child: InkWell(
              key: const ValueKey('goal-reached-dismiss'),
              onTap: notifier.dismiss,
              child: const SizedBox(
                width: 44,
                height: 44,
                child:
                    Icon(Icons.close, size: 18, color: AppColors.textSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "−8.4 kg since 12 Oct 2026" (the app's one change rule on the two
  /// printed weights), or null when the start day cannot be read.
  static String? _changeLine(GoalReached reached) {
    final day = parseDayKey(reached.startDayKey);
    if (day == null) return null;
    return ProgressPhotoCopy.viewerChangeSince(
        weightChangeText(reached.nowKg - reached.startKg),
        photoTimelineDateLabel(day));
  }
}

/// One small photo of the card. Loading, missing or undecodable: a plain
/// tile (no RETRY here; the viewer has it).
class _PhotoTile extends ConsumerWidget {
  const _PhotoTile({super.key, required this.photo});

  final PhotoTimelineEntry photo;

  static const double size = 64;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Uint8List? bytes =
        ref.watch(progressPhotoBytesProvider(photo.storagePath)).value;
    const blank = ColoredBox(color: AppColors.input);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: bytes == null
            ? blank
            : Image.memory(
                bytes,
                fit: BoxFit.cover,
                cacheWidth: 192,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => blank,
              ),
      ),
    );
  }
}
