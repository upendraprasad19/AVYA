/// Android: whether this build is too old for our servers
/// (docs/plans/android-update-prompt.md, docs/operations/VERSION_FLOOR.md).
///
/// FAIL OPEN: only an answer read in THIS run can close the app. Nothing is kept
/// on the phone: without a network nobody can update, so an answer of yesterday
/// must not lock them out.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../constants/app_constants.dart';
import 'app_on_screen.dart';

/// The row of `app_version_policy` this build reads. `android_test` is for a
/// build that shows the screen on a phone without touching a user.
const String kVersionFloorRow =
    String.fromEnvironment('VERSION_FLOOR_ROW', defaultValue: 'android');

/// The build number of "1.0.0+54", or null.
int? buildNumberOf(String version) {
  final plus = version.lastIndexOf('+');
  return plus < 0 ? null : int.tryParse(version.substring(plus + 1));
}

/// The floor in the server's answer (one row), or null for what is no answer.
/// No row, and no table, ARE answers: nobody is shut out by a rule that is gone.
int? floorFrom(int? status, Object? body) {
  if (status == 404 || (body is List && body.isEmpty)) return 0;
  final row = body is List && body.length == 1 ? body.single : null;
  final floor = row is Map ? row['min_supported_build'] : null;
  return floor is int && floor >= 0 ? floor : null;
}

final Dio _dio = Dio(BaseOptions(
  connectTimeout: VersionFloor.timeLimit,
  receiveTimeout: VersionFloor.timeLimit,
));

/// With the public key and without the user's session: an expired one would be
/// refused, and the start of Supabase may hang.
Future<int?> readVersionFloor({Dio? dio}) async {
  final answer = await (dio ?? _dio).get<Object?>(
    '${AppConstants.supabaseUrl}/rest/v1/app_version_policy',
    queryParameters: {
      'select': 'min_supported_build',
      'platform': 'eq.$kVersionFloorRow',
    },
    options: Options(
      headers: {'apikey': AppConstants.supabaseAnonKey},
      validateStatus: (s) => s == 200 || s == 404,
    ),
  );
  return floorFrom(answer.statusCode, answer.data);
}

class VersionFloor extends ChangeNotifier {
  VersionFloor({
    int? Function()? ownBuild,
    this.read = readVersionFloor,
    this.clock = DateTime.now,
    this.onScreen = appIsOnScreen,
  }) : ownBuild = ownBuild ?? (() => buildNumberOf(AppConstants.appVersion));

  static final VersionFloor instance = VersionFloor();

  static const Duration timeLimit = Duration(seconds: 5);
  static const Duration restAfterAnswer = Duration(minutes: 10);
  static const Duration restAfterNone = Duration(minutes: 1);
  static const Duration every = Duration(hours: 1);

  final int? Function() ownBuild;
  final Future<int?> Function() read;
  final DateTime Function() clock;
  final bool Function() onScreen;

  bool _tooOld = false;
  bool _asking = false;
  DateTime? _restUntil;
  Timer? _hourly;

  bool get tooOld => _tooOld;

  static bool get _applies =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Asks now, and every hour for an app that is never left.
  void start() {
    if (!_applies) return;
    unawaited(check());
    _hourly ??= Timer.periodic(every, (_) {
      if (onScreen()) unawaited(check());
    });
  }

  void stop() {
    _hourly?.cancel();
    _hourly = null;
  }

  /// No answer leaves things as they are.
  Future<void> check() async {
    final own = ownBuild();
    if (!_applies || own == null || _asking) return;
    if (_restUntil?.isAfter(clock()) ?? false) return;
    _asking = true;
    var rest = restAfterNone;
    try {
      final floor = await read().timeout(timeLimit);
      if (floor == null) return;
      rest = restAfterAnswer;
      final tooOld = floor > own;
      if (tooOld == _tooOld) return;
      _tooOld = tooOld;
      notifyListeners();
    } catch (_) {
      // Offline.
    } finally {
      _restUntil = clock().add(rest);
      _asking = false;
    }
  }
}
