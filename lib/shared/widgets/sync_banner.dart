/// Slim banner shown when the sync queue has pending work.
///
/// Rendered at the top of screens where the user is likely to notice
/// and care — Home and Profile. Zero height when sync is idle, so it
/// doesn't disturb the layout when nothing's pending; the one exception is
/// background work that waits for a struggling server ([_SlowBanner]).
///
/// Copy rules (docs/architecture/ai.md): no "restart the app" — map to
/// actionable user copy only.
///
/// Reference: docs/superpowers/specs/2026-04-17-sync-reliability.md Pillar C.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/request_gate.dart';
import '../../core/theme/colors.dart';
import '../providers/sync_state_provider.dart';

class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(syncStateProvider);
    return switch (state) {
      SyncIdle() => const _SlowBanner(),
      SyncQueued(:final pendingCount) =>
        _QueuedBanner(count: pendingCount),
      SyncPaused() => const _PausedBanner(),
    };
  }
}

class _QueuedBanner extends ConsumerWidget {
  final int count;
  const _QueuedBanner({required this.count});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = count == 1
        ? '1 change waiting to sync'
        : '$count changes waiting to sync';

    return Material(
      color: AppColors.accentTint,
      child: InkWell(
        onTap: () => ref.read(syncStateProvider.notifier).retryNow(),
        child: Container(
          // Higher where large system text takes a second line (OI-715).
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.border, width: 1),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_queue_rounded,
                size: 16,
                color: AppColors.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  copy,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent,
                  ),
                ),
              ),
              const Text(
                'Retry',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nothing is owed, but background work is waiting for a struggling server
/// (`RequestGate`, scale phase 2a). Nothing to tap: it goes on by itself.
class _SlowBanner extends StatelessWidget {
  const _SlowBanner();

  @override
  Widget build(BuildContext context) {
    final gate = RequestGate.current;
    if (gate == null) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: gate.slowAndWaiting,
      builder: (context, slow, _) => !slow
          ? const SizedBox.shrink()
          : Container(
              // Higher where large system text takes a second line (OI-715).
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(
                color: AppColors.accentTint,
                border: Border(
                  bottom: BorderSide(color: AppColors.border, width: 1),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_bottom_rounded,
                      size: 16, color: AppColors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: const Text(
                        'Slow connection. Your data is safe.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _PausedBanner extends ConsumerWidget {
  const _PausedBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: AppColors.accentTint,
      child: InkWell(
        onTap: () => ref.read(syncStateProvider.notifier).retryPausedSync(),
        child: Container(
          // Higher where large system text takes a second line (OI-715).
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.border, width: 1),
            ),
          ),
          child: const Row(
            children: [
              Icon(Icons.cloud_off_rounded, size: 16, color: AppColors.accent),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sync paused — your data is safe',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent,
                  ),
                ),
              ),
              Text(
                'Retry',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
