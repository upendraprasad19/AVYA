// AS6e-1d (OI-300): the Progress Review as it is drawn, from what
// `reviewViewOf` decided. It decides nothing itself. Plan
// docs/plans/athlete-state-as6e1b-review-app.md, sections 4 and 5.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../services/captains_log.dart';
import '../../services/progress_review_answer.dart';
import '../../services/progress_review_findings.dart' show ReviewPart;
import '../../services/progress_review_text.dart';
import '../../services/progress_review_view.dart';

class ProgressReviewBody extends StatelessWidget {
  const ProgressReviewBody({
    super.key,
    required this.view,
    required this.period,
    required this.profileGap,
    required this.log,
    required this.metric,
    required this.todayKey,
    required this.onAsk,
    required this.onOpen,
    required this.onRetryLog,
    required this.onOpenLog,
    required this.onEditProfile,
  });

  final ReviewView view;

  /// The period the server named; null before it did.
  final String? period;
  final bool profileGap;
  final CaptainsLog? log;
  final bool metric;
  final String todayKey;
  final VoidCallback onAsk, onOpen, onRetryLog, onOpenLog, onEditProfile;

  @override
  Widget build(BuildContext context) {
    final review = view.review;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...switch (view.stage) {
          ReviewStage.waiting => [_say(ProgressReviewCopy.waiting)],
          ReviewStage.failed => _logFailed(),
          ReviewStage.problem => [
              // Spoken: after "writing" it stands where the button was.
              Semantics(
                  liveRegion: true, child: _say(_problemLine(view.problem!))),
              if (view.problem == ReviewProblem.unreachable)
                _button('open', ProgressReviewCopy.tryAgain, onOpen),
            ],
          ReviewStage.checking => [const _Checking()],
          ReviewStage.parts => _parts(),
          ReviewStage.done => [_doc(review!), _say(_doneLine(review))],
          ReviewStage.older => [
              _doc(review!),
              _say(ProgressReviewCopy.older),
              ..._parts(),
            ],
          ReviewStage.passing => [
              _doc(review!),
              if (!view.reduced) _say(ProgressReviewCopy.notSaved),
              ..._ask(),
            ],
        },
        if (view.reduced) ..._reducedLines(),
        if (review != null)
          _say(ProgressReviewCopy.standing, key: 'standing', small: true),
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
        _say(ProgressReviewCopy.failed),
        _button('retry_log', ProgressReviewCopy.tryAgain, onRetryLog),
      ];

  /// The button that writes a review, or what stands in its place.
  List<Widget> _ask() => view.partFailed
      ? _logFailed()
      : [
          if (view.canAsk)
            // A screen reader says it when the button turns to "writing".
            Semantics(
              container: true,
              liveRegion: view.busy,
              child: _button(
                  'ask',
                  view.busy
                      ? ProgressReviewCopy.writing
                      : ProgressReviewCopy.write,
                  onAsk,
                  variant: WardButtonVariant.primary),
            ),
        ];

  List<Widget> _parts() => [
        if (view.reduced)
          _say(ProgressReviewCopy.reducedIntro)
        else if (view.canAsk)
          _say(ProgressReviewCopy.readyOf(view.ready.length, view.parts.length))
        else if (!view.partFailed)
          _say(ProgressReviewCopy.bar),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: WardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading(ProgressReviewCopy.partsTitle),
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
        _say(ProgressReviewCopy.reduced, key: 'reduced'),
        if (profileGap) ...[
          _say(ProgressReviewCopy.profileGap),
          _button('edit_profile', ProgressReviewCopy.editProfile, onEditProfile),
        ],
      ];

  Widget _doc(ReviewDoc doc) {
    final wins = _texts(doc.wins), watchouts = _texts(doc.watchouts);
    final notes = _texts(doc.notes), next = _texts(doc.next);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A review of a newer server, of which this app can say nothing.
          _say([...wins, ...watchouts, ...notes, ...next].isEmpty
              ? ProgressReviewCopy.unreadable
              : ProgressReviewCopy.written(reviewDayOf(doc, todayKey))),
          _section('wins', ProgressReviewCopy.wins, wins, large: true),
          _section('watchouts', ProgressReviewCopy.watchouts, watchouts,
              large: wins.isEmpty),
          _section('notes', ProgressReviewCopy.notes, notes),
          _section('next', ProgressReviewCopy.next, next),
        ],
      ),
    );
  }

  /// The sentences of [lines] that can be said.
  List<String> _texts(List<ReviewLine> lines) {
    final texts = <String>[];
    for (final line in lines) {
      final text = reviewSentence(line, metric: metric);
      if (text != null) {
        texts.add(text);
      } else if (_unfilled.add(line.code)) {
        // The code alone: no value and no name.
        unawaited(ErrorTelemetry.recordNonFatal(
            StateError('no words for ${line.code}'), StackTrace.current,
            reason: 'progress_review_sentence'));
      }
    }
    return texts;
  }

  /// [large]: the first line is the headline of the review.
  Widget _section(String key, String title, List<String> texts,
      {bool large = false}) {
    if (texts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WardCard(
        key: Key('review_$key'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(title),
            for (final (i, text) in texts.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  text,
                  style: (large && i == 0
                          ? AppTypography.titleM
                          : AppTypography.body)
                      .copyWith(color: AppColors.textPrimary, height: 1.4),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Codes already reported in this run of the app.
  static final Set<String> _unfilled = {};

  Widget _heading(String title) => Semantics(
        header: true,
        child: Text(title,
            style: AppTypography.mono
                .copyWith(color: AppColors.accent, letterSpacing: 2)),
      );

  Widget _say(String text, {String? key, bool small = false}) => Padding(
        key: key == null ? null : Key('review_$key'),
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          text,
          style: (small ? AppTypography.bodySm : AppTypography.bodyM)
              .copyWith(color: AppColors.textDim, height: 1.4),
        ),
      );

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
            onPressed: view.busy && key != 'open_log' ? null : onPressed,
          ),
        ),
      );

  @visibleForTesting
  static void debugResetReports() => _unfilled.clear();
}

/// Before the server has answered: no part is named (it may not want goal and
/// food talk for this user).
class _Checking extends StatelessWidget {
  const _Checking();

  @override
  Widget build(BuildContext context) => Semantics(
        label: ProgressReviewCopy.checking,
        liveRegion: true,
        child: ExcludeSemantics(
          child: Column(
            key: const Key('review_checking'),
            children: [
              for (final height in const [18.0, 120.0, 84.0])
                Container(
                  height: height,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
            ],
          ),
        ),
      );
}
