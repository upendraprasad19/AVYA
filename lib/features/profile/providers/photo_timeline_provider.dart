import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

/// One progress photo on the weight photo timeline (slice 2b-i, plan
/// `docs/plans/weight-photo-markers.md`).
class PhotoTimelineEntry {
  const PhotoTimelineEntry({
    required this.id,
    required this.storagePath,
    required this.day,
    required this.takenAt,
    required this.weightKg,
  });

  final String id;
  final String storagePath;

  /// UTC calendar day of the IST date the photo was taken on: the same day
  /// key the weight graph uses for a weigh-in.
  final DateTime day;

  /// The capture instant. Orders the list, also within one day.
  final DateTime takenAt;

  /// The weight saved with the photo; null when none was, or when the stored
  /// value is not a finite number above 0 (the weigh-in rule).
  final double? weightKg;
}

/// The index rows as timeline entries, OLDEST first (capture time, then id).
/// A row with an unreadable `taken_at`, or an empty id or storage path, is
/// skipped.
List<PhotoTimelineEntry> photoTimelineEntriesOf(
    Iterable<Map<String, dynamic>> rows) {
  final out = <PhotoTimelineEntry>[];
  for (final r in rows) {
    final id = r['id'];
    final path = r['storage_path'];
    final takenRaw = r['taken_at'];
    if (id is! String || id.isEmpty) continue;
    if (path is! String || path.isEmpty) continue;
    final takenAt = parseStorageInstant(takenRaw is String ? takenRaw : null);
    if (takenAt == null) continue;
    final ist = istDateOf(takenAt);
    final w = r['weight_kg_at_time'];
    final kg = w is num ? w.toDouble() : null;
    out.add(PhotoTimelineEntry(
      id: id,
      storagePath: path,
      day: DateTime.utc(ist.year, ist.month, ist.day),
      takenAt: takenAt,
      weightKg: kg != null && kg.isFinite && kg > 0 ? kg : null,
    ));
  }
  out.sort((a, b) {
    final c = a.takenAt.compareTo(b.takenAt);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  return out;
}

/// The entries as the weight graph takes them. The ONE conversion: the Home
/// weight card and the viewer's graph both use it, so their rings agree.
List<WeightTrendPhoto> weightTrendPhotosOf(List<PhotoTimelineEntry> entries) =>
    [
      for (final p in entries)
        WeightTrendPhoto(
            id: p.id, day: p.day, takenAt: p.takenAt, weightKg: p.weightKg),
    ];

/// The signed-in user's progress photos from the local [ProgressPhotoIndex].
/// Rebuilds when the index is written (its `revision`), on sign-in / sign-out
/// / account switch (the auth token) and after a completed restore.
///
/// The anonymous token returns the empty list BEFORE the box is read and
/// before the listener is added. This build never starts a refresh (a refresh
/// bumps `revision`, which this build listens to): the Home weight card does,
/// through `ProgressPhotoRepository.refreshIndexIfStale`.
class PhotoTimelineNotifier extends Notifier<List<PhotoTimelineEntry>> {
  @override
  List<PhotoTimelineEntry> build() {
    final token = ref.watch(authUserIdTokenProvider);
    if (token == '<anon>') return const [];
    ref.watch(restoreCompletedTickProvider);
    final revision = ProgressPhotoIndex.revision;
    void onChange() => ref.invalidateSelf();
    revision.addListener(onChange);
    ref.onDispose(() => revision.removeListener(onChange));
    return photoTimelineEntriesOf(ProgressPhotoIndex.read());
  }
}

final photoTimelineProvider =
    NotifierProvider<PhotoTimelineNotifier, List<PhotoTimelineEntry>>(
        PhotoTimelineNotifier.new);
