import 'package:icanbefitter/core/router/tab_reset.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';

import '../providers/goal_forecast_provider.dart';
import '../providers/photo_timeline_provider.dart';
import '../providers/profile_provider.dart';
import '../services/photo_timeline_graph.dart';
import '../services/photo_timeline_stats.dart';
import '../services/photo_timeline_view.dart';
import '../services/progress_photo_bytes.dart';
import '../widgets/photo_timeline_graph_view.dart';
import 'photo_then_vs_now_screen.dart';

/// The progress-photo viewer a green dot on the Home weight graph opens
/// (weight photo timeline, slice 2b-i; plan `docs/plans/weight-photo-markers.md`,
/// section 6).
///
/// The photo with its date and weight, "k of n" while inside the tapped
/// ring's photos, back (older) / next (newer) through ALL the user's photos,
/// close. Everything but the photo's bytes is local (Hive-first): a slow or
/// failed download never blocks the date, the weight or the buttons.
///
/// At the bottom, when there are at least two graph points and the screen is
/// tall enough: the weight graph with a cursor (slice 2b-ii PR A, plan
/// `docs/plans/weight-photo-viewer-graph.md`). A tap or a finger sliding along
/// it moves the cursor to the nearest point; when the finger rests on or
/// lifts from a point with a photo, that point's latest photo is shown.
///
/// It closes itself when the account changes and when no photo is left
/// ([_closeOnce]: exactly once, also when another route is on top of it).
class PhotoTimelineViewer extends ConsumerStatefulWidget {
  const PhotoTimelineViewer({
    super.key,
    required this.initialPhotoId,
    required this.group,
  });

  /// The photo to open on: the tapped ring's latest.
  final String initialPhotoId;

  /// The tapped ring's photo ids, oldest first.
  final List<String> group;

  @override
  ConsumerState<PhotoTimelineViewer> createState() =>
      _PhotoTimelineViewerState();
}

class _PhotoTimelineViewerState extends ConsumerState<PhotoTimelineViewer> {
  late String _selectedId = widget.initialPhotoId;

  /// When the shown photo was taken: if it disappears (deleted, a refresh),
  /// the viewer moves to the photo nearest to it.
  DateTime? _lastTakenAt;
  bool _closing = false;

  /// The then-vs-now screen is open above this one (one at a time).
  bool _comparing = false;

  /// The day of the graph point the finger chose; null = the cursor follows
  /// the shown photo. A DAY, never an index: the points can change under it.
  DateTime? _scrubDay;

  /// Runs [_commitScrub] once the finger has rested on a point.
  Timer? _settle;

  /// The graph of the lists it was computed from (recomputed only when a
  /// provider hands out a new list, never per finger movement).
  PhotoTimelineGraph? _graph;
  List<WeightEntryData>? _graphWeighIns;
  List<PhotoTimelineEntry>? _graphPhotos;
  List<(String, double)>? _ins;
  List<WeightEntryData>? _insWeighIns;

  /// The photo last drawn, kept on screen while the next one loads.
  ({String id, String label, Uint8List bytes})? _kept;

  /// The side padding of the lines above the graph.
  static const double _linesPadding = 16;

  static TextStyle get _predictionStyle => AppTypography.monoXs
      .copyWith(color: AppColors.textMute, letterSpacing: 1);

