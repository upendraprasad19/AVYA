import 'dart:async';

import 'package:flutter/foundation.dart';

import 'custom_food_rules.dart';
import 'hive_service.dart';

/// Programme step 4b (OI-577, plan `docs/plans/custom-food-delete.md`) — the
/// queue of custom-food deletes whose cloud DELETE has not been confirmed.
///
/// Written by `NutritionWriteService.deleteCustomFood` (queue FIRST, then the
/// local keys go), settled and drained by `SyncService._drainPendingCustomFoodDeletes`
/// inside `_syncCustomItems`, cancelled by `NutritionWriteService`'s create and
/// edit (a re-created food must not be deleted). An entry is
/// `{id, name, deleted_at_ms}`: `id` is the food's STORED cloud uuid (a
/// key-suffix or millisecond id is never queued), `deleted_at_ms` tells a
/// later delete of the same id from this one (remove is by the PAIR).
///
/// Stored in `userBox` (user-scoped by the box's own cross-account guard).
/// Survives restarts and offline periods; does NOT survive sign-out (the
/// `userBox` is cleared), the same residual as `PendingTemplateDeletes`
/// (OI-253).
class PendingCustomFoodDeletes {
  PendingCustomFoodDeletes._();

  static const String _key = 'pending_custom_food_deletes';

  /// The ids whose DELETE was confirmed in THIS app run for THIS user. A
  /// restore that fetched its rows before the DELETE would otherwise write the
  /// food back once the entry has left the queue. Memory only (a relaunch
  /// reads the cloud after the DELETE), reset on every account change by
  /// `SyncService._onUserChanged`, and cleared for an id by create and edit.
  /// It lives here, not on `SyncService`, because the writer must not import
  /// the sync engine's public surface for it.
  static final Set<String> drained = <String>{};

  /// Test seam: called with the entry's id at the top of [remove], BEFORE its
  /// put, so a test can assert what [drained] holds at the moment the entry
  /// disappears (the order the plan pins: the id joins [drained] first).
  @visibleForTesting
  static void Function(String id)? debugOnRemoveForTests;

  /// Forgets the drained ids (an account change).
  static void resetForUser() => drained.clear();

  /// The queued deletes, typed and total: an entry with no String id or no int
  /// `deleted_at_ms` is not an entry (never a cast failure that would stop a
  /// sync pass). An id that is not a uuid is still returned: the drain drops
  /// it (a poison entry must leave the queue, not sit in it).
  static List<Map<String, dynamic>> read() {
    final raw = HiveService.instance.userBox.get(_key);
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .where((m) => m['id'] is String && m['deleted_at_ms'] is int)
        .toList();
  }

  /// GROWABLE copy of the queue: [read] can return the `const []` literal and
  /// `.add()` on it throws (OI-270).
  static List<Map<String, dynamic>> _growable() =>
      List<Map<String, dynamic>>.of(read());

  /// True while ANY entry for this id is queued.
  static bool isQueuedId(String id) => read().any((e) => e['id'] == id);

  /// True while this exact entry (id AND `deleted_at_ms`) is queued. The drain
  /// asks it immediately before its DELETE and again after the await.
  static bool isQueued(String id, int deletedAtMs) => read()
      .any((e) => e['id'] == id && e['deleted_at_ms'] == deletedAtMs);

  /// Queues a delete. A NO-OP when the id is already queued: the older entry
  /// keeps its (earlier) `deleted_at_ms`, which is the one a crash-remainder
  /// settle compares the keys against.
  static Future<void> add({
    required String id,
    required String name,
    required int deletedAtMs,
  }) async {
    final list = _growable();
    if (list.any((e) => e['id'] == id)) return;
    list.add({'id': id, 'name': name, 'deleted_at_ms': deletedAtMs});
    await HiveService.instance.userBox.put(_key, list);
  }

  /// Removes the entry matching this id AND `deleted_at_ms`: a newer second
  /// delete of the same id (after a re-create) keeps its own entry.
  static Future<void> remove(String id, int deletedAtMs) async {
    debugOnRemoveForTests?.call(id);
    final list = _growable()
      ..removeWhere((e) => e['id'] == id && e['deleted_at_ms'] == deletedAtMs);
    await HiveService.instance.userBox.put(_key, list);
  }

  /// Cancels EVERY entry of this id (the food was created or edited again, or
  /// a delete's key removal failed and the food stays). Unlike the exercise-log
  /// sibling it does NOT swallow an error: a create or edit whose cancel failed
  /// must fail BEFORE its put, so a re-created food never sits next to an entry
  /// that was not cancelled (the settle's key-digits rule depends on it).
  static Future<void> cancelFor(String id) async {
    final all = read();
    final kept = all.where((e) => e['id'] != id).toList();
    if (kept.length == all.length) return;
    await HiveService.instance.userBox.put(_key, kept);
  }

  /// True when [id] can be sent to the cloud as a row id.
  static bool sendable(String id) => isUuidShape(id);
}
