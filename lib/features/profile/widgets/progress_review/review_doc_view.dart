// AS6e-1d and AS6e-2a (OI-300): one Progress Review as it is drawn, on its own
// screen and in the list of the stored ones.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../services/progress_review_answer.dart';
import '../../services/progress_review_text.dart';
import 'review_sections_view.dart';

class ReviewDocView extends StatelessWidget {
  const ReviewDocView({
    super.key,
    required this.doc,
    required this.metric,
    required this.todayKey,
  });

  final ReviewDoc doc;
  final bool metric;
  final String todayKey;

  @override
  Widget build(BuildContext context) {
    final wins = _texts(doc.wins), watchouts = _texts(doc.watchouts);
    final notes = _texts(doc.notes);
    // The same steps stand in the last section, with their reasons.
    final next = doc.sections.any((s) => s.id == 'next' && s.lines.isNotEmpty)
        ? const <String>[]
        : _texts(doc.next);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A review of a newer server, of which this app can say nothing.
          reviewSay([...wins, ...watchouts, ...notes, ...next].isEmpty
              ? ProgressReviewCopy.unreadable
              : ProgressReviewCopy.written(reviewDayOf(doc, todayKey))),
          if (doc.since case final since?)
            _section('since', reviewSinceTitle(since), _texts(since.lines)),
          _section('wins', ProgressReviewCopy.wins, wins, large: true),
          _section('watchouts', ProgressReviewCopy.watchouts, watchouts,
              large: wins.isEmpty),
          _section('notes', ProgressReviewCopy.notes, notes),
          _section('next', ProgressReviewCopy.next, next),
          ReviewSectionsView(
              sections: doc.sections,
              reduced: doc.reduced,
              textOf: (line) => _texts([line]).firstOrNull),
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
            reviewHeading(title),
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

  @visibleForTesting
  static void debugResetReports() => _unfilled.clear();
}

/// The title of a card.
Widget reviewHeading(String title) => Semantics(
      header: true,
      child: Text(title,
          style: AppTypography.mono
              .copyWith(color: AppColors.accent, letterSpacing: 2)),
    );

/// A line beside the cards.
Widget reviewSay(String text, {String? key, bool small = false}) => Padding(
      key: key == null ? null : Key('review_$key'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: (small ? AppTypography.bodySm : AppTypography.bodyM)
            .copyWith(color: AppColors.textDim, height: 1.4),
      ),
    );

/// Before the server has answered: no part is named (it may not want goal and
/// food talk for this user).
class ReviewChecking extends StatelessWidget {
  const ReviewChecking();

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
