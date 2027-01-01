part of '../sync_service.dart';

/// Mirrors the two hardcoded, non-model apology strings exported from
/// `supabase/functions/_shared/tool-loop.ts`
/// (`HARD_FAILURE_APOLOGY_GEMINI_CALL_FAILED` /
/// `HARD_FAILURE_APOLOGY_ROUNDS_EXHAUSTED`). `ai-proxy`'s reservation-resolve
/// UPDATE persists `ai_response` to the cloud `ai_coach_interactions` row
/// UNCONDITIONALLY — there is no cloud column carrying `hadHardFailure` — so
/// a cold restore of this exact row on another device has no flag to read
/// (plan-review round 1 finding, APK +43 obs 2, diagnose a1c6b9).
/// `_restoreCoachInteractions` below recognizes a restored hard-failure turn
/// by its exact text instead. Parity with the server strings is pinned by
/// test/contracts/hard_failure_apology_texts_parity_test.dart.
const Set<String> kKnownHardFailureApologyTexts = {
  'I had trouble reaching the model. Try again in a moment.',
  "Recruit — I had trouble pinning that down. Try asking again with a bit "
      "more specificity. If you want today's workout or your current plan, "
      "ask plainly: \"what's my workout today\" or \"what's my plan\" — I'll "
      "read the manifest directly.",
};

/// True when [aiResponse] is (trimmed) byte-identical to one of the known
/// hard-failure apology texts above. Pure — no Hive/network reads — so it is
/// directly mutation-testable; the only I/O-touching call site
/// (`_restoreCoachInteractions`) is pinned structurally instead, mirroring
/// the existing `restore_keys_deterministic_test.dart` source-grep pattern.
bool isKnownHardFailureApologyText(String? aiResponse) {
  return kKnownHardFailureApologyTexts.contains((aiResponse ?? '').trim());
}

/// Mirrors `supabase/functions/ai-proxy/index.ts`'s
/// `MODEL_USED_LOOP_THREW_SENTINEL` — set when `runToolLoop` itself THROWS
/// (a genuine crash calling the tool loop), a THIRD, structurally distinct
/// failure-text case from the two apology texts above: that catch block
/// never runs the normal reservation-resolve path at all, so `ai_response`
/// is a different literal ("[failed] runToolLoop threw") not in
/// [kKnownHardFailureApologyTexts]. Plan-review round 2 finding, same
/// diagnose (a1c6b9) — the original restore-path defense covered only the
/// known-apology-TEXT case and missed this one.
const String kModelUsedLoopThrewSentinel = 'failed';

/// What the server puts in place of a model's name when it answered in words
/// but asked no model: a limit, a photo that needs PRO, the end of the free AI.
bool isRefusedAnswer(String? modelUsed) =>
    modelUsed == 'gated' || modelUsed == 'paywall';

/// True when a restored row (identified by [aiResponse] and [modelUsed])
/// should be excluded from history replay: either it matches a known
/// apology text, OR its `model_used` carries the loop-threw sentinel, OR it
/// is a refusal ([isRefusedAnswer]), which the coach never said. All
/// signals are pure/text-based because the cloud table carries no
/// `hadHardFailure` column for either failure shape.
bool isRestoredHardFailureRow({
  required String? aiResponse,
  required String? modelUsed,
}) {
  return isKnownHardFailureApologyText(aiResponse) ||
      modelUsed == kModelUsedLoopThrewSentinel ||
      isRefusedAnswer(modelUsed);
}

/// True when a cloud `ai_coach_interactions.user_message` is a media/photo
/// turn's placeholder text — `ai-media-proxy/index.ts` writes
/// `'[Photo: ${media_type}] ...'` for every image/video-analysis insert
/// (paywall-exhausted, video-paywall, AND the successful PRO analysis, whose
/// `channel` is `'app'` — indistinguishable by channel from a normal chat
/// turn). The client's own local write is `'[Photo] ...'`
/// (`ai_coach_provider.dart:654`), pushed only when the server wrote no row of
/// the turn (a photo refused because the free AI has ended). OI-245: the cloud table carries NO
/// `mode` column (same gap [isRestoredHardFailureRow] documents for the
/// hard-failure case), so `_restoreCoachInteractions` used to hardcode every
/// restored row's `mode` to `'quick'` — a restored photo turn then passed
/// `CoachInteractionRepository.recentHistoryExchanges`'s `mode == 'media'`
/// exclusion and was replayed into Gemini context as plain text. This text
/// match lets restore recover the real mode. Pure — mutation-testable.
bool isRestoredMediaRow(String? userMessage) {
  final m = userMessage ?? '';
  return m.startsWith('[Photo') || m.startsWith('[Video');
}

/// Derives an ISO-8601 UTC timestamp from a `coach_<ms>` Hive key (spec
/// §5.12 fallback order: recorded value -> derive from a *_ms sibling or the
/// Hive key -> omit). `coach_interaction_repository.dart:70-77` mints every
/// key as `coach_<millisecondsSinceEpoch>`, so the key itself IS the
/// creation timestamp for a locally-written row. Returns null when the key
/// carries no parseable millisecond suffix, so the caller OMITS the field
/// rather than sending "now" — matching the existing "absence beats null on
/// the wire" convention (sync_workout.dart:613-614).
String? _coachCreatedAtFromKey(String key) {
  if (!key.startsWith('coach_')) return null;
  final ms = int.tryParse(key.substring('coach_'.length));
  if (ms == null) return null;
  final at = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  // A year beyond 9999 prints as `+010000-...`, which the wire refuses.
  if (at.year > 9999) return null;
  return at.toIso8601String();
}

// ── OI-503: one coach turn = one local row (the shared turn key) ─────────
//
// Plan docs/plans/2026-11-13-coach-chat-time-dup.md section 4 (C4, C5),
// migration 178, diagnose d4a7c9. The phone sends its Hive key of a turn
// (`coach_<ms>`) as `client_key`; ai-proxy / ai-media-proxy store it on the
// cloud row. The restore writes that row back AT the key, so the sending
// phone's row and the cloud row are one row, and another device gets the same
// key. Pure rules here; the I/O is in [SyncServiceCoach].

/// configBox kill switch: `true` restores coach rows with the pre-OI-503 loop
/// (kept verbatim). It gates the RESTORE only; key emission and the push's key
/// lookup stay on (both harmless: a key nobody reads changes nothing, and the
/// lookup falls back on a throw).
const String kDisableCoachClientKeyRestore = 'disable_coach_client_key_restore';

/// A coach chat row key. Only keys of this shape are ever targeted, deleted or
/// compared by the restore: `coach_memory` and other singletons share the box.
final RegExp kCoachRowKeyPattern = RegExp(r'^coach_[0-9]+$');

