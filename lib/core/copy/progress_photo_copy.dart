/// Copy for the progress-photo free weekly cap (OI-348 Landing 3c, founder
/// call 2026-11-26: 1 free photo per IST week, no cap for PRO).
/// No line says "unlimited": the paywall surfaces ban the word
/// (`chat_limit_part_b_client_test.dart`).
///
/// Const-only, no em dashes. Every line except [goPro] is neutral and safe in
/// a build that sells nothing (`PurchaseMode.none`, ADR-0022); [goPro] is
/// drawn only when `showsUpgradeAffordance()` is true.
library;

class ProgressPhotoCopy {
  ProgressPhotoCopy._();

  /// Snackbar when a free user already holds this IST week's photo (the
  /// client pre-check, or the server's refusal).
  static const String weeklyUsed =
      "This week's free photo is in. Next one from Monday. PRO has no weekly limit.";

  /// The snackbar's action in a build that can sell PRO.
  static const String goPro = 'GO PRO';

  /// Caption shown to a free user above the gallery and in the empty state.
  static const String freeCaption = 'FREE · 1 PHOTO A WEEK';

  /// The Photos hub's Progress subtitle for a user who is not PRO.
  static const String hubSubtitleFree =
      '1 free photo a week · no limit with PRO';

  /// The crop step after a progress photo is picked (photo-crop 2b): its
  /// title and the two rotate buttons' tooltips.
  static const String cropTitle = 'Crop photo';
  static const String cropRotateLeft = 'Rotate left';
  static const String cropRotateRight = 'Rotate right';

  /// The paywall feature label (letterhead: "<label> is a PRO feature").
  static const String paywallFeature = 'No-Limit Progress Photos';

  /// The paywall subtitle for [paywallFeature].
  static const String paywallSubtitle =
      'One free photo a week. PRO has no weekly limit, so every check-in counts.';

  // ── Weekly photo check-in on the weight sheet (weight photo timeline,
  // slice 1). Founder decision D4: nothing on that sheet sells or names the
  // paid tier, so none of these lines does, snackbars included. ──────────

  /// The row's label while this IST week's photo is still open.
  static const String checkInOpen = "THIS WEEK'S PHOTO CHECK-IN";

  /// The row's label once a photo is held this IST week.
  static const String checkInDone = "THIS WEEK'S PHOTO CHECK-IN DONE";

  /// The row's button.
  static const String checkInAdd = 'ADD PHOTO';

  /// The link under the done label, for a user with no weekly limit.
  static const String checkInAddAnother = 'ADD ANOTHER PHOTO';

  /// Snackbar: the photo is in.
  static const String checkInSaved = 'Photo check-in saved';

  /// Snackbar: the week's photo is already held (client check or server).
  static const String checkInWeeklyUsed =
      "This week's photo is already in. Next one from Monday.";

  /// Snackbar: the server could not take the photo right now.
  static const String checkInTryLater =
      "Couldn't add the photo just now. Try again in a minute.";

  /// Snackbar: the upload failed.
  static const String checkInFailed = 'Photo upload failed. Try again.';

  // --- The photo viewer a green dot on the weight graph opens (weight
  // photo timeline, slice 2b-i). Plain lines; nothing here names the paid tier.

  /// The photo could not be fetched (no network, a deleted photo).
  static const String viewerLoadFailed = 'Could not load this photo';

  static const String viewerRetry = 'RETRY';

  /// "1 of 3": the position inside the tapped ring's photos, 1 = the latest.
  static String viewerCounter(int k, int n) => '$k of $n';

  /// Semantics / tooltip labels of the viewer's three buttons.
  static const String viewerBack = 'Older photo';
  static const String viewerNext = 'Newer photo';
  static const String viewerClose = 'Close';

  /// Screen-reader label of the photo itself; [date] is "7 Dec 2026".
  static String viewerPhotoLabel(String date) => 'Progress photo, $date';

  // --- The lines under the photo (slice 2b-ii PR C). Plain numbers; the
  // prediction line is the Journey card's own sentence, not copy of this file.

  /// "3.2 of 8.0 kg done": progress from the first weigh-in towards the target.
  static String viewerDoneOfTotal(double done, double total) =>
      '${done.toStringAsFixed(1)} of ${total.toStringAsFixed(1)} kg done';

  /// "−1.4 kg since 12 Oct 2026"; [change] is the app's signed change text.
  static String viewerChangeSince(String change, String date) =>
      '$change since $date';

  /// "12 Nov 2026 · 86.4 kg": the day (and its weigh-in) the graph's cursor
  /// is on, shown only while that is not the photo's own day.
  static String viewerCursorReadout(String date, double? weightKg) =>
      weightKg == null ? date : '$date · ${weightKg.toStringAsFixed(1)} kg';

  // --- Then vs now (weight photo timeline, slice 3a): two photos in one
  // frame with a divider the finger moves. Plain lines.

  /// The viewer's button that opens the screen.
  static const String thenVsNowOpen = 'THEN VS NOW';
  static const String thenVsNowTitle = 'Then vs now';
  static const String thenVsNowThen = 'THEN';
  static const String thenVsNowNow = 'NOW';
  static const String thenVsNowPickTitle = 'Choose a photo';
  static const String thenVsNowPickDone = 'DONE';

  /// Screen-reader labels of the two date labels (each opens the photo list).
  static const String thenVsNowPickThen = 'Choose the THEN photo';
  static const String thenVsNowPickNow = 'Choose the NOW photo';

  /// "−3.2 kg in 54 days"; [change] is the app's signed change text.
  static String thenVsNowChangeInDays(String change, int days) =>
      '$change in ${days == 1 ? '1 day' : '$days days'}';

  static String thenVsNowChangeSameDay(String change) => '$change, same day';

  /// A weight is unknown: only the time between the two photos.
  static String thenVsNowDaysApart(int days) =>
      days == 1 ? '1 day apart' : '$days days apart';
  static const String thenVsNowSameDay = 'Same day';

  /// Screen-reader name and value of the divider.
  static const String thenVsNowSlider = 'Divider between the two photos';
  static String thenVsNowSliderValue(int percent) =>
      '$percent percent of THEN shown';
}
