import 'dart:js_interop';

import 'reload_url.dart';

@JS('window.location')
external _Location get _location;

@JS('window.history')
external _History get _history;

extension type _Location(JSObject _) implements JSObject {
  external String get pathname;
  external String get hash;
  external void reload();
}

extension type _History(JSObject _) implements JSObject {
  external void replaceState(JSAny? data, String unused, String url);
}

/// Reloads the browser page as a fresh start (see [reloadUrlFor]).
/// `replaceState` changes the address without telling the running app.
void reloadPage() {
  final url = reloadUrlFor(pathname: _location.pathname, hash: _location.hash);
  if (url != null) _history.replaceState(null, '', url);
  _location.reload();
}