/// The key shape the server's CHECK (`ai_coach_interactions_client_key_format`)
/// and `_shared/client_key.ts` accept. A `coach_<hex>` key (a restored row with
/// an unparseable `created_at`) is never sent: the CHECK would refuse the upsert
/// on every pass.
final RegExp kCoachClientKeyPattern = RegExp(r'^coach_[0-9]{10,16}$');

// ── OI-505 (a): the push's late link is anchored to the TURN, not to now ──
//
// Plan docs/plans/2026-11-13-coach-late-link-timeout-retry.md fix 1, diagnose
// b7e1f3. The text lookup below looked for a server row of the same words
// created in the last 5 minutes BEFORE NOW; a turn linked later than that (a
// tab closed right after sending, a long outage) found nothing and was
// uploaded again as a second, keyed `in_app_orphan` row. Step 1 anchors the
// window to the turn's own instant (read from its key) instead; step 2 is the
// old query, the same request for a text of up to 500 characters (a longer one:
// OI-755), so nothing the old window caught is lost (a phone clock skewed by
// minutes, a turn the server received late).

/// configBox kill switch: `true` skips step 1 (the old window only).
const String kDisableCoachTurnTimeWindow = 'disable_coach_turn_time_window';

/// Step 1's window around the turn instant `T`: `[T - 5 min, T + 10 min]`.
/// The upper bound stays small so a LATER unrelated row with the same words
/// (the same meal typed the next morning, a cross-channel row 30 min on) is
/// never stamped onto a turn that has no server row of its own.
const Duration kCoachTurnWindowBefore = Duration(minutes: 5);
const Duration kCoachTurnWindowAfter = Duration(minutes: 10);

/// Rows read by step 1; the nearest to `T` wins, so a window with several
/// same-text rows cannot cut the right one off.
const int kCoachTurnWindowLimit = 10;

/// The most of a turn's text a look-up puts into the address of its request:
/// 5,000 Hindi characters would make an address of 45,000. A longer text asks
/// for the rows that BEGIN with this much of it and is compared on the phone
/// ([_coachRowsByText], OI-755).
const int kCoachLookupTextMax = 500;

/// [text] as the beginning of a `LIKE` pattern: `%`, `_` and the escape sign
/// itself stand for themselves. (PostgREST also reads `*` as `%`: then more
/// rows come back, and the comparison on the phone drops them.)
String coachLikePrefix(String text) =>
    '${cutText(text, kCoachLookupTextMax).replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%';

/// The turn's own instant from its `coach_<ms>` key, or null when the key is
/// not a valid client key or its milliseconds are outside DateTime's range
/// (a 16-digit key can be). A null sends the row to step 2.
DateTime? coachTurnInstantFromKey(String key) {
  if (!kCoachClientKeyPattern.hasMatch(key)) return null;
  final ms = int.tryParse(key.substring('coach_'.length));
  if (ms == null) return null;
  try {
    final at = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    // A year beyond 9999 prints as `+010000-...`, which the wire refuses.
    return at.year > 9999 ? null : at;
  } on Object {
    return null;
  }
}

/// The candidate whose `created_at` is nearest to [turn]. Rows with no
/// parseable `created_at`, and rows whose id is in [excludeIds] (already
/// stamped onto ANOTHER local turn), are skipped. Ties keep the earlier row.
/// Pure: the push test and the plan's L11 pin it.
Map<String, dynamic>? nearestRowToInstant(
  List rows,
  DateTime turn, {
  Set<String> excludeIds = const <String>{},
}) {
  Map<String, dynamic>? best;
  int? bestGap;
  for (final raw in rows) {
    if (raw is! Map) continue;
    final row = Map<String, dynamic>.from(raw);
    final id = row['id'];
    if (id is! String || id.isEmpty || excludeIds.contains(id)) continue;
    final created = DateTime.tryParse('${row['created_at']}');
    if (created == null) continue;
    final gap =
        created.millisecondsSinceEpoch - turn.millisecondsSinceEpoch;
    final abs = gap < 0 ? -gap : gap;
    if (bestGap == null || abs < bestGap) {
      best = row;
      bestGap = abs;
    }
  }
  return best;
}

final RegExp _coachMediaTag = RegExp(r'^\[(?:Photo(?::[^\]]*)?|Video)\]\s*');

/// The turn's text with the media tag removed, so the phone's `[Photo] cap`
/// and the server's `[Photo: image] cap` / `[Video] cap` compare equal. Cleaned
/// ([pgSafeText]): a turn an older app kept with a character the database
/// refuses is the turn whose clean text went up (OI-751).
String coachTurnText(String? userMessage) => pgSafeText(userMessage ?? '')
    .trim()
    .replaceFirst(_coachMediaTag, '')
    .trim();

/// A cloud row that carries a real reply: non-empty, not the `pending`
/// reservation, not a hard failure (an apology text or the loop-threw marker).
bool isCompleteCloudCoachRow(Map row) {
  final reply = (row['ai_response'] as String? ?? '').trim();
  final model = row['model_used'] as String?;
  return reply.isNotEmpty &&
      model != 'pending' &&
      // A refusal is all the answer this turn gets.
      (isRefusedAnswer(model) ||
          !isRestoredHardFailureRow(
            aiResponse: row['ai_response'] as String?,
            modelUsed: model,
          ));
}

/// A local row still waiting for (or missing) its reply.
bool isIncompleteLocalCoachRow(Map local) =>
    local['failed'] == true ||
    local['pending'] == true ||
    (local['ai_response'] as String? ?? '').trim().isEmpty;

DateTime? _coachRowInstant(Map row, [String? key]) {
  final parsed = DateTime.tryParse(row['created_at'] as String? ?? '');
  if (parsed != null) return parsed;
  if (key == null) return null;
  final ms = int.tryParse(key.startsWith('coach_') ? key.substring(6) : '');
  return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}

/// One cloud row per key: a complete row over an incomplete one, then the
/// latest `created_at`; on a tie the later row in [rows] (the fetch order).
Map<String, dynamic> pickKeyedCloudCoachRow(List<Map<String, dynamic>> rows) {
  var best = rows.first;
  for (final r in rows.skip(1)) {
    final rc = isCompleteCloudCoachRow(r), bc = isCompleteCloudCoachRow(best);
    if (rc != bc) {
      if (rc) best = r;
      continue;
    }
    final ri = _coachRowInstant(r), bi = _coachRowInstant(best);
    if (bi == null || (ri != null && !ri.isBefore(bi))) best = r;
  }
  return best;
}

