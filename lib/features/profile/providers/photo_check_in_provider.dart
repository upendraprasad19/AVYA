import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';

/// What the weight sheet's weekly photo check-in row shows (weight photo
/// timeline, slice 1; plan `docs/plans/weight-photo-checkin.md`, 3.2).
class PhotoCheckInState {
  const PhotoCheckInState({
    required this.doneThisWeek,
    required this.canAddMore,
  });

  /// A photo is held in this IST week (Monday 00:00 IST), by the local index.
  final bool doneThisWeek;

  /// Whether the row offers "add another photo" once the week's check-in is
  /// done. DISPLAY ONLY (the local PRO state): the tap itself always runs the
  /// server-verified gate, and the server enforces the free cap whatever this
  /// says.
  final bool canAddMore;
}

/// Reads the local [ProgressPhotoIndex]. Rebuilds when the index is written
/// (its `revision`), on sign-in / sign-out / account switch (the auth token),
/// after a completed restore, when the PRO state changes, and at the day
/// rollover (Monday 00:00 IST reopens the week:
/// `DayRolloverObserver._doRolloverWithRef`).
///
/// The anonymous token returns the empty state BEFORE the box is read and
/// before the listener is added (the sign-out and account-switch window).
class PhotoCheckInNotifier extends Notifier<PhotoCheckInState> {
  @override
  PhotoCheckInState build() {
    final token = ref.watch(authUserIdTokenProvider);
    if (token == '<anon>') {
      return const PhotoCheckInState(doneThisWeek: false, canAddMore: false);
    }
    ref.watch(restoreCompletedTickProvider);
    final isPro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
    final revision = ProgressPhotoIndex.revision;
    void onChange() => ref.invalidateSelf();
    revision.addListener(onChange);
    ref.onDispose(() => revision.removeListener(onChange));
    return PhotoCheckInState(
      doneThisWeek: photoHeldThisIstWeek(ProgressPhotoIndex.read(), nowWall()),
      canAddMore: isPro,
    );
  }
}

final photoCheckInProvider =
    NotifierProvider<PhotoCheckInNotifier, PhotoCheckInState>(
        PhotoCheckInNotifier.new);
