# Helpful or not (calm Coach, unit 4)

Cut: `docs/plans/coach-calm-chat.md`. Base: `coach-speaks-first` (unit 3). Mode: inline. Tier L (sync), blast radius account.

**No migration, no Edge Function.** Live, read 2027-01-01: `ai_coach_interactions.was_helpful boolean` exists (0 rows set; migration 067 names a drop, the live table has it), `authenticated` has UPDATE on it, policy `ai_coach_interactions_update_own` (own rows, USING and WITH CHECK), all three rate-limit triggers are BEFORE INSERT only, `suppress_redundant_updates` is BEFORE UPDATE (harmless).

## What the user gets

Press and hold an answer of the coach: a small menu of three rows, `Copy`, `Helpful`, `Not helpful`. A screen reader gets the same three as custom actions of the bubble.

- `Copy` puts the answer as shown, without the `**`, `!!`, `++` marks, on the clipboard; snackbar "Copied.".
- `Helpful` / `Not helpful`: a small thumb (up or down, `textDim`, 14) stands left of the time in that bubble. The menu shows the chosen one in gold; tapping it again takes the mark away.
- After `Not helpful` one quiet line under that answer while it is the newest: "Noted. Tell me what was off." (Drawn: a snackbar covered the text box, then the answer.) Nothing is sent to the AI, no message of the day is used.

Who reads the mark: the user (the thumb, also on a second device), and the founder by a query over `was_helpful`. The coach itself is not told of it in this unit: nothing on the screen says it is.

Where: `Copy` on any answer of the coach with a `replyKey`, not loading, not an error. The two marks only when `helpfulOf(replyKey).can`. Nothing on the user's bubble, the coach's opening, a push note, the greeting, a card.

Discovery: no hint on the screen (the chat was made calm on purpose).

## Code

No field on `ChatMessage`: the bubble asks the row.

```dart
// CoachInteractionRepository
/// Whether the answer of [key] can be marked, and its mark. A real answer only: no apology after a failure, no refusal.
({bool can, bool? helpful}) helpfulOf(String? key) {
  final row = key == null ? null : _hive.coachBox.get(key);
  if (row is! Map) return (can: false, helpful: null);
  final can = (row['ai_response'] as String? ?? '').trim().isNotEmpty &&
      row['failed'] != true && row['pending'] != true && row['had_hard_failure'] != true &&
      !isRefusedAnswer(row['model_used'] as String?);
  return (can: can, helpful: can ? row['helpful'] as bool? : null);
}

/// The user's mark on the answer of [key]; null takes it away. Hive first, then the cloud.
Future<void> markHelpful(String key, bool? helpful) async {
  if (!helpfulOf(key).can) return;
  await _hive.coachBox.put(key, {...(_hive.coachBox.get(key) as Map), 'helpful': helpful,
      'helpful_owed': DateTime.now().toUtc().toIso8601String()});
  unawaited(SyncService.instance.pushCoachHelpful());
}

// sync_coach.dart
/// Sends the marks that wait ([fromSignOut]: only reads the box). Never throws, never marks a sweep owed.
Future<void> pushCoachHelpful({String? userId, bool fromSignOut = false}) {
  Future<void> pass() => _pushCoachHelpfulPass(userId, fromSignOut: fromSignOut);
  if (fromSignOut) return pass();
  // One after the other: an older value never lands behind a newer one.
  return _helpfulTail = _helpfulTail.then((_) => pass());
}
Future<void> _helpfulTail = Future.value(); // top level, this file

Future<void> _pushCoachHelpfulPass(String? userId, {required bool fromSignOut}) async {
  try {
    final user = userId ?? await _ensureSessionOpen();
    if (user == null) return;
    final box = _hive.coachBox;
    for (final key in box.keys.toList()) {
      if (key is! String || !kCoachRowKeyPattern.hasMatch(key)) continue;
      final row = box.get(key);
      final owed = row is Map ? row['helpful_owed'] : null;
      if (row is! Map || owed is! String) continue;
      final id = row['id'];
      final byId = id is String && SyncService._looksLikeUuid(id);
      // A fresh answer has no cloud id until a sweep; its server row carries the phone's key from the start (OI-503).
      if (!byId && !kCoachClientKeyPattern.hasMatch(key)) continue;
      if (ownerChangedSince(user)) return;
      final hit = await _supabase.client.from('ai_coach_interactions')
          .update({'was_helpful': row['helpful']})
          .eq('user_id', user)
          .eq(byId ? 'id' : 'client_key', byId ? id : key)
          .select('id')
          .timeout(const Duration(seconds: 20)); // a dead call must not hold the next pass
      if (fromSignOut) continue;
      if (ownerChangedSince(user)) return;
      // Empty: no row there yet (sent offline), or the value stood there already (the trigger that drops an
      // equal update answers empty too). Asked again by each sweep, 7 days at most.
      final old = DateTime.tryParse(owed)?.isBefore(DateTime.now().subtract(const Duration(days: 7))) ?? true;
      final now = box.get(key);
      // Another `helpful_owed` by now: changed on the way, that one still waits.
      if (now is Map && now['helpful_owed'] == owed && (hit.isNotEmpty || old)) {
        await box.put(key, Map<String, dynamic>.from(now)..remove('helpful_owed'));
      }
    }
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'coach_helpful_push_failed', skipServerPost: true));
  }
}
```

