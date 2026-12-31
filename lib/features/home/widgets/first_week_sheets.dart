// The two questions of the first Home (first month 4): start today, and the
// workout time.

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/first_week_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/workout_time_sheet.dart';

Future<T?> _sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: child,
        ),
      ),
    );

Widget _head(String eyebrow, String title) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(eyebrow,
            style: AppTypography.mono
                .copyWith(color: AppColors.accent, letterSpacing: 2)),
        const SizedBox(height: 8),
        Text(title, style: AppTypography.h3),
        const SizedBox(height: 14),
      ],
    );

/// True for "Start today", false for "Keep [day]", null when it was closed.
Future<bool?> askStartToday(BuildContext context,
        {required String first, required String day}) =>
    _sheet<bool>(
      context,
      Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _head(FirstWeekCopy.restEyebrow, '$first ${FirstWeekCopy.startNow}'),
            WardButton(
              label: FirstWeekCopy.startToday,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: 8),
            WardButton(
              label: FirstWeekCopy.keep(day),
              variant: WardButtonVariant.ghost,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );

/// The picked time as `HH:MM`, null for "Later" or when it was closed. [first]
/// names the first workout, null when it is behind them.
Future<String?> askWorkoutTime(BuildContext context, {String? first}) =>
    _sheet<String>(context, _TimeQuestion(first: first));

class _TimeQuestion extends StatefulWidget {
  const _TimeQuestion({required this.first});

  final String? first;

  @override
  State<_TimeQuestion> createState() => _TimeQuestionState();
}

class _TimeQuestionState extends State<_TimeQuestion> {
  static const _two = [
    ('07:00', FirstWeekCopy.early),
    ('18:00', FirstWeekCopy.afterWork),
  ];
  String? _picked;

  Future<void> _own() async {
    final time = await pickWorkoutTime(context, stored: _picked);
    if (time != null && mounted) setState(() => _picked = time);
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked;
    final own = picked != null && !_two.any((c) => c.$1 == picked);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _head(FirstWeekCopy.timeEyebrow,
            [?widget.first, FirstWeekCopy.whenTrain].join(' ')),
        Text(kIsWeb ? FirstWeekCopy.onHome : FirstWeekCopy.canRemind,
            style: AppTypography.body.copyWith(color: AppColors.textDim)),
        const SizedBox(height: 12),
        for (final (time, label) in _two)
          _choice(clockWords(time), label, picked == time,
              () => setState(() => _picked = time)),
        _choice(own ? clockWords(picked) : FirstWeekCopy.pick,
            own ? FirstWeekCopy.pick : null, own, _own),
        const SizedBox(height: 8),
        WardButton(
          label: kIsWeb ? FirstWeekCopy.save : FirstWeekCopy.remindMe,
          onPressed:
              picked == null ? null : () => Navigator.of(context).pop(picked),
        ),
        const SizedBox(height: 8),
        WardButton(
          label: FirstWeekCopy.later,
          variant: WardButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _choice(String title, String? note, bool on, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          button: true,
          selected: on,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: on ? AppColors.accentSoft : AppColors.input,
                borderRadius: BorderRadius.circular(AppRadius.row),
                border:
                    Border.all(color: on ? AppColors.accent : AppColors.border),
              ),
              child: WardTwoEnds(
                start: Text(title,
                    style: AppTypography.body
                        .copyWith(fontWeight: FontWeight.w700)),
                end: Text(note ?? '',
                    style: AppTypography.bodySm
                        .copyWith(color: AppColors.textDim)),
              ),
            ),
          ),
        ),
      );
}
