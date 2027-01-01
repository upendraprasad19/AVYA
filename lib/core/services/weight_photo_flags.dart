import 'hive_service.dart';

/// Kill switch for the weekly photo check-in row on the weight sheet (weight
/// photo timeline, slice 1; plan `docs/plans/weight-photo-checkin.md`, 3.4).
///
/// The row is ON by default. `configBox['disable_weight_photo_checkin'] ==
/// true` hides it, and the sheet's tree is then exactly what it was before
/// the row existed. Total: an absent key, a value of another type, an
/// unopened box or a missing Hive all read "not disabled". The debug-only dev
/// panel is the only writer (`dev_panel_screen.dart`, "KILL photo check-in
/// row"), so a release build has no switch, and a stored `true` does not
/// survive a sign-out
/// (`UserRepository.clearAllData` clears `configBox`), like the other
/// `disable_*` switches kept there.
bool weightPhotoCheckInDisabled() {
  try {
    return HiveService.instance.configBox
            .get('disable_weight_photo_checkin') ==
        true;
  } catch (_) {
    return false;
  }
}
