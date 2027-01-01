import 'package:icanbefitter/features/home/widgets/weight_log_sheet.dart';
import 'package:icanbefitter/core/router/tab_reset.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/goal_forecast_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

import '../providers/home_provider.dart';

/// The WEIGHT TREND card of Home AND Reports (OI-645: one host, so the two
/// screens cannot differ): the shared chart fed with the weigh-ins and the
/// user's progress photos (green dots, weight photo timeline slice 2b-i, plan
/// `docs/plans/weight-photo-markers.md`).
///
/// It also keeps the local photo index fresh for the rings, WITHOUT a loop: a
/// refresh is asked for from a listener callback and from the app-resume
/// hook, never from a provider build, and only when the index's own mark is
/// stale (`refreshIndexIfStale`). Callers: the first build for a signed-in
/// user and every change to a signed-in user (the token listener, which fires
/// at once), and the app coming back to the foreground (a launch with no
/// network is retried then).
class HomeWeightTrendCard extends ConsumerStatefulWidget {
  const HomeWeightTrendCard({
    super.key,
    required this.targetWeight,
    this.onViewFullHistory,
    this.chartHeight = 150,
    this.footerBuilder,
  });

  /// Goal weight in kg; `<= 0` hides the goal line.
  final double targetWeight;

  final VoidCallback? onViewFullHistory;

  /// The plot's height (px). Home's is the default; Reports draws it taller.
  final double chartHeight;

  /// The host screen's own footer under the graph (`WeightTrendChart
  /// .footerBuilder`): Reports puts its projection sentence there. Null on
  /// Home.
  final Widget Function(List<WeightTrendDayPoint> inRange)? footerBuilder;

  @override
  ConsumerState<HomeWeightTrendCard> createState() =>
      _HomeWeightTrendCardState();
}

class _HomeWeightTrendCardState extends ConsumerState<HomeWeightTrendCard>
    with WidgetsBindingObserver {
  /// The last token the listener saw (null before the first build).
  String? _token;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Fires once now and on every token change. A listener callback, not a
    // build: the refresh it may start bumps the index revision, which the
    // providers' builds listen to.
    ref.listenManual<String>(authUserIdTokenProvider, (_, next) {
      _token = next;
      _refreshPhotosIfStale();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPhotosIfStale();
  }

  void _refreshPhotosIfStale() {
    final token = _token;
    if (token == null || token == '<anon>') return;
    // Best effort and never awaited: the card draws from Hive.
    unawaited(ProgressPhotoRepository.instance.refreshIndexIfStale());
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(weightHistoryProvider);
    final photos = ref.watch(photoTimelineProvider);
    // The goal decides which side of the target counts as reached (OI-638).
    // Watched, so a goal change redraws the footer with the Home card; the
    // same key and type check as `GoalReachedNotifier.build`.
    final rawGoal =
        ref.watch(userProfileProvider.select((p) => p['primary_goal']));
    // The rich date-aware trend chart (range chips + dashed goal line): it
    // carries the last pre-window point in so a post-gap weigh-in always
    // shows a connecting line (Obs 4, 2026-06-02).
    final forecastView = ref.watch(goalForecastProvider);
    return WeightTrendChart(
      entries: [
        for (final e in entries)
          WeightTrendPoint(date: e.date, weight: e.weight),
      ],
      targetWeight: widget.targetWeight,
      goal: rawGoal is String ? rawGoal : '',
      chartHeight: widget.chartHeight,
      footerBuilder: widget.footerBuilder,
      // The footer's "reached" row follows the ONE forecast (null = the
      // chart's own rule: no forecast, or Maintain on target).
      reachedOverride: forecastView == null
          ? null
          : forecastReachedOverride(forecastView.forecast.kind),
      onViewFullHistory: widget.onViewFullHistory,
      onLogWeight: () => showWeightLogSheet(context),
      photos: weightTrendPhotosOf(photos),
      // A tap on a ring opens the viewer on that ring's LATEST photo, with
      // the ring's photos as its "1 of N" group. Pushed on Home's own
      // navigator (the tab bar stays; a sign-out redirect removes it with
      // the shell, and the viewer also closes itself on a token change).
      onPhotoMarkerTap: (marker) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => ViewOnlyRoute(child: PhotoTimelineViewer(
            initialPhotoId: marker.photoIds.last,
            group: marker.photoIds,
          )),
        ),
      ),
    );
  }
}
