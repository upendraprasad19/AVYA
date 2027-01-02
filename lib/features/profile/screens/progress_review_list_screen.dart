// AS6e-2a (OI-300): all stored Progress Reviews, opened from the review's own
// screen. Plan docs/plans/athlete-state-as6e2a-review-comparison.md. What it may
// show: `reviewListViewOf`.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/unit_prefs_rule.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/captains_log_provider.dart';
import '../providers/profile_provider.dart' show userProfileProvider;
import '../providers/progress_review_inputs_provider.dart';
import '../providers/progress_review_provider.dart';
import '../services/progress_review_answer.dart';
import '../services/progress_review_view.dart';
import '../widgets/progress_review/review_doc_view.dart';

class ProgressReviewListScreen extends ConsumerStatefulWidget {
  const ProgressReviewListScreen({super.key});

  @override
  ConsumerState<ProgressReviewListScreen> createState() =>
      _ProgressReviewListScreenState();
}

class _ProgressReviewListScreenState
    extends ConsumerState<ProgressReviewListScreen> {
  /// When the review that is open was written; one at a time.
  DateTime? _open;

  @override
  void initState() {
    super.initState();
    // The two photos of a review are looked up in the list on this phone.
    unawaited(ref.read(reviewPhotosProvider)());
  }

  static String _problemLine(ReviewProblem p) => switch (p) {
        ReviewProblem.unreachable => ProgressReviewCopy.listUnreachable,
        ReviewProblem.refused => ProgressReviewCopy.listRefused,
        ReviewProblem.update => ProgressReviewCopy.listUpdate,
        ReviewProblem.signIn => ProgressReviewCopy.listSignIn,
        ReviewProblem.paused => ProgressReviewCopy.paused,
      };

  @override
  Widget build(BuildContext context) {
    final asked = ref.watch(progressReviewListProvider);
    ref.watch(userProfileProvider.select((p) => p[kUnitsSystemKey]));
    final view = reviewListViewOf(
      ref.watch(progressReviewInputsProvider),
      // While it is asked again, the last answer is not shown.
      asked.isLoading ? null : asked.value,
    );
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.header,
        leading: IconButton(
          key: const Key('progress_review_list_back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.go('/profile/captains-log/progress-review'),
        ),
        title: Text(
          ProgressReviewCopy.listTitle,
          style: AppTypography.body.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: switch (view.stage) {
              ReviewListStage.waiting => [reviewSay(ProgressReviewCopy.waiting)],
              ReviewListStage.failed => [
                  reviewSay(ProgressReviewCopy.failed),
                  _tryAgain(() => retryCaptainsLog(ref)),
                ],
              ReviewListStage.reduced => [
                  reviewSay(ProgressReviewCopy.listReduced, key: 'reduced'),
                ],
              ReviewListStage.checking => const [ReviewChecking()],
              ReviewListStage.problem => [
                  Semantics(
                      liveRegion: true,
                      child: reviewSay(_problemLine(view.problem!))),
                  if (view.problem == ReviewProblem.unreachable)
                    _tryAgain(() => ref.invalidate(progressReviewListProvider)),
                ],
              ReviewListStage.list => _rows(view.reviews),
            },
          ),
        ),
      ),
    );
  }

  Widget _tryAgain(VoidCallback onPressed) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: WardButton(
          key: const Key('review_list_try_again'),
          label: ProgressReviewCopy.tryAgain,
          variant: WardButtonVariant.outline,
          onPressed: onPressed,
        ),
      );

  List<Widget> _rows(List<StoredReview> reviews) {
    if (reviews.isEmpty) return [reviewSay(ProgressReviewCopy.listEmpty)];
    final metric = UserRepository.instance.getUnitsMetric();
    return [
      for (final (:at, :doc) in reviews) ...[
        _row(at, open: at == _open),
        if (at == _open)
          doc == null
              ? reviewSay(ProgressReviewCopy.unreadable)
              : ReviewDocView(
                  doc: doc, metric: metric, todayKey: istTodayStr()),
      ],
      reviewSay(ProgressReviewCopy.standing, small: true),
    ];
  }

  Widget _row(DateTime at, {required bool open}) {
    final day = CaptainsLogCopy.dayMonthYear(istDateStr(at));
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: open,
        child: WardCard(
          key: Key('review_row_${at.toUtc().toIso8601String()}'),
          margin: const EdgeInsets.only(bottom: 10),
          onTap: () => setState(() => _open = open ? null : at),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  day,
                  semanticsLabel: ProgressReviewCopy.listRow(day),
                  style: AppTypography.titleS
                      .copyWith(color: AppColors.textPrimary),
                ),
              ),
              Icon(open ? Icons.expand_less : Icons.expand_more,
                  color: AppColors.textDim),
            ],
          ),
        ),
      ),
    );
  }
}
