/// What `AuthNotifier.signOut()` tells its caller (OI-208, piece C2).
///
/// Before this the method returned `Future<void>` and swallowed everything, so
/// a teardown that hit its 20 s ceiling (or one the OI-526 gate skipped)
/// returned normally and no caller could react. The value is decided by
/// `classifySignOut` (`sign_out_runner.dart`); the table is in
/// `docs/plans/oi208-signout-outcome.md` section 2.3.
enum SignOutOutcome {
  /// The teardown finished inside the ceiling with no step skipped, or the
  /// kill switch restored the old path, or a web ceiling with nothing bound.
  completed,

  /// The ceiling fired and the bounded recovery's identity release returned
  /// inside its bound. "Attempted", not "cleared": every SDK failure inside
  /// `releaseDeviceSessionIdentity` is swallowed. Silent for the user.
  recovered,

  /// The ceiling fired and the recovery hit its bound or threw. The user is
  /// told, in words that claim no cause.
  unrecovered,

  /// Another user signed in while the sign-out was running, so a step was
  /// skipped (or the recovery stood down). Silent: the router sends an
  /// authenticated user home.
  superseded,

  /// The signed-in user is still signed in: a ceiling or throw BEFORE the
  /// teardown's `auth.signOut()` step, or a spurious same-user `signedIn`
  /// that made the OI-526 gate skip every step. The user is told and stays
  /// where they are.
  notSignedOut;

  /// True when the caller shows a notice.
  bool get needsNotice => this == unrecovered || this == notSignedOut;

  /// True when the caller continues to `/sign-in` (as every caller did
  /// before). False only for [notSignedOut]: the router would bounce a user
  /// who is still authenticated.
  bool get shouldLeaveForSignIn => this != notSignedOut;
}
