import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document(JSObject _) implements JSObject {
  external String get visibilityState;
  external void addEventListener(String type, JSFunction listener);
}

bool appIsOnScreen() => _document.visibilityState == 'visible';

bool _watching = false;

/// A tab loaded in the background reports no resume when it is first shown.
void watchAppShown(void Function() onShown) {
  if (_watching) return;
  _watching = true;
  _document.addEventListener(
    'visibilitychange',
    ((JSAny? _) {
      if (appIsOnScreen()) onShown();
    }).toJS,
  );
}
