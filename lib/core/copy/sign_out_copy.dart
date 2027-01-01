/// Sign-out notices (OI-208, piece C2): the two lines a caller shows when
/// `AuthNotifier.signOut()` could not report a clean finish.
///
/// Constants only (no Flutter, no Hive). Neither line claims a cause or a
/// time: the abandoned teardown is not cancelled and may still finish the
/// sign-out seconds later, and a swallowed SDK failure cannot be seen, so the
/// words must stay true under every outcome. No em dashes (the app uses a
/// middle dot where it needs a separator).
///
/// A caller never types these literals; it goes through
/// `showSignOutNotice` (`lib/features/auth/services/sign_out_outcome_notice.dart`).
library;

class SignOutCopy {
  const SignOutCopy._();

  /// The question before every sign-out. A sign-out empties the phone.
  static const String confirm =
      'Are you sure you want to sign out? Your data is removed from this '
      'device and comes back when you sign in again.';

  /// While what the cloud does not have yet is sent.
  static const String savingFirst = 'Saving your latest changes…';

  /// That did not work.
  static const String unsentQuestion =
      "Some changes haven't been saved online yet. If you sign out now, they "
      'are lost. Sign out anyway?';
  static const String stay = 'STAY SIGNED IN';
  static const String leaveAnyway = 'Sign Out';

  /// The ceiling fired and the bounded identity release hit its bound or
  /// threw (phones only: nothing is bound on web).
  static const String unrecovered =
      'Signed out. Some device settings may take a moment to clear.';

  /// The account was deleted, on another phone or from this one (OI-763).
  static const String accountDeleted =
      'This account was deleted. Its data has been cleared from this device.';

  /// The same, when the clearing did not end well.
  static const String accountDeletedDataLeft =
      'This account was deleted. Some of its data may still be on this device: '
      'clear the data of this app or website to remove it.';

  /// The user is, or may still be, signed in: a ceiling or throw before the
  /// session was ended, or a sign-in that arrived while the sign-out ran.
  static const String notSignedOut =
      'Sign-out is taking longer than expected. If you are still signed in, '
      'tap SIGN OUT again.';
}
