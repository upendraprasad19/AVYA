import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

/// Whether this account's AI is open, ends this week or has ended. The new
/// day comes from `day_rollover_service`, a new answer from
/// [FreeAiWindow.revision]. The server decides again on every call.
final freeAiStateProvider = Provider<FreeAiState>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return FreeAiState.open;
  // A payment being confirmed counts: no offer to someone who has just paid.
  final isPro = ref.watch(
      subscriptionInfoProvider.select((s) => s.isPro || s.isVerifying));
  final revision = FreeAiWindow.instance.revision;
  void onChange() => ref.invalidateSelf();
  revision.addListener(onChange);
  ref.onDispose(() => revision.removeListener(onChange));
  return freeAiStateAt(
      endsAt: FreeAiWindow.instance.endsAt, isPro: isPro, now: nowWall());
});