/// Round 4 F1: a `failed` local row the user has already re-sent: a newer local
/// row with the same turn text, not failed, within 60 s after it. Filling the
/// failed row from the cloud would show that exchange twice.
bool isResentFailedCoachRow(Map<dynamic, dynamic> box, String key, Map local) {
  if (local['failed'] != true) return false;
  final at = _coachRowInstant(local, key);
  if (at == null) return false;
  final text = coachTurnText(local['user_message'] as String?);
  for (final k in box.keys) {
    if (k is! String || k == key || !kCoachRowKeyPattern.hasMatch(k)) continue;
    final other = box[k];
    if (other is! Map || other['failed'] == true) continue;
    if (coachTurnText(other['user_message'] as String?) != text) continue;
    final oat = _coachRowInstant(other, k);
    if (oat == null) continue;
    final d = oat.difference(at);
    if (d > Duration.zero && d <= const Duration(seconds: 60)) return true;
  }
  return false;
}

/// The local row a cloud row restores to (the same fields the pre-OI-503
/// loop writes), with `id` = the cloud uuid.
Map<String, dynamic> coachRowFromCloud(Map<String, dynamic> map) => {
      'id': map['id'],
      'user_message': map['user_message'] ?? '',
      'ai_response': map['ai_response'] ?? '',
      'model_used': map['model_used'] ?? 'unknown',
      'mode': isRestoredMediaRow(map['user_message'] as String?)
          ? 'media'
          : 'quick',
      'is_user_message': true,
      'created_at': map['created_at'],
      'channel': map['channel'],
      'source': 'cloud_restore',
      'had_hard_failure': isRestoredHardFailureRow(
        aiResponse: map['ai_response'] as String?,
        modelUsed: map['model_used'] as String?,
      ),
      // OI-663: the link to the reply's cards and each card's recorded
      // outcome, read from the cloud row's tool calls (empty for a row that
      // names no card, and under the kill switch).
      ...coachRestoredCardLink(map['tool_calls']),
      if (map['was_helpful'] is bool) 'helpful': map['was_helpful'],
    };

/// The user's mark on an answer that this phone holds: its own word, taken away
/// or not, always wins over the cloud's, so no order of sends and reads can undo
/// a tap. Empty when it holds none.
Map<String, dynamic> coachOwnMark(Map local) => {
      for (final k in const ['helpful', 'helpful_owed'])
        if (local.containsKey(k)) k: local[k],
    };

/// The passes of [SyncServiceCoach.pushCoachHelpful], one after the other.
Future<void> _helpfulTail = Future<void>.value();

/// The unkeyed restore key of a cloud row (the pre-OI-503 derivation).
String coachUnkeyedRestoreKey(Map<String, dynamic> map) {
  final ts = DateTime.tryParse(map['created_at'] as String? ?? '')
          ?.millisecondsSinceEpoch ??
      0;
  final id = map['id'] as String? ?? '';
  return ts > 0
      ? 'coach_$ts'
      : 'coach_${id.hashCode.toUnsigned(32).toRadixString(16)}';
}

