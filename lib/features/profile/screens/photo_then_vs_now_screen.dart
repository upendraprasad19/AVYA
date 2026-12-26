import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';

import '../providers/photo_timeline_provider.dart';
import '../services/photo_then_vs_now.dart';
import '../services/photo_timeline_view.dart';
import '../services/progress_photo_bytes.dart';

/// Then vs now (weight photo timeline, slice 3a; plan
/// `docs/plans/weight-photo-then-vs-now.md`): two of the user's progress
/// photos in ONE frame, the older on the left, divided by a gold line the
/// finger moves; under it each photo's date and weight and the difference.
///
/// It starts on the first and the latest photo; a tap on either label lists
/// the photos INSIDE this screen (never a route above it: at an account
/// change a sheet would be left behind with the old account's list).
///
/// Like the viewer that opens it, it closes itself exactly once when the
/// account changes and when fewer than two photos are left, and while it
/// closes it draws nothing.
class PhotoThenVsNowScreen extends ConsumerStatefulWidget {
  const PhotoThenVsNowScreen({super.key});

  /// The frame never gets less than this; the labels under it scroll instead.
  static const double frameMinHeight = 160;

  @override
  ConsumerState<PhotoThenVsNowScreen> createState() =>
      _PhotoThenVsNowScreenState();
}

enum _Side { loading, failed, ready }

class _PhotoThenVsNowScreenState extends ConsumerState<PhotoThenVsNowScreen> {
  /// The chosen photos, by id (null: the first and the latest). Normalised to
  /// the resolved pair after every pick.
  String? _thenId;
  String? _nowId;
  double _split = 0.5;
  bool _closing = false;

  /// The slot whose photo list is open (true: THEN, false: NOW), else null.
  bool? _picking;

  /// Storage paths whose bytes arrived but would not decode.
  final Set<String> _undecodable = {};

  @override
  void initState() {
    super.initState();
    ref.listenManual<String>(authUserIdTokenProvider, (previous, next) {
      if (previous == next) return;
      _closeOnce();
    });
  }

  /// The viewer's own rule: off the navigator exactly ONCE; a pop when this
  /// is the current route, removed from under whatever is above it otherwise.
  void _closeOnce() {
    if (_closing || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    // No setState (the viewer's rule): this can run from a provider listener
    // while another widget builds. Whatever rebuilds this screen next finds
    // the flag and draws nothing.
    _closing = true;
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  void _setSplit(double split) {
    if (_closing || !mounted) return;
    setState(() => _split = split.clamp(0.0, 1.0));
  }

  void _togglePicker(bool forThen) {
    if (_closing) return;
    setState(() => _picking = _picking == forThen ? null : forThen);
  }

  void _pick(List<PhotoTimelineEntry> photos, String id) {
    final forThen = _picking;
    if (forThen == null || _closing) return;
    final pair = thenVsNowPick(photos,
        thenId: _thenId, nowId: _nowId, forThen: forThen, id: id);
    setState(() {
      if (pair != null) {
        _thenId = pair.then.id;
        _nowId = pair.now.id;
      }
      _picking = null;
    });
  }

  void _markUndecodable(String path) {
    if (_undecodable.contains(path)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closing) return;
      setState(() => _undecodable.add(path));
    });
  }

  void _retry(String path) {
    if (_closing) return;
    setState(() => _undecodable.remove(path));
    // Bytes that arrived but would not decode are held by the source: forget
    // them, or the retry would get them again.
    ref.read(progressPhotoBytesSourceProvider).evict(path);
    ref.invalidate(progressPhotoBytesProvider(path));
  }

  _Side _sideOf(AsyncValue<Uint8List?> bytes, String path) {
    if (bytes.isLoading) return _Side.loading;
    if (bytes.hasError || bytes.value == null) return _Side.failed;
    return _undecodable.contains(path) ? _Side.failed : _Side.ready;
  }

  @override
  Widget build(BuildContext context) {
    // Closing: never the next account's list or photos, not even for the
    // closing animation.
    if (_closing) return const Scaffold(backgroundColor: AppColors.bg);
    final photos = ref.watch(photoTimelineProvider);
    final pair = thenVsNowPair(photos, thenId: _thenId, nowId: _nowId);
    if (pair == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeOnce());
      return const Scaffold(backgroundColor: AppColors.bg);
    }
    final weighIns = ref.watch(weightHistoryProvider);
    final thenKg = photoTimelineWeightFor(pair.then, weighIns);
    final nowKg = photoTimelineWeightFor(pair.now, weighIns);
    final thenBytes =
        ref.watch(progressPhotoBytesProvider(pair.then.storagePath));
    final nowBytes = ref.watch(progressPhotoBytesProvider(pair.now.storagePath));
    final thenSide = _sideOf(thenBytes, pair.then.storagePath);
    final nowSide = _sideOf(nowBytes, pair.now.storagePath);
    final canPick = photos.length > 2;
    // Nothing to pick any more: the list must not reopen by itself when a
    // third photo arrives later.
    if (!canPick) _picking = null;
    final picking = _picking;

