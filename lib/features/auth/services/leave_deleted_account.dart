import 'package:flutter/material.dart';

import '../../../core/copy/sign_out_copy.dart';
import '../../../core/services/hive_user_session.dart';
import '../models/sign_out_outcome.dart';
import 'sign_out_outcome_notice.dart';

/// Takes the deleted account [uid] off this phone: its data, its push identity,
/// and the screen it is shown on (OI-763).
///
/// [signedInNow] is who is signed in by now, null for nobody. Somebody who
/// signed in while the sign-in service was being asked is left alone.
/// [signOut] is the app's own sign-out, which clears the open user; [say] hears
/// how it ended.
Future<void> leaveDeletedAccount(
  String uid, {
  required String? Function() signedInNow,
  required Future<SignOutOutcome> Function() signOut,
  required void Function() showSignIn,
  required void Function(SignOutOutcome outcome) say,
}) async {
  final open = HiveUserSession.currentOwnerFullId;
  if (signedInNow() != null || (open != null && open != uid)) return;
  // At a start nobody's data is open yet, and the sign-out clears what is open.
  if (open == null) await HiveUserSession.openForUser(uid);
  if (signedInNow() != null) return;
  final done = signOut();
  showSignIn();
  say(await done);
}

/// Says that the data is gone only when it is; every other end of the sign-out
/// has its own words.
void showDeletedAccountNotice(BuildContext? context, SignOutOutcome outcome) {
  if (context == null || !context.mounted) return;
  if (outcome != SignOutOutcome.completed &&
      outcome != SignOutOutcome.recovered) {
    return showSignOutNotice(context, outcome);
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text(SignOutCopy.accountDeleted)));
}