  /// How high a centred [Text] of [text] in [style] is [width] px wide: with the
  /// style around it (the line height comes from there) and the phone's text
  /// size.
  static double _heightOf(BuildContext context, String text, TextStyle style,
      {required double width}) {
    final painter = TextPainter(
      text: TextSpan(
          text: text, style: DefaultTextStyle.of(context).style.merge(style)),
      textDirection: Directionality.of(context),
      textAlign: TextAlign.center,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  /// How long the finger rests on a photo point before its photo is shown.
  static const Duration scrubSettle = Duration(milliseconds: 120);

  @override
  void initState() {
    super.initState();
    // A sign-out, a sign-in or an account switch: these are not this
    // session's photos any more.
    ref.listenManual<String>(authUserIdTokenProvider, (previous, next) {
      if (previous == next) return;
      // Never another account's photo, not even for the closing animation.
      _kept = null;
      _closeOnce();
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  PhotoTimelineGraph _graphFor(
      List<WeightEntryData> weighIns, List<PhotoTimelineEntry> photos) {
    final cached = _graph;
    if (cached != null &&
        identical(_graphWeighIns, weighIns) &&
        identical(_graphPhotos, photos)) {
      return cached;
    }
    _graphWeighIns = weighIns;
    _graphPhotos = photos;
    return _graph = photoTimelineGraph(weighIns, photos);
  }

  /// The weigh-ins one per day, of the list they were computed from.
  List<(String, double)> _insFor(List<WeightEntryData> weighIns) {
    final cached = _ins;
    if (cached != null && identical(_insWeighIns, weighIns)) return cached;
    _insWeighIns = weighIns;
    return _ins = photoTimelineWeighIns(weighIns);
  }

  /// The finger is on point [i] of the current graph.
  void _onCursor(int i) {
    if (_closing || !mounted) return;
    final points = _graph?.points;
    if (points == null || i < 0 || i >= points.length) return;
    setState(() => _scrubDay = points[i].day);
    _settle?.cancel();
    _settle = Timer(scrubSettle, _commitScrub);
  }

  /// The finger rested or lifted: a scrubbed point WITH a photo shows its
  /// latest photo, and the cursor follows that photo again (the same point).
  /// Without a scrub in progress nothing changes, so a tap on the shown
  /// photo's own point never swaps an older photo of that ring for the latest.
  /// Reads the graph and the day as they are NOW, not as they were when the
  /// timer started.
  void _commitScrub() {
    _settle?.cancel();
    _settle = null;
    if (_closing || !mounted) return;
    final day = _scrubDay;
    final points = _graph?.points;
    if (day == null || points == null) return;
    final i = photoTimelinePointOfDay(day, points);
    if (i < 0 || points[i].photoIds.isEmpty) return;
    setState(() {
      _selectedId = points[i].photoIds.last;
      _scrubDay = null;
    });
  }

  /// Back / next: the cursor returns to the shown photo's point.
  void _step(String id) {
    _settle?.cancel();
    _settle = null;
    // A tap that lands while the viewer is closing (a token change) must not
    // show another photo: the same guard as the cursor's two handlers.
    if (_closing || !mounted) return;
    setState(() {
      _selectedId = id;
      _scrubDay = null;
    });
  }

  /// The photo alone: the date row, the lines and the graph are hidden.
  bool _photoOnly = false;

  /// What back, next and a photo-lane chip call, for a test that needs to call
  /// it at a moment no real tap can be timed to (the viewer closing).
  @visibleForTesting
  void debugStep(String id) => _step(id);

  /// Opens then vs now above the viewer (slice 3a). The flag is set before
  /// the push, so a second tap in the same frame opens nothing.
  void _openCompare() {
    if (_closing || _comparing || !mounted) return;
    _comparing = true;
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => ViewOnlyRoute(child: const PhotoThenVsNowScreen()),
        ))
        .then((_) {
      if (mounted) _comparing = false;
    });
  }

  /// Takes the viewer off the navigator exactly ONCE. On top: a pop. With
  /// another route above it (a dialog, a pushed page): it is removed from
  /// under that route, because the reason to close (the account changed, the
  /// last photo is gone) does not come again and a dropped request would
  /// leave the viewer open on another account's session. `_closing` makes a
  /// second reason in the same frame a no-op, so the page underneath is
  /// never popped.
  void _closeOnce() {
    if (_closing || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    _closing = true;
    _settle?.cancel();
    _settle = null;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = ref.watch(photoTimelineProvider);
    final weighIns = ref.watch(weightHistoryProvider);
    final index = photoTimelineIndexOf(photos, _selectedId, _lastTakenAt);
    if (index < 0) {
      // The last photo is gone (or the session ended): nothing to show.
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeOnce());
      return const Scaffold(backgroundColor: AppColors.bg);
    }
    final photo = photos[index];
    _selectedId = photo.id;
    _lastTakenAt = photo.takenAt;

    // The tapped ring's photos that still exist: one deleted while the viewer
    // is open must not be counted.
    final liveIds = {for (final p in photos) p.id};
    final counter = photoTimelineCounter(
        photo.id, [for (final id in widget.group) if (liveIds.contains(id)) id]);
    final weight = photoTimelineWeightFor(photo, weighIns);
    final older = index > 0 ? photos[index - 1] : null;
    final newer = index < photos.length - 1 ? photos[index + 1] : null;

    final graph = _graphFor(weighIns, photos);
    final scrubDay = _scrubDay;
    final cursor = scrubDay != null
        ? photoTimelinePointOfDay(scrubDay, graph.points)
        : photoTimelinePointOfPhoto(photo.id, graph.points);

    // The lines under the photo (PR C): the day they describe is the photo's
    // own day, or while a finger has chosen another point, that point's day.
    final statsDay = scrubDay != null && cursor >= 0
        ? graph.points[cursor].day
        : photo.day;
    final ins = _insFor(weighIns);
    final profile = ref.watch(userProfileProvider);
    // Type-checked, never cast: a wrongly typed stored value must read as
    // "no goal / no target", not throw inside this full-screen route's build.
    final rawGoal = profile['primary_goal'];
    final rawTarget = profile['target_weight_kg'];
    final goal = rawGoal is String ? rawGoal : 'Not set';
    final target = rawTarget is num ? rawTarget.toDouble() : 0.0;
    final statsLine = photoTimelineStatsLine(
        goal: goal, target: target, ins: ins, day: statsDay);
    // The ONE forecast sentence (null: nothing is drawn).
    final prediction = ref.watch(goalForecastProvider)?.sentence;
    final readout = statsDay == photo.day
        ? null
        : ProgressPhotoCopy.viewerCursorReadout(
            photoTimelineDateLabel(statsDay),
            photoTimelineWeighInAt(ins, statsDay)?.weight);

    // What the graph draws about the goal (OI-659): from the same weigh-ins
    // and the same gate as the stats line.
    final goalDrawing =
        photoTimelineProgress(goal: goal, target: target, ins: ins);
    final photoOnly = _photoOnly;

    return PopScope(
      // Back first leaves the photo-only view; the next back closes.
      canPop: !photoOnly,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) setState(() => _photoOnly = false);
      },
      child: Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, body) {
          final hasGraph = !photoOnly && graph.points.length >= 2;
          final sentenceHeight = hasGraph && prediction != null
              ? _heightOf(context, prediction, _predictionStyle,
                  width: body.maxWidth - 2 * _linesPadding)
              : 0.0;
          final showGraph = hasGraph &&
              photoTimelineShowsGraph(body.maxHeight,
                  sentenceHeight: sentenceHeight);
          return Column(
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  IconButton(
                    key: const Key('photo_viewer_close'),
                    tooltip: ProgressPhotoCopy.viewerClose,
                    icon: const Icon(Icons.close, color: AppColors.textPrimary),
                    onPressed: _closeOnce,
                  ),
                  Expanded(
                    child: photos.length < 2
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: EdgeInsets.only(
                                  right: counter == null ? 16 : 12),
                              child: TextButton(
                                key: const Key('photo_viewer_compare'),
                                onPressed: _closing ? null : _openCompare,
                                child: Text(ProgressPhotoCopy.thenVsNowOpen,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.mono.copyWith(
                                        color: AppColors.accent,
                                        fontWeight: FontWeight.w700)),
                              ),
                            ),
                          ),
                  ),
                  if (counter != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: Text(
                        ProgressPhotoCopy.viewerCounter(counter.k, counter.n),
                        key: const Key('photo_viewer_counter'),
                        style: AppTypography.mono.copyWith(
                            color: AppColors.textMute, letterSpacing: 1.5),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: _photoArea(photo, photoOnly)),
            if (!photoOnly)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('photo_viewer_back'),
                    tooltip: ProgressPhotoCopy.viewerBack,
                    icon: const Icon(Icons.chevron_left),
                    color: AppColors.accent,
                    disabledColor: AppColors.line2,
                    onPressed: older == null ? null : () => _step(older.id),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(photoTimelineDateLabel(photo.day),
                            key: const Key('photo_viewer_date'),
                            style: AppTypography.h3
                                .copyWith(color: AppColors.textPrimary)),
                        if (weight != null) ...[
                          const SizedBox(height: 4),
                          Text('${weight.toStringAsFixed(1)} kg',
                              key: const Key('photo_viewer_weight'),
                              style: AppTypography.mono.copyWith(
                                  color: AppColors.textMute,
                                  letterSpacing: 1.5)),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('photo_viewer_next'),
                    tooltip: ProgressPhotoCopy.viewerNext,
                    icon: const Icon(Icons.chevron_right),
                    color: AppColors.accent,
                    disabledColor: AppColors.line2,
                    onPressed: newer == null ? null : () => _step(newer.id),
                  ),
                ],
              ),
            ),
            if (showGraph &&
                (readout != null || statsLine != null || prediction != null))
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    _linesPadding, 0, _linesPadding, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (readout != null)
                      Text(readout,
                          key: const Key('photo_viewer_cursor_readout'),
                          textAlign: TextAlign.center,
                          style: AppTypography.monoXs.copyWith(
                              color: AppColors.textMute, letterSpacing: 1.5)),
                    if (readout != null && statsLine != null)
                      const SizedBox(height: 4),
                    if (statsLine != null)
                      Text(statsLine,
                          key: const Key('photo_viewer_stats'),
                          textAlign: TextAlign.center,
                          style: AppTypography.bodySm
                              .copyWith(color: AppColors.accent)),
                    if (prediction != null) ...[
                      if (readout != null || statsLine != null)
                        const SizedBox(height: 4),
                      Text(prediction,
                          key: const Key('photo_viewer_prediction'),
                          textAlign: TextAlign.center,
                          style: _predictionStyle),
                    ],
                  ],
                ),
              ),
            if (showGraph)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 16, 12),
                child: PhotoTimelineGraphView(
                  graph: graph,
                  cursorIndex: cursor,
                  onCursor: _onCursor,
                  onRelease: _commitScrub,
                  // A chip of the photo lane: that day's latest photo.
                  onPhotoMarkerTap: (m) => _step(m.photoIds.last),
                  boxHeight: photoTimelineGraphHeight(body.maxHeight,
                      sentenceHeight: sentenceHeight),
                  target: target > 0 ? target : 0,
                  progress: goalDrawing == null
                      ? null
                      : WeightTrendProgress(
                          lose: goalDrawing.lose, toGoKg: goalDrawing.toGoKg),
                ),
              ),
          ],
        );
        }),
      ),
      ),
    );
  }

  /// The photo with its tap area (OI-659): a tap shows the photo alone (the
  /// date row, the lines and the graph are not built, so it takes the body),
  /// a second tap brings them back. It wraps EVERY state of the photo, so a
  /// loading or failed photo can still leave the photo-only view; the failed
  /// tile's RETRY keeps its own tap.
  Widget _photoArea(PhotoTimelineEntry photo, bool photoOnly) => Semantics(
        button: true,
        label:
            photoOnly ? kPhotoViewerShowDetails : kPhotoViewerShowFullScreen,
        child: GestureDetector(
          key: const Key('photo_viewer_image_tap'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_closing || !mounted) return;
            setState(() => _photoOnly = !_photoOnly);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              _photo(photo),
              // The hint that the photo can be tapped.
              Positioned(
                top: 6,
                right: 14,
                child: IgnorePointer(
                  child: Icon(
                      photoOnly ? Icons.fullscreen_exit : Icons.fullscreen,
                      size: 18,
                      color: AppColors.textDim),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _photo(PhotoTimelineEntry photo) {
    final bytes = ref.watch(progressPhotoBytesProvider(photo.storagePath));
    Widget failed() {
      _kept = null;
      return _failed(photo);
    }

    return bytes.when(
      // While the next photo loads, the last one drawn stays (under its own
      // id and label); the very first load shows the skeleton.
      loading: () {
        final kept = _kept;
        return kept == null
            ? const _PhotoSkeleton()
            : _image(kept.id, kept.label, kept.bytes,
                onError: () => const _PhotoSkeleton());
      },
      error: (_, _) => failed(),
      data: (Uint8List? data) {
        if (data == null) return failed();
        final label = ProgressPhotoCopy.viewerPhotoLabel(
            photoTimelineDateLabel(photo.day));
        _kept = (id: photo.id, label: label, bytes: data);
        return _image(photo.id, label, data, onError: () => _failed(photo));
      },
    );
  }

  /// Keyed by the photo drawn, so a zoom never carries over to another photo.
  Widget _image(String id, String label, Uint8List data,
          {required Widget Function() onError}) =>
      KeyedSubtree(
        key: ValueKey('photo_viewer_zoom_$id'),
        child: InteractiveViewer(
          key: const Key('photo_viewer_image'),
          maxScale: 4,
          child: Center(
            child: Image.memory(
              data,
              semanticLabel: label,
              fit: BoxFit.contain,
              cacheWidth: 2048,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => onError(),
            ),
          ),
        ),
      );

  Widget _failed(PhotoTimelineEntry photo) => Center(
        key: const Key('photo_viewer_failed'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.image_not_supported_outlined,
                size: 28, color: AppColors.textDim),
            const SizedBox(height: 10),
            Text(ProgressPhotoCopy.viewerLoadFailed,
                style: AppTypography.bodySm.copyWith(color: AppColors.textDim)),
            const SizedBox(height: 6),
            TextButton(
              key: const Key('photo_viewer_retry'),
              onPressed: () {
                // Bytes that arrived but would not decode are held by the
                // source: forget them, or the retry would get them again.
                ref
                    .read(progressPhotoBytesSourceProvider)
                    .evict(photo.storagePath);
                ref.invalidate(progressPhotoBytesProvider(photo.storagePath));
              },
              child: Text(ProgressPhotoCopy.viewerRetry,
                  style: AppTypography.mono.copyWith(
                      color: AppColors.accent,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
}

/// The photo area while the bytes load: a quiet card-coloured block.
class _PhotoSkeleton extends StatelessWidget {
  const _PhotoSkeleton();

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('photo_viewer_loading'),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line2),
        ),
      );
}
