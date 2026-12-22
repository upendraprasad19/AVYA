import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:icanbefitter/features/train/providers/preview_plan_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';

/// AS5a-1b: writes `enable_learned_next_load` and drops the cached LAST / TRY
/// values, which carry the rule they were built with, and the phase preview,
/// whose weights use the beginner half. Stored plan rows keep the weights they
/// were built with until the next build. [invalidate] is the caller's `ref.invalidate` (or a test container's).
Future<void> setLearnedNextLoad(
    bool on, void Function(ProviderOrFamily) invalidate) async {
  await PlanEngineFlags.debugSetLearnedNextLoad(on);
  invalidate(lastPerformanceProvider);
  invalidate(previewPlanProvider);
}
