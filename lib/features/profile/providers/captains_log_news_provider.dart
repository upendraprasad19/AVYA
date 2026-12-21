// AS2c (design decision 13): what Home's "new in your Captain's Log" card
// shows. Plan docs/plans/athlete-state-as2c-home-news.md, D2.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../services/captains_log.dart';
import '../services/captains_log_announced.dart';
import '../services/captains_log_flag.dart';
import 'captains_log_provider.dart';

/// The entries announced today, in the log's order; empty: no card.
///
/// It does NOT watch the log: Home is always alive, and the log is worked out
/// anew on every meal, water, weight and workout write. [check] reads it once a
/// day at most.
class CaptainsLogNewsNotifier extends Notifier<List<CaptainsLogKind>> {
  /// The account this build answered for.
  String? _token;
  String? _owner;

  /// The IST day of the last whole look.
  String? _lookedOn;

  bool _reported = false;

  @override
  List<CaptainsLogKind> build() {
    _token = ref.watch(authUserIdTokenProvider);
    _owner = HiveUserSession.currentOwnerFullId;
    _lookedOn = null;
    return const [];
  }

  /// The one guard. The restore marker is part of it for every call: a log
  /// opened before the user's rows are back must not leave a half-filled map.
  bool get _mayTouch {
    if (!CaptainsLogFlag.enabled || !ref.mounted) return false;
    final owner = HiveUserSession.currentOwnerFullId;
    if (_token == '<anon>' || _token != ref.read(authUserIdTokenProvider)) {
      return false;
    }
    if (owner == null || owner != _owner) return false;
    try {
      return SyncService.instance.restoreSettledForCurrentUser;
    } catch (_) {
      return false; // no sync service
    }
  }

  /// Looks for news when today has had no whole look yet, and shows what is
  /// announced for today (so a new day also takes yesterday's card away).
  void check() => _guarded((map, today) {
        final all = map != null &&
            CaptainsLogKind.values.every((k) => map.containsKey(k.name));
        if (_lookedOn == today || all) return null;
        final log = ref.read(captainsLogProvider);
        if (log == null) return null;
        _lookedOn = today;
        return captainsLogAfterLook(map, knownKindsOf(log), today);
      });

  /// The X, or a tap on the card.
  void markRead() => _guarded((map, _) => _readEntries(map, state));

  /// [known] are on the open log. False when nothing could be stored now (the
  /// restore has not settled, say): the screen then says it again later.
  bool opened(Set<CaptainsLogKind> known) =>
      _guarded((map, _) => _readEntries(map, known));

  Map<String, String>? _readEntries(
      Map<dynamic, dynamic>? map, Iterable<CaptainsLogKind> kinds) {
    final add = {
      for (final k in kinds)
        if (map?[k.name] != kCaptainsLogRead) k.name: kCaptainsLogRead,
    };
    return add.isEmpty ? null : add;
  }

  /// Runs [change] on the map as it is now, stores what it adds, and sets the
  /// state from the result. A Hive put is readable at once, before its disk
  /// write, so two calls in one stretch build on each other.
  bool _guarded(
      Map<String, String>? Function(Map<dynamic, dynamic>? map, String today)
          change) {
    if (!_mayTouch) return false;
    try {
      final today = istDateStr(nowWall());
      final stored = CaptainsLogAnnounced.read();
      if (!stored.readable) {
        _show(const []);
        return false;
      }
      var map = stored.map;
      final add = change(map, today);
      if (add != null) {
        map = {...?map, ...add};
        unawaited(CaptainsLogAnnounced.write(map));
      }
      _show(captainsLogAnnouncedOn(map, today));
      return true;
    } catch (e, st) {
      debugPrint('[captainsLogNewsProvider] $e');
      _show(const []); // yesterday's card must not outlive a failed look
      if (!_reported) {
        _reported = true;
        unawaited(
            ErrorTelemetry.recordNonFatal(e, st, reason: 'captains_log_news'));
      }
      return false;
    }
  }

  void _show(List<CaptainsLogKind> kinds) {
    if (!listEquals(state, kinds)) state = kinds;
  }
}

/// The kinds with a reading to show.
Set<CaptainsLogKind> knownKindsOf(CaptainsLog log) => {
      for (final e in log.entries)
        if (e.state == CaptainsLogState.known) e.kind,
    };

final captainsLogNewsProvider =
    NotifierProvider<CaptainsLogNewsNotifier, List<CaptainsLogKind>>(
        CaptainsLogNewsNotifier.new);
