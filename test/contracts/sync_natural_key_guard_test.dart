import 'package:flutter_test/flutter_test.dart';

import '_sync_service_source.dart';

/// Audit 2026-05-15 — belt-and-suspenders null-key guard contract.
///
/// Background: audit 2026-05-12 P0-A + P0-B (closes-diagnose 3f8a91)
/// switched four sync upserts to natural-key onConflict targets after
/// production telemetry showed 47 × `23505` PostgrestException rows in
/// 24h. The natural keys are:
///
///   workout_logs                 → (user_id, date, exercise_name)
///   workout_log_exercises        → (workout_log_id, exercise_id, set_number)
///   workout_log_sets             → (workout_log_id, exercise_id, set_number)
///   nutrition_logs               → (user_id, date, meal_type)
///
/// The natural-key columns are guarded by partial UNIQUE indexes — if
/// the client ships a row whose natural-key columns are NULL/empty, two
/// failure modes are possible:
///   1. PostgREST 23502 (not_null_violation) on a NOT NULL column,
///      where the row is silently dropped (caught by outer try/catch).
///   2. The natural-key columns are nullable on cloud (future schema
///      regression) and PostgREST merges multiple unrelated rows onto
///      a single null-keyed cloud row — silent data loss.
///
/// Defence: every upsert site reads the natural-key columns into local
/// vars, validates them, and if any are null/empty:
///   - emits `ErrorTelemetry.logEvent('sync_skipped_null_natural_key', ...)`
///     so we can audit production occurrences via `client_errors`
///   - `continue`s the outer loop, preserving the source-row in Hive
///     for the next sync attempt (the underlying data is still safe).
///
/// This test source-greps each upsert site to assert the guard pattern
/// is present and emits the expected `sync_skipped_null_natural_key`
/// op_type. Pinned by the same `_sync_service_source.dart` facade used
/// by every other writer/reader contract in this folder.
///
/// closes-diagnose: 2026-05-15-sync-null-key-guard-9f4ab2
void main() {
  late String syncSrc;

  setUpAll(() {
    // Strip comments BEFORE windowing (per
    // feedback_source_grep_strip_comments_first.md + debugging skill
    // §2.18). Diagnose c9f2a7 (2026-06-01) added a ~28-line explanatory
    // comment block between the nutrition guard's `log['date']` read and
    // its upsert marker, pushing the guard outside the char window and
    // breaking this test even though the guard code was unchanged.
    // Stripping makes the window measure CODE distance, not prose, so
    // future comment churn can't re-break the contract. Stripping only
    // moves each guard CLOSER to its marker, so the other groups stay
    // green. The sync sources contain no `://` (verified), so the naive
    // line-comment strip can't eat a URL string.
    syncSrc = _stripComments(loadSyncServiceSource().readAsStringSync());
  });

  /// Return the slice of `syncSrc` that ends at the upsert call
  /// matching [marker] and reaches back [windowChars] characters.
  String windowBefore(String marker, {int windowChars = 800}) {
    final idx = syncSrc.indexOf(marker);
    expect(idx, greaterThan(0),
        reason: 'upsert marker must exist in concatenated sync source: '
            '$marker');
    final start = (idx - windowChars).clamp(0, syncSrc.length);
    return syncSrc.substring(start, idx);
  }

  /// The body of `_buildExlogPushBundle` (comment-stripped): from its
  /// signature to the push loop's signature that follows it.
  String bundleBody() {
    final start = syncSrc.indexOf('_buildExlogPushBundle(String userId');
    expect(start, greaterThan(0), reason: '_buildExlogPushBundle must exist');
    final end = syncSrc.indexOf('Future<void> _syncExerciseLogs(', start);
    expect(end, greaterThan(start),
        reason: '_syncExerciseLogs must follow _buildExlogPushBundle');
    return syncSrc.substring(start, end);
  }

  /// The push loop from its bundle call to the upsert [marker] after it.
  String pushSite(String marker) {
    final start =
        syncSrc.indexOf('final bundle = _buildExlogPushBundle(userId, key, log');
    expect(start, greaterThan(0), reason: 'the push loop must build a bundle');
    final end = syncSrc.indexOf(marker, start);
    expect(end, greaterThan(start),
        reason: 'the upsert $marker must follow the bundle call');
    return syncSrc.substring(start, end);
  }

  group('sync_skipped_null_natural_key guard — workout_logs', () {
    // day-swapper+sync-load Task 16: the payload moved into a named
    // `payload` variable (feeds a SyncSkipIndex fingerprint), so the upsert
    // call is now `.upsert(\n  payload,\n  onConflict: ...)` — a `{` no
    // longer immediately follows `upsert(`. Dropping the trailing `{`
    // handles the marker itself (windowBefore only uses it as a
    // look-BACKWARD anchor), same fix already applied to the
    // workout_log_exercises group below for the identical OI-204 shape.
    // windowChars widened from the 800 default: the guard now sits inside
    // an `if (index.aborted) break;`-guarded loop with the resolved
    // timestamp computed between the guard and the upsert — measured via a
    // scratch script (same technique as the groups below) at 1585 chars
    // (comment-stripped) from `log['date']` to the marker; 2000 leaves
    // ~400 chars margin.
    final marker =
        "from('workout_logs').upsert(";
    test('guard reads natural-key columns and skips on null/empty', () {
      final pre = windowBefore(marker, windowChars: 2000);
      // Reads `date` + `workout_name` (exercise_name is sourced from
      // workout_name in this projection).
      expect(pre.contains("log['date']"), isTrue,
          reason: 'workout_logs guard must read log[date]');
      expect(pre.contains("log['workout_name']"), isTrue,
          reason: 'workout_logs guard must read log[workout_name]');
      // Emits telemetry op_type.
      expect(pre.contains("'sync_skipped_null_natural_key'"), isTrue,
          reason: 'workout_logs guard must emit '
              "ErrorTelemetry.logEvent('sync_skipped_null_natural_key', ...)");
      // Skips via continue so the outer loop preserves the source row.
      expect(pre.contains('continue;'), isTrue,
          reason: 'workout_logs guard must `continue` past the upsert when '
              'the natural-key is null/empty');
    });
  });

  group(
      'sync_skipped_null_natural_key guard — workout_log_exercises (summary)',
      () {
    // OI-204: marker was "from('workout_log_exercises').upsert({" (trailing
    // literal '{') until the OI-204 restructure moved the summary payload
    // into a named `summaryPayload` variable — the upsert call is now
    // `.upsert(\n  summaryPayload,\n  onConflict: ...)`, so a `{` no longer
    // immediately follows `upsert(`. windowBefore only uses the marker as a
    // look-BACKWARD anchor (it never inspects what follows it), so dropping
    // the trailing '{' handles the marker itself.
    // windowChars ALSO widened: the guard code is unchanged, but it is no
    // longer close to the marker — the OI-204 restructure moved the ENTIRE
    // per-set resolution block (guards/clamps for workout_log_sets) plus the
    // new fingerprint-compute-and-skip-check block to run BEFORE the actual
    // network call, so ~5.1K chars (comment-stripped) of new/relocated code
    // now sits between this guard and the marker where ~0 used to. Measured
    // via a scratch script walking the same stripComments() this file uses;
    // 800 (the old default) is stale by 4x. 6000 leaves ~900 chars of margin.
    //
    // OI-246 (2026-09-29) — a SECOND `from('workout_log_exercises').upsert(`
    // call site was added earlier in the file (`_drainPendingExlogDeletes`'s
    // tombstone UPSERT, sync_workout.dart:196), sharing the bare marker
    // literal with the real per-row push at :495. `src.indexOf(marker)`
    // (used by windowBefore) matches the FIRST occurrence, so the marker
    // silently re-anchored onto the drain call — nowhere near this guard —
    // and this test went from PASS to FAIL for a reason entirely unrelated
    // to the guard itself. Disambiguated by extending the marker with a
    // trailing newline: the drain's call is `.upsert({` (inline map literal,
    // brace on the SAME line, no newline immediately after the open paren);
    // the real per-row call is `.upsert(\n  summaryPayload,` (named
    // variable, multi-line) — a stable structural difference between an
    // inline-map upsert and a named-variable upsert, not a fragile
    // indentation match. Verified this now matches ONLY the :495 occurrence
    // via a scratch grep before landing.
    final marker =
        "from('workout_log_exercises').upsert(\n";
    // OI-538 4e-i-b1 (B-pass seats A F3 / C F6): the guards live in
    // `_buildExlogPushBundle` (L1a-3) while this upsert lives in the push
    // loop, with the snapshot / tracker / follow-up code between them, so a
    // character window before the upsert had to keep growing and accepted
    // any text in that span. Repointed to structure: the guard is asserted
    // inside the bundle builder's own body, and the push call site is
    // asserted to skip a null bundle before this upsert.
    test('guard validates workout_log_id + exercise_id', () {
      final body = bundleBody();
      final guardAt = body.indexOf('table=workout_log_exercises');
      expect(guardAt, greaterThan(0),
          reason: 'the summary guard must sit inside _buildExlogPushBundle');
      final guard = body.substring(guardAt);
      expect(
        body.contains("'sync_skipped_null_natural_key'") &&
            guard.trimLeft().startsWith('table=workout_log_exercises') &&
            guard.indexOf('return null;') >= 0 &&
            guard.indexOf('return null;') < guard.indexOf('final rawReps'),
        isTrue,
        reason: 'workout_log_exercises summary guard must emit '
            "'sync_skipped_null_natural_key' and return null before the "
            'payload is built',
      );
      final site = pushSite(marker);
      expect(site.contains('if (bundle == null) continue;'), isTrue,
          reason: 'the push loop must skip a null bundle before the upsert');
    });
  });

  group('sync_skipped_null_natural_key guard — workout_log_sets (per-set)',
      () {
    final marker =
        "from('workout_log_sets')";
    test('guard validates workout_log_id + exercise_id + set_number', () {
      // OI-538 4e-i-b1 (B-pass seats A F3 / C F6): repointed from a
      // character window to the bundle builder's body (see the group above).
      final body = bundleBody();
      expect(
        body.contains('table=workout_log_sets') &&
            body.contains("'sync_skipped_null_natural_key'"),
        isTrue,
        reason: 'workout_log_sets per-set guard must emit '
            "'sync_skipped_null_natural_key' inside _buildExlogPushBundle",
      );
      // Per-set rows already skip when setNum is null; the explicit
      // telemetry on the set_number_null path makes it auditable.
      final nullSet = body.indexOf('set_number_null=true');
      expect(nullSet, greaterThan(0),
          reason: 'workout_log_sets guard must telemetry-flag '
              'set_number_null=true when individual per-set rows are '
              'dropped for a missing set_number');
      expect(body.indexOf('continue;', nullSet), greaterThan(nullSet),
          reason: 'a set with no set_number must be skipped (continue)');
      final site = pushSite(marker);
      expect(site.contains('final pendingSetRows = bundle.sets;'), isTrue,
          reason: 'the per-set upsert must send the bundle\'s guarded rows');
    });
  });

  group('sync_skipped_null_natural_key guard — nutrition_logs', () {
    final marker = 'from("nutrition_logs").upsert(';
    test('guard reads date + meal_type and skips on null/empty', () {
      // Wider window than the 800 default: even with comments stripped,
      // the guard's `log['date']` read sits ~1.5K chars above the marker
      // because the c9f2a7 `parentPayload` map is legitimately long code.
      // OI-204 widened further (Task 3): the fingerprint-compute-and-
      // skip-check block (slotId + nlogFp + the try/catch around
      // nlogPayloadFingerprint/nlogShouldSkipUpsert) now sits BETWEEN the
      // parentPayload literal and the nutrition_logs upsert call — ~2.7K
      // chars (comment-stripped) measured via the same scratch-script
      // technique the workout_log_exercises/workout_log_sets groups above
      // already document (marker idx 118088, log['date'] idx 115352 ->
      // distance 2736). 2000 was already stale; 3500 leaves ~750 chars
      // margin.
      final pre = windowBefore(marker, windowChars: 3500);
      expect(pre.contains("log['date']"), isTrue,
          reason: 'nutrition_logs guard must read log[date]');
      expect(pre.contains("log['meal_type']"), isTrue,
          reason: 'nutrition_logs guard must read log[meal_type]');
      expect(pre.contains("'sync_skipped_null_natural_key'"), isTrue,
          reason: 'nutrition_logs guard must emit '
              "ErrorTelemetry.logEvent('sync_skipped_null_natural_key', ...)");
      expect(pre.contains('continue;'), isTrue,
          reason: 'nutrition_logs guard must `continue` on null key');
    });
  });

  group('telemetry op_type appears 4+ times in the sync layer', () {
    test('op_type construction count', () {
      // syncSrc is comment-stripped in setUpAll, so this counts only the
      // real `ErrorTelemetry.logEvent('sync_skipped_null_natural_key', …)`
      // CODE sites (4 guards + the per-set extra = 5), never a comment.
      final occurrences = "'sync_skipped_null_natural_key'"
          .allMatches(syncSrc)
          .length;
      // 4 upsert sites × 1 guard each = 4 baseline. The per-set helper
      // emits the op_type twice (parent-key empty path + per-row
      // set_number_null path) so 5 is the realistic minimum.
      expect(occurrences, greaterThanOrEqualTo(4),
          reason: 'expected at least 4 occurrences of '
              "'sync_skipped_null_natural_key' (one per guard site) — found "
              '$occurrences');
    });
  });
}

/// Strips `/* … */` block comments and `// …` line comments so the
/// window assertions measure CODE distance, not explanatory prose.
/// Canonical form, matching `no_top_level_duration_seconds_reads_test.dart`
/// (feedback_source_grep_strip_comments_first.md). Safe for the sync
/// sources because none contain `://` (no URL string the naive line-strip
/// could truncate).
String _stripComments(String src) {
  final block = RegExp(r'/\*[\s\S]*?\*/');
  var out = src.replaceAll(block, '');
  final line = RegExp(r'//.*');
  out = out.replaceAll(line, '');
  return out;
}
