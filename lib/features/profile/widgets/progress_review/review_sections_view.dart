// OI-793 (plan docs/plans/progress-review-six-sections.md, section 4): the six
// sections under a Progress Review. What stands in them was stored with the
// review; only the two photos are looked up on this phone.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../providers/photo_timeline_provider.dart';
import '../../services/progress_photo_bytes.dart';
import '../../services/progress_review_answer.dart';
import '../../services/progress_review_sections.dart';
import '../../services/progress_review_text.dart';
import 'review_doc_view.dart' show reviewHeading;

class ReviewSectionsView extends StatelessWidget {
  const ReviewSectionsView({
    super.key,
    required this.sections,
    required this.reduced,
    required this.textOf,
  });

  final List<ReviewSection> sections;

  /// Whatever the server sent, a reduced review shows nothing of body and food.
  final bool reduced;

  /// A line with its places filled, or null.
  final String? Function(ReviewLine line) textOf;

  bool _shown(String id) =>
      ProgressReviewCopy.sections.containsKey(id) &&
      (!reduced ||
          id == 'next' ||
          kReducedReviewSections.any((s) => s.name == id));

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final s in sections)
            if (_shown(s.id))
              if ([for (final l in s.lines) ?_lineOf(s.id, l)] case final lines
                  when lines.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: WardCard(
                    key: Key('review_section_${s.id}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        reviewHeading(ProgressReviewCopy.sections[s.id]!),
                        for (final line in lines)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: line),
                      ],
                    ),
                  ),
                ),
        ],
      );

  Widget? _lineOf(String id, ReviewSectionText l) {
    final values = l.line.values;
    final muscles = l.line.code == 'muscle_sets'
        ? reviewMusclesOf(values['groups'])
        : const <({String group, int done, int planned})>[];
    if (muscles.isNotEmpty) return _Muscles(muscles);
    final text = textOf(l.line);
    if (text == null) return null;
    final missing = l.line.code == '${id}_missing';
    final said = _say(text, dim: missing);
    if (l.line.code == 'body_photos') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          said,
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, side) in const ['then', 'now'].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _Photo(
                    key: Key('review_photo_$side'),
                    id: '${values['${side}_id']}',
                    day: textOf((
                      code: l.line.code,
                      text: '{{${side}_day}}',
                      values: values
                    )),
                  ),
                ),
              ],
            ],
          ),
        ],
      );
    }
    final why = l.why == null
        ? null
        : textOf((code: l.line.code, text: l.why!, values: values));
    return why == null
        ? said
        : MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [said, const SizedBox(height: 2), _say(why, dim: true)],
            ),
          );
  }
}

Widget _say(String text, {bool dim = false}) => Text(
      text,
      style: (dim ? AppTypography.bodyM : AppTypography.body).copyWith(
          color: dim ? AppColors.textDim : AppColors.textPrimary, height: 1.4),
    );

/// One row a muscle: its name, and the sets done of those planned.
class _Muscles extends StatelessWidget {
  const _Muscles(this.groups);

  final List<({String group, int done, int planned})> groups;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _say(ProgressReviewCopy.musclesHelp, dim: true),
          for (final g in groups)
            Semantics(
              label: ProgressReviewCopy.musclesSpoken(
                  g.group, g.done, g.planned),
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                // Large text: the numbers go under the name.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    _say(g.group),
                    _say(ProgressReviewCopy.musclesOf(g.done, g.planned)),
                  ],
                ),
              ),
            ),
        ],
      );
}

/// The photo with this id, from this phone's index; another one never takes its
/// place.
class _Photo extends ConsumerWidget {
  const _Photo({super.key, required this.id, required this.day});

  final String id;
  final String? day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(photoTimelineProvider.select((all) =>
        all.where((p) => p.id == id).firstOrNull?.storagePath));
    final AsyncValue<Uint8List?> bytes = path == null
        ? const AsyncData(null)
        : ref.watch(progressPhotoBytesProvider(path));
    Widget words(String text) => Center(
        child: Padding(
            padding: const EdgeInsets.all(8), child: _say(text, dim: true)));
    final data = bytes.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(minHeight: 160),
            color: AppColors.input,
            child: bytes.isLoading
                ? const SizedBox(height: 160)
                : data == null
                    ? words(path == null
                        ? ProgressReviewCopy.photoGone
                        : ProgressReviewCopy.photoFailed)
                    : AspectRatio(
                        aspectRatio: 3 / 4,
                        child: Image.memory(
                          data,
                          fit: BoxFit.cover,
                          cacheWidth: 600,
                          semanticLabel: ProgressReviewCopy.photoOf(day ?? ''),
                          errorBuilder: (_, _, _) =>
                              words(ProgressReviewCopy.photoFailed),
                        ),
                      ),
          ),
        ),
        if (day != null) ...[
          const SizedBox(height: 4),
          _say(day!, dim: true),
        ],
      ],
    );
  }
}
