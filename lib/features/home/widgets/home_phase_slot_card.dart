import 'package:flutter/material.dart';

import 'package:icanbefitter/features/train/widgets/phase_generating_card.dart';
import 'package:icanbefitter/features/train/widgets/plan_expired_card.dart';

import '../services/home_today_slot.dart';

/// The card in Home's today slot when it is not the day itself (OI-646,
/// diagnose a7c3d1): the PRO card, preparing or one-tap, or the free-tier
/// plan-expired card.
///
/// ONE [PhaseGeneratingCard] call serves both PRO states, so a build that
/// starts or ends keeps the same card (and a tap in flight keeps its State).
class HomePhaseSlotCard extends StatelessWidget {
  final HomeTodaySlot slot;

  /// After the card changed the plan: the host refreshes its providers.
  final VoidCallback onChanged;

  const HomePhaseSlotCard({
    super.key,
    required this.slot,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isPro = slot != HomeTodaySlot.planExpired;
    if (isPro) {
      return PhaseGeneratingCard(
        preparing: slot == HomeTodaySlot.preparing,
        onGenerated: onChanged,
      );
    }
    return PlanExpiredCard(onRedoComplete: onChanged);
  }
}