Three callers: the tap; the end of `_syncCoachInteractions` (`userId:`), when orphans have gone up; `signOut`, beside `pushCoachCardOutcomes`, `fromSignOut: true`, 2 s, its own try.

Restore (`sync_coach.dart`):
- `coachRowFromCloud` gets `if (map['was_helpful'] is bool) 'helpful': map['was_helpful']`. Both reads (`select()` and migration 219's `SELECT *`) bring the column.
- **The phone's own word always wins.** A local row that HAS the key `helpful` (null too: taken away) is never given the cloud's mark. One without it takes the cloud's. So no order of sends, fetches and dropped marks can undo a tap. Accepted: a change made on another device to an answer this phone marked itself is not seen here.
- keyed path, a local row that stays: as above. Unkeyed path, which puts the cloud row over the local one: a local row of the same `id` that has the key keeps its two fields.
- the old loop behind the kill switch stays as it is.

Every other writer of a coach row copies it (`Map.from(raw)`) and keeps the two fields. `updateInteractionWithResponse` (a key used again within 60 s): when the row had a mark, `helpful: null` and a new `helpful_owed`, so the cloud's old mark goes too; else nothing.

The column: migration 067, which would drop it, was never run on live (`backups/applied_migrations.json`, OI-732), and the CI database is made from `supabase/local/live_structure.sql`, which has it. So no migration.

`recentHistoryExchanges`, the snapshot, the counters read fixed fields; none reads `helpful`.

## Screen

`ChatBubble` gets `helpful` (the thumb) and `onHold(Offset)` (`onLongPressStart`, and `onSecondaryTapDown` for a mouse). `chat_area` asks `helpfulOf` when it builds the bubble; after a choice the screen calls `setState`.

Without a finger: the bubble is a `FocusableActionDetector` (a gold outline while it has the keyboard focus) whose Enter and context-menu key open the same menu at the bubble; `Semantics(customSemanticsActions: {Copy, Helpful, Not helpful})`, the two marks only when they are offered; the thumb is labelled "Marked helpful" / "Marked not helpful".
 The menu is `showMenu` at that point, in the look of the header's menu, no sheet. The keyboard is put away first (`FocusManager.instance.primaryFocus?.unfocus()`): a popup does not know of it and could open behind it. `HapticFeedback.selectionClick()` on open. Links or buttons inside the bubble (photo retry, save chip) keep their own taps.

## Tests (each broken once)

1. Repository + real Hive: mark, change, take away; refused for no row, an empty, failed, pending, hard-failure, refused answer.
2. Sync over a loopback PostgREST: a row with no cloud id goes by `client_key`, one with an id by `id`, both with the user id; the mark waits after a 500 and after an empty answer list, is dropped after 7 days; a change during the send still waits; two quick changes arrive in their order; an account change in between writes nothing; `fromSignOut` writes nothing into the box; the coach pass sends it after its orphan.
3. Restore: a mark comes back; an answer this phone never marked takes the cloud's; one it marked, or unmarked, does not, sent or not, keyed and unkeyed; a key used again sends null and a restore after that brings no old mark.
4. The real screen: hold an answer, three rows; `Not helpful` shows the thumb and the line; again takes it away; a hard-failure answer has `Copy` only; hold on the user's bubble, an error, the greeting, the opening: nothing; `Copy` has no marks; the on-screen keyboard is gone; Tab and Enter open the menu; the three screen-reader actions and the thumb's label; large text on 320 px.

## Papers

Registry concept `coach_answer_helpful`; `pushCoachHelpful` in `sync_service_public_api_snapshot_test.dart`; `.claude/rules/chat.md` row + index; `lib/core/services/.claude/rules/coach.md` line; naming row; the note in `backups/live_schema_columns.json` needs no change (it lists the column).
