// AS6e-1d (OI-300): the Progress Review as it is drawn, from what
// `reviewViewOf` decided. It decides nothing itself. Plan
// docs/plans/athlete-state-as6e1b-review-app.md, sections 4 and 5.

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../services/captains_log.dart';
import '../../services/progress_review_answer.dart';
import '../../services/progress_review_findings.dart' show ReviewPart;
import '../../services/progress_review_text.dart';
import '../../services/progress_review_view.dart';
import 'review_doc_view.dart';

class ProgressReviewBody extends StatelessWidget {
  const ProgressReviewBody({
    super.key,
    required this.view,
    required this.preparing,
    required this.period,
    required this.profileGap,
    required this.log,
    required this.metric,
    required this.todayKey,
    required this.onAsk,
    required this.onOpen,
    required this.onRetryLog,
    required this.onOpenLog,
    required this.onOpenAll,
    required this.onEditProfile,
  });

  final ReviewView view;

  /// A tap on the button waits for the photo list.
  final bool preparing;

  /// The period the server named; null before it did.
  final String? period;
  final bool profileGap;
  final CaptainsLog? log;
  final bool metric;
  final String todayKey;
  final VoidCallback onAsk, onOpen, onRetryLog, onOpenLog, onOpenAll;
  final VoidCallback onEditProfile;

  @override
  Widget build(BuildContext context) {
    final review = view.review;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...switch (view.stage) {
          ReviewStage.waiting => [reviewSay(ProgressReviewCopy.waiting)],
          ReviewStage.failed => _logFailed(),
          ReviewStage.problem => [
              // Spoken: after "writing" it stands where the button was.
              Semantics(
                  liveRegion: true, child: reviewSay(_problemLine(view.problem!))),
              if (view.problem == ReviewProblem.unreachable)
                _button('open', ProgressReviewCopy.tryAgain, onOpen),
            ],
          ReviewStage.checking => [const ReviewChecking()],
          ReviewStage.parts => _parts(),
          ReviewStage.done => [
              _doc(review!),
              ..._all(),
              reviewSay(_doneLine(review)),
            ],
          ReviewStage.older => [
              _doc(review!),
              ..._all(),
              reviewSay(ProgressReviewCopy.older),
              ..._parts(),
            ],
          ReviewStage.passing => [
              _doc(review!),
              if (!view.reduced) reviewSay(ProgressReviewCopy.notSaved),
              ..._ask(),
            ],
        },
        if (view.reduced) ..._reducedLines(),
        if (review != null)
          reviewSay(ProgressReviewCopy.standing, key: 'standing', small: true),
      ],
    );
  }

  String _doneLine(ReviewDoc review) {
    final p = period;
    return p == null || p == kFreeReviewPeriod
        ? ProgressReviewCopy.freeDone
        : ProgressReviewCopy.proNext(reviewNextFrom(p));
  }

  static String _problemLine(ReviewProblem p) => switch (p) {
        ReviewProblem.unreachable => ProgressReviewCopy.unreachable,
        ReviewProblem.refused => ProgressReviewCopy.refused,
        ReviewProblem.update => ProgressReviewCopy.update,
        ReviewProblem.signIn => ProgressReviewCopy.signIn,
        ReviewProblem.paused => ProgressReviewCopy.paused,
      };

  List<Widget> _logFailed() => [
        reviewSay(ProgressReviewCopy.failed),
        _button('retry_log', ProgressReviewCopy.tryAgain, onRetryLog),
      ];

  Widget _doc(ReviewDoc doc) =>
      ReviewDocView(doc: doc, metric: metric, todayKey: todayKey);

  List<Widget> _all() => [
        if (view.several) _button('all', ProgressReviewCopy.all, onOpenAll),
      ];

  /// The button that writes a review, or what stands in its place.
  List<Widget> _ask() => view.partFailed
      ? _logFailed()
      : [
          if (view.canAsk)
            // A screen reader says it when the button turns to "writing".
            Semantics(
              container: true,
              liveRegion: view.busy || preparing,
              child: _button(
                  'ask',
                  preparing
                      ? ProgressReviewCopy.preparing
                      : view.busy
                          ? ProgressReviewCopy.writing
                          : ProgressReviewCopy.write,
                  onAsk,
                  variant: WardButtonVariant.primary),
            ),
        ];

  List<Widget> _parts() => [
        if (view.reduced)
          reviewSay(ProgressReviewCopy.reducedIntro)
        else if (view.canAsk)
          reviewSay(ProgressReviewCopy.readyOf(view.ready.length, view.parts.length))
        else if (!view.partFailed)
          reviewSay(ProgressReviewCopy.bar),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: WardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                reviewHeading(ProgressReviewCopy.partsTitle),
                for (final part in ReviewPart.values)
                  if (view.parts.contains(part)) _part(part),
              ],
            ),
          ),
        ),
        ..._ask(),
        _button('open_log', ProgressReviewCopy.openLog, onOpenLog),
      ];

  Widget _part(ReviewPart part) {
    final ready = view.ready.contains(part);
    final needs = ready ? null : reviewPartNeeds(part, log);
    return MergeSemantics(
      key: Key('review_part_${part.name}'),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(reviewPartName(part),
                    style: AppTypography.titleS
                        .copyWith(color: AppColors.textPrimary)),
                if (ready)
                  const WardChip(
                      label: ProgressReviewCopy.ready, tone: WardChipTone.gold),
              ],
            ),
            if (needs != null)
              Text(needs,
                  style: AppTypography.bodyM
                      .copyWith(color: AppColors.textDim, height: 1.4)),
          ],
        ),
      ),
    );
  }

  List<Widget> _reducedLines() => [
        reviewSay(ProgressReviewCopy.reduced, key: 'reduced'),
        if (profileGap) ...[
          reviewSay(ProgressReviewCopy.profileGap),
          _button('edit_profile', ProgressReviewCopy.editProfile, onEditProfile),
        ],
      ];

  Widget _button(String key, String label, VoidCallback onPressed,
          {WardButtonVariant variant = WardButtonVariant.outline}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: WardButton(
            key: Key('review_$key'),
            label: label,
            variant: variant,
            onPressed: (view.busy || preparing) && key != 'open_log'
                ? null
                : onPressed,
          ),
        ),
      );
}
