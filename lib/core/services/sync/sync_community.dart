part of '../sync_service.dart';

/// Community sync — user-contributed custom exercises and foods.
///
/// Sync direction: local custom items pushed to cloud immediately on
/// create (community contribution); approved community items pulled
/// periodically into local exerciseBox / foodBox so the seeded library
/// grows over time. That pull (`syncCommunityItems`) is REMOVED by default
/// since OI-568: own-only access rules let it read only the user's own
/// approved rows, and it copied them into boxes every account reads.
///
/// Static `_customEntityId` namespace helper stays on the SyncService
/// class — extension methods reference it via `SyncService._customEntityId(...)`.
extension SyncServiceCommunity on SyncService {
  /// One-shot backfill: iterate customBox, (a) assign deterministic ids to
  /// entries that have none (F8/F22 pre-existing entries), and (b) repair
  /// custom exercises with null/missing `logging_type` (F12). Fire-and-
  /// forget from `checkAndSync()`.
  Future<void> _backfillCustomEntityIds() async {
    try {
      // APK Test #12.7 — open the session before iterating customBox.
      final userId = await _ensureSessionOpen();
      if (userId == null) return;
      final box = _hive.customBox;
      var idRepaired = 0;
      var loggingTypeRepaired = 0;
      for (final key in box.keys.toList()) {
        final raw = box.get(key);
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final name = map['name'] as String?;
        if (name == null || name.isEmpty) continue;
        final type = map['type'] as String?;
        // A food is selected by its key prefix as well: a food restored by an
        // older build (or with the edit switch set) carries no `type`.
        final entityType =
            (type == 'food' || (key is String && key.startsWith(kCustomFoodKeyPrefix)))
                ? 'food'
                : 'exercise';

        var mutated = false;
        // F8/F22 — stable id
        final existingId = map['id'] as String?;
        if (existingId == null || existingId.isEmpty) {
          map['id'] = SyncService._customEntityId(userId, entityType, name);
          mutated = true;
          idRepaired++;
        }
        // F12 — logging_type repair (exercises only)
        if (entityType == 'exercise') {
          final lt = map['logging_type'] as String?;
          if (lt == null || lt.isEmpty) {
            final nLower = name.toLowerCase();
            String inferred;
            if (nLower.contains('hold') || nLower.contains('plank') ||
                nLower.contains('handstand') || nLower.contains('l-sit')) {
              inferred = 'timed';
            } else if (nLower.contains('run') || nLower.contains('row') ||
                nLower.contains('bike') || nLower.contains('walk')) {
              inferred = 'cardio';
            } else {
              final equipment = map['equipment_needed'];
              final isBodyweight = equipment is List && equipment.isEmpty;
              inferred = isBodyweight ? 'bodyweight_reps' : 'weight_reps';
            }
            map['logging_type'] = inferred;
            mutated = true;
            loggingTypeRepaired++;
          }
        }

        if (mutated) {
          await box.put(key, map);
        }
      }
      if (idRepaired > 0 || loggingTypeRepaired > 0) {
        debugPrint('[SyncService] backfilled ids=$idRepaired '
            'loggingType=$loggingTypeRepaired');
        unawaited(_syncCustomItems());
      }
    } catch (e, st) {
      debugPrint('[SyncService._backfillCustomEntityIds] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_if', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'backfill_custom_entity_ids', error: e);
      } catch (_) {}
    }
  }

  /// Public wrapper so immediate-save call sites (the create-custom-exercise
  /// sheet, the create-custom-food sheet) can push to Supabase without
  /// waiting for the next weekly sync. Catches its own errors.
  Future<void> syncCustomItemsNow() => _syncCustomItems();

  /// Pushes user-created custom foods and exercises to Supabase
  /// for community contribution.
  ///
  /// Historical bug fixed 2026-04-18: the writer
  /// (`create_custom_exercise_sheet._save`, line 85) stores each exercise
  /// at its own Hive key `custom_exercise_<ms>`, but this function used to
  /// only look at a list key `customBox.get('custom_exercises')` — a
  /// single aggregate List that nobody ever wrote to. Result: custom
  /// exercises never synced. Observed 2026-04-18 on icanbefitter@gmail.com
  /// after creating "L Sit" — user_custom_exercises stayed at 0 rows.
  ///
  /// New behavior: iterate `customBox.keys` by prefix. Falls back to the
  /// legacy list-key path for any old-shape boxes still in the wild.
  Future<void> _syncCustomItems() async {
    Object? error;
    if (!SyncFlags.customItemsSerialised) {
      // Switch set (OI-583): the old unserialised body, no drain, no bound.
      try {
        await _syncCustomItemsPass();
      } catch (e, st) {
        error = e;
        _noteCustomItemsFailure(e, st);
      }
    } else {
      // Step 4b (OI-577): ONE pass at a time. The user id is captured BEFORE
      // the ticket and compared after the turn: `SerialSlot.reset` only clears
      // the tail, so a ticket already waiting across an account swap would
      // otherwise run as the NEW user and overlap that user's first pass. The
      // release is in `finally` and covers the early return too (a missing
      // release there holds the slot forever). The failure report runs AFTER
      // the release: it awaits a token refresh and an Edge Function call with
      // no timeout and must not hold the slot.
      final captured = _liveUserId;
      final ticket = _customItemsSlot.enter();
      try {
        await ticket.turn;
        final live = _liveUserId;
        if (live == null || live != captured) return;
        await _syncCustomItemsPass();
      } catch (e, st) {
        error = e;
        _noteCustomItemsFailure(e, st);
      } finally {
        ticket.release();
      }
    }
    if (error != null) {
      try {
        await _reportSyncFailure(opType: 'sync_custom_items', error: error);
      } catch (_) {}
    }
  }

  void _noteCustomItemsFailure(Object e, StackTrace st) {
    debugPrint('[SyncService._syncCustomItems] $e');
    // audit-2026-05-11 H-42 — telemetry pair.
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'sync_service_catch_8', skipServerPost: true));
  }

  /// Bounds one custom-items request while the delete switch is on: a hung
  /// request must not hold [_customItemsSlot]. The SDK ABORTS the stalled
  /// attempt at `requestTimeout` (postgrest 2.9: an `AbortableRequest`, a
  /// `TimeoutException`; `enabled: false` = ONE attempt, never a re-send), so a
  /// timed-out upsert or DELETE no longer stays open to land late; the
  /// `.timeout` backstop covers a platform client that ignores the abort.
  Future<T> _boundCustomItemRequest<T>(PostgrestBuilder<T, T, T> request) {
    if (!SyncFlags.customItemsSerialised) return request;
    return request
        .retry(
            enabled: false, requestTimeout: SyncService.customItemRequestTimeout)
        .timeout(SyncService.customItemRequestTimeout +
            SyncService.kCustomItemBackstop);
  }

  /// One custom-items pass. Throws; [_syncCustomItems] reports.
  Future<void> _syncCustomItemsPass() async {
    var exerciseSuccessCount = 0;
    var foodSuccessCount = 0;
    {
      final userId = _liveUserId;
      if (userId == null) return;

      // Step 4b: confirmed deletes go out BEFORE the push loop (never after: a
      // deleted food's keys are already gone, so the loop cannot re-send it).
      // The drain has its own try/catch: a failure never skips the push loop.
      if (SyncFlags.customFoodDeleteEnabled) {
        await _drainPendingCustomFoodDeletes(userId);
      }
      // Custom-exercise delete (plan `docs/plans/custom-exercise-delete.md` 3):
      // the same drain for exercises, right after the food one.
      if (SyncFlags.customExerciseDeleteEnabled) {
        await _drainPendingCustomExerciseDeletes(userId);
      }

      final customBox = _hive.customBox;
      // Day-swapper + sync-load Task 17 — custom exercises/foods push through
      // the shared SyncSkipIndex helper (OI-237 write amplification). One
      // shared index across both tables (row keys `exercise:<id>` /
      // `food:<id>` cannot collide with each other or a real uuid `id`).
      final index = SyncSkipIndex(
        box: customBox,
        domain: SyncSkipDomain.customItem,
        disabled: _hashSkipKillSwitchOn(SyncSkipDomain.customItem),
        ownerChangedNow: () => ownerChangedSince(userId),
        reportFailure: (op, e, st) =>
            unawaited(_reportSyncFailure(opType: op, error: e)),
      );
      final liveKeys = <String>{};

      // ── Primary path: per-key entries (the only path any current writer
      // uses) ──
      for (final key in customBox.keys) {
        if (index.aborted) break;
        if (key is! String) continue;
        final raw = customBox.get(key);
        if (raw is! Map) continue;

        if (key.startsWith('custom_exercise_')) {
          final payload = _projectCustomExercise(raw, userId);
          // The FINGERPRINT keeps today's content (the projection WITH the
          // flag as stored), the measurement precedent
          // (`measurementFingerprintContent` vs `measurementMergeSafeBody`):
          // `pushIfChanged` takes the fingerprint and the send as separate
          // closures, so a body change re-pushes nothing on shipping.
          final fpPayload =
              _projectCustomExercise(raw, userId, forFingerprint: true);
          final id = payload['id'] as String?;
          if (id == null || id.isEmpty) continue;
          final rowKey = 'exercise:$id';
          liveKeys.add(rowKey);
          if (kDebugMode) {
            debugPrint(
              '[SyncService] upsert user_custom_exercises '
              'name=${payload['name']} user=$userId id=$id',
            );
          }
          final ok = await index.pushIfChanged(
            rowKey,
            () => SyncFingerprint.of(fpPayload),
            () async {
              await _boundCustomItemRequest(_supabase.client
                  .from('user_custom_exercises')
                  .upsert(payload, onConflict: 'id'));
              return true;
            },
            // F1 (Task 17 fix round 1) -- the shared customItem index's own
            // domain.opType ('sync_custom_items') is also the outer
            // catch-all's string; without this override an exercise-upsert
            // failure, a food-upsert failure and a whole-function crash are
            // telemetry-indistinguishable. Restores the pre-Task-17 string
            // (see git show ea93f97d:lib/core/services/sync/sync_community.dart:140).
            opType: 'upsert_custom_exercise',
          );
          if (ok) exerciseSuccessCount++;
        } else if (key.startsWith('custom_food_')) {
          final payload = _projectCustomFood(raw, userId);
          final id = payload['id'] as String?;
          if (id == null || id.isEmpty) continue;
          final rowKey = 'food:$id';
          liveKeys.add(rowKey);
          if (kDebugMode) {
            debugPrint(
              '[SyncService] upsert user_custom_foods '
              'name=${payload['name']} user=$userId id=$id',
            );
          }
          final ok = await index.pushIfChanged(
            rowKey,
            () => SyncFingerprint.of(payload),
            () async {
              await _boundCustomItemRequest(_supabase.client
                  .from('user_custom_foods')
                  .upsert(payload, onConflict: 'id'));
              return true;
            },
            // F1 (Task 17 fix round 1) -- see the exercise branch's comment
            // above; restores the pre-Task-17 string (see git show
            // ea93f97d:lib/core/services/sync/sync_community.dart:165).
            opType: 'upsert_custom_food',
          );
          if (ok) foodSuccessCount++;
        }
      }
      await index.commit(liveKeys: liveKeys);

      // ── Legacy path DELETED (day-swapper + sync-load Task 17 Decision 3 /
      // D18): the aggregate list keys `custom_exercises` / `custom_foods`
      // have never been populated by any writer in lib/ ("never-shipped" per
      // the pre-existing comment this replaces) and G1 hard-fails an
      // unwrapped write from Task 32 onward, so retiring this dead code —
      // rather than wrapping it in a synthetic-fingerprint pushIfChanged that
      // would buy nothing — is the only non-deferring option. If a stray
      // `custom_exercises`/`custom_foods` list key still exists in Hive on
      // some device (it never should), it is now simply never read here
      // again; see `test/sync/custom_item_skip_test.dart`'s regression test.

      await _setTimestamp(SyncService._lastCustomSyncKey);
      // E.14.A · audit-2026-05-16 — success-path emission. One event
      // per batch with per-table counts so the audit can distinguish
      // "user has zero custom items" from "this loop silently throws".
      // Task 17: a count now means "confirmed in cloud this pass" (skip OR
      // fresh push), not just "freshly pushed" — pushIfChanged returns true
      // in both cases, which is a strictly more accurate signal for this
      // event's original purpose and unaffected by whether a row was skipped.
      if (exerciseSuccessCount > 0 || foodSuccessCount > 0) {
        unawaited(ErrorTelemetry.logEvent('upsert_custom_items_success',
            message:
                'exercises=$exerciseSuccessCount foods=$foodSuccessCount'));
      }
    }
  }

  /// True when any `custom_food_*` key of the box shows [id] (the stored `id`,
  /// else the key suffix the repository injects). Synchronous on purpose: the
  /// drain's pre-send and post-await checks must not yield.
  bool _anyLocalCustomFoodKeyHolds(String id) {
    final box = _hive.customBox;
    for (final k in box.keys) {
      if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
      final raw = box.get(k);
      if (raw is! Map) continue;
      if (shownCustomFoodId(k, raw) == id) return true;
    }
    return false;
  }

  /// Step 4b (OI-577, plan `docs/plans/custom-food-delete.md` 2.4): sends the
  /// queued custom-food DELETEs. Total: never throws (the push loop after it
  /// must run). Per entry: settle under the WRITER's lock (a half-done delete is
  /// judged there, never here), then the synchronous pre-send checks, then
  /// `DELETE ... id AND user_id` with `.select('id')` under the request bound,
  /// then the sink guards, then the drained id joins the in-memory set BEFORE
  /// the entry leaves the queue (a restore must never see an empty queue and an
  /// empty set). A failure keeps the entry and is reported once per pass; the
  /// next pass (relaunch or custom write) retries: `delete_custom_food` is in
  /// `kNotSweptOpTypes` (OI-582).
  Future<void> _drainPendingCustomFoodDeletes(String userId) async {
    if (ownerChangedSince(userId)) return;
    var reported = false;
    try {
      for (final entry in PendingCustomFoodDeletes.read()) {
        if (ownerChangedSince(userId)) return;
        final id = entry['id'] as String;
        final at = entry['deleted_at_ms'] as int;
        if (!isUuidShape(id)) {
          // A poison entry must leave the queue: a DELETE of a non-uuid id
          // raises 22P02 on every pass.
          if (ownerChangedSince(userId)) return;
          await PendingCustomFoodDeletes.remove(id, at);
          continue;
        }
        // A writer that holds the lock past the bound would make EVERY later
        // entry's settle wait the full bound too (the slot held for N x 20 s):
        // the first timeout ends this pass's drain, the entries stay queued.
        var settleTimedOut = false;
        final outcome = await NutritionWriteService.instance
            .settleQueuedCustomFoodDelete(id)
            .timeout(SyncService.customItemRequestTimeout, onTimeout: () {
          settleTimedOut = true;
          return NutritionWriteService.kCustomFoodSettleSkip;
        });
        if (settleTimedOut) break;
        if (outcome != NutritionWriteService.kCustomFoodSettleReady) continue;
        final afterSettle = SyncService.debugAfterCustomFoodSettleForTests;
        if (afterSettle != null) await afterSettle();

        // Synchronous, immediately before the send: a create waiting on the
        // writer's lock can run its cancel and put between the settle and here.
        if (ownerChangedSince(userId)) return;
        if (!PendingCustomFoodDeletes.isQueued(id, at)) continue;
        if (_anyLocalCustomFoodKeyHolds(id)) continue;

        try {
          final rows = await _boundCustomItemRequest(_supabase.client
              .from('user_custom_foods')
              .delete()
              .eq('id', id)
              .eq('user_id', userId)
              .select('id'));
          // The sink guards of the exlog drain: the account, the entry (a
          // newer action may have cancelled it) and a re-create during the await.
          if (ownerChangedSince(userId)) return;
          if (!PendingCustomFoodDeletes.isQueued(id, at)) continue;
          if (_anyLocalCustomFoodKeyHolds(id)) continue;
          if (rows.isEmpty) {
            // A delete that matches no row is a success (the row never reached
            // the cloud, or another device deleted it), but an RLS-silent
            // no-op must be visible.
            unawaited(ErrorTelemetry.logEvent('custom_food_delete_no_row',
                message: 'id=$id'));
          }
          PendingCustomFoodDeletes.drained.add(id);
          await PendingCustomFoodDeletes.remove(id, at);
        } catch (e, st) {
          debugPrint('[SyncService._drainPendingCustomFoodDeletes] $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'sync_service_drain_custom_food_delete',
              skipServerPost: true));
          if (!reported) {
            reported = true;
            unawaited(
                _reportSyncFailure(opType: 'delete_custom_food', error: e));
          }
        }
      }
    } catch (e, st) {
      debugPrint('[SyncService._drainPendingCustomFoodDeletes] outer: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_drain_custom_food_delete_outer',
          skipServerPost: true));
      if (!reported) {
        unawaited(_reportSyncFailure(opType: 'delete_custom_food', error: e));
      }
    }
  }

  /// True when any `custom_exercise_*` key of the box shows [id] (the stored
  /// `id`, else the WHOLE key: `shownCustomExerciseId`). Synchronous on
  /// purpose: the drain's pre-send and post-await checks must not yield.
  bool _anyLocalCustomExerciseKeyHolds(String id) {
    final box = _hive.customBox;
    for (final k in box.keys) {
      if (k is! String || !k.startsWith(kCustomExerciseKeyPrefix)) continue;
      final raw = box.get(k);
      if (raw is! Map) continue;
      if (shownCustomExerciseId(k, raw) == id) return true;
    }
    return false;
  }

  /// The exercise twin of [_drainPendingCustomFoodDeletes] (plan
  /// `docs/plans/custom-exercise-delete.md` section 3). Total: never throws.
  /// The DELETE carries a third filter: a row the cloud approved while this
  /// device still held the stale `false` is NOT deleted (the answer is empty,
  /// the entry leaves, and the next restore writes it back approved and
  /// locked). `delete_custom_exercise` is in `kNotSweptOpTypes`.
  Future<void> _drainPendingCustomExerciseDeletes(String userId) async {
    if (ownerChangedSince(userId)) return;
    var reported = false;
    try {
      for (final entry in PendingCustomExerciseDeletes.read()) {
        if (ownerChangedSince(userId)) return;
        final id = entry['id'] as String;
        final at = entry['deleted_at_ms'] as int;
        if (!isUuidShape(id)) {
          // A poison entry must leave the queue: a DELETE of a non-uuid id
          // raises 22P02 on every pass.
          if (ownerChangedSince(userId)) return;
          await PendingCustomExerciseDeletes.remove(id, at);
          continue;
        }
        // The first settle timeout ends this pass's drain (see the food drain).
        var settleTimedOut = false;
        final outcome = await WorkoutWriteService.instance
            .settleQueuedCustomExerciseDelete(id)
            .timeout(SyncService.customItemRequestTimeout, onTimeout: () {
          settleTimedOut = true;
          return WorkoutWriteService.kCustomExerciseSettleSkip;
        });
        if (settleTimedOut) break;
        if (outcome != WorkoutWriteService.kCustomExerciseSettleReady) continue;
        final afterSettle = SyncService.debugAfterCustomExerciseSettleForTests;
        if (afterSettle != null) await afterSettle();

        // Synchronous, immediately before the send: a create waiting on the
        // writer's lock can run its cancel and put between the settle and here.
        if (ownerChangedSince(userId)) return;
        if (!PendingCustomExerciseDeletes.isQueued(id, at)) continue;
        if (_anyLocalCustomExerciseKeyHolds(id)) continue;

        try {
          final rows = await _boundCustomItemRequest(_supabase.client
              .from('user_custom_exercises')
              .delete()
              .eq('id', id)
              .eq('user_id', userId)
              .or('approved_for_library.is.null,approved_for_library.eq.false')
              .select('id'));
          if (ownerChangedSince(userId)) return;
          if (!PendingCustomExerciseDeletes.isQueued(id, at)) continue;
          if (_anyLocalCustomExerciseKeyHolds(id)) continue;
          if (rows.isEmpty) {
            // No row matched: never in the cloud, deleted elsewhere, approved
            // in the cloud (the third filter), or an RLS-silent no-op.
            unawaited(ErrorTelemetry.logEvent('custom_exercise_delete_no_row',
                message: 'id=$id'));
          }
          PendingCustomExerciseDeletes.drained.add(id);
          await PendingCustomExerciseDeletes.remove(id, at);
        } catch (e, st) {
          debugPrint('[SyncService._drainPendingCustomExerciseDeletes] $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'sync_service_drain_custom_exercise_delete',
              skipServerPost: true));
          if (!reported) {
            reported = true;
            unawaited(_reportSyncFailure(
                opType: 'delete_custom_exercise', error: e));
          }
        }
      }
    } catch (e, st) {
      debugPrint('[SyncService._drainPendingCustomExerciseDeletes] outer: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_drain_custom_exercise_delete_outer',
          skipServerPost: true));
      if (!reported) {
        unawaited(
            _reportSyncFailure(opType: 'delete_custom_exercise', error: e));
      }
    }
  }

  /// Projects a Hive custom-exercise map to ONLY the columns that exist
  /// on the `user_custom_exercises` Supabase table. The Hive map carries
  /// extras (`is_custom`, `type`) that PostgREST 400-rejects; before
  /// 2026-04-18 the sync spread them verbatim into the upsert and every
  /// call silently failed, which is why user_custom_exercises stayed at
  /// 0 rows even after the list-vs-per-key wiring fix.
  ///
  /// Schema reminder (DB truth, verified via information_schema):
  ///   id uuid NOT NULL, user_id uuid NOT NULL, name text NOT NULL,
  ///   logging_type text NOT NULL, category text, primary_muscles
  ///   text[], equipment_needed text[], notes text, default_sets int,
  ///   default_reps text, default_rest_secs int, default_duration_secs
  ///   int, submitted_to_library bool, approved_for_library bool,
  ///   times_used int, created_at timestamptz.
  ///
  /// `approved_for_library` is server-owned (plan
  /// `docs/plans/custom-exercise-delete.md` 3): with the approved-sync switch
  /// live it is never SENT (the column default covers an insert). The
  /// [forFingerprint] projection keeps today's content (the flag as stored) so
  /// the skip index sees no change on shipping, as
  /// `measurementFingerprintContent` does for `measurementMergeSafeBody`.
  Map<String, dynamic> _projectCustomExercise(
    Map source,
    String userId, {
    bool forFingerprint = false,
  }) {
    final src = Map<String, dynamic>.from(source);
    final defaultDur = src['default_duration_seconds'] ?? src['default_duration_secs'];
    return <String, dynamic>{
      'id': src['id'],
      'user_id': userId,
      if (src['name'] != null) 'name': src['name'],
      if (src['logging_type'] != null) 'logging_type': src['logging_type'],
      if (src['category'] != null) 'category': src['category'],
      if (src['primary_muscles'] is List)
        'primary_muscles': (src['primary_muscles'] as List).cast<String>(),
      if (src['equipment_needed'] is List)
        'equipment_needed': (src['equipment_needed'] as List).cast<String>(),
      if (src['notes'] != null) 'notes': src['notes'],
      if (src['default_sets'] != null) 'default_sets': src['default_sets'],
      if (src['default_reps'] != null)
        'default_reps': src['default_reps'].toString(),
      if (src['default_rest_secs'] != null)
        'default_rest_secs': src['default_rest_secs'],
      if (defaultDur != null) 'default_duration_secs': defaultDur,
      if (src['submitted_to_library'] != null)
        'submitted_to_library': src['submitted_to_library'],
      if (src['approved_for_library'] != null &&
          (forFingerprint || !SyncFlags.customExerciseApprovedSyncEnabled))
        'approved_for_library': src['approved_for_library'],
      if (src['times_used'] != null) 'times_used': src['times_used'],
      if (src['created_at'] != null) 'created_at': src['created_at'],
    };
  }

  /// Projects a Hive custom-food map to the `user_custom_foods` schema:
  ///   id uuid NOT NULL, user_id uuid NOT NULL, name text NOT NULL,
  ///   calories_per_100g numeric, protein_per_100g numeric,
  ///   carbs_per_100g numeric, fat_per_100g numeric, fiber_per_100g
  ///   numeric, standard_serving_desc text, standard_serving_g numeric,
  ///   calories_std numeric, protein_std numeric, carbs_std numeric,
  ///   fat_std numeric, times_logged int, submitted_to_db bool,
  ///   approved bool, created_at timestamptz.
  Map<String, dynamic> _projectCustomFood(
    Map source,
    String userId,
  ) {
    final src = Map<String, dynamic>.from(source);
    return <String, dynamic>{
      'id': src['id'],
      'user_id': userId,
      if (src['name'] != null) 'name': pgSafeJson(src['name']),
      // Programme step 6a (switch `disable_custom_food_unknown_values`, removal
      // OI-586): the five per-100 g values and the four serving values go
      // whenever the row HAS the key, a null included, so a blank saved over a
      // known value CLEARS the cloud column (an omitted key leaves it alone:
      // diagnoses e4a1b7 / d8a2f6). A row that lacks a key (restored, legacy)
      // still omits it. Engaged: a null key is omitted again, as before.
      for (final k in _kCustomFoodValueKeys)
        if (src.containsKey(k) &&
            (src[k] != null || SyncFlags.customFoodUnknownValuesEnabled))
          k: src[k],
      if (src['standard_serving_desc'] != null)
        'standard_serving_desc': pgSafeJson(src['standard_serving_desc']),
      if (src['standard_serving_g'] != null)
        'standard_serving_g': src['standard_serving_g'],
      // Programme step 6b (switch `disable_custom_food_unit`): the serving's
      // unit goes only as exactly 'g' or 'ml' (a stray string would hit the
      // column's CHECK and fail the row on every pass), never while engaged.
      // The writer always states it, so this overwrites whatever the cloud
      // holds (a merge-duplicates upsert cannot clear an omitted key).
      if ((src['weight_unit'] == 'g' || src['weight_unit'] == 'ml') &&
          SyncFlags.customFoodUnitEnabled)
        'weight_unit': src['weight_unit'],
      if (src['times_logged'] != null) 'times_logged': src['times_logged'],
      if (src['submitted_to_db'] != null)
        'submitted_to_db': src['submitted_to_db'],
      // Programme step 4a: `approved` goes only when TRUE. The local value is
      // a default (`false` at create) that nothing writes back from the cloud,
      // whose trigger `trg_auto_approve_community` owns the transition; sending
      // the stale `false` on an edit would overwrite an approved row and make
      // `promote-community-item` fail on its duplicate-id insert every tick.
      // The switch restores the old body (sent as stored).
      // Programme step 4c (switch `disable_custom_food_lock`): `approved` is
      // SERVER-OWNED, so with the lock live it is never sent, whatever the
      // 4a switch says (a local true can only have come from the cloud; sending
      // it back re-asserts it, and an adoption would re-push the whole row).
      // Engaged: 4a's body above.
      if (!SyncFlags.customFoodLockEnabled &&
          src['approved'] != null &&
          (src['approved'] == true || !SyncFlags.customFoodEditSyncEnabled))
        'approved': src['approved'],
      if (src['created_at'] != null) 'created_at': src['created_at'],
    };
  }

  /// The legacy-fallback read behind [_restoreCustomExercises] and
  /// [_restoreCustomFoods] (diagnose c7e2a9, Slice B2): the bare
  /// `select().eq('user_id')` was clamped by PostgREST to 1000 rows with an
  /// HTTP 200, so a user with more custom rows silently lost the rest. Fix ON:
  /// paged through [_fetchAllRows] (no `since`, newest first, unique `id` as the
  /// tie-break). Fix OFF (`disable_restore_paging_fix`): the pre-fix read,
  /// VERBATIM.
  Future<List<Map<String, dynamic>>> _readCustomRows(
      String table, String userId) async {
    if (!SyncFlags.restorePagingFixEnabled) {
      return await _supabase.client.from(table).select().eq('user_id', userId);
    }
    return _fetchAllRows(table, userId, tieBreak: const ['id']);
  }

  /// Entry for tests (the exercise twin of [restoreCustomFoodsFromRowsForTest]):
  /// a restore handed the cloud rows directly, no session and no network.
  @visibleForTesting
  Future<void> restoreCustomExercisesFromRowsForTest(
          String userId, List rows) =>
      _restoreCustomExercises(userId, preFetched: rows);

  /// [preFetched] (C3 single-call): injected `user_custom_exercises` rows;
  /// legacy callers omit it → network read. Plan §4.
  Future<void> _restoreCustomExercises(String userId,
      {Object? preFetched = _kNoInject}) async {
    try {
      final rows = identical(preFetched, _kNoInject)
          ? await _readCustomRows('user_custom_exercises', userId)
          : (preFetched as List? ?? const []);

      if (rows.isEmpty) return;

      final items = rows
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();

      // H-13 (audit-2026-05-11) — write PER-KEY entries so the
      // writer (`_syncCustomItems`) + every UI reader
      // (`your_foods_section`, `train_screen`, `workout_schedule_service`)
      // can see them. Pre-fix this wrote to the legacy
      // `custom_exercises` LIST key, which no current consumer reads
      // → restored items vanished from getCustomExercises() and
      // never re-synced to cloud (since _syncCustomItems scans
      // `custom_exercise_*` per-key only).
      //
      // Local key uses cloud row's `id` (deterministic v5 UUID) so
      // repeated restores on the same device don't duplicate rows.
      // Dedup by name (case-insensitive) against existing per-key
      // entries already in customBox.
      final customBox = _hive.customBox;
      final existingNames = <String>{};
      for (final k in customBox.keys) {
        if (k is! String || !k.startsWith('custom_exercise_')) continue;
        final v = customBox.get(k);
        if (v is Map) {
          final n = (v['name'] as String? ?? '').toLowerCase().trim();
          if (n.isNotEmpty) existingNames.add(n);
        }
      }

      // A row the user deleted is not written back. The queue is read ONCE,
      // after the rows are in hand (so the pre-fetched path is covered); the
      // in-memory drained set is checked PER ROW.
      // Plan 2.6: what the cloud holds for `approved_for_library` reaches a
      // HELD exercise too (the name loop skips it). Collected from EVERY row in
      // hand; a row whose map lacks the key says nothing. Bounded like the
      // food twin (the switch is read inside the adoption).
      final cloudApproved = <String, bool>{
        for (final item in items)
          if (item['id'] is String && item.containsKey('approved_for_library'))
            item['id'] as String: item['approved_for_library'] == true,
      };
      await WorkoutWriteService.instance
          .adoptCloudApprovedExercises(userId, cloudApproved)
          .timeout(SyncService.customItemRequestTimeout, onTimeout: () {});

      final deleteOn = SyncFlags.customExerciseDeleteEnabled;
      final queuedIds = deleteOn
          ? PendingCustomExerciseDeletes.read()
              .map((e) => e['id'] as String)
              .toSet()
          : const <String>{};

      for (final item in items) {
        final name = (item['name'] as String? ?? '').toLowerCase().trim();
        if (name.isEmpty) continue;
        if (existingNames.contains(name)) continue;
        final id = (item['id'] as String?) ??
            'restore_${DateTime.now().microsecondsSinceEpoch}';
        if (deleteOn &&
            (queuedIds.contains(id) ||
                PendingCustomExerciseDeletes.drained.contains(id))) {
          continue;
        }
        // APK Test #15.4 / A5 — stamp `type: 'exercise'` so legacy
        // readers that filter by `ex['type'] == 'exercise'` see the
        // restored entry. Cloud `user_custom_exercises` has no `type`
        // column; without this every reader except those that grew
        // key-prefix fallback would skip it. Pinned by
        // `test/widgets/swap_sheet_custom_exercises_test.dart`.
        item['type'] = 'exercise';
        await customBox.put('custom_exercise_$id', item);
        existingNames.add(name);
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreCustomExercises] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_15', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_custom_exercises', error: e);
      } catch (_) {}
    }
  }

  /// [preFetched] (C3 single-call): injected `user_custom_foods` rows; legacy
  /// callers omit it → network read. Plan §4.
  /// OI-579 decision 2: per food id the stored (last confirmed) fingerprint and
  /// the edit stamp of its local keys, read BEFORE the cloud rows are fetched.
  /// An id with no stored fingerprint has no entry (it adopts nothing). Never
  /// throws (a failure is an empty baseline: nothing is adopted).
  Map<String, CustomFoodBaselineEntry> _readAdoptBaseline() {
    try {
      final box = _hive.customBox;
      final stored =
          SyncSkipIndex.readIndex(box, SyncSkipDomain.customItem.indexKey);
      final byId = <String, List<Map>>{};
      for (final k in box.keys) {
        if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
        final v = box.get(k);
        if (v is! Map) continue;
        final id = storedUuidOf(v);
        if (id != null) (byId[id] ??= <Map>[]).add(v);
      }
      return {
        for (final e in byId.entries)
          if ((stored['food:${e.key}'] ?? '').isNotEmpty)
            e.key: CustomFoodBaselineEntry(
                stored['food:${e.key}']!, customFoodEditStamp(e.value)),
      };
    } catch (_) {
      return const <String, CustomFoodBaselineEntry>{};
    }
  }

  /// OI-579 entry for tests: the single-call restore hands rows it fetched
  /// earlier plus a baseline read before that fetch (the attempt itself cannot
  /// be driven end to end: it needs an authed session and the whole bundle).
  @visibleForTesting
  Future<void> restoreCustomFoodsFromRowsForTest(String userId, List rows,
          {Map<String, CustomFoodBaselineEntry>? adoptBaseline}) =>
      _restoreCustomFoods(userId,
          preFetched: rows, adoptBaseline: adoptBaseline);

  Future<void> _restoreCustomFoods(String userId,
      {Object? preFetched = _kNoInject,
      Map<String, CustomFoodBaselineEntry>? adoptBaseline}) async {
    try {
      // OI-579: the baseline is taken BEFORE the fetch. A caller that already
      // fetched (the single-call restore) passes the one it took before ITS
      // fetch; a `preFetched` call without one adopts nothing.
      final baseline = adoptBaseline ??
          (identical(preFetched, _kNoInject) ? _readAdoptBaseline() : null);
      final rows = identical(preFetched, _kNoInject)
          ? await _readCustomRows('user_custom_foods', userId)
          : (preFetched as List? ?? const []);

      if (rows.isEmpty) return;

      final items = rows
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();

      // Programme step 4c (OI-588, switch `disable_custom_food_lock`): what the
      // cloud holds for `approved` reaches a HELD food too (the loop below
      // skips it). Collected from EVERY row in hand BEFORE the name and id
      // skips; a row whose map lacks the key says nothing. Bounded: the writer
      // lock is a plain promise chain and a stuck writer must not stall the
      // restore (the drain's settle does the same).
      // (The switch is read inside `adoptCloudApprovedFoods`, once.)
      final cloudApproved = <String, bool>{
        for (final item in items)
          if (item['id'] is String && item.containsKey('approved'))
            item['id'] as String: item['approved'] == true,
      };
      // OI-579: a held food also takes the CONTENT of another device's edit
      // (never over an unpushed local edit). Both adoptions share ONE stall
      // budget. `Future.timeout` does not cancel the inner future: after a
      // timeout a stuck first call, and then the second, still run LATER under
      // the writer lock (T18 drives that late run; T6c pins that the keys and the
      // stamp are read inside the lock).
      await Future<void>(() async {
        await NutritionWriteService.instance
            .adoptCloudApprovedFoods(userId, cloudApproved);
        await NutritionWriteService.instance.adoptCloudFoodEdits(
          userId,
          items,
          baseline: baseline,
          fingerprint: (row) =>
              SyncFingerprint.of(_projectCustomFood(row, userId)),
          readStored: () => SyncSkipIndex.readIndex(
              _hive.customBox, SyncSkipDomain.customItem.indexKey),
          recordConfirmed: (fps) async {
            if (_hashSkipKillSwitchOn(SyncSkipDomain.customItem)) return;
            await SyncSkipIndex.recordConfirmedAll(
                _hive.customBox, SyncSkipDomain.customItem, fps,
                ownerChangedNow: () => ownerChangedSince(userId));
          },
        );
      }).timeout(SyncService.customItemRequestTimeout, onTimeout: () {});

      // H-13 (audit-2026-05-11) — same per-key restore as
      // _restoreCustomExercises above. Local key uses cloud row's
      // `id` so repeated restores don't duplicate.
      final customBox = _hive.customBox;
      // Programme step 4a (switch `disable_custom_food_edit_sync`): a row whose
      // id ANY local food key already holds is skipped too (after a rename the
      // old-name cloud row of the same id would otherwise be written as a
      // second key), and a restored row is stamped `type: 'food'` (the
      // exercise twin stamps `type: 'exercise'`; without it the coach snapshot
      // read a restored food as a custom exercise).
      final editSync = SyncFlags.customFoodEditSyncEnabled;
      final existingNames = <String>{};
      final existingIds = <String>{};
      for (final k in customBox.keys) {
        if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
        final v = customBox.get(k);
        if (v is Map) {
          final n = (v['name'] as String? ?? '').toLowerCase().trim();
          if (n.isNotEmpty) existingNames.add(n);
          // The id the repository shows: the stored one, else the key suffix.
          existingIds.add(
              (v['id'] ?? k.substring(kCustomFoodKeyPrefix.length)).toString());
        }
      }

      // Step 4b (OI-577): a row the user deleted is not written back. The queue
      // is read ONCE, after the rows are in hand (so the single-call pre-fetched
      // path is covered); the in-memory drained set is checked PER ROW (a
      // delete and a completed drain during a long loop leave neither an entry
      // nor a stale snapshot). A delete queued DURING the loop can let one row
      // through: settle removes a restored `custom_food_<uuid>` key as a
      // remainder and the drain sends the DELETE at the next pass.
      final firstTime = <String, Map<String, dynamic>>{};
      final deleteOn = SyncFlags.customFoodDeleteEnabled;
      final queuedIds = deleteOn
          ? PendingCustomFoodDeletes.read()
              .map((e) => e['id'] as String)
              .toSet()
          : const <String>{};

      for (final item in items) {
        final name = (item['name'] as String? ?? '').toLowerCase().trim();
        if (name.isEmpty) continue;
        if (existingNames.contains(name)) continue;
        final id = (item['id'] as String?) ??
            'restore_${DateTime.now().microsecondsSinceEpoch}';
        if (deleteOn &&
            (queuedIds.contains(id) ||
                PendingCustomFoodDeletes.drained.contains(id))) {
          continue;
        }
        if (editSync && existingIds.contains(id)) continue;
        final restoredRow = editSync ? {...item, 'type': 'food'} : item;
        await customBox.put('custom_food_$id', restoredRow);
        existingNames.add(name);
        existingIds.add(id);
        // OI-579 decision 6: a row written for the first time holds the
        // cloud's content, so it is recorded as confirmed (below).
        if (item['id'] is String) firstTime[id] = restoredRow;
      }
      if (editSync &&
          firstTime.isNotEmpty &&
          SyncFlags.customFoodAdoptEditEnabled &&
          !_hashSkipKillSwitchOn(SyncSkipDomain.customItem)) {
        // PUT-IF-ABSENT: an id that already has a stored entry keeps it (a push
        // that confirmed in between must not be overwritten by restored text).
        final stored = SyncSkipIndex.readIndex(
            customBox, SyncSkipDomain.customItem.indexKey);
        final fps = <String, String>{
          for (final e in firstTime.entries)
            if (!stored.containsKey('food:${e.key}'))
              'food:${e.key}':
                  SyncFingerprint.of(_projectCustomFood(e.value, userId)),
        };
        await SyncSkipIndex.recordConfirmedAll(
            customBox, SyncSkipDomain.customItem, fps,
            ownerChangedNow: () => ownerChangedSince(userId));
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreCustomFoods] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_16', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_custom_foods', error: e);
      } catch (_) {}
    }
  }

  // ── Sync: Community Items (approved by 10+ users) ─────────

  /// Pulls approved community foods/exercises from Supabase into local Hive.
  /// Called on app launch to keep the local database growing.
  ///
  /// OI-568 (diagnose ac8d4a): REMOVED by default. Own-only access rules mean
  /// this pull only ever reads the signed-in user's OWN approved rows, so it
  /// fetched nothing the user did not already hold in `customBox`, and copied
  /// the row into the device-wide `foodBox` / `exerciseBox`, where the next
  /// account on the device could see it. The early return makes no request, no
  /// write and no `last_community_sync` stamp. The old body below is kept
  /// verbatim behind `disable_community_pull_removal` (CLAUDE.md 4.6; its
  /// removal is tracked on the OI board) and re-opens the exercise leak.
  Future<void> syncCommunityItems() async {
    if (SyncFlags.communityPullRemovedEnabled) return;
    // H-14 (audit-2026-05-11) — paginate + apply a hard ceiling.
    // Pre-fix the queries had no `.limit()` or `.range()` so every
    // app launch downloaded the FULL approved community library
    // (potentially thousands of rows) over the user's cellular
    // connection. At 1000 community items a sync would burn ~500KB
    // of bandwidth per launch. Now: 500 rows per page, 10-page
    // ceiling (5000 rows max) for any single sync run.
    const int pageSize = 500;
    const int maxPages = 10;

    try {
      final lastSync = _hive.syncBox.get('last_community_sync');
      final sinceDate = lastSync != null
          ? DateTime.tryParse(lastSync.toString())?.toIso8601String()
          : '2020-01-01T00:00:00Z';
      final since = sinceDate ?? '2020-01-01T00:00:00Z';

      // Pull approved community foods — paginated.
      final foodBox = _hive.foodBox;
      for (int page = 0; page < maxPages; page++) {
        final from = page * pageSize;
        final to = from + pageSize - 1;
        var foodQuery = _supabase.client
            .from('user_custom_foods')
            .select()
            .eq('approved', true)
            .gte('created_at', since)
            .order('created_at', ascending: true);
        if (SyncFlags.restorePagingFixEnabled) {
          // c7e2a9: `created_at` is not unique, so two page requests could
          // order tied rows differently and skip one; the pull then stamps
          // last_community_sync, so a skipped row is never fetched again.
          foodQuery = foodQuery.order('id', ascending: true);
        }
        final foods = await foodQuery.range(from, to);
        if (foods.isEmpty) break;
        for (final row in foods) {
          final map = Map<String, dynamic>.from(row as Map);
          final id = map['id']?.toString();
          if (id != null && id.isNotEmpty && foodBox.get(id) == null) {
            map['source'] = 'community';
            await foodBox.put(id, map);
          }
        }
        if (foods.length < pageSize) break;
        if (page == maxPages - 1) {
          // The pull stopped at its cap, then stamps last_community_sync: say so.
          unawaited(ErrorTelemetry.logEvent('restore_row_ceiling_hit',
              message: 'community_pull:user_custom_foods'));
        }
      }

      // Pull approved community exercises — paginated.
      final exerciseBox = _hive.exerciseBox;
      for (int page = 0; page < maxPages; page++) {
        final from = page * pageSize;
        final to = from + pageSize - 1;
        var exerciseQuery = _supabase.client
            .from('user_custom_exercises')
            .select()
            .eq('approved_for_library', true)
            .gte('created_at', since)
            .order('created_at', ascending: true);
        if (SyncFlags.restorePagingFixEnabled) {
          exerciseQuery = exerciseQuery.order('id', ascending: true);
        }
        final exercises = await exerciseQuery.range(from, to);
        if (exercises.isEmpty) break;
        for (final row in exercises) {
          final map = Map<String, dynamic>.from(row as Map);
          final id = map['id']?.toString();
          if (id != null && id.isNotEmpty && exerciseBox.get(id) == null) {
            map['source'] = 'community';
            // ⑥ slice B2 — normalize equipment_needed to the canonical vocab at
            // this write seam so STORED community rows match the seed (slice A).
            // Kill-switch `disable_community_equipment_normalize` (default ON →
            // normalize; == true → verbatim raw store = prior behavior).
            await exerciseBox.put(
              id,
              EquipmentVocab.normalizedEquipmentRow(
                map,
                enabled: _hive.configBox
                        .get('disable_community_equipment_normalize') !=
                    true,
              ),
            );
          }
        }
        if (exercises.length < pageSize) break;
        if (page == maxPages - 1) {
          unawaited(ErrorTelemetry.logEvent('restore_row_ceiling_hit',
              message: 'community_pull:user_custom_exercises'));
        }
      }

      await _hive.syncBox.put('last_community_sync', DateTime.now().toIso8601String());
    } catch (e, st) {
      debugPrint('[SyncService.syncCommunityItems] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_22', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'sync_community_items', error: e);
      } catch (_) {}
    }
  }

  // ── SyncDomain public forwarders for community helpers (A6 migration) ──

  Future<void> pushCustomItemsForSyncDomain() async {
    await _syncCustomItems();
  }

  Future<void> restoreCustomItemsForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreCustomExercises(userId);
    await _restoreCustomFoods(userId);
  }
}

/// The nine value columns of `user_custom_foods` the push may CLEAR with a null
/// (programme step 6a): [kCustomFoodValueKeys], owned by `custom_food_rules.dart`
/// since OI-579 (the adoption compares the same columns).
const List<String> _kCustomFoodValueKeys = kCustomFoodValueKeys;
