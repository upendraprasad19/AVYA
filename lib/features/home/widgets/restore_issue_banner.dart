import 'dart:async';

import 'package:flutter/material.dart';

import 'package:icanbefitter/core/copy/restore_copy.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/restore_health.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

/// Home says so when the last full reload was not complete, and offers Retry.
/// Renders nothing otherwise. `SyncBanner` speaks about changes going up; this
/// one about data coming down.
class RestoreIssueBanner extends StatelessWidget {
  const RestoreIssueBanner({super.key, this.health, this.ownerUid});

  /// Test seams; null in production.
  final RestoreHealth? health;
  final String? Function()? ownerUid;

  @override
  Widget build(BuildContext context) {
    final source = health ?? RestoreHealth.instance;
    return ValueListenableBuilder<RestoreStatus>(
      valueListenable: source.status,
      builder: (context, status, _) {
        final owner = ownerUid == null ? HiveUserSession.currentOwnerFullId : ownerUid!();
        final line = RestoreCopy.line(status, now: nowWall());
        if (line == null || status.issue?.uid != owner) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.fromLTRB(
              AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 12),
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.cardM),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              const Icon(Icons.cloud_download_outlined, size: 20, color: AppColors.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      line,
                      style: AppTypography.body.copyWith(
                          fontSize: 13, color: AppColors.textDim, height: 1.35),
                    ),
                  ),
                ),
              ),
              if (status.retrying)
                const SizedBox(width: 10, height: 44)
              else
                TextButton(
                  onPressed: () => unawaited(source.retryNow()),
                  style: TextButton.styleFrom(minimumSize: const Size(64, 44)),
                  child: Text(
                    RestoreCopy.retry,
                    style: AppTypography.body.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
