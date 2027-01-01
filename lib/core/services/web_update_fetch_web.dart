import 'dart:js_interop';

@JS('fetch')
external JSPromise<_Response> _fetch(String url, _Options options);

extension type _Options._(JSObject _) implements JSObject {
  external factory _Options({String cache});
}

extension type _Response(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSString> text();
}

/// What the server says is live now, past every cache.
Future<String?> fetchLiveBuildMarker() async {
  final answer =
      await _fetch('/build_id.json', _Options(cache: 'no-store')).toDart;
  return answer.ok ? (await answer.text().toDart).toDart : null;
}
