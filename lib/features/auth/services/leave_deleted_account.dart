import 'package:flutter/material.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../../core/copy/sign_out_copy.dart';
import '../../../core/services/hive_user_session.dart';
import '../models/sign_out_outcome.dart';

/// Takes the deleted account [uid] off this phone: its data, its push identity,
/// and the screen it is shown on (OI-763).
///
/// [signedInNow] is who is signed in by now, null for nobody. Somebody who
/// signed in while the sign-in service was being asked is left alone.
/// [signOut] is the app's own sign-out, which clears the open user; [say] hears
/// how it ended, and whether every file of the user is gone. With nobody signed
/// in the sign-out's own emptying of the boxes is refused by their guard; what
/// clears them here is the deletion of their files.
Future<void> leaveDeletedAccount(
  String uid, {
  required String? Function() signedInNow,
  required Future<SignOutOutcome> Function() signOut,
  required void Function() showSignIn,
  required void Function(SignOutOutcome outcome, {required bool cleared}) say,
}) async {
  final open = HiveUserSession.currentOwnerFullId;
  if (signedInNow() != null || (open != null && open != uid)) return;
  // At a start nobody's data is open yet, and the sign-out clears what is open.
  if (open == null) await HiveUserSession.openForUser(uid);
  if (signedInNow() != null) return;
  final done = signOut();
  showSignIn();
  final outcome = await done;
  say(outcome,
      cleared: outcome == SignOutOutcome.completed &&
          HiveUserSession.currentOwnerFullId == null &&
          HiveUserSession.wipeFailuresOf(uid).isEmpty);
}

/// Says that the data is gone only when it is. Silent when somebody signed in
/// meanwhile.
void showDeletedAccountNotice(BuildContext? context, SignOutOutcome outcome,
    {required bool cleared}) {
  if (context == null || !context.mounted) return;
  if (outcome == SignOutOutcome.superseded) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(wardMessage(
      cleared
            ? SignOutCopy.accountDeleted
            : SignOutCopy.accountDeletedDataLeft,
      tone: cleared ? WardMessageTone.ok : WardMessageTone.plain,
    ));
}
