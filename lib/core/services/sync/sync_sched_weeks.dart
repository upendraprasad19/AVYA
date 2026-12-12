part of '../sync_service.dart';

// OI-530: restore and launch pull of the schedule from week rows (docs/plans/oi530-per-day-schedule-sync.md 5.4 and
// 5.5), the schedule's only cloud copy since Landing C (docs/plans/oi530-landing-c-flip.md: the switch and the plan
// bundle read are gone). The push half is `_pushScheduleWeeks` in sync_workout.dart.
//
// Same behaviour as today, smaller unit (plan 5.0): the weeks the plan row's manifest lists are flattened into the
// SAME merge the retired bundle used (ghost filter -> PlanIntegrityReconciler.mergeScheduleBundleIntoHive: L1 rest guard, L3
// arrangement, completed preserve), always as whole weeks; merge only, never delete. Today's whole-bundle L2 skip and
// echo record become per week (SyncSkipDomain.schedWeek). A week the manifest does not list is ignored, exactly as a
// key absent from today's bundle is never seen.

const int _kSchedWeekPullLimit = 1000;
const int _kSchedWeekInChunk = 100;
const String _kSchedWeekColumns = 'week_start, days, updated_at';
const String _kPlanRowColumns = 'plan, plan_start_date, plan_end_date, weeks, updated_at';

