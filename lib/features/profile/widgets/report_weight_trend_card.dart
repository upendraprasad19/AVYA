import 'package:flutter/material.dart';
import 'package:icanbefitter/features/home/widgets/home_weight_trend_card.dart';

import '../services/report_projection_entries.dart';
import 'weight_projection_callout.dart';

/// The Reports screen's weight card (OI-645 part A2): the SAME card as Home
/// (one host, `HomeWeightTrendCard`: the same weigh-ins, range rule, dots,
/// axes and tap on a photo dot), drawn taller, with the projection sentence
/// as its footer.
///
/// The sentence describes the weigh-ins INSIDE the chosen range (founder
/// decisions W8 and W9 of 2026-12-07): the range counts back from the latest
/// weigh-in, and the older point the graph joins in is not part of it.
class ReportWeightTrendCard extends StatelessWidget {
  const ReportWeightTrendCard({super.key, required this.profile});

  /// `UserRepository.instance.getProfile()` (an empty map when there is none).
  final Map<String, dynamic> profile;

  /// The plot's height on Reports (Home's is 150).
  static const double chartHeight = 200;

  @override
  Widget build(BuildContext context) {
    return HomeWeightTrendCard(
      targetWeight: (profile['target_weight_kg'] as num?)?.toDouble() ?? 0,
      chartHeight: chartHeight,
      footerBuilder: (inRange) => WeightProjectionLine(
          profile: profile, entries: reportProjectionEntries(inRange)),
    );
  }
}
