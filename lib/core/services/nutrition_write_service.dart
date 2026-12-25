import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../constants/app_constants.dart';
import '../utils/ist_date.dart';
import '../utils/meal_card_slot.dart';
import '../utils/pg_text.dart';
import '../../features/home/providers/home_provider.dart'
    show aiInsightProvider, nutritionSummaryProvider, recentFoodLogsProvider;
import '../../features/nutrition/providers/nutrition_provider.dart'
    show dailyNutritionProvider, foodLogProvider, macroTargetsProvider;
import 'custom_food_rules.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';
import 'nutrition_read_service.dart';
import 'nutrition_write_source.dart';
import 'pending_custom_food_deletes.dart';
import 'supabase_service.dart';
import 'sync/nutrition_slot_engine.dart'
    show kDisableNutritionSlotSyncKey, nslotUndoRefusal;
import 'sync_flags.dart';
import 'logged_unknown_rules.dart';
import 'sync_service.dart';
import 'write_result.dart';

/// Single canonical writer for `nutrition_logs` + `nutrition_log_items`.
/// Every nutrition mutation in the app routes through one of these 7
/// methods. Direct `Hive.box('nutrition').put('nlog_*', ...)` writes
/// are forbidden outside this file (regression test in
/// `test/sync/sync_gap_test.dart` enforces).
///
/// All methods:
///   1. Validate input (rejects empty items / bad mealType / etc.)
///   2. Compute deterministic Hive key
///   3. Hive write (single put)
///   4. [Counter increment REMOVED — Test #11 M1. Counters now fire at the
///      API-call site so client UI agrees with server quota. See
///      _counterFeatureForSource for the feature→key mapping.]
///   5. Invalidate canonical Riverpod provider batch
///   6. Fire-and-forget cloud sync (writes BOTH nutrition_logs AND
///      nutrition_log_items rows in same transaction)
///   7. Return WriteResult
class NutritionWriteService {
  NutritionWriteService._();
  static final instance = NutritionWriteService._();

  /// Allowed values for `mealType`. Keep in sync with `mealSlotKeys`
  /// (lib/features/nutrition/services/meal_slot_inference.dart) — not
  /// imported directly since core/services must not depend on features/.
  /// A mismatch here silently drops every write for the disagreeing value
  /// (round-2 plan review, 2026-09-20 — the singular 'snack' vs this set's
  /// plural 'snacks' was exactly this class of drift).
  static const Set<String> _allowedMealTypes = {
    'breakfast',
    'lunch',
    'dinner',
    'snacks',
  };

  /// Riverpod container set by `main.dart` so the service can invalidate
  /// providers without holding a `WidgetRef`. Mirrors Plan A's pattern
  /// in WorkoutWriteService.
  ProviderContainer? _container;
  void attachContainer(ProviderContainer c) => _container = c;

  /// The calories and protein [logMeal] stores for [items]: the Atwater
  /// fallback per item when its calories are 0, each sum rounded once, and an
  /// override only when > 0 (OI-493 Landing B, B8: an AI total that came back
  /// 0 must not store a meal whose items carry calories as 0 kcal). Pure; the
  /// coach meal cards call it so the total they show is the total stored
  /// (OI-348 Landing 3b, plan R1-2).
  static ({int kcal, int protein}) mealTotals(
    List<FoodItem> items, {
    int? overrideCals,
    int? overrideProtein,
  }) {
    final itemsCals =
        items.fold<double>(0, (a, i) => a + i.kcalWithFallback).round();
    final itemsProtein = items.fold<double>(0, (a, i) => a + i.protein).round();
    return (
      kcal: (overrideCals != null && overrideCals > 0) ? overrideCals : itemsCals,
      protein: (overrideProtein != null && overrideProtein > 0)
          ? overrideProtein
          : itemsProtein,
    );
  }

  /// Creates a `nutrition_logs` row + N `nutrition_log_items` rows
  /// atomically. Increments no counter (counters live at the API-call site).
  ///
  /// [date] is any instant (device-local, or UTC-flagged like a server
  /// `createdAt`); its IST day is taken ONCE here (`istDateStr`). Never pass
  /// `istNow()` (already shifted; OI-494).
  Future<WriteResult> logMeal({
    required DateTime date,
    required String mealType,
    required List<FoodItem> items,
    int? overrideTotalCals,
    int? overrideTotalProtein,
    required NutritionWriteSource source,
  }) async {
    // 1. Validate
    if (items.isEmpty) {
      return WriteResult.fail(
        'logMeal: items list is empty (rejected to prevent ghost row)',
      );
    }
    if (!isAllowedMealType(mealType)) {
      return WriteResult.fail(
        'logMeal: mealType "$mealType" not in {breakfast,lunch,dinner,snacks}',
      );
    }

    // 2. Compute the BASE key (IST-anchored: computeLogKey takes the IST day
    //    of `date`). The row is written to the first FREE occurrence of it
    //    (OI-493 Landing B, founder decision F4: the same meal logged twice is
    //    two entries), chosen in step 4 right before the put.
    final baseKey =
        computeLogKey(istDate: date, mealType: mealType, items: items);

    // 3. Compute totals: the one rule in [mealTotals] (OI-348 Landing 3b: the
    //    coach meal cards show the same numbers before the write).
    final totals = mealTotals(items,
        overrideCals: overrideTotalCals, overrideProtein: overrideTotalProtein);
    final totalCals = totals.kcal;
    final totalProtein = totals.protein;
    final totalCarbs = items.fold<double>(0, (a, i) => a + i.carbs).round();
    final totalFat = items.fold<double>(0, (a, i) => a + i.fat).round();
    final totalFiber = items.fold<double>(0, (a, i) => a + i.fiber).round();

    final dateStr = istDateStr(date);

    final payload = <String, dynamic>{
      // APK Test #12.6 / Obs 7 — `id` field is what `_showEditMacrosSheet`
      // and `TodaysMealsCard` dismissible reads (alongside `log_key`).
      // Pre-fix only `log_key` was set → readers' `meal['id']` returned null
      // → edit silently no-op'd, dismissible had no key. Stamp both for
      // forward + legacy compat. Same value for both.
      // Both are re-stamped with the chosen occurrence key in step 4.
      'id': baseKey,
      'log_key': baseKey,
      'date': dateStr,
      'meal_type': mealType,
      'total_calories': totalCals,
      'total_protein': totalProtein,
      'total_carbs': totalCarbs,
      'total_fat': totalFat,
      'total_fiber': totalFiber,
      'items': items.map((i) => i.toMap()).toList(),
      'source': source.name,
      'logged_at': DateTime.now().toUtc().toIso8601String(),
      'created_at': DateTime.now().toUtc().toIso8601String(),
      // OI-348 Landing 1a-ii (§4.1): the meal's identity across devices.
      // Every caller (relog, coach, scan, ...) goes through here.
      'entry_id': _entryIdGen.v4(),
    };

    // Programme step 6d-i (OI-587): remember which values were UNKNOWN (an own
    // food's blank protein, carbs or fat counted as 0 above). The entry key is
    // the union of the items' markers and is ABSENT when empty (every other row
    // stays byte-identical). The switch gates creation only: engaged, no marker
    // is written and the item key is stripped.
    if (SyncFlags.loggedUnknownMarkerEnabled) {
      withEntryUnknown(payload, entryUnknownOf(items.map((i) => i.toMap())));
    } else {
      for (final it in payload['items'] as List) {
        (it as Map).remove(kItemUnknownKey);
      }
    }

    // 4. Hive write (FC6: clamp absurd calorie/macro values first)
    _clampMealPayload(payload);
    final String key;
    try {
      // OI-493 Landing B (B1): choose the first free occurrence and put it
      // with NO `await` between the choice and the put. Hive inserts into its
      // keystore synchronously before its first await (hive 2.2.3
      // `BoxImpl._writeFrames`), so two un-awaited calls with equal input
      // write two rows. Inside the try: the box getter can throw.
      final box = HiveService.instance.nutritionBox;
      key = firstFreeLogKey(box.containsKey, baseKey);
      payload['id'] = key;
      payload['log_key'] = key;
      await box.put(key, payload);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] Hive put failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_log_meal_hive_put'));
      return WriteResult.fail('Hive write failed: $e');
    }

    // 5. Counter increment — REMOVED from this site (Test #11 M1).
    //    Counters now increment at the API-call site so the client UI
    //    agrees with the server quota regardless of whether the user saves.
    //    • AI text  → food_logger_section.dart _analyse() success path
    //    • Scan meal → nutrition_provider.dart ScanMealNotifier.scanImage() success path
    //    • Cart auditor → nutrition_provider.dart CartAuditorNotifier.analyseCart() success path
    //    • AI coach meal → NO counter (OI-493 Landing A): the coach's parse is
    //      not a food_text_analysis call, so the server never counts it.
    //    The dead `_counterFeatureForSource` switch is kept for documentation
    //    and future reference (see counterFeatureForSource @visibleForTesting export).

    // 6. Provider invalidation batch (if container attached)
    _invalidateNutritionProviders();

