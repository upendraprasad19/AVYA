/// One exchange at a time between a store of the open account and the server.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/providers/auth_provider.dart' show AuthNotifier;
import '../utils/ist_date.dart';
import 'deleted_account_watch.dart';
import 'error_telemetry.dart';
import 'hive_user_session.dart';
import 'supabase_service.dart';
import 'sync_service.dart';

abstract class OwnerExchange {
  static const Duration retryGap = Duration(seconds: 60);
  static const Duration _sendTimeout = Duration(seconds: 20);

  /// What a failed exchange is reported as, once per run of the app.
  @protected
  String get reason;

  @protected
  bool get exchangeOn;

  /// Sends what is owed for [uid] and takes the answer.
  @protected
  Future<void> exchange(String uid);

  Future<void>? _running;
  bool _again = false;
  bool _reported = false;
  bool _serverHasNoFunction = false;
  final Map<String, DateTime> _failedAt = {};

  /// For tests.
  @mustCallSuper
  void debugReset() {
    _running = null;
    _again = _reported = _serverHasNoFunction = false;
    _failedAt.clear();
  }

  /// Never throws. A call during a run makes it go round again.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run();
  }

  Future<void> _run() async {
    await null; // `_running` is set before the end below can clear it
    try {
      do {
        _again = false;
        String? uid;
        try {
          uid = _liveUid();
          if (uid != null && !_serverHasNoFunction && exchangeOn) {
            await exchange(uid);
          }
        } on PostgrestException catch (e, st) {
          if (e.code == 'PGRST202' || e.code == '404') {
            // Not on this server yet: quiet for the rest of this run.
            _serverHasNoFunction = true;
          } else {
            _failed(uid, e, st);
          }
        } catch (e, st) {
          _failed(uid, e, st);
        }
      } while (_again);
    } finally {
      _running = null;
    }
  }

  void _failed(String? uid, Object e, StackTrace st) {
    debugPrint('[$runtimeType] ${e.runtimeType}');
    if (uid != null) _failedAt[uid] = nowWall();
    if (_reported) return;
    _reported = true;
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: reason));
  }

  /// Sign-out and account deletion wipe the boxes BEFORE they end the session,
  /// so the session alone does not say whose boxes are open.
  String? _liveUid() {
    if (AuthNotifier.signOutInProgress ||
        DeletedAccountWatch.ownDeletionRunning) {
      return null;
    }
    final uid = SupabaseService.instance.currentUser?.id;
    return uid != null && uid == HiveUserSession.currentOwnerFullId
        ? uid
        : null;
  }

  /// The server's answer to [function] called as [uid]. Null when it was not
  /// asked, or when the boxes may be another account's by now.
  @protected
  Future<Map<dynamic, dynamic>?> call(
      String uid, String function, Map<String, dynamic> params) async {
    final failed = _failedAt[uid];
    if (failed != null && nowWall().difference(failed).abs() < retryGap) {
      return null;
    }
    final session = HiveUserSession.sessionOpenGeneration;
    final bearer =
        await SyncService.instance.ownerBearerFor(uid).timeout(_sendTimeout);
    if (bearer == null) return null;
    final reply = await SupabaseService.instance.client
        .rpc(function, params: params)
        .setHeader('Authorization', bearer)
        .timeout(_sendTimeout);
    if (reply is! Map) throw StateError('$function: no answer');
    return _liveUid() == uid && HiveUserSession.sessionOpenGeneration == session
        ? reply
        : null;
  }
}
