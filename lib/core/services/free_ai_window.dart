// When this account's free AI ends (docs/plans/2026-12-30-free-ai-end-date.md). The server owns the date and decides;
// this is the copy the screens read. No date on the phone = nothing ends: the server answers null while its switch is
// off.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'hive_user_session.dart';
import 'migrated_key.dart';
import 'supabase_service.dart';

enum FreeAiState { open, endsSoon, ended }

/// The state of an account whose free AI ends at [endsAt], the first moment
/// after the first plan's fourth week. The notice starts five days before it:
/// on the Wednesday of that week.
FreeAiState freeAiStateAt({
  required DateTime? endsAt,
  required bool isPro,
  required DateTime now,
}) {
  if (isPro || endsAt == null) return FreeAiState.open;
  if (!now.isBefore(endsAt)) return FreeAiState.ended;
  return now.isBefore(endsAt.subtract(const Duration(days: 5)))
      ? FreeAiState.open
      : FreeAiState.endsSoon;
}

class FreeAiWindow {
  FreeAiWindow._();
  static final FreeAiWindow instance = FreeAiWindow._();

  static const endsAtKey = 'free_ai_ends_at';
  static const askedAtKey = 'free_ai_asked_at';

  /// A return to the app asks again only when the last answer is older.
  static const refreshEvery = Duration(hours: 6);

  /// Bumped after every answer that was stored.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// The signed-in account's end date as the server words it, or null.
  @visibleForTesting
  static Future<String?> Function() ask = _askServer;

  @visibleForTesting
  static String? Function() signedIn = _signedIn;

  static String? _signedIn() => SupabaseService.instance.currentUser?.id;

  static Future<String?> _askServer() async =>
      (await SupabaseService.instance.client
              .rpc('my_free_ai_ends_at')
              .timeout(const Duration(seconds: 15)))
          as String?;

  int _seq = 0;

  DateTime? get endsAt =>
      DateTime.tryParse(MigratedKey.read<String>(endsAtKey) ?? '');

  /// Asks the server and keeps its answer. Never throws; a failure changes
  /// nothing. Of two calls under way only the later one is kept: the first
  /// may have been asked before the plan's start reached the server.
  Future<void> refresh({bool force = true}) async {
    try {
      final owner = HiveUserSession.currentOwnerFullId;
      if (owner == null || signedIn() != owner) return;
      final now = nowWall();
      if (!force) {
        final last =
            DateTime.tryParse(MigratedKey.read<String>(askedAtKey) ?? '');
        final age = last == null ? null : now.difference(last);
        if (age != null && !age.isNegative && age < refreshEvery) return;
      }
      final seq = ++_seq;
      final answer = await ask();
      if (seq != _seq ||
          HiveUserSession.currentOwnerFullId != owner ||
          signedIn() != owner) {
        return;
      }
      if (answer == null) {
        await MigratedKey.delete(endsAtKey);
      } else {
        await MigratedKey.write(
            endsAtKey, DateTime.parse(answer).toUtc().toIso8601String());
      }
      await MigratedKey.write(askedAtKey, now.toUtc().toIso8601String());
      revision.value++;
    } catch (e) {
      unawaited(ErrorTelemetry.logEvent('free_ai_window_unread',
          message: e.runtimeType.toString()));
    }
  }

  @visibleForTesting
  void reset() {
    _seq = 0;
    ask = _askServer;
    signedIn = _signedIn;
  }
}
