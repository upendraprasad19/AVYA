// The deletion of an account, from the server's answer to a cleared device
// (OI-753, OI-431). No Flutter and no Hive: the screen hands in what it does.
//
// The server's answer does not always say what happened: the line can drop, or
// the time run out, after the account is gone. Then the sign-in service is
// asked, which knows no user any more (`user_not_found`). Until OI-431 the next
// try met a 401 and read "Your session expired" for a deletion that had worked.

import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, FunctionException;

/// The server answered, and named the error in a body of its own.
class DeletionError implements Exception {
  const DeletionError(this.code);
  final String code;

  @override
  String toString() => 'DeletionError: $code';
}

/// The case of a deletion that failed with [e]. `refused`: the server answered
/// that the account is still there. `generic`: any other fault, or no answer we
/// can read (no connection, the time limit), so nobody knows.
String deleteAccountErrorCode(Object e) {
  if (e is DeletionError) return e.code;
  final msg = e.toString();
  if ((e is FunctionException && e.status == 401) ||
      msg.contains('No active session')) {
    // Stale/expired session token — either the EF returned 401, OR
    // callFunction's hard-refresh threw "No active session" because the
    // refresh token was dead (the common backgrounded-web logged-out case
    // the Hermes E-pass flagged — a plain Exception, not a
    // FunctionException). Obs#9: used to fall through to the opaque generic.
    return 'session_expired';
  }
  // OI-162 slice 4 (f2c8d5): the delete_account rate limit (5/hour) is live
  // via consume_quota. Without this branch a genuine 429 reads as a real
  // failure rather than a wait-and-retry.
  if (e is FunctionException && e.status == 429) return 'rate_limited';
  if (msg.contains('confirmation_token_mismatch')) {
    return 'confirmation_token_mismatch';
  }
  // The one 500 of the function that says where the account is. Another one can
  // be the platform's own, before or after anything was done.
  if (msg.contains('auth_delete_failed')) return 'refused';
  // Nothing is erased: the server could not stop the renewal (its own alert
  // tells us). The user says how to go on.
  for (final code in billingNotStopped) {
    if (msg.contains(code)) return code;
  }
  return 'generic';
}

/// What the user reads for [code]. `cleanup`: the account is gone, but not
/// everything on this device.
String deleteAccountErrorText(String code) => switch (code) {
      'session_expired' =>
        'Your session expired. Sign out, sign back in, then try again.',
      'confirmation_token_mismatch' =>
        "Confirmation didn't match. Please try again.",
      'rate_limited' =>
        'Too many attempts. Please wait an hour and try again, or write to upendra@icanbefitter.com.',
      'cleanup' =>
        'Your account is deleted. Some of its data may still be on this device: clear the data of this app or website to remove it.',
      'generic' =>
        "We couldn't confirm the deletion. Check your connection and try again, or write to upendra@icanbefitter.com.",
      _ =>
        'The deletion stopped partway: your account is still here, but part of your data, such as photos, may already be gone. Write to upendra@icanbefitter.com and we\'ll finish it.',
    };

/// The server's two words for a renewal it could not stop: of Google Play, and
/// of a plan bought on the web. `billing_choice.dart` asks what now.
const billingNotStopped = {
  'billing_not_stopped_play', 'billing_not_stopped_web', //
};

/// The cases the user can settle alone, and that nobody has to hear of.
const deletionSettledByUser = {
  'session_expired', 'rate_limited', 'confirmation_token_mismatch', //
  ...billingNotStopped,
};

/// Whether [code], the end of a deletion, says that the account is still there.
/// With `generic` nobody knows, and with `session_expired` neither: a second try
/// after a deletion that worked is answered the same. Without a code, and with
/// `cleanup`, it is gone.
bool accountStillThere(String? code) => !const {
      null, 'generic', 'session_expired', 'cleanup', //
    }.contains(code);

/// What the sign-in service says when it is asked whose a token is.
enum AccountAnswer {
  /// No such user.
  gone,

  /// The user, or a session of theirs that was ended.
  there,

  /// The token has run out, so the service does not look the user up.
  tokenRanOut,

  /// Any other answer, or none in ten seconds.
  unknown,
}

Future<AccountAnswer> askForAccount(Future<void> Function() askWhoIAm) async {
  try {
    await askWhoIAm().timeout(const Duration(seconds: 10));
    return AccountAnswer.there;
  } on AuthException catch (e) {
    return switch (e.code) {
      'user_not_found' => AccountAnswer.gone,
      'session_not_found' => AccountAnswer.there,
      'bad_jwt' => AccountAnswer.tokenRanOut,
      _ => AccountAnswer.unknown,
    };
  } catch (_) {
    return AccountAnswer.unknown;
  }
}

/// Runs the deletion. Null: the account is gone and the device is clear.
/// `cleanup`: the account is gone, [clearDevice] failed. Any other code: the
/// account is still there, or nobody knows, and nothing on the device was
/// touched. Never throws. [stillThere] hears that the account lives: the server
/// or the sign-in service said so.
///
/// Once the account is gone each step of [release], [clearDevice] and [leave]
/// runs whatever happened to the one before: a sign-out that finds no network
/// must not keep the push identity of somebody who is gone on this phone.
/// [release] comes first: what is reported after it names nobody (unless one
/// of its steps did not end in time), and the shop
/// no longer asks for the customer the server has just deleted. A step of it
/// that takes longer than five seconds goes on alone.
Future<String?> runAccountDeletion({
  required Future<Map<String, dynamic>> Function() askServer,
  required Future<void> Function() askWhoIAm,
  required Future<void> Function() stillThere,
  required List<Future<void> Function()> release,
  required Future<void> Function() clearDevice,
  required List<Future<void> Function()> leave,
  required void Function(Object e, StackTrace st, String reason) report,
}) async {
  try {
    final error = (await askServer())['error'];
    // An error named in the answer is a failure even without an exception.
    if (error != null && error != '') throw DeletionError('$error');
  } catch (e, st) {
    final code = deleteAccountErrorCode(e);
    final answer = await askForAccount(askWhoIAm);
    if (answer != AccountAnswer.gone) {
      if (answer == AccountAnswer.there || accountStillThere(code)) {
        await stillThere();
      }
      if (!deletionSettledByUser.contains(code)) {
        report(e, st, 'delete_account_failed');
      }
      return code;
    }
  }

  Future<bool> done(Future<void> Function() step) async {
    try {
      await step();
      return true;
    } catch (e, st) {
      report(e, st, 'delete_account_cleanup_failed');
      return false;
    }
  }

  for (final step in release) {
    // The shop's sign-out can wait for the network for a minute; the data on
    // this phone does not wait for it.
    await done(() => step().timeout(const Duration(seconds: 5)));
  }
  final cleared = await done(clearDevice);
  for (final step in leave) {
    await done(step);
  }
  return cleared ? null : 'cleanup';
}

/// Which renewal the user is asked about after the answer [code]; null: none.
/// [told]: what an earlier answer said. Out of tries, the last way out has tries
/// of its own, and only that question leads there.
String? billingToAsk(String? code, {required String? told, required bool anyway}) =>
    billingNotStopped.contains(code)
        ? code
        : code == 'rate_limited' && !anyway
            ? told
            : null;
