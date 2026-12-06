import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../providers/photo_timeline_provider.dart';
import '../repositories/progress_photo_repository.dart';
import '../services/report_photo_rings.dart';

/// The Reports weight chart with its photo rings (weight photo timeline,
/// slice 3c): hands [chart] the indexes of [entries] (the list the chart
/// draws, already filtered) whose day has a progress photo, and draws the
/// caption under it when there is at least one.
///
/// The photo list is the device's own copy; it is refreshed once per mount
/// (best effort, never awaited, as the Home weight card does), so Reports
/// shows rings also when Home was not opened first.
class ReportWeightChartWithRings extends ConsumerStatefulWidget {
  const ReportWeightChartWithRings({
    super.key,
    required this.entries,
    required this.chart,
    this.refresh,
  });

  final List<Map<String, dynamic>> entries;
  final Widget Function(Set<int> rings) chart;

  /// Test seam; the repository's stale-only refresh by default.
  final Future<void> Function()? refresh;

  @override
  ConsumerState<ReportWeightChartWithRings> createState() =>
      _ReportWeightChartWithRingsState();
}

class _ReportWeightChartWithRingsState
    extends ConsumerState<ReportWeightChartWithRings> {
  @override
  void initState() {
    super.initState();
    try {
      final refresh = widget.refresh ??
          ProgressPhotoRepository.instance.refreshIndexIfStale;
      // Never awaited and never shown: the chart draws from Hive.
      unawaited(refresh().catchError((Object _) {}));
    } catch (_) {
      // The user box was not readable (no session yet): no refresh this time.
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = ref.watch(photoTimelineProvider);
    final dates = <String?>[
      for (final e in widget.entries)
        e['date'] is String ? e['date'] as String : null,
    ];
    final rings = reportPhotoRingIndexes(dates, photos);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: 180, child: widget.chart(rings)),
        if (rings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(kReportPhotoRingCaption,
                key: const Key('reports_photo_ring_caption'),
                style: AppTypography.monoXs
                    .copyWith(color: AppColors.textMute, letterSpacing: 1)),
          ),
      ],
    );
  }
}
