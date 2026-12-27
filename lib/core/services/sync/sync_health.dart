part of '../sync_service.dart';

/// Sync + restore for health-domain Hive surfaces: weight, body
/// measurements, sleep, daily steps, urine color. All reads/writes
/// route through `_hive.healthBox`. Cloud tables: weight_logs,
/// body_measurements, sleep_logs, daily_steps, water_logs (urine
/// color is merged onto water_logs rows by date — health_metrics
/// table doesn't exist).
extension SyncServiceHealth on SyncService {
  /// day-swapper + sync-load plan D2 (closes-diagnose f4c7a9) — every
  /// HealthWriteService writer (`logSleep`/`logReadiness`/`logWeight`/
  /// `logMeasurement`, health_write_service.dart:67-253) stamps
  /// `updated_at_ms` alongside `created_at` on every write, so a row missing
  /// `created_at` (pre-WriteService legacy data) still carries a real
  /// historical timestamp to derive from. Returns null (the caller then
  /// OMITS the field) only when neither is present.
  static String? _healthCreatedAtFromMs(Map<String, dynamic> log) {
    final ms = log['updated_at_ms'];
    if (ms is! int) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
  }

  // ── Public entry points (called from biometric provider) ────

  /// Immediately pushes Hive weight logs to Supabase. Safe to call
  /// fire-and-forget from anywhere — catches its own errors.
  ///
  /// Added 2026-04-18: the weight-log save path (home_provider.logWeight)
  /// now fires this directly so the cloud `weight_logs` table fills in
  /// seconds instead of waiting for the next weekly full sync.
  Future<void> syncWeightNow() async {
    if (SyncService.pausedForSimulation) return; // sim bulk-backfill
    try {
      final userId = _liveUserId;
      if (userId == null) return;
      await _syncWeightLogs(userId);
    } catch (e, st) {
      debugPrint('[SyncService.syncWeightNow] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_sync_weight_now', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'sync_weight_now', error: e);
      } catch (_) {}
    }
  }

  // ── ⑥ Batch 6 (6-C) readiness_daily sync + restore ─────────────
  // Cloud durability for the W2.3 check-in. Push = a `.from('readiness_daily')`
  // LITERAL (gated by check_schema_column_refs → committed only AFTER the
  // migration + live_schema_columns regen). Restore = `_fetchAllRows` (VARIABLE
  // `.from` → gate-exempt); readiness is deliberately NOT in the fail-closed
  // single-call bundle, so `_restoreReadiness` runs standalone on ALL 3 restore
  // paths (a one-off extra read; avoids collapsing the C3 fast-path platform-wide).

  /// Immediately pushes Hive `readiness_<date>` rows to `readiness_daily`.
  /// Fire-and-forget; fired by HealthWriteService.logReadiness.
  Future<void> syncReadinessNow() async {
    if (SyncService.pausedForSimulation) return;
    try {
      final userId = _liveUserId;
      if (userId == null) return;
      await _syncReadiness(userId);
    } catch (e, st) {
      debugPrint('[SyncService.syncReadinessNow] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_sync_readiness_now', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'sync_readiness_now', error: e);
      } catch (_) {}
    }
  }

  Future<void> _syncReadiness(String userId) async {
    final healthBox = _hive.healthBox;
    final index = SyncSkipIndex(
      box: healthBox,
      domain: SyncSkipDomain.readiness,
      disabled: _hashSkipKillSwitchOn(SyncSkipDomain.readiness),
      ownerChangedNow: () => ownerChangedSince(userId),
      reportFailure: (op, e, st) =>
          unawaited(_reportSyncFailure(opType: op, error: e)),
    );
    final liveKeys = <String>{};
    for (final entry in healthBox.toMap().entries) {
      if (index.aborted) break;
      if (!entry.key.toString().startsWith('readiness_')) continue;
      final raw = entry.value;
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;
      liveKeys.add(dateStr);
      final createdAt = log['created_at'] as String? ?? _healthCreatedAtFromMs(log);
      final payload = <String, dynamic>{
        'user_id': userId,
        'date': dateStr,
        'sleep': log['sleep'],
        'soreness': log['soreness'],
        'energy': log['energy'],
        'level': log['level'],
        if (createdAt != null) 'created_at': createdAt,
      };
      await index.pushIfChanged(
        dateStr,
        () => SyncFingerprint.of(payload),
        () async {
          await _supabase.client
              .from('readiness_daily')
              .upsert(payload, onConflict: 'user_id,date');
          return true;
        },
      );
    }
    await index.commit(liveKeys: liveKeys);
  }

  /// The ONE `readiness_daily` restore read: `_restoreReadiness`'s own read and
  /// the single-call restore's prefetch (OI-348 B10, a0d5f7) both call it.
  Future<List<Map<String, dynamic>>> _fetchReadinessRows(
          String userId, String since) =>
      _fetchAllRows(
        'readiness_daily', userId,
        dateColumn: 'created_at', since: since, orderBy: 'created_at',
        tieBreak: const ['date'],
      );

  /// Restores `readiness_daily` → healthBox `readiness_<date>` keys. Additive /
  /// local-wins (never overwrites a locally-logged row). Paginated via
  /// `_fetchAllRows` (variable `.from` → schema-gate-exempt). Runs on every
  /// restore path (NOT via the single-call bundle — see the block comment).
  Future<void> _restoreReadiness(String userId, String since,
      {Object? preFetched = _kNoInject}) async {
    try {
      final rows = identical(preFetched, _kNoInject)
          ? await _fetchReadinessRows(userId, since)
          : (preFetched as List? ?? const []);
      if (rows.isEmpty) return;
      final healthBox = _hive.healthBox;
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final date = map['date'] as String?;
        if (date == null) continue;
        final key = 'readiness_$date';
        if (healthBox.get(key) != null) continue; // local-wins (additive)
        await healthBox.put(key, {...map, 'source': 'cloud_restore'});
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreReadiness] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_restore_readiness', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_readiness', error: e);
      } catch (_) {}
    }
  }

  /// Pushes recent sleep entries to Supabase `sleep_logs`. Fire-and-forget per
  /// docs/architecture/sync.md. Delegates to `_syncSleepLogs`, which reads the
  /// per-day `sleep_log_YYYY-MM-DD` keys only.
  Future<void> syncSleepNow() async {
    if (SyncService.pausedForSimulation) return; // sim bulk-backfill
    try {
      final userId = _liveUserId;
      if (userId == null) return;
      await _syncSleepLogs(userId);
      // day-swapper + sync-load plan D18 — the legacy `sleep_logs` LIST
      // push (conversational_log_handler._logSleep's old target) is
      // DELETED here, not migrated: that writer moved to the per-day
      // `sleep_log_<date>` key in 2026-05-16
      // (conversational_log_handler.dart:120-139) and current build
      // 1.0.0+46 is well past the "+28" the writer's own comment named as
      // the retirement trigger. `profile_provider.dart:488`'s READ of
      // `healthBox.get('sleep_logs')` is untouched (a UI fallback, not a
      // push) — this only removes the CLOUD PUSH of that legacy list,
      // which the loop being deleted already fully drained on every prior
      // pass (nothing new is ever added to the list any more).
    } catch (e, st) {
      debugPrint('[SyncService.syncSleepNow] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_catch_7', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'sync_sleep_now', error: e);
      } catch (_) {}
    }
  }

  /// Pushes recent body measurements to Supabase `body_measurements`.
  /// Fire-and-forget per docs/architecture/sync.md. Delegates to existing `_syncMeasurements`
  /// which reads `measurement_YYYY-MM-DD` keys — the same pattern written by
  /// conversational_log_handler._logMeasurement.
  Future<void> syncMeasurementsNow() async {
    if (SyncService.pausedForSimulation) return; // sim bulk-backfill
    try {
      final userId = _liveUserId;
      if (userId == null) return;
      await _syncMeasurements(userId);
    } catch (e, st) {
      debugPrint('[SyncService.syncMeasurementsNow] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_sync_measurements_now', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'sync_measurements_now', error: e);
      } catch (_) {}
    }
  }

  // ── Private push helpers ────────────────────────────────────

  Future<void> _syncWeightLogs(String userId) async {
    final healthBox = _hive.healthBox;
    final index = SyncSkipIndex(
      box: healthBox,
      domain: SyncSkipDomain.weight,
      disabled: _hashSkipKillSwitchOn(SyncSkipDomain.weight),
      ownerChangedNow: () => ownerChangedSince(userId),
      reportFailure: (op, e, st) =>
          unawaited(_reportSyncFailure(opType: op, error: e)),
    );
    final liveKeys = <String>{};
    // Writers use per-day keys like 'weight_2026-04-07', NOT a single list key.
    for (final key in healthBox.keys) {
      if (index.aborted) break;
      if (key is! String || !key.startsWith('weight_')) continue;
      final raw = healthBox.get(key);
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['type'] != 'weight_log') continue;
      final date = log['date'] as String?;
      if (date == null) continue;
      liveKeys.add(date);
      final createdAt = log['created_at'] as String? ?? _healthCreatedAtFromMs(log);
      final payload = <String, dynamic>{
        'user_id': userId,
        'date': date,
        'weight_kg': log['weight_kg'],
        'notes': log['notes'],
        if (createdAt != null) 'created_at': createdAt,
      };
      await index.pushIfChanged(
        date,
        () => SyncFingerprint.of(payload),
        () async {
          // id OMITTED + onConflict on the new user-inclusive natural key
          // (migration 082). Was id='weight_<date>' (date-only) + onConflict
          // 'id' → two users weighing in on the same date collided on the PK
          // (23505) and the second lost their row. Fix 2026-06-02.
          await _supabase.client
              .from('weight_logs')
              .upsert(payload, onConflict: 'user_id,date');
          return true;
        },
      );
    }
    await index.commit(liveKeys: liveKeys);
  }

  Future<void> _syncMeasurements(String userId) async {
    final healthBox = _hive.healthBox;
    final index = SyncSkipIndex(
      box: healthBox,
      domain: SyncSkipDomain.measurement,
      disabled: _hashSkipKillSwitchOn(SyncSkipDomain.measurement),
      ownerChangedNow: () => ownerChangedSince(userId),
      reportFailure: (op, e, st) =>
          unawaited(_reportSyncFailure(opType: op, error: e)),
    );
    final liveKeys = <String>{};
    // L2a (OI-297, diagnose c8a4d1): the wire body carries only the sites this
    // device HOLDS, so a push never blanks a value another device entered. The
    // flag is read once per pass; the fingerprint is the LEGACY-shape content
    // either way, so neither an upgrade nor a toggle re-pushes anything.
    final mergeSafe = SyncFlags.measurementMergeSafePushEnabled;
    // Writers use per-day keys like 'measurement_2026-04-07'.
    for (final key in healthBox.keys) {
      if (index.aborted) break;
      if (key is! String || !key.startsWith('measurement_')) continue;
      final raw = healthBox.get(key);
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      final date = log['date'] as String?;
      if (date == null) continue;
      liveKeys.add(date);
      final createdAt = log['created_at'] as String? ?? _healthCreatedAtFromMs(log);
      final legacy = measurementLegacyPayload(
        userId: userId,
        date: date,
        log: log,
        createdAt: createdAt,
      );
      // Kill switch set: the legacy body verbatim (the defect's shape, kept
      // reachable per CLAUDE.md section 4.6). On: only what the device holds;
      // a record holding no site and no notes pushes nothing.
      final body = mergeSafe ? measurementMergeSafeBody(legacy) : legacy;
      if (body == null) continue;
      await index.pushIfChanged(
        date,
        () => SyncFingerprint.of(measurementFingerprintContent(legacy)),
        () async {
          // id OMITTED + onConflict on the new user-inclusive natural key
          // (migration 082) — same cross-user PK-collision fix as weight_logs.
          // Fix 2026-06-02.
          await _supabase.client
              .from('body_measurements')
              .upsert(body, onConflict: 'user_id,date');
          // E.14.A · audit-2026-05-16 — success-path emission.
          unawaited(ErrorTelemetry.logEvent('upsert_body_measurements_success',
              message: 'date=$date'));
          return true;
        },
      );
    }
    await index.commit(liveKeys: liveKeys);
  }

  Future<void> _syncSleepLogs(String userId) async {
    final healthBox = _hive.healthBox;
    final index = SyncSkipIndex(
      box: healthBox,
      domain: SyncSkipDomain.sleep,
      disabled: _hashSkipKillSwitchOn(SyncSkipDomain.sleep),
      ownerChangedNow: () => ownerChangedSince(userId),
      reportFailure: (op, e, st) =>
          unawaited(_reportSyncFailure(opType: op, error: e)),
    );
    final liveKeys = <String>{};
    // Writers use per-day keys like 'sleep_log_2026-04-07'.
    for (final key in healthBox.keys) {
      if (index.aborted) break;
      if (key is! String || !key.startsWith('sleep_log_')) continue;
      final raw = healthBox.get(key);
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      final date = log['date'] as String?;
      if (date == null) continue;
      liveKeys.add(date);
      final createdAt = log['created_at'] as String? ?? _healthCreatedAtFromMs(log);
      final payload = <String, dynamic>{
        'user_id': userId,
        'date': date,
        'duration_hrs': log['duration_hrs'],
        'quality': log['quality'],
        'bed_time': log['bed_time'],
        'wake_time': log['wake_time'],
        'notes': log['notes'],
        if (createdAt != null) 'created_at': createdAt,
      };
      await index.pushIfChanged(
        date,
        () => SyncFingerprint.of(payload),
        () async {
          // id OMITTED + onConflict on the new user-inclusive natural key
          // (migration 082) — cross-user PK-collision fix + per-day/list-path
          // dedup. Fix 2026-06-02.
          await _supabase.client
              .from('sleep_logs')
              .upsert(payload, onConflict: 'user_id,date');
          // E.14.A · audit-2026-05-16 — success-path emission.
          unawaited(ErrorTelemetry.logEvent('upsert_sleep_logs_success',
              message: 'date=$date'));
          return true;
        },
      );
    }
    await index.commit(liveKeys: liveKeys);
  }

  /// F20 · Pushes daily step totals to Supabase `daily_steps`.
  Future<void> _syncStepsLogs(String userId) async {
    final healthBox = _hive.healthBox;
    final index = SyncSkipIndex(
      box: healthBox,
      domain: SyncSkipDomain.steps,
      disabled: _hashSkipKillSwitchOn(SyncSkipDomain.steps),
      ownerChangedNow: () => ownerChangedSince(userId),
      reportFailure: (op, e, st) =>
          unawaited(_reportSyncFailure(opType: op, error: e)),
    );
    final liveKeys = <String>{};
    // Writers use per-day keys like 'step_2026-04-07' with
    // {type:'step_log', date, steps, source}.
    for (final key in healthBox.keys) {
      if (index.aborted) break;
      if (key is! String || !key.startsWith('step_')) continue;
      final raw = healthBox.get(key);
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['type'] != 'step_log') continue;
      final date = log['date'] as String?;
      final steps = (log['steps'] as num?)?.toInt();
      if (date == null || steps == null) continue;
      liveKeys.add(date);
      final payload = <String, dynamic>{
        'user_id': userId,
        'date': date,
        'steps': steps,
        'source': log['source'] ?? 'health_connect',
        'synced_at': DateTime.now().toUtc().toIso8601String(),
      };
      await index.pushIfChanged(
        date,
        // Global Constraint: steps' `synced_at` is a sent-at stamp, excluded.
        () => SyncFingerprint.of(<String, dynamic>{
          for (final e in payload.entries)
            if (e.key != 'synced_at') e.key: e.value,
        }),
        () async {
          await _supabase.client
              .from('daily_steps')
              .upsert(payload, onConflict: 'user_id,date');
          return true;
        },
      );
    }
    await index.commit(liveKeys: liveKeys);
  }

  Future<void> _syncUrineColorLogs(String userId) async {
    // Urine color data is merged into the water_logs table (health_metrics
    // table does not exist).
    final healthBox = _hive.healthBox;
    final index = SyncSkipIndex(
      box: healthBox,
      domain: SyncSkipDomain.urine,
      disabled: _hashSkipKillSwitchOn(SyncSkipDomain.urine),
      ownerChangedNow: () => ownerChangedSince(userId),
      reportFailure: (op, e, st) =>
          unawaited(_reportSyncFailure(opType: op, error: e)),
    );
    final liveKeys = <String>{};
    for (final key in healthBox.keys) {
      if (index.aborted) break;
      if (key is! String || !key.startsWith('urine_color_')) continue;
      final raw = healthBox.get(key);
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      final date = log['date'] as String?;
      if (date == null) continue;
      liveKeys.add(date);
      final payload = <String, dynamic>{
        'user_id': userId,
        'date': date,
        'urine_color': (log['index'] as int?) ?? -1,
        'urine_status': log['label'] ?? 'unknown',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      await index.pushIfChanged(
        date,
        // Global Constraint: urine's `updated_at` is a sent-at stamp, excluded.
        () => SyncFingerprint.of(<String, dynamic>{
          for (final e in payload.entries)
            if (e.key != 'updated_at') e.key: e.value,
        }),
        () async {
          await _supabase.client
              .from('water_logs')
              .upsert(payload, onConflict: 'user_id,date');
          return true;
        },
      );
    }
    await index.commit(liveKeys: liveKeys);
  }

  // ── Private pull helpers ────────────────────────────────────

  /// [preFetched] (C3 single-call): injected `weight_logs` rows; legacy callers
  /// omit it → paginated network read. Plan §4.
  Future<void> _restoreWeightLogs(String userId, String since,
      {Object? preFetched = _kNoInject}) async {
    try {
      final rows = identical(preFetched, _kNoInject)
          ? await _fetchAllRows(
              'weight_logs', userId,
              dateColumn: 'created_at', since: since, orderBy: 'created_at',
              tieBreak: const ['id'],
            )
          : (preFetched as List? ?? const []);

      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final date = map['date'] as String? ?? '';
        final key = 'weight_$date';
        if (_hive.healthBox.get(key) != null) continue;
        await _hive.healthBox.put(key, {
          'type': 'weight_log',
          'date': date,
          'weight_kg': map['weight_kg'],
          'created_at': map['created_at'],
          'source': 'cloud_restore',
        });
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreWeightLogs] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_17', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_weight_logs', error: e);
      } catch (_) {}
    }
  }

  /// [preFetched] (C3 single-call): injected `body_measurements` rows; legacy
  /// callers omit it → paginated network read. Plan §4.
  Future<void> _restoreMeasurements(String userId, String since,
      {Object? preFetched = _kNoInject}) async {
    try {
      final rows = identical(preFetched, _kNoInject)
          ? await _fetchAllRows(
              'body_measurements', userId,
              dateColumn: 'created_at', since: since, orderBy: 'created_at',
              tieBreak: const ['id'],
            )
          : (preFetched as List? ?? const []);

      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final date = map['date'] as String? ?? '';
        final key = 'measurement_$date';
        if (_hive.healthBox.get(key) != null) continue;
        await _hive.healthBox.put(key, {
          ...map,
          'source': 'cloud_restore',
        });
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreMeasurements] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_18', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_measurements', error: e);
      } catch (_) {}
    }
  }

  /// [preFetched] (C3 single-call): injected `sleep_logs` rows; legacy callers
  /// omit it → paginated network read. Plan §4.
  Future<void> _restoreSleepLogs(String userId, String since,
      {Object? preFetched = _kNoInject}) async {
    try {
      // F37 (2026-06-07): route through the paginated _fetchAllRows helper
      // (same as _restoreWeightLogs / _restoreMeasurements siblings). The
      // prior raw `.select().eq().gte()` had NO .limit/.range → PostgREST
      // truncated the result at the default 1000-row cap, silently dropping
      // older sleep history on restore. _fetchAllRows paginates to the 50k
      // ceiling.
      final rows = identical(preFetched, _kNoInject)
          ? await _fetchAllRows(
              'sleep_logs', userId,
              dateColumn: 'created_at', since: since, orderBy: 'created_at',
              tieBreak: const ['id'],
            )
          : (preFetched as List? ?? const []);

      if (rows.isEmpty) return;

      final healthBox = _hive.healthBox;
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final date = map['date'] as String?;
        if (date == null) continue;
        final key = 'sleep_log_$date';
        if (healthBox.get(key) != null) continue; // Don't overwrite local data
        await healthBox.put(key, {
          ...map,
          'source': 'cloud_restore',
        });
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreSleepLogs] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_19', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_sleep_logs', error: e);
      } catch (_) {}
    }
  }

  /// F20 · Restore daily step totals from Supabase into healthBox.
  ///
  /// [preFetched] (C3 single-call): injected `daily_steps` rows; legacy callers
  /// omit it → paginated network read. Plan §4.
  Future<void> _restoreStepsLogs(String userId, String since,
      {Object? preFetched = _kNoInject}) async {
    try {
      final List rows;
      if (identical(preFetched, _kNoInject)) {
        final sinceDate = since.length >= 10 ? since.substring(0, 10) : since;
        rows = await _fetchAllRows(
          'daily_steps', userId,
          dateColumn: 'date', since: sinceDate, orderBy: 'date',
          tieBreak: const ['id'],
        );
      } else {
        rows = preFetched as List? ?? const [];
      }
      if (rows.isEmpty) return;
      final healthBox = _hive.healthBox;
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final date = map['date'] as String?;
        final steps = (map['steps'] as num?)?.toInt();
        if (date == null || steps == null) continue;
        final key = 'step_$date';
        // A day's count only grows, as in every writer of these rows: on a new
        // install the phone can have stored its part of today before this runs
        // (OI-776), and the push would then send the smaller count back.
        final local = healthBox.get(key);
        final held = local is Map ? local['steps'] : null;
        if (held is num && held >= steps) continue;
        await healthBox.put(key, {
          'type': 'step_log',
          'date': date,
          'steps': steps,
          'source': map['source'] ?? 'cloud_restore',
          'created_at': map['created_at'],
        });
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreStepsLogs] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_20', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_steps_logs', error: e);
      } catch (_) {}
    }
  }

  // ── SyncDomain public forwarders for health helpers (A6 migration) ──
  // See lib/core/services/sync_flags.dart for the per-domain flag gate.

  static const String _kSyncDomainRestoreSinceHealth = '2020-01-01T00:00:00Z';

  Future<void> pushWeightLogsForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _syncWeightLogs(userId);
  }

  Future<void> restoreWeightLogsForSyncDomain({String? since}) async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreWeightLogs(userId, since ?? _kSyncDomainRestoreSinceHealth);
  }

  Future<void> pushMeasurementsForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _syncMeasurements(userId);
  }

  Future<void> restoreMeasurementsForSyncDomain({String? since}) async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreMeasurements(userId, since ?? _kSyncDomainRestoreSinceHealth);
  }

  /// OI-297 B-pass (diagnose c8a4d1) - test seam: runs the cross-channel
  /// pull's measurement leg WITHOUT [pullRecentCrossChannelLogs]'s
  /// `currentUser` gate (the stub harness has no auth session), so the pull's
  /// merge and its `put` are behaviourally testable. Delegates to
  /// `_pullMeasurements`; the production path is unchanged.
  @visibleForTesting
  Future<void> pullMeasurementsForTest({String? since}) async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _pullMeasurements(userId, since ?? _kSyncDomainRestoreSinceHealth);
  }

  Future<void> pushSleepLogsForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _syncSleepLogs(userId);
  }

  Future<void> restoreSleepLogsForSyncDomain({String? since}) async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreSleepLogs(userId, since ?? _kSyncDomainRestoreSinceHealth);
  }

  // ⑥ 6-C — readiness fan-out (periodic full-sync retry for a failed/offline
  // immediate push; restore backstop on the health domain).
  Future<void> pushReadinessForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _syncReadiness(userId);
  }

  Future<void> restoreReadinessForSyncDomain({String? since}) async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreReadiness(userId, since ?? _kSyncDomainRestoreSinceHealth);
  }

  Future<void> pushStepsLogsForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _syncStepsLogs(userId);
  }

  Future<void> restoreStepsLogsForSyncDomain({String? since}) async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreStepsLogs(userId, since ?? _kSyncDomainRestoreSinceHealth);
  }

  Future<void> pushUrineColorLogsForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _syncUrineColorLogs(userId);
  }
}
