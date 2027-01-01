import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/plan_change.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// How long the user's workouts are, asked and answered in the Home card (web
/// check O14): the profile form is not opened for one tap.
class SessionLengthQuestion extends ConsumerStatefulWidget {
  const SessionLengthQuestion({super.key, required this.onNotNow});

  final VoidCallback onNotNow;

  @override
  ConsumerState<SessionLengthQuestion> createState() =>
      _SessionLengthQuestionState();
}

class _SessionLengthQuestionState extends ConsumerState<SessionLengthQuestion> {
  bool _saving = false;

  Future<void> _choose(int minutes) async {
    if (_saving) return;
    setState(() => _saving = true);
    // The card goes with its answer; these outlive it.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final owner = HiveUserSession.currentOwnerFullId;
    var saved = false;
    var rebuilt = false;
    try {
      final profile = ref.read(userProfileProvider);
      final other =
          minutes != SessionBudget.initialSessionDuration(profile) &&
              ref.read(workoutScheduleReadServiceProvider).hasPlan();
      final rebuild = other ? await _askRebuild(minutes) : false;
      if (rebuild == null || owner == null) return;
      Map<String, dynamic> change(Map<String, dynamic> _) =>
          {'session_duration_minutes': minutes};
      if (rebuild) {
        if (HiveUserSession.currentOwnerFullId != owner) return;
        saved = rebuilt =
            await changePlanProfile(container, change, from: nowWall());
      } else {
        saved = await container.read(userProfileProvider.notifier).updateProfileIf(
            change,
            stillOwner: () => HiveUserSession.currentOwnerFullId == owner);
      }
      _say(
          messenger,
          !saved
              ? 'That could not be saved. Please try again.'
              : rebuilt
                  ? 'Your workouts from today fit about $minutes minutes.'
                  : 'Saved: about $minutes minutes.');
    } catch (_) {
      // The write service reported it.
      _say(messenger, 'That could not be saved. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _say(ScaffoldMessengerState messenger, String line) =>
      messenger.showSnackBar(SnackBar(
        content: Text(line,
            style: AppTypography.bodySm.copyWith(color: AppColors.textPrimary)),
        backgroundColor: AppColors.card,
      ));

  /// Null: put away without an answer, and nothing is stored.
  Future<bool?> _askRebuild(int minutes) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.cardM),
            side: const BorderSide(color: AppColors.border),
          ),
          title: Text('Rebuild your workouts?', style: AppTypography.h3),
          content: SingleChildScrollView(
            child: Text(
              'Your workouts from today on are made again to fit about '
              '$minutes minutes. Finished workouts stay.',
              style: AppTypography.bodyM.copyWith(color: AppColors.textDim),
            ),
          ),
          actions: [
            TextButton(
              key: const Key('session_length_keep_plan'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('Keep my plan',
                  style:
                      AppTypography.bodyM.copyWith(color: AppColors.textDim)),
            ),
            TextButton(
              key: const Key('session_length_rebuild'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text('Rebuild',
                  style: AppTypography.bodyM.copyWith(
                      color: AppColors.accent, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final level = ref.watch(
        userProfileProvider.select((p) => p['fitness_experience']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'How long is your usual workout?',
          style: AppTypography.bodyM.copyWith(
              color: AppColors.textPrimary, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          'In minutes. Your plan is made to fit it.',
          style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (i, m) in SessionBudget.lengthsFor(level).indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: WardButton(
                    key: Key('session_length_$m'),
                    label: '$m',
                    variant: WardButtonVariant.outline,
                    onPressed: _saving ? null : () => _choose(m),
                  ),
                ),
              ),
            ],
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const Key('session_length_not_now'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _saving ? null : widget.onNotNow,
            child: Text('Not now',
                style: AppTypography.bodySm.copyWith(color: AppColors.textDim)),
          ),
        ),
      ],
    );
  }
}