/// Sync + restore for AI coach surfaces: coach_memory (induction state +
/// coach_notes) and ai_coach_interactions (chat history). See CLAUDE.md
/// §11 for the AI architecture context.
extension SyncServiceCoach on SyncService {
  /// Upserts coach_memory induction columns to Supabase.
  /// Only non-null Hive fields are included — preserves partial induction
  /// state without overwriting cloud columns with null when the user hasn't
  /// yet completed the muster. Uses migration 042 columns.
  /// Fire-and-forget per docs/architecture/sync.md.
  Future<void> syncCoachMemoryNow(String userId) async {
    try {
      final coach = _hive.coachBox;
      final payload = <String, dynamic>{
        'user_id': userId,
      };
      // Helper: only include when non-null — preserves partial induction state.
      void putIfPresent(String key) {
        final v = coach.get(key);
        if (v != null) payload[key] = v;
      }
      putIfPresent('committed_at');
      final ltcdr = coach.get('committed_to_lt_cdr');
      if (ltcdr is bool) payload['committed_to_lt_cdr'] = ltcdr;
      putIfPresent('induction_completed_at');
      putIfPresent('why_now');
      putIfPresent('definition_of_winning');
      putIfPresent('known_injuries');
      putIfPresent('typical_wake_time');
      putIfPresent('preferred_workout_time');
      putIfPresent('body_part_priorities');

      // audit-2026-05-16 F3-1.1 — Hive `coaching_notes` <-> cloud `coach_notes`
      // name mismatch caused this column to be 100% NULL across all users (4/4).
      // Upward sync never projected it; AI memory was lost on every reinstall.
      // Hive key preserved as `coaching_notes` for back-compat with consumers
      // (`coachBox.get('coaching_notes')`); the cloud column is `coach_notes`.
      final notes = coach.get('coaching_notes');
      if (notes != null) payload['coach_notes'] = notes;

      await _supabase.client
          .from('coach_memory')
          .upsert(payload, onConflict: 'user_id')
          .select()
          .single();
    } catch (e, st) {
      debugPrint('[SyncService.syncCoachMemoryNow] coach_memory upsert failed: $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_put_if_present', skipServerPost: true));
      unawaited(_reportSyncFailure(
        opType: 'upsert_coach_memory_induction',
        error: e,
      ));
    }
  }

  /// Pushes AI coach interactions to Supabase for analytics + history.
  ///
  /// Audit 2026-05-12 P2-B — pre-fix this was a hot double-write path. The
  /// `ai-proxy` Edge Function ALREADY writes an authoritative
  /// `ai_coach_interactions` row server-side at every chat turn (channel =
  /// 'app'). Then this method walked the Hive coachBox and re-upserted each
  /// entry with `channel: 'in_app'`, producing 81 phantom-duplicate rows
  /// vs. 22 legitimate 'app' rows in the live table (79% noise).
  /// Interaction-volume analytics were inflated 4× by this double-write.
  ///
  /// New behaviour: skip the upsert by default. The 'app' rows from
  /// ai-proxy ARE the source of truth. If `entry['id']` is non-null AND
  /// shaped like a UUID, the server already received this turn, so we have
  /// nothing to add. The pre-fix path only existed to catch "edge-case
  /// local-only entries" — those were always rare and the cost (4× row
  /// inflation) wasn't worth the catch.
  Future<void> _syncCoachInteractions(String userId) async {
    // OI-663: the retry leg of a card outcome the tap's own push lost
    // (offline, a timeout). Never throws. Bounded: the record is cosmetic and
    // must not hold the chat sync behind a call that does not answer (the
    // pass itself keeps running and is single flight).
    await pushCoachCardOutcomes(userId)
        .timeout(const Duration(seconds: 5), onTimeout: () {});
    final coachBox = _hive.coachBox;
    // OI-505: cloud ids already stamped onto a local turn, by id -> its key, so
    // step 1 never stamps one server row onto two turns.
    final stampedIds = <String, String>{};
    for (final k in coachBox.keys) {
      if (k is! String || !k.startsWith('coach_')) continue;
      final v = coachBox.get(k);
      // A restored copy (`source: cloud_restore`, id = the cloud id) is a COPY
      // of a server row, not a turn that can compete for one: counting it
      // would bar the very row it copies from the unlinked local turn that
      // owns it (B-pass A-F1, restore-then-push order).
      if (v is Map && v['source'] == 'cloud_restore') continue;
      final stamped = v is Map ? v['id'] : null;
      if (stamped is String && SyncService._looksLikeUuid(stamped)) {
        stampedIds[stamped] = k;
      }
    }
    for (final key in coachBox.keys) {
      if (key is! String || !key.startsWith('coach_')) continue;
      final raw = coachBox.get(key);
      if (raw is! Map) continue;
      final entry = Map<String, dynamic>.from(raw);
      // Unit 1 (coach-completion-tap-card) — kind-tagged LOCAL-ONLY action
      // rows (the 'completion_prompt' card) are NOT ai_coach_interactions and
      // must NEVER be pushed to the cloud table — they carry no
      // user_message / ai_response and would corrupt interaction analytics.
      // (They're already keyed `completion_prompt_<date>`, not `coach_*`, so
      // the prefix guard above skips them; this is the belt-and-braces
      // semantic guard in case a future writer changes the key shape.)
      if (entry['kind'] != null) continue;
      // OI-503 (round 5 P2-a): a row restored from the cloud is already there.
      // Pushing it once it is older than the 5-minute text window created the
      // `in_app_orphan` echoes; with a key it would create KEYED echoes.
      if (entry['source'] == 'cloud_restore') continue;
      // OI-503 (round 3 F8): a live send's server row may not exist yet.
      if (CoachInteractionRepository.isInFlight(key)) continue;

      try {
        final rawId = entry['id'];
        // Audit 2026-05-12 P2-B — server already wrote the authoritative
        // row when id is a real UUID (ai-proxy emits one on every turn).
        // Skip the duplicate 'in_app' write.
        if (rawId is String && SyncService._looksLikeUuid(rawId)) {
          continue;
        }

        // audit-2026-05-16 F6-4 — cross-channel dedup. Pre-fix the orphan
        // path silently produced paired duplicate rows whenever a user
        // pasted the same meal text into both the AI Coach chat (Hive
        // `coach_<ms>` entry → orphan upsert) and the Nutrition AI Text
        // tab (server-side `food_text_analysis` placeholder insert from
        // ai-proxy) within 60-90 seconds of each other. The server-side
        // 60s dedup gate at ai-proxy/index.ts:222-254 only catches
        // intra-channel duplicates — it can't see the client orphan path.
        //
        // Live audit found 8 such cross-channel pairs spanning
        // 2026-05-11 → 2026-05-15 (every one was a meal-log text the
        // founder typed twice during testing). Class fix: before the
        // orphan upsert, SELECT for ANY existing row from this user with
        // the same user_message within the last 5 minutes. If hit, skip
        // the orphan write — the server-side row IS the source of truth
        // for that turn regardless of channel.
        // OI-503 (C4): the server row of this turn carries the phone's key.
        // Look it up FIRST; no hit falls through to the text lookup below
        // (older rows carry no key). A throw (a database without the column)
        // also falls through, and the orphan then goes up without the key.
        final sendKey = kCoachClientKeyPattern.hasMatch(key);
        var keyLookupFailed = false;
        if (sendKey) {
          try {
            final keyed = await _supabase.client
                .from('ai_coach_interactions')
                .select('id')
                .eq('user_id', userId)
                .eq('client_key', key)
                .limit(1)
                .maybeSingle();
            final keyedId = keyed?['id'] as String?;
            if (keyedId != null && keyedId.isNotEmpty) {
              await _stampCoachCloudId(key, keyedId);
              stampedIds[keyedId] = key;
              continue;
            }
          } catch (e, st) {
            keyLookupFailed = true;
            debugPrint('[SyncService._syncCoachInteractions] key lookup: $e');
            // Local telemetry only: a database without the column would fail
            // this lookup for every row on every pass.
            unawaited(ErrorTelemetry.recordNonFatal(e, st,
                reason: 'coach_client_key_lookup_failed', skipServerPost: true));
          }
        }

        // Cleaned here as well as at the send below: a turn kept by an app
        // from before OI-751 may hold a character the database refuses, in the
        // look-up too. No key is made of this text.
        final userMsg =
            pgSafeText(entry['user_message'] as String? ?? '').trim();
        if (userMsg.isNotEmpty) {
          // OI-505 step 1: a server row of this turn anchored to the turn's
          // own instant (see the header above [kDisableCoachTurnTimeWindow]).
          // No hit, an unparseable key or the kill switch: step 2 below, the
          // pre-OI-505 lookup, runs unchanged.
          Map<String, dynamic>? windowRow;
          try {
            windowRow = await _lookupCoachTurnWindowRow(
              userId,
              key,
              userMsg,
              keyLookupFailed: keyLookupFailed,
              stampedIds: stampedIds,
            );
          } catch (e, st) {
            // A failed step 1 must not skip step 2 and the upload (B-pass
            // A-F2): fall through to the pre-OI-505 lookup.
            unawaited(ErrorTelemetry.recordNonFatal(e, st,
                reason: 'coach_turn_window_lookup_failed',
                skipServerPost: true));
          }
          final windowId = windowRow?['id'] as String?;
          if (windowId != null && windowId.isNotEmpty) {
            await _stampCoachCloudId(key, windowId);
            stampedIds[windowId] = key;
            continue;
          }
          final cutoff =
              DateTime.now().toUtc().subtract(const Duration(minutes: 5));
          final hits = await _coachRowsByText(
            userId,
            userMsg,
            // OI-503 B-pass A-F1: read the hit's key too, when the
            // column is known to exist (a failed key lookup means it may
            // not, and naming it would fail this lookup as well).
            sendKey && !keyLookupFailed
                ? 'id, channel, created_at, client_key'
                : 'id, channel, created_at',
            (query) => query.gte('created_at', cutoff.toIso8601String()),
            limit: 1,
            oldestFirst: false,
          );
          // OI-503 B-pass A-F1: a text hit that carries ANOTHER turn's key
          // is that turn, not this one (the same words re-sent: a failed K1,
          // then K2 succeeded). Stamping its id here would mark K1 synced
          // under K2's cloud id; K1 goes up as its own (keyed) orphan instead.
          final own = hits.where((hit) {
            final hitKey = hit['client_key'];
            return !(hitKey is String && hitKey != key);
          });
          // Of several (a long text) the first that no other local turn holds.
          final existing = own
                  .where((hit) =>
                      (stampedIds[hit['id']] ?? key) == key)
                  .firstOrNull ??
              own.firstOrNull;
          if (existing != null) {
            // Server already has a row for this turn (any channel) — drop
            // the orphan write. Stamp the Hive entry with the cloud id
            // so future cold restores collapse cleanly on the
            // `coach_<ts>` derivation path in _restoreCoachInteractions.
            final cloudId = existing['id'] as String?;
            if (cloudId != null && cloudId.isNotEmpty) {
              await _stampCoachCloudId(key, cloudId);
              stampedIds[cloudId] = key;
            }
            continue;
          }
        }

        // True local-only entry (no server-side match within 5 min).
        // Persist with a deterministic v5 UUID under the orphan channel
        // so server-side analytics can isolate this fallback path if it
        // becomes surprisingly hot.
        final cloudId = SyncService._deterministicId('coach|$userId|$key');
        final createdAt =
            entry['created_at'] as String? ?? _coachCreatedAtFromKey(key);
        final payload = <String, dynamic>{
          'id': cloudId,
          'user_id': userId,
          'channel': 'in_app_orphan',
          'user_message': entry['user_message'] ?? '',
          'ai_response': entry['ai_response'] ?? '',
          'model_used': entry['model_used'] ?? 'unknown',
          // Merge note (origin/main a2b, 2026-09-28): main changed the old
          // `now()` fallback here to UTC; this branch removed the `now()`
          // fallback entirely (G2 gate) and derives the time from the Hive key
          // as UTC (`_coachCreatedAtFromKey`), which already covers it.
          if (createdAt != null) 'created_at': createdAt,
          // OI-503: keyed, so a later restore writes it back at this key.
          if (sendKey && !keyLookupFailed) 'client_key': key,
        };
        await _supabase.client
            .from('ai_coach_interactions')
            .upsert(pgSafeRow(payload), onConflict: 'id');
        // OI-204 write-amplification fix (day-swapper + sync-load Task 19):
        // stamp the cloud id back into the Hive row, exactly like the
        // dedup-hit branch above (:186-191). Without this, `entry['id']`
        // never becomes a real UUID, so the rawId guard at :148-150 never
        // catches the row and it re-upserts on every single sync pass.
        await _stampCoachCloudId(key, cloudId);
      } catch (e, st) {
        debugPrint('[SyncService._syncCoachInteractions] $e');
        // audit-2026-05-11 H-42 — telemetry pair.
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'sync_service_for_27', skipServerPost: true));
        try {
          await _reportSyncFailure(opType: 'upsert_coach_interaction', error: e);
        } catch (_) {}
      }
    }
    // The marks on answers, now that their rows are up. Not waited for.
    unawaited(pushCoachHelpful(userId: userId));
  }

  /// Sends the marks on answers that wait in their rows (`helpful_owed`). Never
  /// throws, never marks a sweep owed. From the tap, from the coach sync when
  /// its rows have gone up, and at sign-out ([fromSignOut]: only reads the box).
  Future<void> pushCoachHelpful({String? userId, bool fromSignOut = false}) {
    Future<void> pass() =>
        _pushCoachHelpfulPass(userId, fromSignOut: fromSignOut);
    if (fromSignOut) return pass();
    // One after the other, so an older value does not land behind a newer one.
    return _helpfulTail = _helpfulTail.then((_) => pass());
  }

  Future<void> _pushCoachHelpfulPass(String? userId,
      {required bool fromSignOut}) async {
    // A dead call must not hold the next pass.
    const limit = Duration(seconds: 20);
    try {
      final box = _hive.coachBox;
      Object? owedBy(Object? key) =>
          key is String && kCoachRowKeyPattern.hasMatch(key)
              ? switch (box.get(key)) { final Map row => row['helpful_owed'], _ => null }
              : null;
      final waiting = [
        for (final key in box.keys)
          if (owedBy(key) is String) key as String,
      ];
      if (waiting.isEmpty) return;
      final user = userId ?? await _ensureSessionOpen().timeout(limit);
      if (user == null) return;
      for (final key in waiting) {
        if (ownerChangedSince(user)) return;
        final row = box.get(key);
        final owed = row is Map ? row['helpful_owed'] : null;
        if (row is! Map || owed is! String) continue;
        // Changed on the way: another `helpful_owed` stands there, still to send.
        Future<void> settled() async {
          final now = box.get(key);
          if (now is Map && now['helpful_owed'] == owed) {
            await box.put(
                key, Map<String, dynamic>.from(now)..remove('helpful_owed'));
          }
        }

        final since = DateTime.tryParse(owed);
        if (!fromSignOut &&
            (since == null ||
                since.isBefore(
                    DateTime.now().subtract(const Duration(days: 7))))) {
          await settled(); // given up; the thumb stays on this phone
          continue;
        }
        final id = row['id'];
        final byId = id is String && SyncService._looksLikeUuid(id);
        // A fresh answer has no cloud id until a sweep; its server row carries
        // the phone's key from the start (OI-503).
        if (!byId && !kCoachClientKeyPattern.hasMatch(key)) continue;
        final List<Map<String, dynamic>> hit;
        try {
          hit = await _supabase.client
              .from('ai_coach_interactions')
              .update({'was_helpful': row['helpful']})
              .eq('user_id', user)
              .eq(byId ? 'id' : 'client_key', byId ? id : key)
              .select('id')
              .timeout(limit);
        } on PostgrestException catch (e, st) {
          // Anything but a refusal of this one row ends the pass.
          if (!isCardOutcomeRefusal(e.code)) rethrow;
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'coach_helpful_refused', skipServerPost: true));
          continue;
        }
        if (fromSignOut) continue;
        if (ownerChangedSince(user)) return;
        // Nothing: no row there yet (sent offline), or the value stood there
        // already (an equal update is dropped and answers nothing). Each sweep
        // asks again until the 7 days are over.
        if (hit.isNotEmpty) await settled();
      }
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'coach_helpful_push_failed', skipServerPost: true));
    }
  }

  /// OI-505 step 1: the server row of this turn, found by the turn's own
  /// instant. Null when the kill switch is on, the key carries no valid
  /// instant, or no candidate exists (the caller then runs the old lookup).
  ///
  /// Candidates: same user, same text ([_coachRowsByText], as the old
  /// lookup), `created_at` in `[T - 5 min, T + 10 min]`, and, unless the key
  /// lookup failed (the column may not exist), no `client_key` at all: a row
  /// of another turn's key is never this turn, and this turn's own key was
  /// already looked up exactly. The row NEAREST to `T` that is not already
  /// stamped onto another local turn wins.
  Future<Map<String, dynamic>?> _lookupCoachTurnWindowRow(
    String userId,
    String key,
    String userMsg, {
    required bool keyLookupFailed,
    required Map<String, String> stampedIds,
  }) async {
    if (_hive.configBox.get(kDisableCoachTurnTimeWindow) == true) return null;
    final turn = coachTurnInstantFromKey(key);
    if (turn == null) return null;
    final rows = await _coachRowsByText(
      userId,
      userMsg,
      'id, created_at',
      (query) {
        final inWindow = query
            .gte('created_at',
                turn.subtract(kCoachTurnWindowBefore).toIso8601String())
            .lte('created_at',
                turn.add(kCoachTurnWindowAfter).toIso8601String());
        return keyLookupFailed
            ? inWindow
            : inWindow.isFilter('client_key', null);
      },
      limit: kCoachTurnWindowLimit,
      oldestFirst: true,
    );
    return nearestRowToInstant(
      rows,
      turn,
      excludeIds: {
        for (final e in stampedIds.entries)
          if (e.value != key) e.key,
      },
    );
  }

  /// This user's cloud rows whose text is [userMsg]. Up to
  /// [kCoachLookupTextMax] the server compares it, and the request is the one
  /// it always was ([limit], [oldestFirst]). Of a longer text the server gets
  /// the beginning only, and the phone keeps two kinds of row of the ten oldest
  /// that begin so: the whole text (a chat message; until OI-755 it was never
  /// found and went up a second time), or exactly its beginning (a food text:
  /// the server stores 500 characters of it, `ai-proxy`, the same cut).
  Future<List<Map<String, dynamic>>> _coachRowsByText(
    String userId,
    String userMsg,
    String columns,
    PostgrestFilterBuilder<PostgrestList> Function(
            PostgrestFilterBuilder<PostgrestList> query)
        narrow, {
    required int limit,
    required bool oldestFirst,
  }) async {
    final long = userMsg.length > kCoachLookupTextMax;
    final mine = _supabase.client
        .from('ai_coach_interactions')
        .select(long ? '$columns, user_message' : columns)
        .eq('user_id', userId);
    final asked = narrow(long
        ? mine.like('user_message', coachLikePrefix(userMsg))
        : mine.eq('user_message', userMsg));
    final rows = await (long || oldestFirst
            ? asked.order('created_at', ascending: true)
            : asked)
        .limit(long ? kCoachTurnWindowLimit : limit);
    if (!long) return rows;
    final beginning = cutText(userMsg, kCoachLookupTextMax);
    return rows.where((row) {
      final stored = row['user_message'] as String?;
      return stored?.trim() == userMsg || stored == beginning;
    }).toList();
  }

  /// OI-663 (diagnose 6c3d9e): sends the coach card outcomes waiting in
  /// [CoachCardOutcomeOutbox] to the cloud, one
  /// `set_coach_card_outcome(p_intent_id, p_outcome)` call each (the function
  /// writes the outcome onto the card's own element of the reply row's tool
  /// calls, first write wins).
  ///
  /// NEVER throws. Callers: [CoachCardOutcomeOutbox.record] (fire-and-forget,
  /// right after the tap), [_syncCoachInteractions] (the retry leg) and the
  /// sign-out teardown ([fromSignOut], best effort before the wipe).
  ///
  /// An ANSWER (true: written; false: no row of this user holds the card, or
  /// the outcome is already there) removes the entry. A REFUSAL by the server
  /// ([isCardOutcomeRefusal]: the function is missing, it raised, a refused
  /// value) counts a try and the entry is dropped at
  /// [CoachCardOutcomeOutbox.maxTries]. Any other failure (offline, a timeout,
  /// an outage-shaped `PostgrestException` such as a 503) keeps the entry
  /// untouched and ends the pass. This push never calls `_reportSyncFailure`: that would mark a sweep
  /// owed and arm the retry controller for a cosmetic record. One
  /// `coach_card_outcome_push_failed` event per IST day at most.
  ///
  /// One pass at a time ([CoachCardOutcomeOutbox.singleFlight]); a call during
  /// a pass asks for one more pass after it.
  ///
  /// With [fromSignOut] the box is only READ: a timed-out sign-out push keeps
  /// running after `clearAllData` and after the next account signed in, so it
  /// removes nothing, counts nothing and stamps nothing (a late call under the
  /// next user's session finds no card of theirs and answers false).
  Future<void> pushCoachCardOutcomes(String userId,
      {bool fromSignOut = false}) {
    // The sign-out push must be attempted now, whatever else is running.
    if (fromSignOut) return _pushCoachCardOutcomesPass(userId, fromSignOut: true);
    return CoachCardOutcomeOutbox.singleFlight(
        userId, (u) => _pushCoachCardOutcomesPass(u, fromSignOut: false));
  }

  Future<void> _pushCoachCardOutcomesPass(String userId,
      {required bool fromSignOut}) async {
    try {
      if (ownerChangedSince(userId)) return;
      final pending = CoachCardOutcomeOutbox.pending();
      if (pending.isEmpty) return;
      await _supabase.ensureFreshToken();
      String? refusal;
      for (final entry in pending) {
        if (ownerChangedSince(userId)) return;
        try {
          await _supabase.client.rpc('set_coach_card_outcome', params: {
            'p_intent_id': entry.id,
            'p_outcome': entry.outcome,
          });
          if (fromSignOut || ownerChangedSince(userId)) continue;
          await CoachCardOutcomeOutbox.remove(entry.id, entry.outcome,
              expectedOwner: userId);
        } on PostgrestException catch (e) {
          // Outage-shaped (5xx, a gateway page, PGRST000-003, 401, 429): the
          // entry waits, untouched, and the pass ends. Only a REFUSAL counts
          // a try (B-pass F1).
          if (!isCardOutcomeRefusal(e.code)) break;
          refusal ??= 'PostgrestException ${e.code ?? ''}'.trim();
          if (fromSignOut || ownerChangedSince(userId)) continue;
          await CoachCardOutcomeOutbox.countTry(entry.id, entry.outcome,
              expectedOwner: userId);
        }
      }
      if (refusal == null) return;
      if (fromSignOut) {
        unawaited(ErrorTelemetry.logEvent('coach_card_outcome_push_failed',
            message: 'fromSignOut=true: $refusal'));
        return;
      }
      if (ownerChangedSince(userId)) return;
      if (await CoachCardOutcomeOutbox.claimFailureReport(
          expectedOwner: userId)) {
        unawaited(ErrorTelemetry.logEvent('coach_card_outcome_push_failed',
            message: refusal));
      }
    } catch (e, st) {
      // Offline, a timeout, a token refresh that failed: the entries stay for
      // the next pass. Local telemetry only (it would repeat on every offline
      // pass), and never the error's text in the log line.
      debugPrint('[SyncService.pushCoachCardOutcomes] ${e.runtimeType}');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'coach_card_outcome_push', skipServerPost: true));
    }
  }

  /// OI-503 (round 3 F8): writes ONLY `id` onto a FRESH read of the row, with
  /// no await between the read and the put. The push used to write back the
  /// copy it took before its network awaits, which could undo a restore's
  /// fill or re-create a row deleted meanwhile (a null fresh read: no put).
  Future<void> _stampCoachCloudId(String key, String cloudId) async {
    final fresh = _hive.coachBox.get(key);
    if (fresh is! Map || fresh['id'] == cloudId) return;
    await _hive.coachBox.put(key, Map<String, dynamic>.from(fresh)..['id'] = cloudId);
  }

  /// Restores AI coach interactions from Supabase (for chat history on new device).
  /// [preFetched] (C3 single-call): injected `ai_coach_interactions` rows;
  /// legacy callers omit it → network read. Plan §4.
  Future<void> _restoreCoachInteractions(String userId, String since,
      {Object? preFetched = _kNoInject}) async {
    try {
      final rows = identical(preFetched, _kNoInject)
          ? await _supabase.client
              .from('ai_coach_interactions')
              .select()
              .eq('user_id', userId)
              .gte('created_at', since)
              .order('created_at')
              .limit(1000)
          : (preFetched as List? ?? const []);

      // OI-503: the keyed restore, unless the kill switch is set (then the
      // pre-OI-503 loop below runs unchanged).
      if (_hive.configBox.get(kDisableCoachClientKeyRestore) != true) {
        await _applyKeyedCoachRows(userId, rows);
        return;
      }

      for (final row in rows) {
        final map = Map<String, dynamic>.from(row as Map);
        final id = map['id'] as String? ?? '';
        if (id.isEmpty) continue;
        // APK Test #12.8 / Bug #1 — derive deterministic Hive key from
        // (user_id, created_at). Pre-fix `'coach_${id.hashCode}'` keyed
        // by the cloud UUID's hash, which never matches the local-write
        // key `coach_<created_at_ms>` produced by `ai_coach_repository`
        // — every cold restore appended a sibling row. The cloud
        // `created_at` ISO string is stable and globally unique per
        // user-message turn so it collapses cloud→local on round-trip.
        final createdAt = map['created_at'] as String? ?? '';
        final ts =
            DateTime.tryParse(createdAt)?.millisecondsSinceEpoch ?? 0;
        final hiveKey = ts > 0
            ? 'coach_$ts'
            : 'coach_${id.hashCode.toUnsigned(32).toRadixString(16)}';

        await _hive.coachBox.put(hiveKey, {
          'id': hiveKey,
          'user_message': map['user_message'] ?? '',
          'ai_response': map['ai_response'] ?? '',
          'model_used': map['model_used'] ?? 'unknown',
          // OI-245 — was hardcoded 'quick', which made a restored photo turn
          // replay into Gemini context as plain text (see
          // [isRestoredMediaRow] doc above).
          'mode': isRestoredMediaRow(map['user_message'] as String?)
              ? 'media'
              : 'quick',
          'is_user_message': true,
          'created_at': map['created_at'],
          // Preserve the cloud channel so recentHistoryExchanges can exclude
          // restored NON-CHAT interactions (food_text_analysis / scan_meal /
          // cart_auditor / …) from the replayed coach history (Hermes P2).
          'channel': map['channel'],
          'source': 'cloud_restore',
          // Plan-review round 1 finding (APK +43 obs 2, diagnose a1c6b9):
          // the cloud row carries no `hadHardFailure` column, so a restored
          // hard-failure turn is recognized by its exact text/sentinel
          // instead (round 2 widened this to a THIRD failure shape — the
          // runToolLoop-threw case, recognized via model_used rather than
          // apology text). Deliberately a SEPARATE field from `failed` —
          // `failed` also drives ChatHistoryNotifier.build's
          // error-bubble+Retry UI, which a hard-failure turn must NOT
          // trigger on restore any more than it does on the live path.
          // recentHistoryExchanges excludes on EITHER field.
          'had_hard_failure': isRestoredHardFailureRow(
            aiResponse: map['ai_response'] as String?,
            modelUsed: map['model_used'] as String?,
          ),
        });
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreCoachInteractions] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_for_28', skipServerPost: true));
      try {
        await _reportSyncFailure(opType: 'restore_coach_interactions', error: e);
      } catch (_) {}
    }
  }

  /// OI-503 (plan section 4, C5): one turn, one local row.
  ///
  /// Cloud rows WITH a valid `client_key` are grouped by it and each group
  /// restores to that key; rows without one keep the pre-OI-503 derivation
  /// (`coach_<server ms>`). Every write re-checks the account first, and each
  /// decision (in-flight check, read, decide, put) is one synchronous slice:
  /// no await between the read of the local row and the `put(` call.
  Future<void> _applyKeyedCoachRows(String userId, List rows) async {
    final box = _hive.coachBox;
    final keyed = <String, List<Map<String, dynamic>>>{};
    final unkeyed = <Map<String, dynamic>>[];
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      if ((map['id'] as String? ?? '').isEmpty) continue;
      final ck = map['client_key'];
      if (ck is String && kCoachClientKeyPattern.hasMatch(ck)) {
        (keyed[ck] ??= []).add(map);
      } else {
        unkeyed.add(map);
      }
    }
    // Round 3 F3: an unkeyed row with the same turn text and the same instant
    // as a keyed row is a legacy echo of that turn (a pre-OI-503 orphan push
    // of a restored copy); writing it would re-create the stale copy.
    final keyedFingerprints = <String>{
      for (final g in keyed.values)
        for (final m in g)
          '${coachTurnText(m['user_message'] as String?)}|'
              '${_coachRowInstant(m)?.millisecondsSinceEpoch}',
    };

    final occupiedKeys = <String>{};
    for (final entry in keyed.entries) {
      if (ownerChangedSince(userId)) return;
      final key = entry.key;
      final group = entry.value;
      final cloud = pickKeyedCloudCoachRow(group);
      final cloudId = cloud['id'] as String;
      // ── one synchronous slice: in-flight check, read, decide, put( ──
      final inFlight = CoachInteractionRepository.isInFlight(key);
      final local = box.get(key);
      Map<String, dynamic>? next;
      var occupied = false;
      if (local is! Map) {
        if (!inFlight) next = coachRowFromCloud(cloud);
      } else if (coachTurnText(local['user_message'] as String?) !=
          coachTurnText(cloud['user_message'] as String?)) {
        occupied = true; // round 3 F2: another turn holds this key
      } else {
        final updated = Map<String, dynamic>.from(local);
        var changed = false;
        final localId = local['id'];
        if (!(localId is String && SyncService._looksLikeUuid(localId))) {
          updated['id'] = cloudId;
          changed = true;
        }
        if (!inFlight &&
            isIncompleteLocalCoachRow(local) &&
            isCompleteCloudCoachRow(cloud) &&
            !isResentFailedCoachRow(box.toMap(), key, local)) {
          updated['ai_response'] = cloud['ai_response'] ?? '';
          updated['model_used'] = cloud['model_used'] ?? 'unknown';
          updated['had_hard_failure'] = isRestoredHardFailureRow(
            aiResponse: cloud['ai_response'] as String?,
            modelUsed: cloud['model_used'] as String?,
          );
          updated['pending'] = false;
          updated['failed'] = false;
          updated.remove('error_text');
          changed = true;
        }
        if (cloud['was_helpful'] is bool && !local.containsKey('helpful')) {
          updated['helpful'] = cloud['was_helpful'];
          changed = true;
        }
        if (changed) next = updated;
      }
      if (next != null) await box.put(key, next);
      // ── end of the slice ──

      if (occupied) {
        occupiedKeys.add(key);
        // The cloud row goes down the unkeyed path at its own server key.
        for (final m in group) {
          unkeyed.add(m);
        }
        continue;
      }
      // A stale copy an earlier, pre-key build made of THESE cloud rows:
      // `source: cloud_restore` at `coach_<that row's ms>`, same text.
      for (final m in group) {
        final copyKey = coachUnkeyedRestoreKey(m);
        if (copyKey == key || !kCoachRowKeyPattern.hasMatch(copyKey)) continue;
        if (ownerChangedSince(userId)) return;
        final copy = box.get(copyKey);
        if (copy is Map &&
            copy['source'] == 'cloud_restore' &&
            copy['user_message'] == m['user_message'] &&
            !CoachInteractionRepository.isInFlight(copyKey)) {
          await box.delete(copyKey);
        }
      }
    }

    for (final map in unkeyed) {
      if (ownerChangedSince(userId)) return;
      // B-pass A-F3: an unkeyed row with no parseable instant is never an
      // echo (a keyed row without one fingerprints as `text|null`).
      if (map['client_key'] == null &&
          _coachRowInstant(map) != null &&
          keyedFingerprints.contains('${coachTurnText(map['user_message'] as String?)}|'
              '${_coachRowInstant(map)!.millisecondsSinceEpoch}')) {
        continue;
      }
      final hiveKey = coachUnkeyedRestoreKey(map);
      // Never over the row that occupies a key, nor into a live send.
      if (occupiedKeys.contains(hiveKey)) continue;
      if (CoachInteractionRepository.isInFlight(hiveKey)) continue;
      final held = box.get(hiveKey);
      await box.put(hiveKey, {
        ...coachRowFromCloud(map),
        if (held is Map && held['id'] == map['id']) ...coachOwnMark(held),
      });
    }
  }

  /// Pulls coach_memory induction state from Supabase into local coachBox.
  ///
  /// Run on restoreFromCloud so returning users (new device or post-logout)
  /// get their induction state back — the cloud row already has
  /// [induction_completed_at] and any legacy muster answers (the Induction
  /// and Muster screens were retired 2026-11-14; the commitment is now
  /// stamped by the Plan screen's I COMMIT inside completeOnboarding). If the user has no coach_memory row yet (un-inducted),
  /// maybeSingle() returns null and we skip silently.
  /// [preFetched] (C3 single-call): injected `coach_memory` object|null;
  /// legacy callers omit it → network `maybeSingle` read. An injected `null`
  /// (un-inducted user — a legitimately-empty row) is honored exactly like the
  /// network null. Plan §4.
  Future<void> _restoreCoachMemory(String userId,
      {Object? preFetched = _kNoInject}) async {
    try {
      final Object? rawRow = identical(preFetched, _kNoInject)
          ? await _supabase.client
              .from('coach_memory')
              .select(
                'committed_at, committed_to_lt_cdr, induction_completed_at, '
                'why_now, definition_of_winning, known_injuries, '
                'typical_wake_time, preferred_workout_time, body_part_priorities, '
                'coach_notes',
              )
              .eq('user_id', userId)
              .maybeSingle()
          : preFetched;
      if (rawRow == null) return;
      // Both the maybeSingle result and an injected bundle value are JSON
      // objects; normalize to a typed map so the apply loop below is unchanged.
      final Map row = rawRow as Map;

      final coach = _hive.coachBox;
      const keys = [
        'committed_at',
        'committed_to_lt_cdr',
        'induction_completed_at',
        'why_now',
        'definition_of_winning',
        'known_injuries',
        'typical_wake_time',
        'preferred_workout_time',
        'body_part_priorities',
      ];
      for (final key in keys) {
        final v = row[key];
        if (v != null) await coach.put(key, v);
      }

      // A6 — coach_notes: restore AI coach memory so it's available
      // between reinstall and the next 11 PM IST extraction run.
      // Cloud column is `coach_notes` (singular table, see migration set);
      // Hive field-name contract preserves `coaching_notes` so consumers
      // (`coachBox.get('coaching_notes')`) keep working unchanged.
      final notes = row['coach_notes'];
      if (notes != null) {
        await coach.put('coaching_notes', notes);
      }
    } catch (e, st) {
      debugPrint('[SyncService._restoreCoachMemory] $e');
      // audit-2026-05-11 H-42 — telemetry pair.
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'sync_service_if_22', skipServerPost: true));
      unawaited(_reportSyncFailure(
        opType: 'restore_coach_memory',
        error: e,
      ));
    }
  }

  // ── SyncDomain public forwarders for coach helpers (A6 migration) ──

  static const String _kSyncDomainRestoreSinceCoach = '2020-01-01T00:00:00Z';

  Future<void> pushCoachInteractionsForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _syncCoachInteractions(userId);
  }

  Future<void> restoreCoachInteractionsForSyncDomain({String? since}) async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreCoachInteractions(userId, since ?? _kSyncDomainRestoreSinceCoach);
  }

  Future<void> pushCoachMemoryForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await syncCoachMemoryNow(userId);
  }

  Future<void> restoreCoachMemoryForSyncDomain() async {
    final userId = await _ensureSessionOpen();
    if (userId == null) return;
    await _restoreCoachMemory(userId);
  }

  /// OI-479 test seam — drives [_restoreCoachInteractions] with INJECTED
  /// `ai_coach_interactions` rows ([preFetched] is required, so this never
  /// reaches the network).
  @visibleForTesting
  Future<void> restoreCoachInteractionsForTest(String userId,
          {required Object? preFetched}) =>
      _restoreCoachInteractions(userId, '2020-01-01T00:00:00Z',
          preFetched: preFetched);
}