extension SyncServiceSchedWeeks on SyncService {
  /// Week-row restore. [full] (a full restore: new device, reinstall) reads the plan row and every week regardless of
  /// the stored watermarks; otherwise (the per-launch pull) only rows changed since them, then the manifest catch-up
  /// and the per-week self-heal. Throws on a read failure; callers report.
  ///
  /// [preFetchedPlanRows] / [preFetchedWeekRows] (a FULL restore only): the `user_workout_plan` and
  /// `user_schedule_weeks` rows the single-call restore already received (`restore-user-snapshot` with
  /// `week_rows: true`, every week of the caller, ordered by week_start), used instead of the two reads.
  Future<void> _restoreScheduleWeeks(
    String userId, {
    required bool full,
    Set<String>? preFetchedDeletedTemplateIds,
    List<dynamic>? preFetchedPlanRows,
    List<dynamic>? preFetchedWeekRows,
  }) async {
    assert(full || (preFetchedPlanRows == null && preFetchedWeekRows == null),
        'pre-fetched week rows are a full restore');
    final wb = _hive.workoutBox;
    final rawPlanWm = wb.get(SchedWeekRows.planWatermarkKey);
    final rawWeeksWm = wb.get(SchedWeekRows.weeksWatermarkKey);
    final storedPlanWm = full || rawPlanWm is! String ? null : rawPlanWm;
    final storedWeeksWm = full || rawWeeksWm is! String ? null : rawWeeksWm;

    // 1. The plan row (empty = unchanged since the watermark). Today's seed / re-anchor runs on it, and its `weeks`
    //    replaces the stored manifest.
    final planLower = SchedWeekRows.lowerBound(storedPlanWm);
    final planRows = full && preFetchedPlanRows != null
        ? preFetchedPlanRows
        : planLower == null
        ? await _supabase.client
            .from('user_workout_plan')
            .select(_kPlanRowColumns)
            .eq('user_id', userId)
            .limit(1)
        : await _supabase.client
            .from('user_workout_plan')
            .select(_kPlanRowColumns)
            .eq('user_id', userId)
            .gte('updated_at', planLower)
            .limit(1);
    String? newPlanWm;
    if (planRows.isNotEmpty) {
      final row = Map<String, dynamic>.from(planRows.first as Map);
      if (ownerChangedSince(userId)) return;
      final windowSettled =
          await _applyCloudPlanAndWindow(row['plan'], row['plan_start_date'], row['plan_end_date']);
      final received = SchedWeekRows.parseManifest(row['weeks']) ?? const <String>[];
      if (ownerChangedSince(userId)) return;
      await SchedWeekRows.writeManifest(wb, received);
      await SyncSkipIndex.recordConfirmed(
          wb,
          SyncSkipDomain.planRow,
          SchedWeekRows.planRowKey,
          SyncFingerprint.of({
            'plan': row['plan'],
            'plan_start_date': row['plan_start_date'],
            'plan_end_date': row['plan_end_date'],
            'weeks': received,
          }));
      // A window a phase advance pinned was not considered: keep the old plan watermark so the next launch re-reads
      // this row (B-pass finding 3; the bundle path re-applies the window every launch).
      final raw = row['updated_at'];
      if (raw is String && windowSettled) newPlanWm = raw;
    }
    final manifest = SchedWeekRows.readManifest(wb);
    if (manifest == null) {
      // No plan row has ever been seen: nothing is listed, so nothing is read (a week row no manifest lists is
      // ignored). The plan watermark is not stored either, so the next launch asks again.
      return;
    }
    final listed = manifest.toSet();

    // 2. Week rows: changed since the watermark, or all of them (no watermark = first run, after sign-out, a reset, or
    //    an interrupted full pull; exactly [_kSchedWeekPullLimit] incremental rows also switch to the full pull).
    final received = <String, Map<String, dynamic>>{};
    String? maxWeeksWm;
    void take(Iterable<dynamic> rows, {required bool advancesWatermark}) {
      for (final r in rows) {
        final m = Map<String, dynamic>.from(r as Map);
        final ws = m['week_start'];
        final days = m['days'];
        if (ws is! String || days is! Map) continue;
        received[ws] = Map<String, dynamic>.from(days);
        final ua = m['updated_at'];
        if (advancesWatermark && ua is String) maxWeeksWm = SchedWeekRows.laterRaw(maxWeeksWm, ua);
      }
    }

    final weeksLower = SchedWeekRows.lowerBound(storedWeeksWm);
    var fullPull = weeksLower == null;
    if (!fullPull) {
      final rows = await _supabase.client
          .from('user_schedule_weeks')
          .select(_kSchedWeekColumns)
          .eq('user_id', userId)
          .gte('updated_at', weeksLower)
          .order('updated_at', ascending: true)
          .order('week_start', ascending: true)
          .limit(_kSchedWeekPullLimit);
      if (rows.length >= _kSchedWeekPullLimit) {
        fullPull = true; // a shared updated_at (the backfill stamps one) must never cut a page mid-value
      } else {
        take(rows, advancesWatermark: true);
      }
    }
    if (fullPull) {
      received.clear();
      maxWeeksWm = null;
      take(
          full && preFetchedWeekRows != null
              ? preFetchedWeekRows
              : await _fetchAllRows('user_schedule_weeks', userId,
                  orderBy: 'week_start', selectColumns: _kSchedWeekColumns),
          advancesWatermark: true);
    }

    // 3. Manifest catch-up + per-week self-heal (incremental pulls only; a full pull already has every week). A week
    //    row can be written before the manifest that lists it, so every listed week with no keys-index entry is
    //    fetched by week_start whatever the watermark; a listed key absent locally refetches its week (today's
    //    incidental re-merge, kept per week). Neither touches a watermark.
    final emptyEntries = <String, List<String>>{};
    if (!fullPull) {
      final index = SchedWeekRows.readKeysIndex(wb);
      final need = <String>{};
      for (final ws in manifest) {
        if (received.containsKey(ws)) continue;
        final keys = index[ws];
        if (keys == null || keys.any((k) => !wb.containsKey(k))) need.add(ws);
      }
      final wanted = need.toList()..sort();
      for (var i = 0; i < wanted.length; i += _kSchedWeekInChunk) {
        final chunk = wanted.sublist(i, i + _kSchedWeekInChunk > wanted.length ? wanted.length : i + _kSchedWeekInChunk);
        take(
            await _supabase.client
                .from('user_schedule_weeks')
                .select(_kSchedWeekColumns)
                .eq('user_id', userId)
                .inFilter('week_start', chunk),
            advancesWatermark: false);
      }
      // A listed week the cloud has no row for gets an EMPTY entry, so it is not refetched every launch; a later row
      // for it arrives through the watermark (its updated_at is newer). Its keys stay absent: merge nothing.
      for (final ws in wanted) {
        if (!received.containsKey(ws) && !index.containsKey(ws)) emptyEntries[ws] = const <String>[];
      }
    }

    // 4. Merge, per week: skip a week whose content equals the stored fingerprint AND whose keys all still exist
    //    locally (today's L2 rule incl. the OI-252 ghost exception); otherwise the week joins ONE merge call.
    final stored = SyncSkipIndex.readIndex(wb, SyncSkipDomain.schedWeek.indexKey);
    final toMerge = <String, dynamic>{};
    final confirms = <String, String>{};
    final entries = <String, List<String>>{...emptyEntries};
    Set<String>? deletedCache = preFetchedDeletedTemplateIds;
    bool accountedFor(String key, Object? value) {
      if (wb.containsKey(key)) return true;
      if (value is! Map) return false;
      final tmplKey = value['template_id'];
      return tmplKey is String && cloudIdFromKey(tmplKey) != null && !wb.containsKey(tmplKey);
    }

    for (final ws in received.keys.toList()..sort()) {
      if (!listed.contains(ws)) continue;
      final days = received[ws]!;
      final fp = SyncFingerprint.of(days);
      final allPresent = days.entries.every((e) => accountedFor(e.key, e.value));
      if (SyncFlags.planMergeSkipWhenKnownEnabled && stored[ws] == fp && allPresent) {
        entries[ws] = [for (final k in days.keys) if (wb.containsKey(k)) k];
        continue;
      }
      // OI-252 ghost-day filter, the same loop the bundle restore ran before Landing C (shared predicate isGhostScheduleEntry);
      // the deleted-template set is resolved once, lazily, only when a day carries a template_id.
      final live = <String, dynamic>{};
      for (final e in days.entries) {
        final incoming = e.value;
        if (incoming is Map &&
            incoming['template_id'] != null &&
            isGhostScheduleEntry(Map<String, dynamic>.from(incoming),
                deletedCache ??= await _deletedTemplateCloudIds(userId))) {
          continue;
        }
        live[e.key] = incoming;
      }
      toMerge.addAll(live);
      confirms[ws] = fp;
      entries[ws] = live.keys.toList();
    }
    if (ownerChangedSince(userId)) return;
    if (toMerge.isNotEmpty) {
      final result = await PlanIntegrityReconciler.mergeScheduleBundleIntoHive(toMerge);
      if (result.discardedLocalArrangement) {
        unawaited(ErrorTelemetry.logEvent('swap_merge_conflict', message: 'source=restoreScheduleWeeks'));
      }
    }
    if (ownerChangedSince(userId)) return;
    // Echo, per week: a merge that reproduced the cloud week makes the next push send nothing; one that kept local
    // work differs and pushes (today: the same, for the whole bundle).
    await SyncSkipIndex.recordConfirmedAll(wb, SyncSkipDomain.schedWeek, confirms,
        ownerChangedNow: () => ownerChangedSince(userId));
    await SchedWeekRows.updateKeysIndex(wb, entries, manifest: manifest);

    // 5. Watermarks: only after every page merged and the owner is unchanged.
    if (ownerChangedSince(userId)) return;
    final weeksWm = SchedWeekRows.laterRaw(storedWeeksWm, maxWeeksWm);
    if (weeksWm != null && weeksWm != wb.get(SchedWeekRows.weeksWatermarkKey)) {
      await wb.put(SchedWeekRows.weeksWatermarkKey, weeksWm);
    } else if (fullPull && weeksWm == null && !wb.containsKey(SchedWeekRows.weeksWatermarkKey)) {
      // A complete full pull that found no week row still completes the first run: store the epoch so the next
      // launch reads incrementally instead of paging the whole table again.
      await wb.put(SchedWeekRows.weeksWatermarkKey, DateTime.utc(1970).toIso8601String());
    }
    final planWm = SchedWeekRows.laterRaw(storedPlanWm, newPlanWm);
    if (planWm != null && planWm != wb.get(SchedWeekRows.planWatermarkKey)) {
      await wb.put(SchedWeekRows.planWatermarkKey, planWm);
    }
  }

