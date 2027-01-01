/// Web: whether a newer version than the one in this tab is live
/// (docs/plans/web-update-bar.md). A tab keeps the app it loaded until it is
/// reloaded; `scripts/vercel_build.sh` gives each build an id, compiled into the
/// app and written beside it.
library;

import 'dart:async';
import 'dart:convert';

import '../copy/web_update_copy.dart';
import '../utils/ist_date.dart';
import 'cross_tab_sign_out.dart' show reloadCurrentPage;
import 'hive_service.dart';
import 'update_source.dart';
import 'web_update_fetch_stub.dart'
    if (dart.library.js_interop) 'web_update_fetch_web.dart';

final RegExp _idShape = RegExp(r'^[0-9a-f]{16}$');

/// The id in the marker file, or null: a server without the file answers with
/// the app's own HTML page.
String? buildIdFrom(String? body) {
  try {
    final json = jsonDecode(body ?? '');
    final id = json is Map ? json['id'] : null;
    return id is String && _idShape.hasMatch(id) ? id : null;
  } on FormatException {
    return null;
  }
}

class WebUpdate extends UpdateSource {
  WebUpdate({
    this.ownId = const String.fromEnvironment('WEB_BUILD_ID'),
    this.fetch = fetchLiveBuildMarker,
    this.clock = DateTime.now,
    this.reload = reloadCurrentPage,
  });

  static final WebUpdate instance = WebUpdate();

  static const dismissedOnKey = 'web_update_dismissed_on';
  static const Duration checkEvery = Duration(minutes: 5);
  static const Duration retryAfter = Duration(minutes: 1);
  static const Duration timeLimit = Duration(seconds: 10);

  /// Empty outside the deployed web build: then nothing here ever runs.
  final String ownId;
  final Future<String?> Function() fetch;
  final DateTime Function() clock;
  final void Function() reload;

  bool _available = false;
  bool _checking = false;
  DateTime? _restUntil;

  @override
  UpdateWords get words => WebUpdateCopy.words;

  @override
  bool get restarts => true;

  @override
  bool get showable =>
      _available &&
      HiveService.instance.configBox.get(dismissedOnKey) != istTodayStr();

  /// Asks the server, then rests for [checkEvery], or for [retryAfter] without
  /// an answer. No answer is no news: being offline is normal.
  @override
  Future<void> check() async {
    if (ownId.isEmpty || _available || _checking) return;
    if (_restUntil?.isAfter(clock()) ?? false) return;
    _checking = true;
    var rest = retryAfter;
    try {
      final live = buildIdFrom(await fetch().timeout(timeLimit));
      if (live == null) return;
      rest = checkEvery;
      if (live == ownId) return;
      _available = true;
      notifyListeners();
    } catch (_) {
      // A later look asks again.
    } finally {
      _restUntil = clock().add(rest);
      _checking = false;
    }
  }

  @override
  Future<String?> act() async {
    reload();
    return null;
  }

  @override
  void dismiss() {
    unawaited(
        HiveService.instance.configBox.put(dismissedOnKey, istTodayStr()));
    notifyListeners();
  }
}
