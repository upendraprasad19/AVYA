import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/sign_out_copy.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../models/sign_out_outcome.dart';

/// The notice for [outcome], or null when the outcome is silent
/// (`completed`, `recovered`, `superseded`). Pure, so the mapping is testable
/// without a widget.
String? signOutNoticeFor(SignOutOutcome outcome) {
  switch (outcome) {
    case SignOutOutcome.unrecovered:
      return SignOutCopy.unrecovered;
    case SignOutOutcome.notSignedOut:
      return SignOutCopy.notSignedOut;
    case SignOutOutcome.completed:
    case SignOutOutcome.recovered:
    case SignOutOutcome.superseded:
      return null;
  }
}

/// Shows the notice for [outcome], if any. The call follows a wait of up to
/// 23 s, so the context is checked first, and the current SnackBar is hidden
/// so N taps that joined one run do not queue N notices.
void showSignOutNotice(BuildContext context, SignOutOutcome outcome) {
  final text = signOutNoticeFor(outcome);
  if (text == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(wardMessage(text, tone: WardMessageTone.bad));
}
