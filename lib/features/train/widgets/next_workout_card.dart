// The finish screen's next-workout card (first month 1d): what comes next, the
// time the user trains at, and "I'll be there".

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/next_card_provider.dart';
import '../services/next_card.dart';
import 'move_day_sheet.dart';

class NextWorkoutCard extends ConsumerWidget {
  const NextWorkoutCard({
    super.key,
    required this.next,
    required this.onThere,
  });

  final NextCard next;

  /// Leaves the finish screen; [goodbye] is shown once on Home.
  final void Function(String goodbye) onThere;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final time = clockOf(ref.watch(userProfileProvider)['preferred_workout_time']);
    final source = istDateStr(next.date);
    final canMove = ref.watch(moveDayTargetsProvider(source)).isNotEmpty;
    return WardCard(
      variant: WardCardVariant.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            nextCardEyebrow(next.days),
            style: AppTypography.mono
                .copyWith(color: AppColors.accent, letterSpacing: 2.5),
          ),
          const SizedBox(height: 6),
          Text(nextCardTitle(next.name, next.date, next.days),
              style: AppTypography.h2),
          if (next.focus.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(next.focus,
                style:
                    AppTypography.body.copyWith(color: AppColors.textDim)),
          ],
          const SizedBox(height: 10),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _pickTime(context, time),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text('Your workout time', style: AppTypography.body),
                  Text(
                    time == null ? 'Pick a time' : clockWords(time),
                    style: AppTypography.body.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                      decorationColor: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (canMove) ...[
            WardButton(
              label: 'MOVE DAY',
              variant: WardButtonVariant.ghost,
              onPressed: () =>
                  MoveDaySheet.show(context, source: source, name: next.name),
            ),
            const SizedBox(height: 4),
          ],
          WardButton(
            label: "I'LL BE THERE",
            onPressed: () => onThere(nextCardGoodbye(next.date, next.days)),
          ),
        ],
      ),
    );
  }

  Future<void> _pickTime(
      BuildContext context, String? stored) async {
    final messenger = ScaffoldMessenger.of(context);
    // Kept past the card: the user may leave while the time is being saved.
    final providers = ProviderScope.containerOf(context, listen: false);
    final marked = stored == null ? null : nearestTimeChoice(stored);
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.bgRaise,
      builder: (sheet) => SafeArea(child: _TimeList(marked: marked)),
    );
    if (picked == null) return;
    void say(String text) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }

    try {
      await UserRepository.instance
          .updateProfileFields({'preferred_workout_time': picked});
    } catch (e) {
      unawaited(ErrorTelemetry.logEvent('finish_time_save_failed',
          message: e.runtimeType.toString()));
      say('Could not save the time.');
      return;
    }
    providers.invalidate(userProfileProvider);
    // The coach reads the time from the snapshot, as after an Edit Profile save.
    unawaited(SyncService.instance.pushSnapshot());
    say('Saved. ${clockWords(picked)} is your time for every workout.');
  }
}

/// The times, opened at the marked one (else 6:00 AM).
class _TimeList extends StatefulWidget {
  const _TimeList({required this.marked});

  final String? marked;

  @override
  State<_TimeList> createState() => _TimeListState();
}

class _TimeListState extends State<_TimeList> {
  static const _row = 48.0;
  ScrollController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          // Never past the end: a late time would open overscrolled.
          final at = nextCardTimeChoices.indexOf(widget.marked ?? '06:00');
          final end = nextCardTimeChoices.length * _row - box.maxHeight;
          _controller ??= ScrollController(
              initialScrollOffset: (at * _row).clamp(0, end < 0 ? 0 : end));
          return ListView.builder(
            controller: _controller,
            itemExtent: _row,
            itemCount: nextCardTimeChoices.length,
            itemBuilder: (_, i) {
              final choice = nextCardTimeChoices[i];
              final on = choice == widget.marked;
              return InkWell(
                onTap: () => Navigator.of(context).pop(choice),
                child: Center(
                  child: Text(
                    clockWords(choice),
                    style: AppTypography.body.copyWith(
                      color: on ? AppColors.accent : AppColors.textPrimary,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
}
