import 'dart:js_interop';

@JS('window.location')
external _Location get _location;

extension type _Location(JSObject _) implements JSObject {
  external void reload();
}

/// Reloads the browser page (`window.location.reload()`).
void reloadPage() => _location.reload();
