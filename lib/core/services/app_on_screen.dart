/// Whether AVYA is really in front of someone. On web the browser answers (a
/// background tab is not on screen, whatever the framework's lifecycle says).
library;

export 'app_on_screen_stub.dart'
    if (dart.library.js_interop) 'app_on_screen_web.dart';
