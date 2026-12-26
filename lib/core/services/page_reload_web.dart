import 'dart:js_interop';

import 'reload_url.dart';

@JS('window.location')
external _Location get _location;

@JS('window.history')
external _History get _history;

extension type _Location(JSObject _) implements JSObject {
  external String get href;
  external String get pathname;
  external void reload();
}

extension type _History(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, String unused, String url);
}

/// Reloads the browser page as a fresh start (see [reloadUrlFor]).
/// `replaceState` changes the address without telling the running app. The
/// reload matters more than the address (the tab holds stale data), so it runs
/// even if setting the address throws.
void reloadPage() {
  try {
    final url =
        reloadUrlFor(href: _location.href, pathname: _location.pathname);
    if (url != null) _history.replaceState(null, '', url);
  } finally {
    _location.reload();
  }
}
