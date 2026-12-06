import 'package:flutter/foundation.dart';

import '../../../core/services/hive_service.dart';
import '../../../core/services/hive_user_session.dart';
import '../repositories/progress_photo_repository.dart'
    show parseStorageInstant, progressPhotoWeekStartUtc;

/// The local copy of the signed-in user's `progress_photos` rows (weight photo
/// timeline, slice 1; plan `docs/plans/weight-photo-checkin.md`).
///
/// One `userBox` key holding a `List` of maps, newest first, each with the
/// row's own column names: `id`, `storage_path`, `body_area`, `taken_at`,
/// `weight_kg_at_time`, `created_at`. No signed URL is stored. At most the
/// newest 400 rows (the size of `ProgressPhotoRepository.refreshIndex`'s read).
/// It is a copy of a cloud table: never pushed, never restored; the refresh
/// refills it. `userBox` is user-scoped, so the sign-out wipe removes it.
///
/// OWNER RULE (every writer). The caller passes [ownerAtStart], the value of
/// [HiveUserSession.currentOwnerFullId] it read BEFORE its first await. A
/// writer writes only when that value is non-null and still the current owner,
/// so a read or an upload that started for one account can never land in
/// another account's box. During a sign-out wipe the owner is null (it is
/// cleared before the first close), so no separate wipe clause is needed.
/// Writers and [read] never throw. A successful write bumps [revision]; a
/// refused one bumps nothing.
class ProgressPhotoIndex {
  ProgressPhotoIndex._();

  static const String key = 'progress_photo_index';

  /// Bumped once per successful write. `photoCheckInProvider` listens to it.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// The stored rows, newest first. Total: a closed box, a missing Hive, a
  /// value of another shape or a non-map entry all read as "no rows".
  static List<Map<String, dynamic>> read() {
    try {
      final raw = HiveService.instance.userBox.get(key);
      if (raw is! List) return const [];
      return [
        for (final e in raw)
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// A capture's row insert succeeded: put [row] first. A row with the same
  /// id is replaced.
  static Future<bool> recordCaptured(
      String? ownerAtStart, Map<String, dynamic> row) {
    return _write(ownerAtStart, (rows) {
      final id = row['id'];
      return [
        Map<String, dynamic>.from(row),
        for (final r in rows)
          if (r['id'] != id) r,
      ];
    });
  }

  /// A photo's row was deleted (or is already gone on the server): drop it.
  static Future<bool> recordDeleted(String? ownerAtStart, String id) {
    return _write(ownerAtStart, (rows) => [
          for (final r in rows)
            if (r['id'] != id) r,
        ]);
  }

  /// A cloud read returned [rows]: replace the whole list, but ONLY when no
  /// local write landed since the read started ([revisionAtStart] is the
  /// [revision] value read before the read's first await). A capture or a
  /// delete that finished in between wins; the next refresh picks the cloud
  /// up. A skipped refresh bumps nothing.
  static Future<bool> recordRefreshed(
    String? ownerAtStart,
    List<Map<String, dynamic>> rows,
    int revisionAtStart,
  ) {
    if (revision.value != revisionAtStart) return Future.value(false);
    return _write(ownerAtStart, (_) => [
          for (final r in rows) Map<String, dynamic>.from(r),
        ]);
  }

  static Future<bool> _write(
    String? ownerAtStart,
    List<Map<String, dynamic>> Function(List<Map<String, dynamic>> rows) change,
  ) async {
    try {
      if (!_ownerStillCurrent(ownerAtStart)) return false;
      final next = change(read());
      await HiveService.instance.userBox.put(key, next);
      revision.value++;
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _ownerStillCurrent(String? ownerAtStart) =>
      ownerAtStart != null &&
      ownerAtStart == HiveUserSession.currentOwnerFullId;
}

/// Does [rows] hold a photo of the IST week that contains [now]? The week is
/// the server's (Monday 00:00 IST, `progressPhotoWeekStartUtc`), judged on the
/// row's `created_at` and, when that is unreadable, its `taken_at`. A row with
/// neither readable is not counted.
bool photoHeldThisIstWeek(Iterable<Map<String, dynamic>> rows, DateTime now) {
  final start = progressPhotoWeekStartUtc(now);
  for (final r in rows) {
    final at = parseStorageInstant(_asString(r['created_at'])) ??
        parseStorageInstant(_asString(r['taken_at']));
    if (at != null && !at.isBefore(start)) return true;
  }
  return false;
}

String? _asString(Object? v) => v is String ? v : null;
