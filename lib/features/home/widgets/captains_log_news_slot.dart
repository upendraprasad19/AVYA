// AS2c (design decision 13). Plan docs/plans/athlete-state-as2c-home-news.md, D3;
// the introduction: docs/plans/athlete-state-as4a2-whats-coming.md, D3.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/captains_log_news_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';

/// Home's "new in your Captain's Log" notice: which entries became known, for
/// the day they did, or once, while the log is still empty, that it is there. No
/// value is printed. A tap opens the log, the X puts it
/// away; either way it does not come back. Not a modal, no push, free.
///
/// Home mounts it only with `enable_captains_log` on. It owns its triggers: its
/// first frame, an app resume, and the restore tick.
class CaptainsLogNewsSlot extends ConsumerStatefulWidget {
  const CaptainsLogNewsSlot({super.key});

  @override
  ConsumerState<CaptainsLogNewsSlot> createState() =>
      _CaptainsLogNewsSlotState();
}

class _CaptainsLogNewsSlotState extends ConsumerState<CaptainsLogNewsSlot> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _check() {
    if (mounted) ref.read(captainsLogNewsProvider.notifier).check();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(restoreCompletedTickProvider, (_, _) => _check());
    final news = ref.watch(captainsLogNewsProvider);
    final kinds = news.kinds;
    if (kinds.isEmpty && !news.intro) return const SizedBox.shrink();
    final notifier = ref.read(captainsLogNewsProvider.notifier);
    final (title, line) = kinds.isEmpty
        ? (CaptainsLogCopy.introTitle, CaptainsLogCopy.introLine)
        : (
            CaptainsLogCopy.newsTitle,
            CaptainsLogCopy.newsLine(
                [for (final k in kinds) captainsLogTitleOf(k)]),
          );
    return Container(
      key: const ValueKey('captains-log-news'),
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
              button: true,
              label: '$title. $line',
              child: InkWell(
                key: const ValueKey('captains-log-news-open'),
                borderRadius: BorderRadius.circular(AppRadius.cardM),
                onTap: () {
                  // The router first: the card leaves the tree.
                  final router = GoRouter.of(context);
                  notifier.markRead();
                  router.go('/profile/captains-log');
                },
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: AppTypography.mono.copyWith(
                                color: AppColors.accent, letterSpacing: 2)),
                        const SizedBox(height: 4),
                        Text(line,
                            style: AppTypography.body
                                .copyWith(color: AppColors.textPrimary)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            label: CaptainsLogCopy.newsDismiss,
            button: true,
            child: InkWell(
              key: const ValueKey('captains-log-news-dismiss'),
              onTap: notifier.markRead,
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
}
