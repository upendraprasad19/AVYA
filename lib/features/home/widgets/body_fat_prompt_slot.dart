import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/copy/body_fat_prompt_copy.dart';
import 'package:icanbefitter/features/home/widgets/measurement_due_banner.dart';
import 'package:icanbefitter/features/profile/providers/body_fat_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/body_fat_prompt_rules.dart';
import 'package:icanbefitter/features/profile/widgets/body_measurements_sheet.dart';

/// The Home slot for the body fat card. It owns its checks, so the host adds
/// one line.
class BodyFatPromptSlot extends ConsumerWidget {
  const BodyFatPromptSlot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prompt = ref.watch(bodyFatPromptProvider);
    if (prompt == BodyFatPrompt.none) return const SizedBox.shrink();
    final tape = prompt == BodyFatPrompt.freeTape;
    final woman =
        ref.watch(userProfileProvider.select((p) => p['gender'] == 'female'));
    return MeasurementDueBanner(
      message: switch (prompt) {
        BodyFatPrompt.freePhoto => BodyFatPromptCopy.freePhoto,
        BodyFatPrompt.freeTape => woman
            ? BodyFatPromptCopy.freeTapeWoman
            : BodyFatPromptCopy.freeTape,
        _ => BodyFatPromptCopy.proPhoto,
      },
      icon: tape ? Icons.straighten : Icons.photo_camera_outlined,
      onOpen: () => tape
          ? BodyMeasurementsSheet.show(context)
          : openEditProfile(GoRouter.of(context), Spot.bodyFat),
      onDismiss: () => ref.read(bodyFatPromptProvider.notifier).dismiss(),
    );
  }
}
