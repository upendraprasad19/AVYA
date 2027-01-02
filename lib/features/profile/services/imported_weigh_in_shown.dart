import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:icanbefitter/core/copy/target_impact_copy.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show todayWeightLoggedProvider, weightHistoryProvider;
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/profile_surface_invalidation.dart';
import 'weigh_in_target_refresh.dart';

/// What the app's own weigh-in does on the screens, for one that came from the phone's health app (OI-713): the charts,
/// the profile and the targets are read again, and moved targets are said with their numbers.
void showImportedWeighIn(
  void Function(ProviderOrFamily) invalidate,
  WeighInRefresh? refresh, {
  required BuildContext? context,
}) {
  invalidate(weightHistoryProvider);
  invalidate(todayWeightLoggedProvider);
  invalidateProfileDerivedSurfaces(invalidate, source: 'health_import');
  if (refresh == null || !refresh.targetsMoved || context == null) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(wardMessage(
    TargetImpactCopy.importedWeighInSnackbar(
        caloriesFrom: refresh.caloriesFrom,
        caloriesTo: refresh.caloriesTo ?? 0,
        proteinFrom: refresh.proteinFrom,
        proteinTo: refresh.proteinTo ?? 0,
      ),
    floating: true,
    duration: const Duration(seconds: 6),
  ));
}
