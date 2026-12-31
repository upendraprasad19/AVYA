import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../providers/leaving_facts_provider.dart';
import '../services/leaving_words.dart';

/// The end of Profile: "Leaving the service?". "Delete account" stands under the
/// heading while it is closed too, so nobody has to look for it.
class LeavingSection extends StatelessWidget {
  const LeavingSection(
      {super.key, required this.onNotifications, required this.onDelete});

  final VoidCallback onNotifications;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        iconColor: AppColors.textMute,
        collapsedIconColor: AppColors.textMute,
        title: Text(WardroomCopy.leavingHeading, style: AppTypography.h3),
        subtitle: Text(
          WardroomCopy.leavingDelete,
          style: AppTypography.body
              .copyWith(fontSize: 13, color: AppColors.textMute),
        ),
        children: [
          _Farewell(onNotifications: onNotifications, onDelete: onDelete),
        ],
      );
}

/// Built only while the section is open, and with it what it asks for.
class _Farewell extends ConsumerWidget {
  const _Farewell({required this.onNotifications, required this.onDelete});

  final VoidCallback onNotifications;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words = leavingWords(ref.watch(leavingFactsProvider),
        bodyTalk: ref.watch(leavingBodyTalkProvider));
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(words.title, style: AppTypography.h3.copyWith(fontSize: 19)),
          const SizedBox(height: 6),
          Text(words.body,
              style: AppTypography.body
                  .copyWith(color: AppColors.textDim, height: 1.5)),
          const SizedBox(height: 12),
          _Row(
            title: WardroomCopy.leavingAlerts,
            subtitle: WardroomCopy.leavingAlertsHint,
            onTap: onNotifications,
          ),
          _Row(
            title: WardroomCopy.leavingDelete,
            subtitle: WardroomCopy.leavingDeleteHint,
            color: AppColors.bad,
            onTap: () {
              // This section keeps the facts alive while a workout is finished
              // on another tab: the page must name today's record.
              ref.invalidate(leavingFactsProvider);
              onDelete();
            },
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.color = AppColors.textPrimary,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.line2))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: AppTypography.body.copyWith(
                              color: color, fontWeight: FontWeight.w600)),
                      Text(subtitle,
                          style: AppTypography.body.copyWith(
                              fontSize: 13, color: AppColors.textMute)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right,
                    size: 20, color: AppColors.textMute),
              ],
            ),
          ),
        ),
      );
}