    return PopScope(
      canPop: picking == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _picking != null) setState(() => _picking = null);
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('then_vs_now_close'),
                      tooltip: ProgressPhotoCopy.viewerClose,
                      icon:
                          const Icon(Icons.close, color: AppColors.textPrimary),
                      onPressed: _closeOnce,
                    ),
                    Expanded(
                      child: Text(ProgressPhotoCopy.thenVsNowTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.h3
                              .copyWith(color: AppColors.textPrimary)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(builder: (context, body) {
                  final below = (body.maxHeight -
                          PhotoThenVsNowScreen.frameMinHeight)
                      .clamp(0.0, double.infinity);
                  return Column(
                    children: [
                      Expanded(
                        child: picking != null
                            ? _picker(photos, pair, weighIns, picking)
                            : _CompareFrame(
                                split: _split,
                                onSplit: _setSplit,
                                then: _photo(pair.then, thenBytes, thenSide,
                                    then: true),
                                now: _photo(pair.now, nowBytes, nowSide,
                                    then: false),
                              ),
                      ),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: below),
                        child: SingleChildScrollView(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: _label(pair.then, thenKg, thenSide,
                                          then: true,
                                          canPick: canPick,
                                          picking: picking == true),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _label(pair.now, nowKg, nowSide,
                                          then: false,
                                          canPick: canPick,
                                          picking: picking == false),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  thenVsNowDifference(
                                      thenKg: thenKg,
                                      nowKg: nowKg,
                                      days: thenVsNowDays(pair.then, pair.now)),
                                  key: const Key('then_vs_now_difference'),
                                  textAlign: TextAlign.center,
                                  style: AppTypography.body
                                      .copyWith(color: AppColors.accent),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One photo of the frame. Loading or failed: a plain tile with no
  /// controls (the label under the frame says so and holds RETRY, because
  /// inside the frame the other photo would cover it).
  Widget _photo(PhotoTimelineEntry photo, AsyncValue<Uint8List?> bytes,
      _Side side,
      {required bool then}) {
    final slot = then ? 'then' : 'now';
    final data = side == _Side.ready ? bytes.value : null;
    if (data == null) {
      return ColoredBox(
          key: Key('then_vs_now_tile_$slot'), color: AppColors.card);
    }
    return LayoutBuilder(builder: (context, box) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final w = box.maxWidth.isFinite ? box.maxWidth * dpr : 1080.0;
      return SizedBox.expand(
        child: Image.memory(
          data,
          key: Key('then_vs_now_image_$slot'),
          semanticLabel: ProgressPhotoCopy.viewerPhotoLabel(
              photoTimelineDateLabel(photo.day)),
          fit: BoxFit.cover,
          cacheWidth: w.round().clamp(1, 2160),
          gaplessPlayback: true,
          errorBuilder: (_, _, _) {
            _markUndecodable(photo.storagePath);
            return const ColoredBox(color: AppColors.card);
          },
        ),
      );
    });
  }

  /// A photo's label under the frame: THEN / NOW, the date, the weight. With
  /// more than two photos it opens the photo list for its slot. A failed
  /// photo keeps its date and weight (they are local and feed the difference
  /// line) and shows RETRY beside (never inside) the tap target.
  Widget _label(PhotoTimelineEntry photo, double? kg, _Side side,
      {required bool then, required bool canPick, required bool picking}) {
    final slot = then ? 'then' : 'now';
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
                then
                    ? ProgressPhotoCopy.thenVsNowThen
                    : ProgressPhotoCopy.thenVsNowNow,
                style: AppTypography.mono.copyWith(
                    color: picking ? AppColors.accent : AppColors.textMute)),
            if (canPick)
              Icon(picking ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: picking ? AppColors.accent : AppColors.textMute),
          ],
        ),
        const SizedBox(height: 4),
        Text(photoTimelineDateLabel(photo.day),
            key: Key('then_vs_now_date_$slot'),
            style: AppTypography.titleS.copyWith(color: AppColors.textPrimary)),
        if (kg != null) ...[
          const SizedBox(height: 2),
          Text('${kg.toStringAsFixed(1)} kg',
              key: Key('then_vs_now_weight_$slot'),
              style: AppTypography.mono
                  .copyWith(color: AppColors.textMute, letterSpacing: 1.5)),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (canPick)
          Semantics(
            button: true,
            label: then
                ? ProgressPhotoCopy.thenVsNowPickThen
                : ProgressPhotoCopy.thenVsNowPickNow,
            child: InkWell(
              key: Key('then_vs_now_pick_$slot'),
              onTap: () => _togglePicker(then),
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: text),
            ),
          )
        else
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: text),
        if (side == _Side.failed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.image_not_supported_outlined,
                  size: 16, color: AppColors.textDim),
              TextButton(
                key: Key('then_vs_now_retry_$slot'),
                onPressed: () => _retry(photo.storagePath),
                child: Text(ProgressPhotoCopy.viewerRetry,
                    semanticsLabel:
                        '${ProgressPhotoCopy.viewerLoadFailed}. ${ProgressPhotoCopy.viewerRetry}',
                    style: AppTypography.mono.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 2,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
      ],
    );
  }

  /// The photo list for one slot, newest first, in place of the frame. Built
  /// from the live list on every build.
  Widget _picker(List<PhotoTimelineEntry> photos, ThenVsNowPair pair,
      List<WeightEntryData> weighIns, bool forThen) {
    final inSlot = forThen ? pair.then.id : pair.now.id;
    final other = forThen ? pair.now.id : pair.then.id;
    return Column(
      key: const Key('then_vs_now_picker'),
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(ProgressPhotoCopy.thenVsNowPickTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleS
                        .copyWith(color: AppColors.textPrimary)),
              ),
              TextButton(
                key: const Key('then_vs_now_picker_done'),
                onPressed: () => setState(() => _picking = null),
                child: Text(ProgressPhotoCopy.thenVsNowPickDone,
                    style: AppTypography.mono.copyWith(
                        color: AppColors.accent, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: photos.length,
            itemBuilder: (context, i) {
              final p = photos[photos.length - 1 - i];
              final kg = photoTimelineWeightFor(p, weighIns);
              final disabled = p.id == other;
              final color =
                  disabled ? AppColors.textDim : AppColors.textPrimary;
              return InkWell(
                key: Key('then_vs_now_option_${p.id}'),
                onTap: disabled ? null : () => _pick(photos, p.id),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(photoTimelineDateLabel(p.day),
                            style: AppTypography.body.copyWith(color: color)),
                      ),
                      if (kg != null)
                        Text('${kg.toStringAsFixed(1)} kg',
                            style: AppTypography.mono.copyWith(
                                color: AppColors.textMute, letterSpacing: 1.5)),
                      SizedBox(
                        width: 32,
                        child: p.id == inSlot
                            ? Icon(Icons.check,
                                key: Key('then_vs_now_check_${p.id}'),
                                size: 18,
                                color: AppColors.accent)
                            : null,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The two photos in one frame: [then] fills it, [now] fills it too but is
/// drawn only right of the divider. One detector on the whole frame owns the
/// drag and the tap; the handle is decoration.
class _CompareFrame extends StatelessWidget {
  const _CompareFrame({
    required this.split,
    required this.onSplit,
    required this.then,
    required this.now,
  });

  final double split;
  final ValueChanged<double> onSplit;
  final Widget then;
  final Widget now;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth;
        final height = box.maxHeight;
        void at(Offset p) => onSplit(thenVsNowSplit(p.dx, width));
        Widget tag(String text) => DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.bg.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text(text,
                    style: AppTypography.monoXs
                        .copyWith(color: AppColors.textPrimary)),
              ),
            );
        return Semantics(
          container: true,
          explicitChildNodes: true,
          slider: true,
          label: ProgressPhotoCopy.thenVsNowSlider,
          value: ProgressPhotoCopy.thenVsNowSliderValue((split * 100).round()),
          increasedValue: ProgressPhotoCopy.thenVsNowSliderValue(
              ((split + 0.1).clamp(0.0, 1.0) * 100).round()),
          decreasedValue: ProgressPhotoCopy.thenVsNowSliderValue(
              ((split - 0.1).clamp(0.0, 1.0) * 100).round()),
          onIncrease: () => onSplit(split + 0.1),
          onDecrease: () => onSplit(split - 0.1),
          child: GestureDetector(
            key: const Key('then_vs_now_frame'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => at(d.localPosition),
            onHorizontalDragStart: (d) => at(d.localPosition),
            onHorizontalDragUpdate: (d) => at(d.localPosition),
            child: Stack(
              fit: StackFit.expand,
              children: [
                then,
                ClipRect(
                  key: const Key('then_vs_now_clip'),
                  clipper: _RightOf(split),
                  child: now,
                ),
                Positioned(left: 8, bottom: 8, child: tag(ProgressPhotoCopy.thenVsNowThen)),
                Positioned(right: 8, bottom: 8, child: tag(ProgressPhotoCopy.thenVsNowNow)),
                Positioned(
                  left: split * width - 1,
                  top: 0,
                  bottom: 0,
                  width: 2,
                  child: const ColoredBox(color: AppColors.accent),
                ),
                Positioned(
                  key: const Key('then_vs_now_handle'),
                  left: thenVsNowHandleX(split, width) - 18,
                  top: height / 2 - 18,
                  width: 36,
                  height: 36,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                        color: AppColors.accent, shape: BoxShape.circle),
                    child: Icon(Icons.unfold_more,
                        size: 20, color: AppColors.bg),
                  ),
                ),
              ],
            ),
          ),
        );
      });
}

/// Keeps only what is right of the divider.
class _RightOf extends CustomClipper<Rect> {
  const _RightOf(this.split);
  final double split;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(size.width * split, 0, size.width, size.height);

  @override
  bool shouldReclip(_RightOf old) => old.split != split;
}