    // 7. Fire-and-forget cloud sync (writes BOTH nutrition_logs AND
    //    nutrition_log_items per `_syncNutritionLogs`)
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(key);
  }

  // FC6 (diagnose 4e8f1b) — absurd-value clamp ceilings. Set FAR above any real
  // meal so no legitimate entry is corrupted; anything above is garbage /
  // injection (e.g. a coach `log_meal_by_text` override of 1,000,000 kcal —
  // there is NO upstream numeric bound). A full day is ~2500–4000 kcal.
  static const int _kMaxMealCalories = 15000;
  static const int _kMaxItemCalories = 10000;
  static const int _kMaxMacroGrams = 2000; // protein/carbs/fat; real meal <~300g
  static const int _kMaxFiberGrams = 500;

  /// Clamp absurd calorie/macro values in a meal payload IN PLACE before it is
  /// persisted. Applied at EVERY nutrition write path (logMeal / appendItemsToMeal
  /// / editLog) because per-item values resurface on re-edit (those paths
  /// recompute totals from `items[].kcalWithFallback`), so both the TOTAL and
  /// each ITEM must be bounded. Clamp-and-telemetry, NEVER reject — offline-first
  /// must not silently drop a fat-fingered-but-real entry.
  void _clampMealPayload(Map<String, dynamic> m) {
    // Pure mutation is extracted into [clampMealPayloadValues] (@visibleForTesting)
    // so the clamp behavior can be asserted without Hive. This wrapper only owns
    // the side-effect: fire clamp telemetry when the pure step actually clamped.
    if (clampMealPayloadValues(m)) {
      unawaited(ErrorTelemetry.recordNonFatal(
        Exception('nutrition value exceeded sane ceiling — clamped'),
        StackTrace.current,
        reason: 'nutrition_absurd_value_clamped',
      ));
    }
  }

  /// FC6 / Hermes P2-FC6-1 — public restore-path entry point. The nutrition
  /// restore writer ([SyncService._restoreNutritionLogs]) is production code in
  /// a different library, so it cannot call the `@visibleForTesting`
  /// [clampMealPayloadValues] directly. This thin static wrapper bounds absurd
  /// calorie/macro values on a restored row IN PLACE (delegates to the same
  /// pure clamp) so a garbage cloud row can't reintroduce the value the local
  /// write path already clamps. Null-guards missing keys (safe on any nutrition
  /// row map). Returns whether anything was clamped.
  static bool clampRestoredNutritionRow(Map<String, dynamic> m) =>
      clampMealPayloadValues(m);

  /// Pure clamp of absurd calorie/macro values in a meal payload IN PLACE.
  ///
  /// Mutates [m] (both the TOTAL fields and each `items[]` entry) and RETURNS
  /// whether anything was clamped. NO side effects — the telemetry fire lives
  /// in [_clampMealPayload]. Exposed for the FC6 regression test
  /// (`test/contracts/nutrition_calorie_clamp_test.dart`) so the clamp can be
  /// asserted without a Hive box. Behavior is identical to the prior inline
  /// implementation (diagnose 4e8f1b).
  @visibleForTesting
  static bool clampMealPayloadValues(Map<String, dynamic> m) {
    var clamped = false;
    num clampNum(dynamic v, int ceiling) {
      final n = v is num ? v : 0;
      if (n > ceiling) {
        clamped = true;
        return ceiling;
      }
      if (n < 0) {
        clamped = true;
        return 0;
      }
      return n;
    }

    m['total_calories'] = clampNum(m['total_calories'], _kMaxMealCalories).round();
    m['total_protein'] = clampNum(m['total_protein'], _kMaxMacroGrams).round();
    m['total_carbs'] = clampNum(m['total_carbs'], _kMaxMacroGrams).round();
    m['total_fat'] = clampNum(m['total_fat'], _kMaxMacroGrams).round();
    m['total_fiber'] = clampNum(m['total_fiber'], _kMaxFiberGrams).round();

    final items = m['items'];
    if (items is List) {
      for (final it in items) {
        if (it is Map) {
          it['calories'] = clampNum(it['calories'], _kMaxItemCalories).toDouble();
          it['protein'] = clampNum(it['protein'], _kMaxMacroGrams).toDouble();
          it['carbs'] = clampNum(it['carbs'], _kMaxMacroGrams).toDouble();
          it['fat'] = clampNum(it['fat'], _kMaxMacroGrams).toDouble();
          it['fiber'] = clampNum(it['fiber'], _kMaxFiberGrams).toDouble();
        }
      }
    }

    return clamped;
  }

  /// Appends items to an existing meal log; recomputes totals.
  Future<WriteResult> appendItemsToMeal({
    required String existingLogKey,
    required List<FoodItem> additionalItems,
  }) async {
    if (additionalItems.isEmpty) {
      return WriteResult.fail('appendItemsToMeal: no items to append');
    }

    final box = HiveService.instance.nutritionBox;
    final raw = box.get(existingLogKey);
    if (raw == null) {
      return WriteResult.fail('logKey $existingLogKey not found');
    }

    final m = Map<String, dynamic>.from(raw as Map);
    final existing = ((m['items'] as List?) ?? const [])
        .map((e) => FoodItem.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    final union = [...existing, ...additionalItems];

    m['items'] = union.map((i) => i.toMap()).toList();
    // Programme step 6d-i: the entry marker follows the items and never loses
    // what the entry already remembered.
    withEntryUnknown(
        m,
        unionUnknown([
          m[kEntryUnknownKey],
          entryUnknownOf(union.map((i) => i.toMap())),
        ]));
    m['total_calories'] =
        union.fold<double>(0, (a, i) => a + i.kcalWithFallback).round();
    m['total_protein'] = union.fold<double>(0, (a, i) => a + i.protein).round();
    m['total_carbs'] = union.fold<double>(0, (a, i) => a + i.carbs).round();
    m['total_fat'] = union.fold<double>(0, (a, i) => a + i.fat).round();
    m['total_fiber'] = union.fold<double>(0, (a, i) => a + i.fiber).round();
    m['logged_at'] = DateTime.now().toUtc().toIso8601String();
    _clampMealPayload(m); // FC6

    try {
      await box.put(existingLogKey, m);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] append put failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_append_items_put'));
      return WriteResult.fail('Hive write failed: $e');
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(existingLogKey);
  }

  /// Edits an existing log (used by edit-meal sheet).
  Future<WriteResult> editLog({
    required String logKey,
    required Map<String, dynamic> updates,
    Set<String> statedFields = const {},
  }) async {
    final box = HiveService.instance.nutritionBox;
    final raw = box.get(logKey);
    if (raw == null) {
      return WriteResult.fail('logKey $logKey not found');
    }
    final m = Map<String, dynamic>.from(raw as Map);

    // Apply incoming updates. OI-348 Landing 1a-ii (§4.1): an `updates` map
    // can never re-identify or re-slot a row (a move is moveMealLog).
    m.addAll(Map<String, dynamic>.from(updates)
      ..removeWhere((k, _) => kEditLogProtectedKeys.contains(k)));

    // If items[] changed, recompute totals
    if (updates.containsKey('items')) {
      final rawItems = (updates['items'] as List).cast<dynamic>();
      final items = rawItems
          .map((e) => FoodItem.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (items.isEmpty) {
        return WriteResult.fail(
          'editLog: items cannot be emptied (use deleteLog)',
        );
      }
      m['items'] = items.map((i) => i.toMap()).toList();
      m['total_calories'] =
          items.fold<double>(0, (a, i) => a + i.kcalWithFallback).round();
      m['total_protein'] =
          items.fold<double>(0, (a, i) => a + i.protein).round();
      m['total_carbs'] = items.fold<double>(0, (a, i) => a + i.carbs).round();
      m['total_fat'] = items.fold<double>(0, (a, i) => a + i.fat).round();
      m['total_fiber'] = items.fold<double>(0, (a, i) => a + i.fiber).round();
      // Programme step 6d-i: the entry marker follows the items, and never
      // loses what the entry already remembered (a restored entry can hold a
      // marker with no item markers).
      withEntryUnknown(
          m,
          unionUnknown([
            m[kEntryUnknownKey],
            entryUnknownOf(items.map((i) => i.toMap())),
          ]));
    }
    _applyStatedFields(m, statedFields);

    m['logged_at'] = DateTime.now().toUtc().toIso8601String();
    _clampMealPayload(m); // FC6

    try {
      await box.put(logKey, m);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] editLog put failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_edit_log_put'));
      return WriteResult.fail('Hive write failed: $e');
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(logKey);
  }

  /// Moves a logged meal to a different meal-type slot (obs 1 retag), and
  /// optionally applies macro edits in the same atomic write.
  ///
  /// Mirrors `WorkoutWriteService.moveExerciseLogs` (workout_write_service.dart
  /// :728-854): recompute the canonical key with the new slot, write to its
  /// first free occurrence (OI-493 Landing B: a slot already holding the same
  /// meal keeps two entries, no merge), delete the old key.
  ///
  /// Cloud consistency (OI-348 1a-ii, diagnose a6c4e2): the row keeps its
  /// `entry_id`, so the slot sync (`sync/nutrition_slot_engine.dart`) puts
  /// the NEW slot first and then puts (or deletes, when emptied) the OLD one;
  /// another device's day pass removes the old copy. A kill between this
  /// put and delete leaves two same-id rows: `stampLocked` keeps the newer.
  /// With the kill switch `disable_nutrition_slot_sync` (legacy mode) the
  /// old residual returns: the legacy push upserts the NEW slot by natural
  /// key and never tombstones the vacated one (sync_nutrition.dart
  /// `_syncNutritionLogsLegacy`; id omitted per diagnose c9f2a7).
  Future<WriteResult> moveMealLog({
    required String logKey,
    required String newMealType,
    Map<String, dynamic>? macroUpdates,
    Set<String> statedFields = const {},
  }) async {
    if (!isAllowedMealType(newMealType)) {
      return WriteResult.fail(
        'moveMealLog: mealType "$newMealType" not in {breakfast,lunch,dinner,snacks}',
      );
    }
    // Step 5b (OI-558 item 6, round 3): a second un-awaited move of the same
    // row would see the source still present and write a second row with the
    // same `entry_id`. Claimed synchronously below, released in a `finally`.
    if (_movesInFlight.contains(logKey)) {
      return WriteResult.invalid(
        'move_in_progress',
        'moveMealLog: $logKey is already being moved',
      );
    }
    final box = HiveService.instance.nutritionBox;
    final raw = box.get(logKey);
    if (raw == null) {
      return WriteResult.fail('logKey $logKey not found');
    }
    final row = Map<String, dynamic>.from(raw as Map);
    if (row['meal_type'] == newMealType) {
      // No-op move — just apply macro updates via the existing path.
      if ((macroUpdates != null && macroUpdates.isNotEmpty) ||
          statedFields.isNotEmpty) {
        return editLog(
            logKey: logKey,
            updates: macroUpdates ?? const <String, dynamic>{},
            statedFields: statedFields);
      }
      return WriteResult.ok(logKey);
    }

    final dateStr = row['date'] as String?;
    if (dateStr == null || dateStr.isEmpty) {
      return WriteResult.fail('moveMealLog: source row has no date');
    }
    // Step 5b: the key is built from the stored IST date STRING (never
    // `DateTime.parse`: that is LOCAL midnight, and on a device whose offset is
    // greater than +5:30 `computeLogKey` named the PREVIOUS day, diagnose
    // 5b2d71). Byte-identical to the old key on IST for a canonical date.
    if (!_kIstDateShape.hasMatch(dateStr)) {
      return WriteResult.invalid(
        'bad_date',
        'moveMealLog: source row date "$dateStr" is not YYYY-MM-DD',
      );
    }
    final keyItems = (row['items'] as List?) ?? const [];

    row['meal_type'] = newMealType;
    row['logged_at'] = DateTime.now().toUtc().toIso8601String();

    if (macroUpdates != null) {
      // The collision-merge this once followed was removed by OI-493
      // Landing B (B3): the moved row goes to the first FREE occurrence of
      // the destination key, so two entries stay two. Reject an
      // `items` key here the same way editLog's own recompute branch owns
      // `items` exclusively — a caller passing items through macroUpdates
      // would otherwise silently bypass the totals recompute and corrupt
      // the row (no current caller does this; guarded defensively per
      // review round 1).
      final safeMacroUpdates = Map<String, dynamic>.from(macroUpdates)
        ..remove('items')
        ..remove(kEntryUnknownKey);
      row.addAll(safeMacroUpdates);
    }
    _applyStatedFields(row, statedFields);

    // FC6 — clamp AFTER macroUpdates, so whichever version of `row` gets
    // written (moved-only or macro-overridden) has its totals + per-item
    // values bounded. Mirrors editLog / appendItemsToMeal, which both clamp
    // after their own recompute (review round 1 finding).
    _clampMealPayload(row);

    final String newKey;
    // The claim is added directly before the try (nothing between them) and
    // released in the `finally`. The write order stays `await put; await
    // delete`: a failed put must never reach the delete (round 3 P1).
    _movesInFlight.add(logKey);
    try {
      try {
        // OI-493 Landing B (B3): the first free occurrence at the destination,
        // chosen and put with no `await` between (same rule as logMeal).
        newKey = destinationKeyFor(
            dateStr, newMealType, keyItems, box.containsKey);
        row['id'] = newKey;
        row['log_key'] = newKey;
        await box.put(newKey, row);
        await box.delete(logKey);
      } catch (e, st) {
        debugPrint('[NutritionWriteService] moveMealLog put/delete failed: $e\n$st');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'nutrition_write_service_move_meal_log'));
        return WriteResult.fail('Hive write failed: $e');
      }
    } finally {
      _movesInFlight.remove(logKey);
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(newKey);
  }

  /// Soft-deletes with undo (matches DeleteNutritionLogNotifier pattern).
  ///
  /// When `writeAuditLog: true` (default), also appends a `recent_deletes`
  /// entry to nutritionBox capped at 10 — used by AI coach to acknowledge
  /// corrections like "you removed your lunch Biryani entry" without the
  /// user re-explaining. OI-36 (audit-2026-05-17 Hermes C1) folded this
  /// behavior INTO the WriteService so DeleteNutritionLogNotifier can
  /// delegate fully instead of writing recent_deletes directly.
  Future<WriteResult> deleteLog({
    required String logKey,
    bool allowUndo = true,
    bool writeAuditLog = true,
  }) async {
    final box = HiveService.instance.nutritionBox;
    final raw = box.get(logKey);
    if (raw == null) {
      return WriteResult.fail('logKey $logKey not found');
    }

    // OI-493 Landing B (B2): bind this delete to the current Hive owner for
    // BOTH UNDO paths (the stash below, and a caller's own copy restored via
    // restoreFoodLog), so an UNDO never writes into another account's box.
    _rememberDeleteOwner(logKey);
    if (allowUndo) {
      _lastDeletedPayload = Map<String, dynamic>.from(raw as Map);
      _lastDeletedKey = logKey;
    } else {
      _lastDeletedPayload = null;
      _lastDeletedKey = null;
    }

    // OI-36 — write recent_deletes audit log BEFORE the delete so the
    // entry is still readable. Only meaningful when the deleted row is a
    // food log (has name + meal_type + date fields); skipped for
    // non-meal nutritionBox keys (water logs, etc.) so we don't pollute
    // the coach's correction history with non-food deletions.
    if (writeAuditLog && raw is Map) {
      // OI-493: a logMeal row keeps its names in items[] and never has a
      // top-level food_name/name, so this audit (the coach's correction
      // history) was never written for any meal. A row with a meal_type and
      // a non-empty items[] (or the legacy top-level name) is a food log.
      final rawItems = raw['items'];
      final hasFoodMeta = raw['meal_type'] != null &&
          ((rawItems is List && rawItems.isNotEmpty) ||
              raw['food_name'] != null ||
              raw['name'] != null);
      if (hasFoodMeta) {
        try {
          final deletes = (box.get('recent_deletes') as List?)
                  ?.whereType<Map>()
                  .toList() ??
              <Map>[];
          deletes.insert(0, {
            'food_name': raw['food_name'] ??
                raw['name'] ??
                NutritionReadService.shortMealDisplayName(
                    Map<String, dynamic>.from(raw)),
            'meal_type': raw['meal_type'] ?? '',
            'calories': raw['total_calories'] ?? raw['calories'] ?? 0,
            'deleted_at': DateTime.now().toIso8601String(),
            'logged_date': raw['date'] ?? '',
          });
          while (deletes.length > 10) {
            deletes.removeLast();
          }
          await box.put('recent_deletes', deletes);
        } catch (e, st) {
          debugPrint(
              '[NutritionWriteService] recent_deletes audit failed (non-fatal): $e\n$st');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'nutrition_write_service_audit_log'));
          // Non-fatal — the delete itself still proceeds.
        }
      }
    }

    try {
      await box.delete(logKey);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] deleteLog failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_delete_log'));
      return WriteResult.fail('Hive delete failed: $e');
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(logKey);
  }

  /// Re-puts the last-deleted log. Returns an error WriteResult if no stash
  /// exists.
  ///
  /// OI-493 Landing B (B2):
  /// - [expectedKey] is the key the caller's snackbar deleted. The stash holds
  ///   only the LATEST delete, so after two deletes in a row the first
  ///   snackbar's UNDO is a no-op instead of restoring the second row (the
  ///   stash is kept for the second snackbar).
  /// - The delete must have been made under the current Hive owner (both
  ///   non-null), else the stash is dropped and nothing is written.
  /// - The row goes back under its own key when that key is free, else under
  ///   the first free occurrence of its base key (the same meal was logged
  ///   again inside the UNDO window): an UNDO never overwrites a newer entry.
  Future<WriteResult> restoreLastDeleted({required String expectedKey}) async {
    final payload = _lastDeletedPayload;
    final key = _lastDeletedKey;
    if (payload == null || key == null || key != expectedKey) {
      return WriteResult.fail('nothing to restore');
    }
    if (!_deleteOwnedByCurrentOwner(key)) {
      _lastDeletedPayload = null;
      _lastDeletedKey = null;
      _deletedOwnerByKey.remove(key);
      return WriteResult.fail('nothing to restore');
    }
    final String target;
    try {
      final box = HiveService.instance.nutritionBox;
      // OI-348 Landing 1a-ii (§4.1): a meal a pull brought back, or an id-less
      // pre-build row after the re-baseline, is never put back a second time.
      final refusal = nslotUndoRefusal(payload, box, _slotSyncNewMode());
      if (refusal != null) {
        _lastDeletedPayload = null;
        _lastDeletedKey = null;
        _deletedOwnerByKey.remove(key);
        return WriteResult.fail('nothing to restore ($refusal)');
      }
      target = _restoreTargetKey(box.containsKey, key);
      await box.put(target, _withLogKey(payload, target));
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] restoreLastDeleted failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_restore_last_deleted'));
      return WriteResult.fail('Hive restore failed: $e');
    }
    _lastDeletedPayload = null;
    _lastDeletedKey = null;
    _deletedOwnerByKey.remove(key);

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(target);
  }

  // Stash for undo. Keyed by logKey.
  Map<String, dynamic>? _lastDeletedPayload;
  String? _lastDeletedKey;

  /// OI-493 Landing B (B2): the Hive owner each recent delete was made under,
  /// oldest first, capped at [_kDeleteOwnerMemory] keys.
  final Map<String, String?> _deletedOwnerByKey = <String, String?>{};
  static const int _kDeleteOwnerMemory = 16;

  /// OI-676: how long after a delete an UNDO may still restore it. Every UNDO
  /// snackbar lasts 5-10 s, but the stash had no lifetime of its own, so a tap
  /// on a bar that never went away restored a delete from hours earlier. The
  /// window is generous (a bar that is still fading) and a refusal is silent.
  static const Duration kUndoWindow = Duration(seconds: 30);

  /// The clock the window reads; a test replaces it (and restores it).
  @visibleForTesting
  static DateTime Function() undoNow = DateTime.now;

  /// When each remembered delete was made, in step with [_deletedOwnerByKey].
  final Map<String, DateTime> _deletedAtByKey = <String, DateTime>{};

  void _rememberDeleteOwner(String key) {
    _deletedOwnerByKey.remove(key);
    _deletedOwnerByKey[key] = HiveUserSession.currentOwnerHash;
    _deletedAtByKey[key] = undoNow();
    while (_deletedOwnerByKey.length > _kDeleteOwnerMemory) {
      final oldest = _deletedOwnerByKey.keys.first;
      _deletedOwnerByKey.remove(oldest);
      _deletedAtByKey.remove(oldest);
    }
    // A restore or refusal removes the owner entry on its own; keep the two
    // maps the same size.
    _deletedAtByKey.removeWhere((k, _) => !_deletedOwnerByKey.containsKey(k));
  }

  /// True while [key]'s delete is inside [kUndoWindow]. A clock stepped back
  /// since the delete reads as expired too (a frozen window would never
  /// close: debugging class 2.140).
  bool _undoWindowOpen(String key) {
    final at = _deletedAtByKey[key];
    if (at == null) return false;
    final age = undoNow().difference(at);
    return !age.isNegative && age <= kUndoWindow;
  }

  /// True only when [key]'s delete was recorded, is still inside the undo
  /// window, and both the recorded and the current owner hash are non-null
  /// and equal. A null on either side (signed out, a full delete) refuses.
  bool _deleteOwnedByCurrentOwner(String key) {
    if (!_deletedOwnerByKey.containsKey(key)) return false;
    if (!_undoWindowOpen(key)) return false;
    final recorded = _deletedOwnerByKey[key];
    final current = HiveUserSession.currentOwnerHash;
    return recorded != null && current != null && recorded == current;
  }

  /// Where an UNDO puts [key]'s row back: [key] itself when free; when taken
  /// and [key] has the `nlog_` occurrence shape, the first free occurrence of
  /// its base key; otherwise [key] (a non-`nlog_` row keeps the old
  /// behaviour).
  static String _restoreTargetKey(bool Function(String) taken, String key) {
    if (!taken(key) || !kNlogKeyShape.hasMatch(key)) return key;
    return firstFreeLogKey(taken, baseLogKey(key));
  }

  /// A copy of [row] whose `id` / `log_key` name [key]. Never mutates [row].
  static Map<String, dynamic> _withLogKey(
      Map<String, dynamic> row, String key) {
    final copy = Map<String, dynamic>.from(row);
    copy['id'] = key;
    copy['log_key'] = key;
    return copy;
  }

  // audit-fixwave 2026-07-02 / F14 — removed dead `logWater`. It wrote a
  // `water_<date>` key to nutritionBox that NO sync helper reads (a latent
  // trap: a future caller would create water rows that never reach cloud). The
  // canonical water writer is HealthWriteService.setWaterMl → `water_ml_<istDate>`
  // → water_logs (synced by _syncWaterLogs). See diagnose d8a6f2.

  /// Re-log of an existing saved meal template.
  ///
  /// Owns the `times_used` bump for BOTH saved-meal formats (legacy
  /// `saved_meal_*` and `meal_*` templates) — diagnose `a8e3f1`. The bump
  /// used to live in `SavedMealsNotifier.relogSavedMeal`, which only the
  /// legacy path calls; `meal_*` templates (the only format the UI creates)
  /// re-log straight through here and never counted, so the most-used sort
  /// in `SavedMealsNotifier.build` never moved.
  Future<WriteResult> relogSavedMeal({
    required String savedMealKey,
    required DateTime date,
    required String mealType,
  }) async {
    final box = HiveService.instance.nutritionBox;
    final raw = box.get(savedMealKey);
    if (raw == null) {
      return WriteResult.fail('saved meal $savedMealKey not found');
    }
    final tpl = Map<String, dynamic>.from(raw as Map);
    final items = ((tpl['items'] as List?) ?? const [])
        .map((e) => FoodItem.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();

    final result = await logMeal(
      date: date,
      mealType: mealType,
      items: items,
      source: NutritionWriteSource.savedMealRelog,
    );
    if (!result.success) return result;

    // Count the use only once the log landed. Re-read so a concurrent edit to
    // the template between the read above and now is not overwritten.
    try {
      final current = box.get(savedMealKey);
      if (current is Map) {
        await box.put(savedMealKey, bumpSavedMealTimesUsed(current));
        _invalidateNutritionProviders();
        // logMeal already fired the coalesced nutrition sync; this call
        // marks it dirty so its trailing pass reads the new count.
        unawaited(SyncService.instance.syncNutritionData());
      }
    } catch (e, st) {
      // The meal IS logged — a failed counter bump must not report failure.
      debugPrint('[NutritionWriteService] times_used bump failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_relog_times_used'));
    }
    return result;
  }

  /// PURE — the saved-meal row after one more use. A missing or non-int
  /// `times_used` counts as 0.
  static Map<String, dynamic> bumpSavedMealTimesUsed(Map row) {
    final updated = Map<String, dynamic>.from(row);
    final used = updated['times_used'];
    updated['times_used'] = (used is int ? used : 0) + 1;
    return updated;
  }

  /// Promote a logged meal to a saved template.
  Future<WriteResult> saveMealAsTemplate({
    required String sourceLogKey,
    String? customName,
  }) async {
    final box = HiveService.instance.nutritionBox;
    final raw = box.get(sourceLogKey);
    if (raw == null) {
      return WriteResult.fail('sourceLogKey $sourceLogKey not found');
    }
    final src = Map<String, dynamic>.from(raw as Map);
    final rawItems = ((src['items'] as List?) ?? const [])
        .map((e) => pgSafeRow(Map<String, dynamic>.from(e as Map)))
        .toList();
    if (rawItems.isEmpty) {
      return WriteResult.fail('cannot template a meal with no items');
    }

    final hash = rawItems
        .map((i) =>
            '${(i['name'] ?? '').toString().toLowerCase()}|${i['quantity_g'] ?? 0}')
        .join(';')
        .hashCode
        .toUnsigned(32)
        .toRadixString(16)
        .padLeft(8, '0');
    final templateKey = 'meal_$hash';

    final typed = pgSafeText(customName ?? '');
    final food = (rawItems.first['name']?.toString() ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final name = typed.trim().isNotEmpty
        ? typed
        : (food.isEmpty ? 'Saved Meal' : food);

    final payload = <String, dynamic>{
      'template_key': templateKey,
      'name': name,
      'items': rawItems,
      'total_calories': src['total_calories'] ?? 0,
      'total_protein': src['total_protein'] ?? 0,
      'total_carbs': src['total_carbs'] ?? 0,
      'total_fat': src['total_fat'] ?? 0,
      'total_fiber': src['total_fiber'] ?? 0,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'is_template': true,
    };
    // Re-saving the same meal lands on the same key: keep its use count, or
    // the save would silently reset what relogSavedMeal has been counting
    // (diagnose a8e3f1).
    final prior = box.get(templateKey);
    if (prior is Map && prior['times_used'] is int) {
      payload['times_used'] = prior['times_used'];
    }

    try {
      await box.put(templateKey, payload);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] saveMealAsTemplate failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_save_meal_as_template'));
      return WriteResult.fail('Hive write failed: $e');
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(templateKey);
  }

  /// C-12 (audit-2026-05-11) — save a meal preset from-scratch.
  ///
  /// Distinct from [saveMealAsTemplate] which promotes an existing
  /// `nlog_*` row. This path is used by the AI breakdown / scan /
  /// search "Save as preset" flows where the meal hasn't yet been
  /// logged. Single Hive write (`saved_meal_<ts>`) + fan-out via the
  /// canonical sync helpers — matches the WriteService SoT contract
  /// per docs/architecture/sync.md.
  Future<WriteResult> saveMealPreset({
    required String name,
    required int totalCalories,
    required int totalProtein,
    required int totalCarbs,
    required int totalFat,
    int totalFiber = 0,
    required List<Map<String, dynamic>> items,
  }) async {
    name = pgSafeText(name).trim();
    if (name.isEmpty) {
      return WriteResult.fail('name must be non-empty');
    }
    final box = HiveService.instance.nutritionBox;
    final now = DateTime.now();
    // Diagnose b8d5c2 — key by the canonical name (matches the restore + the
    // cloud (user_id,name) natural key), NOT by ms-timestamp. The old
    // `saved_meal_<ms>` key disagreed with the restore's name key → a restore
    // duplicated every saved meal locally.
    final id = savedMealKey(name);
    // F4 (f7e3a1 B-pass) — preserve a prior re-log count on same-name re-save:
    // the key is the meal's identity, so re-saving UPDATES it rather than
    // silently resetting times_used to 0.
    final prior = box.get(id);
    final priorTimesUsed =
        (prior is Map ? (prior['times_used'] as num?)?.toInt() : null) ?? 0;
    final payload = <String, dynamic>{
      'id': id,
      'is_saved_meal': true,
      'name': name,
      'total_calories': totalCalories,
      'total_protein': totalProtein,
      'total_carbs': totalCarbs,
      'total_fat': totalFat,
      if (totalFiber > 0) 'total_fiber': totalFiber,
      'items': [for (final item in items) pgSafeRow(item)],
      'times_used': priorTimesUsed,
      // OI-652: a stored instant is UTC with a `Z`, never the phone's local time.
      'created_at': utcInstantStamp(now),
    };
    try {
      await box.put(id, payload);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint(
          '[NutritionWriteService] saveMealPreset put failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_save_meal_preset_put'));
      return WriteResult.fail('Hive write failed: $e');
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(id);
  }

  /// C-12 (audit-2026-05-11) — delete a saved meal preset.
  ///
  /// Routes through the WriteService so the provider invalidation + sync
  /// fan-out happens consistently with every other nutrition mutation.
  Future<WriteResult> deleteSavedMeal(String savedMealKey) async {
    if (savedMealKey.isEmpty) {
      return WriteResult.fail('savedMealKey must be non-empty');
    }
    final box = HiveService.instance.nutritionBox;
    try {
      await box.delete(savedMealKey);
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint(
          '[NutritionWriteService] deleteSavedMeal delete failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_delete_saved_meal'));
      return WriteResult.fail('Hive delete failed: $e');
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    return WriteResult.ok(savedMealKey);
  }

  /// C-12 (audit-2026-05-11) — restore a previously-deleted food log
  /// row at its original Hive key, or (OI-493 Landing B, B2) at the first
  /// free occurrence of its base key when that key was taken meanwhile. The
  /// delete must have gone through [deleteLog] under the current Hive owner;
  /// [log] is copied, never mutated.
  ///
  /// Used by the food-log undo flow on the nutrition screen. Distinct
  /// from [restoreLastDeleted] which relies on the in-memory stash —
  /// this variant takes the full log map so callers that have their own
  /// stash (e.g., snackbar undo handlers) can route their write through
  /// the service.
  Future<WriteResult> restoreFoodLog(Map<String, dynamic> log) async {
    final key = log['id'] as String?;
    if (key == null || key.isEmpty) {
      return WriteResult.fail('log["id"] must be a non-empty string');
    }
    if (!_deleteOwnedByCurrentOwner(key)) {
      _deletedOwnerByKey.remove(key);
      return WriteResult.fail('nothing to restore');
    }
    final String target;
    try {
      final box = HiveService.instance.nutritionBox;
      // OI-348 Landing 1a-ii (§4.1): same refusals as restoreLastDeleted.
      final refusal = nslotUndoRefusal(log, box, _slotSyncNewMode());
      if (refusal != null) {
        _deletedOwnerByKey.remove(key);
        return WriteResult.fail('nothing to restore ($refusal)');
      }
      target = _restoreTargetKey(box.containsKey, key);
      await box.put(target, _withLogKey(log, target));
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint(
          '[NutritionWriteService] restoreFoodLog put failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_restore_food_log_put'));
      return WriteResult.fail('Hive write failed: $e');
    }

    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      // audit-2026-05-11 H-42 — telemetry pair.
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }

    _deletedOwnerByKey.remove(key);
    return WriteResult.ok(target);
  }

  // ---- private helpers ----

  String? _counterFeatureForSource(NutritionWriteSource s) {
    switch (s) {
      case NutritionWriteSource.aiText:
        return AppConstants.featureAiTextLogPro;
      case NutritionWriteSource.aiCoachTool:
        return null; // OI-493: a coach meal spends no AI-text unit
      case NutritionWriteSource.scan:
        return AppConstants.featureScanMealPro;
      case NutritionWriteSource.cart:
        return AppConstants.featureCartAuditorPro;
      case NutritionWriteSource.manualSearch:
      case NutritionWriteSource.barcode:
      case NutritionWriteSource.savedMealRelog:
      case NutritionWriteSource.mealRelog:
      case NutritionWriteSource.prelog:
        return null; // free unlimited
    }
  }

  // ── Custom foods (programme step 4a, OI-558 item 1, plan
  //    docs/plans/custom-food-manage.md) ───────────────────────────────────

  /// ONE lock for every custom-food write (a per-id lock would let a rename
  /// race a create of the old name: both read the same box, different locks).
  Future<void> _customFoodTail = Future<void>.value();

  Future<T> _withCustomFoodLock<T>(Future<T> Function() body) {
    final prev = _customFoodTail;
    final done = Completer<void>();
    _customFoodTail = done.future;
    return prev.then((_) => body()).whenComplete(done.complete);
  }

  /// The ONE writer of a custom food (create AND edit), the only place that
  /// puts a `custom_food_*` key by hand. [id] null creates; non-null edits the
  /// food the user tapped (the id as the repository shows it: the stored one,
  /// or, for an id-less row, the key suffix it injects; the writer re-reads the
  /// box and takes the id ONLY from the stored row).
  ///
  /// Create: a name another own food holds is refused (`duplicate_name`); the
  /// id is the v5 of (user, name) unless a renamed food already holds it, then
  /// a random v4 ([mintCustomFoodId]). Edit: the edited row is written to the
  /// SORTED-LAST key among the keys holding the id (the repository's collapse
  /// takes the later key on a created_at tie), carrying the winning row's
  /// `created_at`, and the other keys of the id are then removed; a rename
  /// keeps the id. Fires the custom-items sync and the snapshot push after the
  /// lock is released.
  Future<WriteResult> upsertCustomFood({
    String? id,
    required String name,
    required double caloriesPer100g,
    required double? proteinPer100g,
    required double? carbsPer100g,
    required double? fatPer100g,
    double? fiberPer100g = 0,
    String? servingDesc,
    double? servingG,
    bool submittedToDb = false,
    String? servingUnit,
  }) async {
    final result = await _withCustomFoodLock<WriteResult>(() async {
      try {
        return await _upsertCustomFoodLocked(
          id: id,
          name: name,
          caloriesPer100g: caloriesPer100g,
          proteinPer100g: proteinPer100g,
          carbsPer100g: carbsPer100g,
          fatPer100g: fatPer100g,
          fiberPer100g: fiberPer100g,
          servingDesc: servingDesc,
          servingG: servingG,
          submittedToDb: submittedToDb,
          servingUnit: servingUnit,
        );
      } catch (e, st) {
        debugPrint('[NutritionWriteService.upsertCustomFood] $e\n$st');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'nutrition_write_service_upsert_custom_food'));
        return WriteResult.fail(e.toString());
      }
    });
    if (result.success) {
      // Sync (Plan D Task 1): the batch sync covers the single-item upsert.
      unawaited(SyncService.instance.syncCustomItemsNow());
      unawaited(SyncService.instance.pushSnapshot());
    }
    return result;
  }

  Future<WriteResult> _upsertCustomFoodLocked({
    required String? id,
    required String name,
    required double caloriesPer100g,
    required double? proteinPer100g,
    required double? carbsPer100g,
    required double? fatPer100g,
    required double? fiberPer100g,
    required String? servingDesc,
    required double? servingG,
    required bool submittedToDb,
    required String? servingUnit,
  }) async {
    final box = HiveService.instance.customBox;
    final trimmed = pgSafeText(name).trim();
    if (trimmed.isEmpty) {
      return WriteResult.invalid('name_required', 'A food needs a name.');
    }

    // Own food rows by key, in Hive's sorted key order.
    final entries = <String, Map<String, dynamic>>{};
    for (final k in box.keys) {
      if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
      final raw = box.get(k);
      if (raw is! Map) continue;
      entries[k] = Map<String, dynamic>.from(raw);
    }
    // The id the repository shows for a row: the stored `id`, else the key
    // suffix it injects (`FoodRepository._ownFoods`).
    String shownId(String k, Map r) => shownCustomFoodId(k, r);

    final mine = customFoodNameKey(trimmed);
    final now = DateTime.now();
    final userId = SupabaseService.instance.currentUser?.id ?? 'anon';
    // Programme step 6a (switch `disable_custom_food_unknown_values`, removal
    // OI-586): a blank value is UNKNOWN (null). Engaged, an unknown is coerced
    // to 0 BEFORE the serving values and the share check: the old stored shape.
    final unknownOn = SyncFlags.customFoodUnknownValuesEnabled;
    if (!unknownOn) {
      proteinPer100g ??= 0;
      carbsPer100g ??= 0;
      fatPer100g ??= 0;
      fiberPer100g ??= 0;
    }
    final std = customFoodStdFields(
      caloriesPer100g: caloriesPer100g,
      proteinPer100g: proteinPer100g,
      carbsPer100g: carbsPer100g,
      fatPer100g: fatPer100g,
      servingG: servingG,
    );
    // Programme step 6b (switch `disable_custom_food_unit`): the writer ALWAYS
    // states the unit ('g' or 'ml') so a merge-duplicates push overwrites
    // whatever the cloud holds; engaged, no key is written at all. A null
    // `servingUnit` keeps the stored row's unit on an edit and is grams on a
    // create (decided below, where the stored row is known).
    final unitOn = SyncFlags.customFoodUnitEnabled;
    final fields = <String, dynamic>{
      'name': trimmed,
      'calories_per_100g': caloriesPer100g,
      'protein_per_100g': proteinPer100g,
      'carbs_per_100g': carbsPer100g,
      'fat_per_100g': fatPer100g,
      'fiber_per_100g': fiberPer100g,
      'standard_serving_desc': pgSafeText(servingDesc ?? '100g'),
      'standard_serving_g': servingG ?? 100,
      ...std,
    };

    if (id == null) {
      // CREATE.
      if (unitOn) fields['weight_unit'] = normalizeCustomFoodUnit(servingUnit);
      final taken = entries.values.any((r) => customFoodNameKey(r['name']) == mine);
      if (taken) {
        return WriteResult.invalid(
            'duplicate_name', 'You already have a food with this name.');
      }
      final newId = mintCustomFoodId(
          userId: userId, name: trimmed, rows: entries.values);
      var ms = now.millisecondsSinceEpoch;
      while (box.containsKey('$kCustomFoodKeyPrefix$ms')) {
        ms++;
      }
      final key = '$kCustomFoodKeyPrefix$ms';
      // Step 4b: a re-create of a just-deleted name mints the SAME v5 id, so a
      // queued DELETE of that id must go BEFORE the put (not swallowed: a failed
      // cancel fails the create, see PendingCustomFoodDeletes.cancelFor).
      await _cancelQueuedCustomFoodDelete(newId);
      final row = <String, dynamic>{
        'id': newId,
        ...fields,
        'times_logged': 0,
        'type': 'food',
        'is_custom': true,
        // A food with an unknown calories / protein / carbs / fat is never
        // offered for review (`customFoodShareable`, plan 6a W1). The share
        // decision reads the unit the user CHOSE, and `unitSent` says whether it
        // is stored and pushed: with the unit switch engaged `fields` has no
        // `weight_unit`, so an ml choice would be stored and shared as grams
        // (programme step 6e, plan 2.3b, B-pass fold).
        'submitted_to_db': submittedToDb &&
            customFoodShareable(
              {...fields, 'weight_unit': normalizeCustomFoodUnit(servingUnit)},
              unitSent: unitOn,
            ),
        'approved': false,
        // OI-652: UTC with a `Z` (a no-offset local string is read as UTC by the
        // cloud's timestamptz column, hours in the future).
        'created_at': utcInstantStamp(now),
      };
      await box.put(key, row);
      // NOT into foodBox (OI-557, diagnose a59977): foodBox is the device-wide
      // library every account on this device reads and sign-out never clears.
      return WriteResult.ok(key);
    }

    // EDIT. Every key holding the food (several after old same-name re-saves).
    final keys = entries.keys
        .where((k) => shownId(k, entries[k]!) == id)
        .toList();
    if (keys.isEmpty) return WriteResult.fail('not_found');

    // Programme step 4c (OI-588, switch `disable_custom_food_lock`): a
    // community-approved food is locked. ANY key of the id decides (a restored
    // key and an older writer key can differ before an adoption ran), and the
    // refusal comes before everything that writes, cancels or answers
    // `duplicate_name`: a refused edit leaves the box and the queue untouched.
    final lockOn = SyncFlags.customFoodLockEnabled;
    if (keys.any((k) => customFoodLocked(entries[k]!, enabled: lockOn))) {
      return WriteResult.invalid('food_locked', kCustomFoodLockedMessage);
    }

    // Another food (a different id) already holding the name.
    for (final e in entries.entries) {
      if (shownId(e.key, e.value) != id &&
          customFoodNameKey(e.value['name']) == mine) {
        return WriteResult.invalid(
            'duplicate_name', 'You already have a food with this name.');
      }
    }

    // The winning row: the newest created_at, the later key on a tie (the
    // repository's collapse).
    // A nameless row is not a candidate (the repository drops it before it
    // collapses the keys of one id); only when every key is nameless are they.
    final named = keys
        .where((k) =>
            (entries[k]!['name'] as String?)?.trim().isNotEmpty ?? false)
        .toList();
    final candidates = named.isEmpty ? keys : named;
    var winKey = candidates.first;
    for (final k in candidates.skip(1)) {
      // OI-652: by instant (the stored forms differ: local no-offset, `Z`, `+00:00`).
      if (compareCustomFoodCreatedAt(entries[k]!['created_at'],
              entries[winKey]!['created_at']) >=
          0) {
        winKey = k;
      }
    }
    final winning = entries[winKey]!;

    // The id comes from the STORED row; an id-less (or non-uuid) row is minted
    // with the held-id check, against the OTHER foods' rows.
    var storedId = storedUuidOf(winning);
    storedId ??= mintCustomFoodId(
      userId: userId,
      name: trimmed,
      rows: entries.entries
          .where((e) => !keys.contains(e.key))
          .map((e) => e.value),
    );

    if (unitOn) {
      fields['weight_unit'] = servingUnit == null
          ? customFoodServingUnit(winning)
          : normalizeCustomFoodUnit(servingUnit);
    }
    // The decisions below read the row that will be written, never the keyless
    // `fields` (an engaged switch writes no unit, the stored one stays).
    final merged = <String, dynamic>{...winning, ...fields};
    final changed =
        customFoodContentChanged(winning, merged, nullIsZero: !unknownOn);
    final wasSubmitted = winning['submitted_to_db'] == true;
    final approved = winning['approved'] == true;
    final afterEdit = submittedAfterEdit(
      wasSubmitted: wasSubmitted,
      approved: approved,
      contentChanged: changed,
      requestedShare: submittedToDb,
    );
    final row = <String, dynamic>{
      ...winning,
      'id': storedId,
      ...fields,
      'type': 'food',
      // An approved, already submitted food keeps 4a's rule (reachable only
      // with the 4c lock switch engaged: an approved food is refused above);
      // any other food with an unknown value is never submitted (plan 6a W1).
      'submitted_to_db': (approved && wasSubmitted)
          ? afterEdit
          : afterEdit && customFoodShareable(merged, unitSent: unitOn),
      'created_at': (winning['created_at'] ?? '').toString().isEmpty
          ? utcInstantStamp(now)
          : winning['created_at'],
      'updated_at': now.toIso8601String(),
    };

    final writeKey = keys.last; // sorted-last: the edit wins a created_at tie
    // Step 4b: an edit of a half-deleted food keeps it (see create above).
    await _cancelQueuedCustomFoodDelete(storedId);
    await box.put(writeKey, row);
    // The edit is stored once the put returned: a stale key that cannot be
    // removed (the next edit removes it) must not turn a saved edit into a
    // failure that skips the sync.
    for (final k in keys) {
      if (k == writeKey) continue;
      try {
        await box.delete(k);
      } catch (e, st) {
        debugPrint('[NutritionWriteService.upsertCustomFood] stale key $k: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'nutrition_write_service_custom_food_stale_key'));
      }
    }
    return WriteResult.ok(writeKey);
  }

  /// Step 4b: the food is written again, so a queued DELETE of its id and a
  /// "drained in this run" mark must not survive it. Behind the delete switch.
  Future<void> _cancelQueuedCustomFoodDelete(String id) async {
    if (!SyncFlags.customFoodDeleteEnabled) return;
    await PendingCustomFoodDeletes.cancelFor(id);
    PendingCustomFoodDeletes.drained.remove(id);
  }

  /// Test seam (the `debugUpsertScheduledResultForTests` pattern): awaited
  /// between the queue step and the key removal of [deleteCustomFood], while
  /// the writer still holds `_withCustomFoodLock`.
  @visibleForTesting
  static Future<void> Function()? debugAfterCustomFoodDeleteQueuedForTests;

  /// Test seam: called with a key INSIDE the removal's try, before its delete;
  /// a throw takes the failed-removal branch.
  @visibleForTesting
  static void Function(String key)? debugRemoveCustomFoodKeyForTests;

  /// Deletes a custom food (programme step 4b, OI-577, plan
  /// `docs/plans/custom-food-delete.md`): every local key holding [id] goes
  /// and, when the food has a STORED cloud uuid, the delete is QUEUED FIRST
  /// (`PendingCustomFoodDeletes`), so a crash between the two leaves an entry
  /// the next sync pass settles. `not_found` when no key holds the id. Under
  /// the same lock as [upsertCustomFood]. A food with no stored uuid never
  /// reached the cloud (the push skips an id-less row): nothing is queued.
  Future<WriteResult> deleteCustomFood(String id) async {
    if (!SyncFlags.customFoodDeleteEnabled) {
      return WriteResult.fail('custom_food_delete_disabled');
    }
    final result = await _withCustomFoodLock<WriteResult>(() async {
      try {
        return await _deleteCustomFoodLocked(id);
      } catch (e, st) {
        debugPrint('[NutritionWriteService.deleteCustomFood] $e\n$st');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'nutrition_write_service_delete_custom_food'));
        return WriteResult.fail(e.toString());
      }
    });
    _syncAfterCustomFoodDelete(result);
    return result;
  }

  void _syncAfterCustomFoodDelete(WriteResult result) {
    if (!result.success) return;
    unawaited(SyncService.instance.syncCustomItemsNow());
    unawaited(SyncService.instance.pushSnapshot());
  }

  Future<WriteResult> _deleteCustomFoodLocked(String id) async {
    final box = HiveService.instance.customBox;
    final keys = <String>[];
    String? cloudId;
    var name = '';
    var locked = false;
    final lockOn = SyncFlags.customFoodLockEnabled;
    for (final k in box.keys) {
      if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
      final raw = box.get(k);
      if (raw is! Map) continue;
      if (shownCustomFoodId(k, raw) != id) continue;
      keys.add(k);
      if (customFoodLocked(raw, enabled: lockOn)) locked = true;
      cloudId ??= storedUuidOf(raw);
      final n = raw['name'];
      if (name.isEmpty && n is String) name = n.trim();
    }
    if (keys.isEmpty) return WriteResult.fail('not_found');
    // Programme step 4c (OI-588): an approved food is locked, so it is not
    // deleted either (the row other users read). Before the queue add.
    if (locked) {
      return WriteResult.invalid('food_locked', kCustomFoodLockedMessage);
    }

    // Queue FIRST. The time is read here, inside the lock, after the keys were
    // collected: a create queued ahead of this delete cannot carry a later
    // reading than the entry it must be told apart from.
    if (cloudId != null) {
      await PendingCustomFoodDeletes.add(
        id: cloudId,
        name: name,
        deletedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }
    await debugAfterCustomFoodDeleteQueuedForTests?.call();

    try {
      for (final k in keys) {
        debugRemoveCustomFoodKeyForTests?.call(k);
        await box.delete(k);
      }
    } catch (e, st) {
      // The sheet will say it failed and the food must still be there at the
      // next pass: cancel the entry BY ID (an older entry of the same id, kept
      // by add's no-op, must go too), or settle would call the surviving keys a
      // remainder and delete the food the user was told was kept.
      if (cloudId != null) {
        try {
          await PendingCustomFoodDeletes.cancelFor(cloudId);
        } catch (e2, st2) {
          unawaited(ErrorTelemetry.recordNonFatal(e2, st2,
              reason: 'nutrition_write_service_custom_food_delete_cancel'));
        }
      }
      debugPrint('[NutritionWriteService.deleteCustomFood] removal: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_delete_custom_food_remove'));
      return WriteResult.fail(e.toString());
    }
    return WriteResult.ok(id);
  }

  /// What the drain does with a queued delete after [settleQueuedCustomFoodDelete].
  /// `skip`: nothing to send now (the entry is gone, or the local state could
  /// not be settled: the next pass retries). `recreated`: the user made the
  /// food again; the entry was cancelled. `ready`: no local key holds the id.
  /// (Plain strings, not an enum: the drain only compares them.)
  static const String kCustomFoodSettleSkip = 'skip';
  static const String kCustomFoodSettleRecreated = 'recreated';
  static const String kCustomFoodSettleReady = 'ready';

  /// The drain's view of one queued delete, decided UNDER `_withCustomFoodLock`
  /// (the writer's queue-first order has a window in which the entry exists
  /// while the original keys are still there; the drain must never judge that
  /// itself). Each local key holding the id is classified BY THE KEY, with no
  /// clock: a writer-minted key `custom_food_<digits>` (the whole suffix parses
  /// as an int) whose digits are `>=` the entry's `deleted_at_ms` is a
  /// RE-CREATE (entry cancelled, `recreated`); every other key (a restored
  /// `custom_food_<uuid>` key, a smaller ms, any other shape) is the remainder
  /// of THIS delete and is removed (this also heals a crash between the queue
  /// step and the key removal). Total: never throws.
  Future<String> settleQueuedCustomFoodDelete(String id) =>
      _withCustomFoodLock<String>(() async {
        try {
          final entry = PendingCustomFoodDeletes.read()
              .where((e) => e['id'] == id)
              .toList();
          if (entry.isEmpty) return kCustomFoodSettleSkip;
          final deletedAtMs = entry.first['deleted_at_ms'] as int;
          final box = HiveService.instance.customBox;
          final remainder = <String>[];
          for (final k in box.keys) {
            if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
            final raw = box.get(k);
            if (raw is! Map) continue;
            if (shownCustomFoodId(k, raw) != id) continue;
            final ms = int.tryParse(k.substring(kCustomFoodKeyPrefix.length));
            if (ms != null && ms >= deletedAtMs) {
              await PendingCustomFoodDeletes.cancelFor(id);
              return kCustomFoodSettleRecreated;
            }
            remainder.add(k);
          }
          for (final k in remainder) {
            await box.delete(k);
          }
          return kCustomFoodSettleReady;
        } catch (e, st) {
          debugPrint('[NutritionWriteService.settleQueuedCustomFoodDelete] $e');
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'nutrition_write_service_settle_custom_food_delete'));
          return kCustomFoodSettleSkip;
        }
      });

  /// Programme step 4c (OI-588, plan `docs/plans/custom-food-lock.md` 2.3): the
  /// restore tells the device what the cloud holds for `approved`, so a food
  /// the community approved opens locked on every device. [cloudApproved] maps a
  /// food id to the cloud row's `approved` (true raises, false or null lowers;
  /// a row whose cloud map lacks the key is never passed). Under the writer's
  /// lock (a read-modify-write outside it could lose a concurrent edit), the
  /// keys are re-read INSIDE it and ONLY `approved` changes on a key whose value
  /// differs: no `updated_at`, no content, no sync (the cloud already holds the
  /// value). Skips a queued or drained delete id, a foreign owner (checked
  /// inside the lock: the call can run late) and, with the switch engaged,
  /// everything. Total: never throws. Never call it from the drain or settle.
  Future<void> adoptCloudApprovedFoods(
      String userId, Map<String, bool> cloudApproved) {
    if (cloudApproved.isEmpty) return Future<void>.value();
    return _withCustomFoodLock<void>(() async {
      try {
        if (!SyncFlags.customFoodLockEnabled) return;
        if (SyncService.instance.ownerChangedSince(userId)) return;
        if (HiveUserSession.currentOwnerFullId != userId) return;
        final queued = SyncFlags.customFoodDeleteEnabled
            ? PendingCustomFoodDeletes.read()
                .map((e) => e['id'] as String)
                .toSet()
            : const <String>{};
        final box = HiveService.instance.customBox;
        final changes = <String, Map<String, dynamic>>{};
        for (final k in box.keys) {
          if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
          final raw = box.get(k);
          if (raw is! Map) continue;
          final id = shownCustomFoodId(k, raw);
          final cloud = cloudApproved[id];
          if (cloud == null) continue;
          if (queued.contains(id) ||
              PendingCustomFoodDeletes.drained.contains(id)) {
            continue;
          }
          if ((raw['approved'] == true) == cloud) continue;
          changes[k] = {...Map<String, dynamic>.from(raw), 'approved': cloud};
        }
        for (final e in changes.entries) {
          await box.put(e.key, e.value);
        }
      } catch (e, st) {
        debugPrint('[NutritionWriteService.adoptCloudApprovedFoods] $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'nutrition_write_service_adopt_cloud_approved'));
      }
    });
  }

  /// OI-579 (plan `docs/plans/custom-food-adopt-cloud-edit.md` v3): the restore
  /// hands over the cloud rows, and a food this device HOLDS takes the content
  /// of another device's newer edit, never over an edit this device has not
  /// pushed. The decision is [shouldAdoptCloudFood], per food id over ALL its
  /// local keys: [baseline] (the stored fingerprint and the edit stamp read
  /// BEFORE the rows were fetched), the stored map and the local fingerprints
  /// (read INSIDE the lock, after the keys) and a real content difference
  /// ([customFoodContentDiffers], never a fingerprint comparison: the two sides
  /// write `created_at` and nulls differently). Under the writer's lock, the keys
  /// are re-read inside it; a queued or drained delete id, a foreign owner
  /// (checked inside the lock: the call can run late) and, with either switch
  /// engaged, everything is skipped. Writes the keys of an id in ONE `putAll`
  /// (never `updated_at`, `created_at`, `approved`, `id`, `type`, local-only
  /// keys), then records the fingerprint of the WRITTEN local row through
  /// [recordConfirmed] (the sync layer's closure; this service imports no sync
  /// internals), so the next push skips the row. No sync fire. Total: never
  /// throws. Returns the number of ids adopted. Never call it from the drain or
  /// settle.
  Future<int> adoptCloudFoodEdits(
    String userId,
    List<Map<String, dynamic>> cloudRows, {
    required Map<String, CustomFoodBaselineEntry>? baseline,
    required String Function(Map row) fingerprint,
    required Map<String, String> Function() readStored,
    required Future<void> Function(Map<String, String> fingerprints)
        recordConfirmed,
  }) {
    if (baseline == null || baseline.isEmpty || cloudRows.isEmpty) {
      return Future<int>.value(0);
    }
    return _withCustomFoodLock<int>(() async {
      try {
        if (!SyncFlags.customFoodAdoptEditEnabled) return 0;
        if (!SyncFlags.customFoodEditSyncEnabled) return 0;
        if (SyncService.instance.ownerChangedSince(userId)) return 0;
        if (HiveUserSession.currentOwnerFullId != userId) return 0;
        final queued = SyncFlags.customFoodDeleteEnabled
            ? PendingCustomFoodDeletes.read()
                .map((e) => e['id'] as String)
                .toSet()
            : const <String>{};
        final box = HiveService.instance.customBox;
        // Every local key of every food id (the id the push keys by).
        final keysOf = <String, List<String>>{};
        final rowOf = <String, Map>{};
        for (final k in box.keys) {
          if (k is! String || !k.startsWith(kCustomFoodKeyPrefix)) continue;
          final raw = box.get(k);
          if (raw is! Map) continue;
          rowOf[k] = raw;
          final id = storedUuidOf(raw);
          if (id != null) (keysOf[id] ??= <String>[]).add(k);
        }
        final stored = readStored();
        final changes = <String, Map<String, dynamic>>{};
        final adoptedFps = <String, String>{};
        for (final cloud in cloudRows) {
          final id = cloud['id'];
          if (id is! String) continue;
          final keys = keysOf[id];
          final b = baseline[id];
          if (keys == null || b == null) continue;
          if (queued.contains(id) ||
              PendingCustomFoodDeletes.drained.contains(id)) {
            continue;
          }
          final newName = customFoodNameKey(cloud['name']);
          if (newName.isEmpty) continue;
          var taken = false;
          for (final e in rowOf.entries) {
            if (storedUuidOf(e.value) != id &&
                customFoodNameKey(e.value['name']) == newName) {
              taken = true;
              break;
            }
          }
          if (taken) continue;
          final rows = [for (final k in keys) rowOf[k]!];
          try {
            final storedFp = stored['food:$id'];
            final fps = [for (final r in rows) fingerprint(r)];
            final localFp = fps.every((f) => f == fps.first) ? fps.first : null;
            if (!shouldAdoptCloudFood(
              baselineFp: b.fp,
              baselineStamp: b.stamp,
              storedFp: storedFp,
              stampNow: customFoodEditStamp(rows),
              localFp: localFp,
              contentDiffers:
                  rows.any((r) => customFoodContentDiffers(r, cloud)),
            )) {
              continue;
            }
            final written = <String, Map<String, dynamic>>{};
            for (final k in keys) {
              final next = adoptedCustomFoodRow(rowOf[k]!, cloud);
              final prev = rowOf[k]!;
              final same = next.keys.every((f) => prev[f] == next[f]);
              if (!same) written[k] = next;
            }
            if (written.isEmpty) continue;
            changes.addAll(written);
            adoptedFps['food:$id'] = fingerprint(written.values.first);
          } catch (e, st) {
            debugPrint('[NutritionWriteService.adoptCloudFoodEdits] $e');
            unawaited(ErrorTelemetry.recordNonFatal(e, st,
                reason: 'nutrition_write_service_adopt_cloud_food_edits'));
          }
        }
        if (changes.isEmpty) return 0;
        // The owner cannot change between the checks above and this put (no
        // await in between), and the keys of an id go in ONE write.
        await box.putAll(changes);
        await recordConfirmed(adoptedFps);
        _invalidateNutritionProviders();
        return adoptedFps.length;
      } catch (e, st) {
        debugPrint('[NutritionWriteService.adoptCloudFoodEdits] $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'nutrition_write_service_adopt_cloud_food_edits'));
        return 0;
      }
    });
  }

  /// APK Test #12.4 / Task #3 — reactivity hook (same pattern as
  /// `SubscriptionService.onStateChanged`).
  ///
  /// Pre-fix: the service invalidated providers via `_container`
  /// captured by `attachContainer`, but **`attachContainer` was NEVER
  /// CALLED** anywhere in the codebase. So `_container` stayed null
  /// for the entire app's lifetime, and `_invalidateNutritionProviders`
  /// always early-returned. Every nutrition write since Test #6 has
  /// silently failed to refresh the UI.
  ///
  /// New approach: wire from `app.dart` initState as a callback hook.
  /// Inside the callback, invalidate the canonical provider batch
  /// using the parent ConsumerState's `ref`. Symmetric with
  /// `SubscriptionService.onStateChanged`.
  static void Function()? onStateChanged;

  /// OI-348 walk B1 hotfix (Landing 1a-i) — the sync layer's entry to the
  /// SAME provider invalidation every write here fires, for a sync step that
  /// changed nutrition rows outside this service (the one-time removal of the
  /// cross-channel pull's copies, `SyncServiceNutrition._cleanupNutritionPullCopies`).
  static void invalidateAfterSync() => instance._invalidateNutritionProviders();

  /// OI-348 Landing 1a-ii (§4.11 step 3): the re-baseline drops the undo
  /// stash in the same synchronous run as its writes, so an UNDO can never
  /// re-add a pre-build row the rebuild already replaced.
  static void clearUndoStash() {
    instance._lastDeletedPayload = null;
    instance._lastDeletedKey = null;
  }

  /// Programme step 6d-i: the user typed a value for [stated] fields in the Edit
  /// Macros sheet, so the entry no longer remembers them as unknown. Only the
  /// ENTRY key is touched: the items keep what they remember (their per-food
  /// split of a stated total is unknowable, and keeping the marker is the
  /// conservative answer for a later split or template).
  static void _applyStatedFields(
      Map<String, dynamic> row, Set<String> stated) {
    if (stated.isEmpty) return;
    final kept = [
      for (final f in normalizeUnknownFields(row[kEntryUnknownKey]))
        if (!stated.contains(f)) f,
    ];
    withEntryUnknown(row, kept);
  }

  /// Keys an `editLog` updates map may never set (§4.1).
  static const Set<String> kEditLogProtectedKeys = {
    'entry_id',
    'id',
    'log_key',
    'date',
    'meal_type',
    // Programme step 6d-i: the marker is set only by the writer's own rules
    // (`entryUnknownOf`, `statedFields`), never by a caller's updates map.
    kEntryUnknownKey,
  };

  static const Uuid _entryIdGen = Uuid();

  /// New mode of the nutrition slot sync (§4.6: the switch is the only way
  /// out). Read fresh on every call; a missing box counts as new mode.
  static bool _slotSyncNewMode() {
    try {
      return HiveService.instance.configBox.get(kDisableNutritionSlotSyncKey) !=
          true;
    } catch (_) {
      return true;
    }
  }

  void _invalidateNutritionProviders() {
    // Legacy container path — kept for back-compat in tests that wire
    // _container directly via attachContainer. Production code goes
    // through onStateChanged.
    final c = _container;
    if (c != null) {
      try {
        c.invalidate(dailyNutritionProvider);
        c.invalidate(nutritionSummaryProvider);
        c.invalidate(recentFoodLogsProvider);
        c.invalidate(macroTargetsProvider);
        c.invalidate(aiInsightProvider);
        c.invalidate(foodLogProvider);
      } catch (e, st) {
        // audit-2026-05-11 H-42 — telemetry pair.
        debugPrint('[NutritionWriteService] provider invalidate skipped: $e');
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'nutrition_write_service_provider_invalidate'));
      }
    }
    // APK Test #12.4 / Task #3 — also fire the static hook. This is
    // the production path (wired from app.dart initState).
    try {
      onStateChanged?.call();
    } catch (_) {}
  }

  // ---- private helpers exposed for testing ----

  @visibleForTesting
  static String computeLogKey({
    required DateTime istDate,
    required String mealType,
    required List<FoodItem> items,
  }) {
    final dateStr = istDateStr(istDate);
    final itemsHash = _stableItemsHash(items);
    return 'nlog_${dateStr}_${mealType}_$itemsHash';
  }

  /// OI-493 Landing B: the ONE shape of a current `nlog_` key, optionally
  /// with an occurrence suffix (`_2`, `_3`, ... for the same meal logged again
  /// the same day in the same slot). Group 1 is the base key. Anchored on the
  /// 8-hex hash: about 2.3% of hashes are all digits, so a bare `_\d+$` strip
  /// would cut a hash off a base key.
  static final RegExp kNlogKeyShape =
      RegExp(r'^(nlog_\d{4}-\d{2}-\d{2}_[a-z]+_[0-9a-f]{8})(_\d+)?$');

  /// The base key of an occurrence key; any other key is returned unchanged.
  static String baseLogKey(String key) =>
      kNlogKeyShape.firstMatch(key)?.group(1) ?? key;

  /// [base] when free, else the first free `<base>_2`, `<base>_3`, ...
  /// Pure: callers pass the box's `containsKey` and put the result with no
  /// `await` in between (Hive inserts into its keystore synchronously).
  static String firstFreeLogKey(bool Function(String key) taken, String base) {
    if (!taken(base)) return base;
    var n = 2;
    while (taken('${base}_$n')) {
      n++;
    }
    return '${base}_$n';
  }

  /// Canonical Hive key for a saved-meal preset: `saved_meal_<v5(name)>`.
  ///
  /// Identity is the (lowercased, trimmed) name. `SyncService._restoreSavedMeals`
  /// derives the SAME key by CALLING this helper, and the cloud natural key is
  /// `(user_id, name)`, so the same meal collapses to ONE row on every path
  /// (write / sync / restore). Diagnose b8d5c2 (2026-06-03, surfaced by the
  /// f7e3a1 B-pass): the writer formerly keyed by `millisecondsSinceEpoch`,
  /// which disagreed with the restore's name key → a restore wrote a SECOND
  /// local row for every saved meal. `SavedMealKeyMigrator` re-keys legacy rows
  /// on boot.
  ///
  /// Uses **UUID v5** (deterministic, full 122-bit) over the name — NOT
  /// `String.hashCode`, which is unstable across Dart VM versions (the exact
  /// hazard `NlogKeyMigrator`'s H-17 note documents) AND only 32-bit (a saved-meal
  /// hash-collision would merge two distinct meals). v5 is stable across SDK
  /// upgrades and collision-free, so neither failure mode applies (f7e3a1 B-pass
  /// Findings F3 + F6).
  static String savedMealKey(String name) =>
      'saved_meal_${_itemsHashUuidGen.v5(_itemsHashNamespace, 'saved_meal|${pgSafeText(name).toLowerCase().trim()}')}';

  /// UUID namespace for the stable items hash. NEVER change without
  /// a migration bump in `NlogKeyMigrator`.
  static const _itemsHashUuidGen = Uuid();
  static const _itemsHashNamespace =
      '6ba7b810-9dad-11d1-80b4-00c04fd430c8';

  /// H-17 (audit-2026-05-11) — was `String.hashCode` which is not
  /// stable across Dart VM versions / isolates / platforms. Devices
  /// running the same restore could produce different `_<hash>` tags
  /// for the same `(meal, items)` tuple → duplicate Hive rows for
  /// what should be one logical meal. Switched to UUID v5
  /// (deterministic, cross-platform stable); take the first 8 hex
  /// chars to keep the Hive key compact and visually identical to
  /// the prior shape. NlogKeyMigrator bumped v1 → v2 to consolidate
  /// any pre-existing rows.
  static String _stableItemsHash(List<FoodItem> items) {
    final sorted = [...items]..sort((a, b) => a.name.compareTo(b.name));
    final joined = sorted
        .map((i) =>
            '${i.name.toLowerCase().trim()}|${i.quantityG.toStringAsFixed(1)}')
        .join(';');
    return _itemsHashUuidGen
        .v5(_itemsHashNamespace, joined)
        .replaceAll('-', '')
        .substring(0, 8);
  }

  /// OI-348 Landing 1a-ii: [computeLogKey]'s key for a stored row's IST
  /// [dateStr] and item MAPS (the sync side holds maps, not FoodItems, and a
  /// date string, not an instant). Same hash, so a meal restored from the
  /// cloud lands where its own device would have put it.
  /// OI-348 Landing 1a-ii: the `nlog_<date>_<meal>_` prefix every key of one
  /// slot starts with, and the key of an entry whose own key cannot be used
  /// (8 hex digits taken from its entry id).
  static String logKeyPrefix(String dateStr, String mealType) =>
      'nlog_${dateStr}_${mealType}_';
  static String logKeyForHash(String dateStr, String mealType, String hex8) =>
      '${logKeyPrefix(dateStr, mealType)}$hex8';

  static String logKeyForMaps(String dateStr, String mealType, List items) {
    final foods = <FoodItem>[];
    for (final i in items) {
      if (i is! Map) continue;
      try {
        foods.add(FoodItem.fromMap(Map<String, dynamic>.from(i)));
      } catch (_) {
        // A malformed item (wrong type) does not take part in the key.
      }
    }
    return 'nlog_${dateStr}_${mealType}_${_stableItemsHash(foods)}';
  }

  static bool isAllowedMealType(String type) =>
      _allowedMealTypes.contains(type);

  // ---- Step 5b (OI-558 item 6): move ONE food out of a combined entry ----

  /// Rows being moved by [moveMealLog] right now (a synchronous claim, round 3
  /// P1). Declared here with the step 5b code so no cited range shifts.
  final Set<String> _movesInFlight = <String>{};

  /// A canonical stored IST date (`YYYY-MM-DD`). A key is built from this
  /// string, never from `DateTime.parse` (diagnose 5b2d71).
  static final RegExp _kIstDateShape = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Test seam (T6): receives the ordered frames of [moveMealItem]'s one
  /// `putAll` just before the put and MAY mutate them (inject an un-encodable
  /// value to fail the write after Hive began its transaction).
  @visibleForTesting
  static void Function(Map<String, dynamic> frames)?
      debugMoveItemFramesForTests;

  /// Test seam (T6): called right after [moveMealItem]'s `putAll` returned;
  /// a throw here stands for "Hive threw after committing" (compaction).
  @visibleForTesting
  static void Function()? debugAfterMoveItemPutForTests;

  /// The key rule both moves share (diagnose 5b2d71): the first free
  /// occurrence of `nlog_<date>_<slot>_<hash>` for [itemMaps] on the stored IST
  /// [dateStr]. Pure, no `DateTime`.
  static String destinationKeyFor(
    String dateStr,
    String slot,
    List itemMaps,
    bool Function(String key) taken,
  ) =>
      firstFreeLogKey(taken, logKeyForMaps(dateStr, slot, itemMaps));

  /// The two rows of a split, pure (the slot-sync test harness calls this too,
  /// so it cannot drift from the writer). The STORED totals are allocated, not
  /// recomputed from the items: per field `moved = clamp(round(S * v / V), 0,
  /// S)` and `source = S - moved`, so the day total never changes (an AI
  /// override, an Edit-Macros edit and rounding all survive). Items are copied
  /// (the stored maps are never mutated); the new row keeps the source's
  /// `created_at` (slot time label, Search recents); both rows carry [nowIso]
  /// as `logged_at` (the slot-sync merge clock).
  static ({Map<String, dynamic> newRow, Map<String, dynamic> sourceRow})
      splitMealRows({
    required Map<String, dynamic> sourceRow,
    required int itemIndex,
    required String newSlot,
    required String newEntryId,
    required String newKey,
    required String nowIso,
  }) {
    final items = <Map<String, dynamic>>[
      for (final e in (sourceRow['items'] as List? ?? const []))
        Map<String, dynamic>.from(e as Map),
    ];
    if (itemIndex < 0 || itemIndex >= items.length) {
      throw RangeError.index(itemIndex, items, 'itemIndex');
    }
    final foods = [for (final m in items) FoodItem.fromMap(m)];
    final moved = items[itemIndex];
    final remaining = <Map<String, dynamic>>[
      for (var i = 0; i < items.length; i++)
        if (i != itemIndex) items[i],
    ];

    int stored(String key) {
      final v = sourceRow[key];
      return v is num ? v.round() : 0;
    }

    int allocate(int s, double v, double all) {
      if (s <= 0 || all <= 0) return 0;
      final m = (s * v / all).round();
      if (m < 0) return 0;
      return m > s ? s : m;
    }

    final fields = <String, double Function(FoodItem)>{
      'total_calories': (f) => f.kcalWithFallback,
      'total_protein': (f) => f.protein,
      'total_carbs': (f) => f.carbs,
      'total_fat': (f) => f.fat,
      'total_fiber': (f) => f.fiber,
    };
    final movedTotals = <String, int>{};
    final restTotals = <String, int>{};
    fields.forEach((key, pick) {
      final s = stored(key);
      final all = foods.fold<double>(0, (a, f) => a + pick(f));
      final m = allocate(s, pick(foods[itemIndex]), all);
      movedTotals[key] = m;
      restTotals[key] = s - m;
    });

    final newRow = <String, dynamic>{
      'id': newKey,
      'log_key': newKey,
      'date': sourceRow['date'],
      'meal_type': newSlot,
      ...movedTotals,
      'items': <Map<String, dynamic>>[moved],
      'source': sourceRow['source'],
      'logged_at': nowIso,
      'created_at': sourceRow['created_at'] ?? nowIso,
      'entry_id': newEntryId,
    };
    final rest = Map<String, dynamic>.from(sourceRow)
      ..addAll(restTotals)
      ..['items'] = remaining
      ..['logged_at'] = nowIso;
    // Programme step 6d-i: each row remembers what ITS items remember. The
    // source row is a copy of the old row, so its key is REMOVED when the
    // remainder holds no unknown (a known food moved out of a mixed entry is
    // not marked; the unknown food moved out leaves the source clean).
    withEntryUnknown(newRow, entryUnknownOf([moved]));
    withEntryUnknown(rest, entryUnknownOf(remaining));
    return (newRow: newRow, sourceRow: rest);
  }

  /// Moves ONE food of a combined entry to another meal slot of the same day.
  ///
  /// The food's identity ([expectedName], [expectedQuantityG],
  /// [expectedKcal]) is checked against `items[itemIndex]` so a stale index
  /// (double tap, a slot-sync pull, a coach edit) never moves another food:
  /// `item_changed`, nothing written. A one-food entry delegates to
  /// [moveMealLog]. Else ONE `putAll` writes the NEW row first, then the
  /// shrunk source (Hive: all-or-nothing in memory; a torn disk write keeps
  /// at most the leading frames, so the worst case is the food in BOTH
  /// places, never in neither). Codes: `bad_slot`, `bad_date`, `not_found`,
  /// `bad_index`, `item_changed`, `move_in_progress`. Plan:
  /// `docs/plans/move-meal-item.md`.
  Future<WriteResult> moveMealItem({
    required String logKey,
    required int itemIndex,
    required String newMealType,
    required String expectedName,
    required double expectedQuantityG,
    required double expectedKcal,
  }) async {
    // Set once the new key is chosen: lets the catch tell "the write failed"
    // from "Hive threw AFTER the commit" (compaction runs after it).
    String? splitKey;
    try {
      if (!isAllowedMealType(newMealType)) {
        return WriteResult.invalid('bad_slot',
            'moveMealItem: mealType "$newMealType" not in {breakfast,lunch,dinner,snacks}');
      }
      if (_movesInFlight.contains(logKey)) {
        return WriteResult.invalid(
            'move_in_progress', 'moveMealItem: $logKey is already being moved');
      }
      final box = HiveService.instance.nutritionBox;
      final raw = box.get(logKey);
      if (raw == null) {
        return WriteResult.invalid('not_found', 'logKey $logKey not found');
      }
      final row = Map<String, dynamic>.from(raw as Map);
      final dateStr = row['date'];
      if (dateStr is! String || !_kIstDateShape.hasMatch(dateStr)) {
        return WriteResult.invalid(
            'bad_date', 'moveMealItem: source row date is not YYYY-MM-DD');
      }
      final items = (row['items'] as List?) ?? const [];
      if (itemIndex < 0 || itemIndex >= items.length) {
        return WriteResult.invalid(
            'bad_index', 'moveMealItem: item $itemIndex of ${items.length}');
      }
      final food =
          FoodItem.fromMap(Map<String, dynamic>.from(items[itemIndex] as Map));
      if (food.name != expectedName ||
          (food.quantityG - expectedQuantityG).abs() > 0.01 ||
          food.kcalWithFallback.round() != expectedKcal.round()) {
        return WriteResult.invalid(
            'item_changed', 'moveMealItem: item $itemIndex is not the one shown');
      }
      if (row['meal_type'] == newMealType) return WriteResult.ok(logKey);
      if (items.length == 1) {
        // `await`: moveMealLog's code before its own try can throw (a NaN
        // total in the clamp); un-awaited that would skip this catch.
        return await moveMealLog(logKey: logKey, newMealType: newMealType);
      }

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final newKey = destinationKeyFor(
        dateStr,
        newMealType,
        [Map<String, dynamic>.from(items[itemIndex] as Map)],
        box.containsKey,
      );
      final split = splitMealRows(
        sourceRow: row,
        itemIndex: itemIndex,
        newSlot: newMealType,
        newEntryId: _entryIdGen.v4(),
        newKey: newKey,
        nowIso: nowIso,
      );
      _clampMealPayload(split.newRow);
      _clampMealPayload(split.sourceRow);
      // NEW row first (see the doc comment); the choice of `newKey` and this
      // put have no `await` between (OI-493).
      final frames = <String, dynamic>{
        newKey: split.newRow,
        logKey: split.sourceRow,
      };
      debugMoveItemFramesForTests?.call(frames);
      splitKey = newKey;
      // B-pass seat A: claim the row for the length of the write, so an
      // un-awaited moveMealLog (the Edit Macros save) or a second split of an
      // identical twin food is refused (`move_in_progress`) instead of acting
      // on the already-shrunk row; a failed write would then lose the food.
      // Nothing sits between the add and the try.
      _movesInFlight.add(logKey);
      try {
        await box.putAll(frames);
        debugAfterMoveItemPutForTests?.call();
      } finally {
        _movesInFlight.remove(logKey);
      }
      _afterMoveItemWrite();
      return WriteResult.ok(newKey);
    } catch (e, st) {
      debugPrint('[NutritionWriteService] moveMealItem failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_move_meal_item'));
      // Hive threw AFTER committing (compaction runs after the commit): both
      // rows are written and correct, so the move happened. Refresh the UI
      // and sync instead of reporting a failure the user would retry into
      // `item_changed`.
      final k = splitKey;
      if (k != null) {
        try {
          if (HiveService.instance.nutritionBox.containsKey(k)) {
            _afterMoveItemWrite();
            return WriteResult.ok(k);
          }
        } catch (_) {}
      }
      return WriteResult.fail('moveMealItem failed: $e');
    }
  }

  /// Provider invalidation and the two unawaited fan-outs after a split (the
  /// same pair every sibling writer fires).
  void _afterMoveItemWrite() {
    _invalidateNutritionProviders();
    try {
      unawaited(SyncService.instance.syncNutritionData());
      unawaited(SyncService.instance.pushSnapshot());
    } catch (e, st) {
      debugPrint('[NutritionWriteService] sync skipped (non-fatal): $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_sync_skipped'));
    }
  }

  /// Returns the feature key that increments for [source], or `null` if
  /// no counter applies. Exposed for test verification.
  @visibleForTesting
  static String? counterFeatureForSource(NutritionWriteSource s) =>
      instance._counterFeatureForSource(s);

  // ---- Log a past meal again (docs/plans/meal-history-by-day.md) ----------

  /// Test seam: called right after the write of [relogMeals] or [undoRelog]; a
  /// throw stands for "Hive threw after committing" (compaction).
  @visibleForTesting
  static void Function()? debugAfterRelogWriteForTests;

  /// The rows that log [sources] again on [todayKey], by their new key. Pure;
  /// the writer and the slot-sync test harness both call it.
  ///
  /// The STORED totals are copied, so a hand edit survives (recomputing them
  /// from the foods, as [logMeal] does, would lose it). So are the unknown
  /// markers: the entry's own set is taken as it is, because a value the user
  /// has typed since is known although its foods still carry the marker.
  /// Every source must be [canRelog].
  static Map<String, Map<String, dynamic>> relogRows({
    required List<Map<String, dynamic>> sources,
    required String todayKey,
    required String nowIso,
    required String Function() newEntryId,
    required bool Function(String key) taken,
  }) {
    num total(Map<String, dynamic> row, String key) {
      final v = row[key];
      return v is num ? v : 0;
    }

    final out = <String, Map<String, dynamic>>{};
    for (final src in sources) {
      final slot = mealCardSlotOf(src);
      final mealType = slot == 'snack' ? 'snacks' : slot;
      final items = [
        for (final e in src['items'] as List)
          relogItem(readFoodItem(e)!).toMap(),
      ];
      final key = destinationKeyFor(todayKey, mealType, items,
          (k) => out.containsKey(k) || taken(k));
      out[key] = withEntryUnknown({
        'id': key,
        'log_key': key,
        'date': todayKey,
        'meal_type': mealType,
        for (final t in const [
          'total_calories',
          'total_protein',
          'total_carbs',
          'total_fat',
          'total_fiber',
        ])
          t: total(src, t),
        'items': items,
        'source': NutritionWriteSource.mealRelog.name,
        'logged_at': nowIso,
        'created_at': nowIso,
        'entry_id': newEntryId(),
      }, normalizeUnknownFields(src[kEntryUnknownKey]));
    }
    return out;
  }

  /// Logs the meals under [logKeys] again today, each into its own slot: all
  /// of them in one `putAll`, or none. The receipt takes them back
  /// ([undoRelog]). Spends no counter.
  Future<({WriteResult result, RelogReceipt? receipt})> relogMeals(
      {required List<String> logKeys}) async {
    var keys = const <String>[];
    RelogReceipt? receipt;
    try {
      final box = HiveService.instance.nutritionBox;
      final sources = <Map<String, dynamic>>[];
      for (final k in logKeys) {
        final raw = box.get(k);
        if (raw is! Map || !canRelog(raw)) {
          return (
            result: WriteResult.fail('relogMeals: $k cannot be logged again'),
            receipt: null,
          );
        }
        sources.add(Map<String, dynamic>.from(raw));
      }
      if (sources.isEmpty) {
        return (
          result: WriteResult.fail('relogMeals: nothing to log'),
          receipt: null,
        );
      }
      final rows = relogRows(
        sources: sources,
        todayKey: istTodayStr(),
        nowIso: nowWall().toUtc().toIso8601String(),
        newEntryId: _entryIdGen.v4,
        taken: box.containsKey,
      );
      rows.values.forEach(_clampMealPayload);
      keys = rows.keys.toList();
      receipt = RelogReceipt(
        entryIds: {for (final r in rows.values) r['entry_id'] as String},
        at: undoNow(),
      );
      // The choice of the keys and this put have no `await` between (OI-493).
      await box.putAll(rows);
      debugAfterRelogWriteForTests?.call();
      _afterMoveItemWrite();
      return (result: WriteResult.ok(keys.first), receipt: receipt);
    } catch (e, st) {
      debugPrint('[NutritionWriteService] relogMeals failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_relog_meals'));
      // Written although Hive threw (see [moveMealItem]): a success, or the
      // user would tap again and log the meal twice.
      if (_relogKeysAre(keys, present: true)) {
        _afterMoveItemWrite();
        return (result: WriteResult.ok(keys.first), receipt: receipt);
      }
      return (
        result: WriteResult.fail('relogMeals failed: $e'),
        receipt: null,
      );
    }
  }

  /// Takes a [relogMeals] back: removes the rows it added, wherever they were
  /// moved since, and returns how many (one FOOD moved out of a row is an entry
  /// of its own by then and stays). Nothing once [kUndoWindow] has passed
  /// or the clock was set back. No `recent_deletes` line (the meal was never
  /// eaten) and the UNDO of a deleted meal is left alone. Never throws.
  Future<int> undoRelog(RelogReceipt receipt) async {
    final age = undoNow().difference(receipt.at);
    if (age.isNegative || age > kUndoWindow) return 0;
    var keys = const <String>[];
    try {
      final box = HiveService.instance.nutritionBox;
      keys = [
        for (final k in box.keys)
          if (k is String)
            if (box.get(k) case final Map row
                when receipt.entryIds.contains(row['entry_id']))
              k,
      ];
      if (keys.isEmpty) return 0;
      await box.deleteAll(keys);
      debugAfterRelogWriteForTests?.call();
      _afterMoveItemWrite();
      return keys.length;
    } catch (e, st) {
      debugPrint('[NutritionWriteService] undoRelog failed: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'nutrition_write_service_undo_relog'));
      if (!_relogKeysAre(keys, present: false)) return 0;
      _afterMoveItemWrite();
      return keys.length;
    }
  }

  /// Whether every one of [keys] is (or is not) in the box; false for none,
  /// and when the box cannot be read.
  static bool _relogKeysAre(List<String> keys, {required bool present}) {
    if (keys.isEmpty) return false;
    try {
      final box = HiveService.instance.nutritionBox;
      return keys.every((k) => box.containsKey(k) == present);
    } catch (_) {
      return false;
    }
  }
}

/// What one [NutritionWriteService.relogMeals] added.
class RelogReceipt {
  const RelogReceipt({required this.entryIds, required this.at});

  final Set<String> entryIds;
  final DateTime at;
}
