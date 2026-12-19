import '../utils/confirm_link_detector.dart';

/// The address a web tab should have when it reloads itself after losing its
/// sign-in (`cross_tab_sign_out.dart`). Null means: reload the current one.
///
/// A reload keeps the address, and go_router takes a non-root address over its
/// `initialLocation` of `/splash`. The splash is what starts the Supabase
/// client at boot, so a tab reloaded elsewhere has no client until a screen
/// action starts one. Reproduced on the built web app (2026-11-30): a tab
/// reloaded at `#/restoring` landed on sign-in with no client, where "Reset
/// password", which starts none itself, would fail. Reloading the bare
/// [pathname] is an ordinary fresh start through the splash. It also drops
/// the query, including any one-time code still in it.
///
/// A confirmation link that still carries its token is the exception: its
/// screen starts the client itself, and the token must survive to be verified.
/// [href] is the full current address.
String? reloadUrlFor({required String href, required String pathname}) {
  final uri = Uri.parse(href);
  final liveConfirmLink = uri.fragment.startsWith('/confirm') &&
      ConfirmLinkDetector.detect(uri) != null;
  return liveConfirmLink ? null : pathname;
}
