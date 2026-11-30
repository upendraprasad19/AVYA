/// The address a web tab should have when it reloads itself after losing its
/// sign-in (`cross_tab_sign_out.dart`). Null means: reload the current one.
///
/// A reload keeps the address, and go_router takes a non-root address over its
/// `initialLocation` of `/splash`. The splash is what starts the Supabase
/// client, so a tab reloaded at `#/home` was redirected to sign-in with no
/// client at all: "Reset password" then failed on every attempt (reproduced on
/// the built web app, 2026-11-30). Reloading the bare [pathname] is an
/// ordinary fresh start through the splash. It also drops a query that was
/// already used (an OAuth `?code=`).
///
/// The email confirmation link is the exception: its screen starts the client
/// itself, and the link (`?token_hash=`) must survive to be verified.
String? reloadUrlFor({required String pathname, required String hash}) =>
    hash.startsWith('#/confirm') ? null : pathname;
