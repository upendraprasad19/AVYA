/// Android: whether Google Play has a newer version, and taking it while the app
/// is used (docs/plans/play-update-prompt.md).
///
/// The plugin's futures may never end: `start` after a lost answer, `complete`
/// always. So nothing here waits for them; a look at Play is the truth.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:in_app_update/in_app_update.dart';

import '../copy/play_update_copy.dart';
import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'update_source.dart';

enum PlayUpdateState { none, available, downloading, downloaded }

/// What ends a download.
enum PlayUpdateEvent { downloaded, canceled, failed }

/// The plugin. Tests pass their own.
class PlayUpdateApi {
  const PlayUpdateApi();

  Future<AppUpdateInfo> check() => InAppUpdate.checkForUpdate();

  Future<AppUpdateResult> start() => InAppUpdate.startFlexibleUpdate();

  Future<void> complete() => InAppUpdate.completeFlexibleUpdate();

  Stream<InstallStatus> get events => InAppUpdate.installUpdateListener;
}

PlayUpdateState stateFrom(AppUpdateInfo info) => switch (info) {
      AppUpdateInfo(installStatus: InstallStatus.downloaded) =>
        PlayUpdateState.downloaded,
      AppUpdateInfo(
        installStatus: InstallStatus.pending ||
            InstallStatus.downloading ||
            InstallStatus.installing
      ) =>
        PlayUpdateState.downloading,
      AppUpdateInfo(
        updateAvailability: UpdateAvailability.updateAvailable,
        flexibleUpdateAllowed: true
      ) =>
        PlayUpdateState.available,
      _ => PlayUpdateState.none,
    };

class PlayUpdate extends UpdateSource {
  PlayUpdate({
    this.api = const PlayUpdateApi(),
    this.clock = DateTime.now,
    bool Function()? inFront,
  }) : inFront = inFront ?? _appInFront;

  static final PlayUpdate instance = PlayUpdate();

  static const dismissedOnKey = 'play_update_dismissed_on';
  static const Duration timeLimit = Duration(seconds: 10);

  /// Long: each look leaves a listener behind in the plugin.
  static const Duration restAfterAnswer = Duration(hours: 6);
  static const Duration restAfterNone = Duration(minutes: 30);
  static const Duration restWhileDownloading = Duration(minutes: 10);

  final PlayUpdateApi api;
  final DateTime Function() clock;
  final bool Function() inFront;

  PlayUpdateState _state = PlayUpdateState.none;
  Future<bool>? _looking;
  bool _acting = false;
  final _reported = <String>{};
  int _downloads = 0;
  DateTime? _restUntil;
  Timer? _timer;
  StreamSubscription<InstallStatus>? _events;

  PlayUpdateState get state => _state;

  static bool get _applies =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool _appInFront() {
    final now = WidgetsBinding.instance.lifecycleState;
    return now == null || now == AppLifecycleState.resumed;
  }

  @override
  bool get showable =>
      (_state == PlayUpdateState.available ||
          _state == PlayUpdateState.downloaded) &&
      HiveService.instance.configBox.get(dismissedOnKey) != istTodayStr();

  @override
  UpdateWords get words => restarts
      ? PlayUpdateCopy.downloaded
      : PlayUpdateCopy.available;

  @override
  bool get restarts => _state == PlayUpdateState.downloaded;

  @override
  bool get busy => _acting;

  @override
  Future<void> check() async {
    if (!_applies || !inFront()) return;
    if (_restUntil?.isAfter(clock()) ?? false) return;
    await _look();
  }

  /// One look at a time; who comes second gets the answer of the first. True
  /// when Play answered.
  Future<bool> _look() =>
      _looking ??= _ask().whenComplete(() => _looking = null);

  Future<bool> _ask() async {
    final downloads = _downloads;
    var answered = false;
    try {
      final info = await api.check().timeout(timeLimit);
      // An older look does not take back what Play has said since.
      if (downloads == _downloads) _state = stateFrom(info);
      answered = true;
    } catch (e) {
      _report('look', e);
    }
    _settle(answered ? restAfterAnswer : restAfterNone);
    return answered;
  }

  /// The only place for the rest and the timer. The timer is for somebody who
  /// stays on one screen during a download: nothing else would look again.
  void _settle(Duration rest) {
    final downloading = _state == PlayUpdateState.downloading;
    final wait = downloading ? restWhileDownloading : rest;
    _restUntil = clock().add(wait);
    _timer?.cancel();
    _timer = downloading
        ? Timer(wait, () {
            if (inFront()) unawaited(_look());
          })
        : null;
    notifyListeners();
  }

  @override
  Future<String?> act() async {
    if (_acting) return null;
    _acting = true;
    notifyListeners();
    try {
      final wanted = _state;
      // The answer in hand can be hours old, and Play refuses an old one
      // without a word.
      if (!await _look()) return PlayUpdateCopy.noAnswer;
      if (_state != wanted) return null;
      if (wanted == PlayUpdateState.downloaded) {
        unawaited(_complete());
        // The next look tells if Play could not install it.
        _restUntil = null;
      } else if (wanted == PlayUpdateState.available) {
        // Before the start: the plugin drops what nobody listens to.
        _events ??= api.events.listen(
          (status) => _onEvent(switch (status) {
            InstallStatus.downloaded => PlayUpdateEvent.downloaded,
            InstallStatus.canceled => PlayUpdateEvent.canceled,
            InstallStatus.failed => PlayUpdateEvent.failed,
            _ => null,
          }),
          onError: (Object e) => _report('events', e),
        );
        _state = PlayUpdateState.downloading;
        _settle(restWhileDownloading);
        unawaited(_start());
      }
      return null;
    } finally {
      _acting = false;
      notifyListeners();
    }
  }

  Future<void> _start() async {
    try {
      final result = await api.start();
      if (result == AppUpdateResult.inAppUpdateFailed) _report('start', result);
      _onEvent(switch (result) {
        AppUpdateResult.success => PlayUpdateEvent.downloaded,
        AppUpdateResult.userDeniedUpdate => PlayUpdateEvent.canceled,
        AppUpdateResult.inAppUpdateFailed => PlayUpdateEvent.failed,
      });
    } catch (e) {
      _report('start', e);
      _onEvent(PlayUpdateEvent.failed);
    }
  }

  Future<void> _complete() async {
    try {
      await api.complete();
    } catch (e) {
      _report('complete', e);
    }
  }

  /// From the stream or from the answer to `start`: late and twice are normal.
  void _onEvent(PlayUpdateEvent? event) {
    if (event == PlayUpdateEvent.downloaded) {
      _downloads++;
      _state = PlayUpdateState.downloaded;
      return _settle(restAfterAnswer);
    }
    if (event == null || _state != PlayUpdateState.downloading) return;
    _state = PlayUpdateState.available;
    if (event == PlayUpdateEvent.canceled) _hideToday();
    _settle(restAfterAnswer);
  }

  /// Each failure once per start of the app: an APK that is not from Play fails
  /// at every look, and that must not hide another one.
  void _report(String step, Object error) {
    final what = error is PlatformException
        ? 'code=${error.code} ${error.message}'
        : 'type=${error.runtimeType}';
    if (!_reported.add('$step $what')) return;
    unawaited(ErrorTelemetry.logEvent('play_update_failed',
        message: 'step=$step $what'));
  }

  void _hideToday() => unawaited(
      HiveService.instance.configBox.put(dismissedOnKey, istTodayStr()));

  @override
  void dismiss() {
    _hideToday();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_events?.cancel());
    super.dispose();
  }
}
