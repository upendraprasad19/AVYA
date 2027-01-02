// When this account's free AI ends (docs/plans/2026-12-30-free-ai-end-date.md). The server owns the date and decides;
// this is the copy the screens read. No date on the phone = nothing ends: the server answers null while its switch is
// off.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'hive_user_session.dart';
import 'migrated_key.dart';
import 'subscription_service.dart';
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

/// The server's code for an ended free account, in every answer of an AI door.
const kFreeAiEndedCode = 'FREE_AI_ENDED';

/// Whether [error] is a food door's 403 for an ended free account. Asked before
/// anything else looks at the error: a 403 also means an expired session.
bool isFreeAiEnded(Object error) {
  if (error is! FunctionException || error.status != 403) return false;
  final details = error.details;
  if (details is Map) return details['code'] == kFreeAiEndedCode;
  return details is String && details.contains('"$kFreeAiEndedCode"');
}

/// True when [error] is that answer: one line in the log (it is expected, no
/// fault), and the phone learns it for [owner], who made the call.
bool noteFreeAiEnded(Object error, String? owner) {
  if (!isFreeAiEnded(error)) return false;
  unawaited(ErrorTelemetry.logEvent('free_ai_ended_answer'));
  unawaited(FreeAiWindow.instance.serverSaidEnded(owner));
  return true;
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

  /// Asks the server whether this account is PRO and corrects the phone.
  @visibleForTesting
  static Future<void> Function() recheckPro = _recheckPro;

  static Future<void> _recheckPro() async {
    if (SubscriptionService.instance.isPro()) {
      await SubscriptionService.instance.verifyFromServer(force: true);
    }
  }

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

  /// A door of the server answered that the free AI has ended for [owner], who
  /// made the call. A phone that still believes in PRO asks the server first;
  /// then the end is now, until the next [refresh] brings the date itself.
  Future<void> serverSaidEnded(String? owner) async {
    try {
      if (owner == null || HiveUserSession.currentOwnerFullId != owner) return;
      await recheckPro();
      if (HiveUserSession.currentOwnerFullId != owner) return;
      final now = nowWall();
      final held = endsAt;
      if (held != null && !held.isAfter(now)) return;
      _seq++; // an answer asked for before this one is older
      await MigratedKey.write(endsAtKey, now.toUtc().toIso8601String());
      revision.value++;
    } catch (e) {
      unawaited(ErrorTelemetry.logEvent('free_ai_window_unread',
          message: e.runtimeType.toString()));
    }
  }

  @visibleForTesting
  void reset() {
    _seq = 0;
    recheckPro = _recheckPro;
    ask = _askServer;
    signedIn = _signedIn;
  }
}
