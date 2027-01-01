import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/widgets/biometric_sync_card.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

/// Opens the full BiometricSyncCard inside a bottom sheet so the rich
/// widget (toggle, sleep-log button, live steps/sleep readouts) stays
/// intact. Two doors: Profile's "Health Sync" row and Home's STEPS tile.
///
/// Extracted from `ProfileScreen` (a `part` extension with a private state)
/// on 2026-12-09 so Home can open the SAME sheet. It takes only a context: the
/// callbacks outlive whichever screen opened the sheet, so they go through the
/// app's [ProviderContainer] (captured here, before any await), never a
/// widget's `ref`, which throws once that widget is gone.
///
/// [lapsed]: opened by the app itself after a new install (OI-776). Opening it
/// reads the phone again.
void showHealthSyncSheet(BuildContext context, {bool lapsed = false}) {
  final container = ProviderScope.containerOf(context, listen: false);
  unawaited(readHealthAgain(container));
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetCtx) => Consumer(
      // Obs 5 (2026-06-05): watch the provider INSIDE the sheet so the card
      // rebuilds when toggleSync's invalidateSelf fires. Previously the sheet
      // rendered a captured BiometricData snapshot → "Connected" only showed
      // after closing + reopening the sheet.
      builder: (consumerCtx, sheetRef, _) {
        final b = sheetRef.watch(biometricProvider);
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(consumerCtx).viewInsets.bottom,
          ),
          child: Container(
            margin: const EdgeInsets.all(AppSpacing.screenPadding),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            padding: const EdgeInsets.all(6),
            // As tall as the card (the sheet hands down its full height, and
            // the box around the card took all of it); with very large text on
            // a small phone the card is taller than the screen and scrolls.
            child: SheetFrame(
              child: BiometricSyncCard(
                stepsToday: b.stepsToday,
                sleepHours: b.sleepHours,
                phoneWeightKg: b.phoneWeightKg,
                phoneWeightOn: b.phoneWeightOn,
                readAt: b.readAt,
                isSyncEnabled: b.isSyncEnabled,
                lapsed: lapsed,
                onToggleSync: (on) async {
                  // AWAIT so the permission result + invalidateSelf settle; the
                  // watched provider then rebuilds the card to its true
                  // connected state in-place (Obs 5).
                  final result = await container
                      .read(biometricProvider.notifier)
                      .toggleSync(on);
                  if (on) container.invalidate(todayStepsProvider);
                  return result;
                },
                onLogSleep: (hours, quality) {
                  container.read(biometricProvider.notifier).logSleep(
                        hours: hours,
                        quality: quality,
                      );
                },
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Reads steps, sleep and weight from the phone again and shows what came
/// (OI-776): when the user comes back to the app, and when this sheet opens.
Future<void> readHealthAgain(ProviderContainer container) async {
  if (!await HealthSyncService.instance.readAgain()) return;
  container.invalidate(biometricProvider);
  container.invalidate(todayStepsProvider);
}