  /// [_restoreScheduleWeeks] with today's error contract for the plan op: a failure is recorded and reported as
  /// `restore_workout_plan` (in `kStreakCriticalRestoreOpTypes`), never thrown. Every plan restore goes through here
  /// (Landing C: `_restoreWorkoutPlan` and its bundle branch are deleted).
  Future<void> _restoreScheduleWeeksReported(String userId,
      {required bool full,
      Set<String>? preFetchedDeletedTemplateIds,
      List<dynamic>? preFetchedPlanRows,
      List<dynamic>? preFetchedWeekRows}) async {
    try {
      await _restoreScheduleWeeks(userId,
          full: full,
          preFetchedDeletedTemplateIds: preFetchedDeletedTemplateIds,
          preFetchedPlanRows: preFetchedPlanRows,
          preFetchedWeekRows: preFetchedWeekRows);
    } catch (e, st) {
      debugPrint('[SyncService._restoreScheduleWeeks] $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'sync_service_restore_schedule_weeks', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_workout_plan', error: e);
      } catch (_) {}
    }
  }

  /// The per-launch plan restore: the incremental week-row pull (watermarks, manifest catch-up, per-week self-heal).
  Future<void> _launchPlanRestore(String userId) => _restoreScheduleWeeksReported(userId, full: false);

  /// For [PlanIntegrityReconciler.reconcile] (its only cloud source since Landing C): the plan row
  /// and every week its manifest lists, in today's bundle shape `{plan, plan_start_date, plan_end_date, schedules}`.
  /// Null when the user has no plan row. Reads only; writes nothing (the reconciler merges as today).
  Future<Map<String, dynamic>?> scheduleWeeksBundle(String userId) async {
    final client = _supabase.client;
    final planRows =
        await client.from('user_workout_plan').select(_kPlanRowColumns).eq('user_id', userId).limit(1);
    if (planRows.isEmpty) return null;
    final row = Map<String, dynamic>.from(planRows.first as Map);
    final listed = (SchedWeekRows.parseManifest(row['weeks']) ?? const <String>[]).toSet();
    final schedules = <String, dynamic>{};
    for (final r in await _fetchAllRows('user_schedule_weeks', userId,
        orderBy: 'week_start', selectColumns: _kSchedWeekColumns)) {
      final ws = r['week_start'];
      final days = r['days'];
      if (ws is String && listed.contains(ws) && days is Map) {
        schedules.addAll(Map<String, dynamic>.from(days));
      }
    }
    return {
      'plan': row['plan'],
      'plan_start_date': row['plan_start_date'],
      'plan_end_date': row['plan_end_date'],
      'schedules': schedules,
    };
  }

  /// Test seam: the week-row restore with an injected deleted-template set (no network for that lookup).
  @visibleForTesting
  Future<void> restoreScheduleWeeksForTest(String userId,
          {required bool full,
          Set<String>? preFetchedDeletedTemplateIds,
          List<dynamic>? preFetchedPlanRows,
          List<dynamic>? preFetchedWeekRows}) =>
      _restoreScheduleWeeks(userId,
          full: full,
          preFetchedDeletedTemplateIds: preFetchedDeletedTemplateIds,
          preFetchedPlanRows: preFetchedPlanRows,
          preFetchedWeekRows: preFetchedWeekRows);
}
