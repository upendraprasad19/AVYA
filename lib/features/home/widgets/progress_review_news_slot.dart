// AS6e-3b (OI-300). Plan docs/plans/athlete-state-as6e3b-review-news.md, D4.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider, restoreGaveUpTickProvider;
import 'package:icanbefitter/features/profile/providers/progress_review_news_provider.dart';

import 'home_notice_card.dart';

/// Home's word that a Progress Review can be written: once for each period, for
/// three days at most. Home mounts it only with `enable_progress_review` on. It
/// owns its triggers: its first frame, an app resume, and the restore tick.
class ProgressReviewNewsSlot extends ConsumerStatefulWidget {
  const ProgressReviewNewsSlot({super.key});

  @override
  ConsumerState<ProgressReviewNewsSlot> createState() =>
      _ProgressReviewNewsSlotState();
}

class _ProgressReviewNewsSlotState
    extends ConsumerState<ProgressReviewNewsSlot> {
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
    if (mounted) ref.read(progressReviewNewsProvider.notifier).check();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(restoreCompletedTickProvider, (_, _) => _check());
    ref.listen(restoreGaveUpTickProvider, (_, _) => _check());
    if (!ref.watch(progressReviewNewsProvider)) return const SizedBox.shrink();
    final notifier = ref.read(progressReviewNewsProvider.notifier);
    return HomeNoticeCard(
      keyPrefix: 'progress-review-news',
      title: ProgressReviewCopy.newsTitle,
      line: ProgressReviewCopy.newsLine,
      onOpen: () {
        // The router first: the card leaves the tree.
        final router = GoRouter.of(context);
        notifier.markRead();
        router.go('/profile/progress-review');
      },
      onDismiss: notifier.markRead,
    );
  }
}
