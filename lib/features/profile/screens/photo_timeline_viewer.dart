import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';

import '../providers/photo_timeline_provider.dart';
import '../services/photo_timeline_view.dart';
import '../services/progress_photo_bytes.dart';

/// The progress-photo viewer a gold ring on the Home weight graph opens
/// (weight photo timeline, slice 2b-i; plan `docs/plans/weight-photo-markers.md`,
/// section 6).
///
/// The photo with its date and weight, "k of n" while inside the tapped
/// ring's photos, back (older) / next (newer) through ALL the user's photos,
/// close. Everything but the photo's bytes is local (Hive-first): a slow or
/// failed download never blocks the date, the weight or the buttons.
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

  @override
  void initState() {
    super.initState();
    // A sign-out, a sign-in or an account switch: these are not this
    // session's photos any more.
    ref.listenManual<String>(authUserIdTokenProvider, (previous, next) {
      if (previous != next) _closeOnce();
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

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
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
                  const Spacer(),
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
            Expanded(child: _photo(photo)),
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
                    onPressed: older == null
                        ? null
                        : () => setState(() => _selectedId = older.id),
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
                    onPressed: newer == null
                        ? null
                        : () => setState(() => _selectedId = newer.id),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photo(PhotoTimelineEntry photo) {
    final bytes = ref.watch(progressPhotoBytesProvider(photo.storagePath));
    return bytes.when(
      loading: () => const _PhotoSkeleton(),
      error: (_, _) => _failed(photo),
      data: (Uint8List? data) => data == null
          ? _failed(photo)
          : InteractiveViewer(
              key: const Key('photo_viewer_image'),
              maxScale: 4,
              child: Center(
                child: Image.memory(
                  data,
                  semanticLabel: ProgressPhotoCopy.viewerPhotoLabel(
                      photoTimelineDateLabel(photo.day)),
                  fit: BoxFit.contain,
                  cacheWidth: 2048,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => _failed(photo),
                ),
              ),
            ),
    );
  }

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
