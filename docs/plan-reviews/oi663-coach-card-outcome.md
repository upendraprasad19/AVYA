---
branch: oi663-coach-card-outcome
plan: docs/plan-reviews/oi663-coach-card-outcome.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/fc84ff0bd-review.md
---

# Plan v4: OI-663, the outcome of a coach card survives a sign-out and sign-in

- **Execution mode (decided at start, §4.12.7):** INLINE in this worktree; reviews and the B-pass are context-blind subagents.
- **Tier:** L (an Edge Function change, a migration, sync). Plan review x2, B-pass, record. Blast radius measured by `scripts/blast_radius_from_diff.dart` on the real file set once the files exist.
- **Founder decision (2026-12-08, chat):** record the outcome in the cloud (the industry pattern: the state lives on the message), reuse the existing `tool_calls` column, cover every APPLY card type. The live migration apply and the `ai-proxy` deploy each wait for the founder's own go.
- **Round 1 (one reviewer, on v1) said NOT converged:** no blocker, seven material findings, each verified in the code and folded here: (1) the two sheet cards mint ids that are not UUIDs (`sheet_log_<ms>_<i>`, `sheet_swap_<ms>`) and would fail the `uuid` parameter on every pass: only a UUID id is ever recorded (3c); (2) `coach_tool_intents_link_behavioral_test.dart:157-160` pins that `sync_coach.dart` never names `tool_intents`: the restore link is built in the new core file, the pin stays as it is (3d); (3) the public API snapshot and the teardown pin need the new push (section 4, items 8 and 9); (4) a repeat call returns FALSE, not true (the redundant-update trigger makes `ROW_COUNT` 0): text and SQL test corrected (3b); (5) the "adopt a later outcome" branch is dropped (its only reader was a second device's later restore; stated residue), and the legacy restore loop is named (3d); (6) failure handling of the push is specified: no `_reportSyncFailure`, a per-entry try count, one telemetry event a day (3c); (7) the live ACL check, the table-writers registry and the naming glossary are added to the records (section 5). Minor findings 8 to 11 are folded into 3b, section 4 and section 7. Round 2 ran on that text (v2).
- **Round 2 (one reviewer, on v2) said NOT converged:** one blocker and four material findings, each verified and folded here: (B1) a file under `supabase/migrations/` cannot be committed before its apply (`supabase/migrations/CLAUDE.md`, "Review a migration as a DRAFT outside this directory"): the SQL is reviewed and rehearsed as `test/sql/coach_card_outcome_draft.sql`, and the apply (founder go) happens BEFORE the landing so the migration file, the ledger entry and the draft's deletion ride in the same PR (3b, section 6); (M2) the push's removal raced `record` on one JSON key: every outbox mutation, the push's removals included, goes through ONE serialised queue and re-reads the box inside it (3c); (M3) the test seams are named (3c, section 4); (M4) an answer of false is final by design and what that loses is stated (section 7); (M5) a sign-out push that lands after the next account signed in is tested, and with `fromSignOut` the push never writes the box (3c, test 4). Minor 6 to 9 folded (tests 1, 8, 10; section 7). Round 3 was a delta review of that text (v3).
- **Round 3 (one fresh reviewer, on v3) said CONVERGED:** no blocker, no material finding, three minor ones folded into v4: an RPC cannot be held by `SyncStubServer.hold` (it matches table requests only), so the two-account test holds inside the RPC responder with a Completer (test 4); the registry gates are named (section 5); `record` fires the push only when its step really wrote (3c).
- **Copy:** no new words. A restored bubble uses the words OI-654 already ships (`Applied.`, `Applied in part.`, `No changes were made.`, `Dismissed.`, `That card is no longer open.`).

## 1. Ground truth (read in the code and live on 2026-12-08)

**What the cloud stores today.** `ai-proxy` resolves the chat row with `tool_calls: storedToolCalls` (`supabase/functions/ai-proxy/index.ts:1566-1588`), which is `loop.toolCallsLog`. For a queued APPLY card the record is pushed at `supabase/functions/_shared/tool-loop.ts:724-729`: `{name, status: "queued", args}`. The intent's id is minted two lines above (`id: crypto.randomUUID()`, `:721`) and is NOT stored in the record. So no cloud row can be tied to a card today. Live shape (project `dedsavbjuwgarrhphgnl`): `tool_calls` is SQL NULL on 381 rows, a JSON array on 7, a JSON OBJECT on 27 (`proactive-coach-promotion/index.ts:152` writes an object there); queued records have exactly the keys `args, name, status`.

**Who else reads `tool_calls`.** `chat_dedup.ts:124-134` (`carriesUnreplayableToolCall`: a row with a `queued` status is never replayed to a Retry, so one row's intent ids are never handed out twice); the views of migrations 029 and 053 (they read `name` / `status` of each element; an extra key changes nothing); the client reads `tool_calls_log` of the RESPONSE for telemetry (`ai_service.dart:332`). `ai-media-proxy` emits no intents (`ai_service.dart:326`).

**What the client knows locally.** OI-654 (`lib/features/ai_coach/services/queued_line_settlement.dart`): a reply row carries the local-only `tool_intents` (`[{id, type}]`, `ToolIntentRef`), and the settled sentence is worded from the markers `intent_<id>_dispatched_at` (`tool_dispatcher.dart:587`, only after a success) and `intent_<id>_dismissed_at` (`tool_confirm_card.dart:79`), the live provider state, and `CoachActionLog.storedResultOf` (partial / no change, six list types, last 3, 24 h). Every outcome goes through ONE notifier: `PendingToolIntentsNotifier.confirm` (`providers/pending_tool_intents_provider.dart:69-124`; callers: the card `tool_confirm_card.dart:61`, the sheet `tool_confirm_sheet.dart:71`, `retry`) and `reject` (`:146-154`; callers: the card `:83`, the sheet `:104`, the destructive tile `destructive_intent.dart:84`).

**What a sign-out does.** It wipes `coachBox` (links, markers, the action log). The next sign-in restores chat rows from the cloud: `restore-user-snapshot` reads `select("*")` (`paged_reads.ts:327-345`, so `tool_calls` already arrives), the legacy path does `.select()` (`sync_coach.dart:620-627`), and `coachRowFromCloud` (`sync_coach.dart:260-276`) builds the local row WITHOUT any link. `settledReplyText` then reads the row as unlinked: "That card is no longer open." (`queued_line_settlement.dart:260-262`).

**Live table facts.** `authenticated` holds UPDATE; policy `ai_coach_interactions_update_own` (`auth.uid() = user_id`, USING and WITH CHECK); triggers: three BEFORE INSERT rate limits (not fired by an UPDATE) and `trg_suppress_redundant_updates` BEFORE UPDATE (drops a no-op update); index `idx_ai_coach_user_created (user_id, created_at DESC)`. No client code updates a cloud chat row today.

**Precedent for the write shape.** `raise_coach_chat_cleared_at` (migration 177): a SECURITY INVOKER function keyed on `auth.uid()`, pushed fire-and-forget, retried by the sync pass, and pushed best effort (2 s) in the sign-out teardown BEFORE the wipe (`auth_provider.dart:1232-1241`, `sync_profile.dart:1307-1335`).

**Bug history (§4.1.5).** Not a recurrence: `5e8b3a` (OI-654) is the unit that found this gap and named it as residue; `d4a7c9` (OI-503) is the restore identity (`client_key`), reused here unchanged. Class neighbours read: `feedback_restore_never_refreshes_profile_provider_state`, `feedback_render_time_state_needs_a_source_after_the_prune` (the source after the wipe is what this unit adds).

## 2. The card types and the situations (every one answered)

Card types (the dispatcher's cases, `tool_dispatcher.dart:146-185`):

| Group | Types | Outcomes |
|---|---|---|
| Routine (7) | `log_meal_by_text`, `log_set`, `swap_exercise`, `create_custom_exercise`, `shorten_workout`, `swap_workout_days`, `create_custom_template` | applied / dismissed / never tapped |
| List-applying (6) | `reschedule_week`, `generate_hotel_workout`, `regenerate_plan_block`, `switch_goal`, `schedule_template`, `modify_workout_for_injury` | also applied in part / nothing changed |
| Auto-run (1) | `request_completion_tile` | no card, never linked (`ToolIntentRef.queuedOf`), out of scope |
| Legacy tag cards | water / weight / sleep / measurement / food / workout tags | a different card (`pendingLogActionsProvider`), OI-664, out of scope |

Situations:

| Situation | Answer |
|---|---|
| Applied, sign out, sign in | cloud holds `outcome: applied`; restored bubble reads `Applied.` |
| Applied in part / nothing changed | `applied_in_part` / `nothing_changed`; `Applied in part.` / `No changes were made.` |
| Dismissed (card, sheet or destructive tile) | `dismissed`; `Dismissed.` |
| Apply FAILED | nothing is recorded (the card keeps its retry; nothing changed); a later success or dismiss records then |
| Never tapped (expired after 1 h, or signed out first) | no outcome in the cloud; the restored bubble keeps today's neutral line (see the rule below) |
| Several cards in one reply | one outcome per intent id; the restored sentence is worded only when EVERY linked card has a recorded outcome |
| Tapped offline | the outcome is in a local outbox first; pushed by the next sync pass |
| Signed out before the push | best-effort 2 s push in the teardown; if it is lost the bubble keeps the neutral line (stated residue) |
| A second device | restores the same rows with the same outcomes |
| A row written before this unit, or by an old app build | no `intent_id` or no outcome: the neutral line, as today |
| A card made on the device with no reply row (`log_workout_sheet.dart:167` id `sheet_log_<ms>_<i>`, `swap_exercise_coach_sheet.dart:177` id `sheet_swap_<ms>`) | its id is not a UUID: nothing is recorded, nothing is pushed (3c) |
| One reply, one card applied and one dismissed | `Applied in part.` (the existing `_settledWord` rule; the same words the device that applied them shows) |
| Replay of an already applied intent | records nothing (as the action log) |

**The one wording rule that keeps a restored bubble true.** The cloud can say "this card was applied / dismissed". It can NOT say "this card was never applied" (a lost push looks the same as no tap). So a restored card with no recorded outcome is `unrecorded`, and a sentence with any `unrecorded` card reads the neutral `That card is no longer open.`, never `Not applied.`.

## 3. The change

### 3a. Server: the record carries the card's id (additive)

`tool-loop.ts:724-729`: the queued record becomes `{name, status: "queued", args, intent_id: intent.id, intent_type: intent.type}`; `ToolCallRecord` (`_shared/tools/types.ts:53`) gains the two optional fields. Nothing else: the status stays `queued` (so `chat_dedup` is untouched), the tile record (`:606`) and the legacy marker get no id. No server switch: the fields are additive and their only reader is the function of 3b.

### 3b. Migration `set_coach_card_outcome` (reviewed as the draft `test/sql/coach_card_outcome_draft.sql`)

The draft carries the four-tag header (`Intent`, `Destructive?: no`, `Rollback strategy: inline`, `Linked diagnose-doc`). The local rehearsal, the mutations, this review and the B-pass all read the draft. After the founder's go: `sh scripts/mint_migration.sh --stub <slug>` reserves the number (206 expected), the draft is copied to its migration name (`cmp` identical), rehearsed once more, applied, and the file, the `backups/applied_migrations.json` entry and the draft's deletion are committed together on THIS branch before the landing (the parity test of section 4 item 7 is repointed from the draft to the migration in that commit).

```sql
CREATE OR REPLACE FUNCTION public.set_coach_card_outcome(p_intent_id uuid, p_outcome text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rows integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'set_coach_card_outcome: no authenticated user';
  END IF;
  IF p_intent_id IS NULL THEN
    RAISE EXCEPTION 'set_coach_card_outcome: p_intent_id must not be null';
  END IF;
  IF p_outcome IS NULL OR p_outcome NOT IN
      ('applied', 'applied_in_part', 'nothing_changed', 'dismissed') THEN
    RAISE EXCEPTION 'set_coach_card_outcome: unknown outcome';
  END IF;

  UPDATE public.ai_coach_interactions a
     SET tool_calls = (
       SELECT jsonb_agg(
                CASE
                  WHEN jsonb_typeof(t.e) = 'object'
                   AND t.e->>'intent_id' = p_intent_id::text
                   AND t.e->>'status' = 'queued'
                   AND NOT (t.e ? 'outcome')
                  THEN t.e || jsonb_build_object('outcome', p_outcome, 'outcome_at', now())
                  ELSE t.e
                END
                ORDER BY t.ord)
         FROM jsonb_array_elements(a.tool_calls) WITH ORDINALITY AS t(e, ord)
     )
   WHERE a.user_id = auth.uid()
     AND a.created_at > now() - interval '8 days'
     AND jsonb_typeof(a.tool_calls) = 'array'
     AND a.tool_calls @> jsonb_build_array(
           jsonb_build_object('intent_id', p_intent_id::text, 'status', 'queued'));
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RETURN v_rows > 0;
END;
$$;
REVOKE ALL ON FUNCTION public.set_coach_card_outcome(uuid, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.set_coach_card_outcome(uuid, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.set_coach_card_outcome(uuid, text) TO authenticated;
```

- **No new column, no row rewritten at apply time.** Rollback inline: `DROP FUNCTION`.
- **SECURITY INVOKER + `auth.uid()`** (the shape of migration 177): the caller's own-row RLS applies; a caller can only touch a card on its own row. It grants nothing the role does not already hold (`authenticated` can UPDATE its own rows today); it narrows the write to one field of one element.
- **First write wins** (`NOT (e ? 'outcome')`): no outcome ever changes after it is recorded. The client only ever sends a terminal outcome (a failed apply sends nothing), and a card cannot be applied after it is dismissed (`isActionable`), so first-wins loses nothing.
- **Returns true** when the outcome was written, **false** when no row of the caller holds the card OR the outcome was already there (the row matches, the SET is a no-op, the built-in `suppress_redundant_updates_trigger` returns NULL for it and `ROW_COUNT` is 0). The client treats true and false the same (3c); the local test asserts false on the repeat.
- **Two cards of one row at the same moment:** under READ COMMITTED the second UPDATE waits on the row lock and re-evaluates its SET subquery on the new row version, so neither outcome is lost. Tested with two sessions (section 4, test 2).
- **8 days** bounds the scan to `idx_ai_coach_user_created (user_id, created_at DESC)`; the outbox drops an entry after 7 days. The `@>` test is a filter on those few rows (the GIN index of migration 029 was dropped by 141 and is not relied on).
- **After the apply (live, `supabase/migrations/CLAUDE.md` rule for every new `public` function):** `select has_function_privilege('anon', 'public.set_coach_card_outcome(uuid,text)', 'execute')` must be false, and true for `authenticated`.
- The object-shaped `tool_calls` of `proactive-coach-promotion` never matches (`jsonb_typeof = 'array'`).
- Rehearsed ONLY in local docker (`test/sql/coach_card_outcome_local.sh`, the pattern of `coach_chat_cleared_at_local.sh`), never on prod. `backups/live_schema_columns.json` is unchanged (no column). At apply time the live trigger list of the table is read again (`select tgname from pg_trigger where tgrelid='public.ai_coach_interactions'::regclass and not tgisinternal`) and compared with section 1.

### 3c. Client writer: the outbox and the push

New `lib/core/services/coach_card_outcome_outbox.dart` (core, so the sync layer can read it):

- `CoachCardOutcome`: the four strings above, and `fromActionResult(String)` mapping `CoachActionResult` (`applied` -> `applied`; `applied_in_part`, `changed_not_finished` -> `applied_in_part`; `nothing_changed` -> `nothing_changed`; `declined` -> `dismissed`; `failed` -> null).
- Storage: `coachBox['card_outcome_outbox']`, a JSON String `{v: 1, entries: [{id, outcome, at}]}` (a String, like `recent_coach_actions`, so every `is! Map` loop over coachBox skips it). At most 50 entries, none older than 7 days; same id replaces. **ONE serialised queue for every mutation** (a single `_tail` chain, the shape of `coach_action_log.dart:139-156`): `record`, the push's per-entry removal, the try count and the `fail_day` stamp each run as one queued step that RE-READS the box inside the step and writes once. The push never writes back a list it read before an await: after an answer it queues `remove(id, outcome)`, which deletes only an entry that still has that id AND that outcome (an entry recorded while the RPC was in flight survives). The owner captured before the action is checked inside each step (the `CoachActionLog.record` rules).
- **Only a server card is recorded:** `record` returns at once unless the id is UUID-shaped (one `RegExp` in this file, the shape `crypto.randomUUID()` gives). The two sheet cards (`sheet_log_...`, `sheet_swap_...`) have no cloud record and never enter the outbox.
- Writers, both in `PendingToolIntentsNotifier`: `confirm`, after a SUCCESS that is not a replay, records `CoachCardOutcome.fromActionResult(CoachActionLog.resultOf(intent.type, result.data))` (`resultOf` is the card's own rule for all 13 types: a routine type has no gaps and reads `applied`); `reject`, when `declines`, records `dismissed`. Each then fires the push the way `CoachChatClear.clear` does (`coach_chat_clear.dart:101-107`): `final owner = HiveUserSession.currentOwnerFullId; unawaited((debugPushOverride ?? SyncService.instance.pushCoachCardOutcomes)(owner))`, inside the outbox's `record`, and only when its queued step really wrote the entry (not on a refused owner, the kill switch or a non-UUID id), so the notifier calls ONE method and holds no sync code. `debugPushOverride` is `@visibleForTesting`.
- `SyncService.pushCoachCardOutcomes(userId, {fromSignOut})` in `sync_coach.dart`, the shape of `pushCoachChatClearedAt`: never throws; owner re-checked after every await; `ensureFreshToken`; one `rpc('set_coach_card_outcome')` per entry; an answer (true OR false) removes the entry. **Failures:** a REFUSAL by the server (`isCardOutcomeRefusal`, B-pass F1: the function missing before the apply, a raise, a refused value; never an outage-shaped `PostgrestException` such as a 503, PGRST000-003, a 401 or a 429) adds 1 to the entry's `tries` and the entry is dropped at 5; any other failure (offline, timeout, an outage-shaped answer) keeps the entry untouched; the 7-day age drops either. The push NEVER calls `_reportSyncFailure` (it would mark a sweep owed and arm the retry controller for a cosmetic record). Telemetry: `coach_card_outcome_push_failed` at most once per IST day (the day is remembered in the outbox JSON, `fail_day`), message = the redacted error class only. Retry legs: the head of `_syncCoachInteractions` and the sign-out teardown (2 s, before the wipe, after the two existing 2 s pushes; 6 s of 20 s `signOutTimeout`; with `fromSignOut` the push is READ-ONLY on the box: it reads the entries once, sends them, and writes nothing back on success or on failure (no removal, no try count, no `fail_day`), because a timed-out push keeps running after the wipe and after the next account signed in; a failure is only logged. A late RPC that runs under the NEXT user's session finds no element of theirs and answers false: no data is touched. The owner re-check after every await is load-bearing on the normal path).

### 3d. Client reader: the restore builds the link and the outcome

- `ToolIntentRef` gains an optional `outcome` (String); `toMap` writes it when set, `parseList` reads it.
- `coachRowFromCloud` spreads `...coachRestoredCardLink(map['tool_calls'])`, a pure function in the new core file (`coach_card_outcome_outbox.dart`), which returns `{'tool_intents': [...]}` or an empty map. For each ARRAY element that is a map with a String `intent_id` and `status == 'queued'`: `{id: intent_id, type: intent_type (a String) or '', outcome: <the recorded outcome if it is one of the four, else 'unrecorded'>}`. No such element (NULL, an object, the legacy marker, a tile record, a non-String id): the empty map, and the row is byte for byte today's. The literal `tool_intents` therefore stays OUT of `sync_coach.dart`, and the existing pin `coach_tool_intents_link_behavioral_test.dart:157-160` (the push never names the key) stays as written and true.
- **Where a cloud row becomes a local row:** `coachRowFromCloud` is called for a keyed row with no local row (`sync_coach.dart:744`) and for every unkeyed row (`:815`). A local row that already exists is NOT touched (the keyed merge branch `:745-772` is unchanged, so the pinned no-await slice of `coach_client_key_restore_test.dart` k23 is unchanged): after a sign-out the box is empty, so every row is built fresh, which is the OI's case. The legacy loop under `kDisableCoachClientKeyRestore` (`:637-688`) builds its own inline map and gets no link: with that switch set a restored bubble reads the neutral line, as today (stated).
- `queued_line_settlement.dart`: `IntentFact` gains `unrecorded`. `intentFactOf`: markers first, then the live intent (unchanged); when there is neither and `ref.outcome != null`: `applied` -> applied, `applied_in_part` -> partial, `nothing_changed` -> noChange, `dismissed` -> dismissed, anything else -> unrecorded. `_settledWord`: any `unrecorded` fact -> `kQueuedSettledNoCard` (checked right after the `live` check). A ref with no `outcome` (every row this device wrote) behaves exactly as today.

### 3e. Kill switch (§4.6)

`configBox['disable_card_outcome_sync']` (read silently, unreadable = fix ON, cleared with the box at sign-out like every `disable_*`): when true, the notifier records nothing, the push does nothing, and `coachRestoredCardLink` returns the empty map (the restored row and the bubble are byte for byte today's). Default: fix ON. Removal is filed as an OI at build time (`mint_oi.sh`), next to OI-639-style switch removals.

## 4. Tests (each written to FAIL without its fix; one mutation each, §4.4 rule 21)

1. Deno `supabase/functions/_shared/tool-loop_intent_id_record_test.ts`: a queued tool's log record carries `intent_id` equal to the returned intent's id and `intent_type` equal to its type; a non-queued record and the tile record (`tile_requested`) carry neither; `keyedReplayVerdict` still refuses to replay a row holding such a record.
2. SQL `test/sql/coach_card_outcome_local.sh` (local docker): sets the outcome on the one element; keeps element order and the other elements byte for byte; first write wins; another user's row is untouched and returns false; an object-shaped `tool_calls` is untouched; an unknown outcome and a NULL are refused; a row older than 8 days is untouched; no session is refused; a repeat returns false and changes nothing; two elements with two ids on ONE row written by two sessions at once (session A holds its transaction open, B waits, A commits) both keep their outcome; an empty array is untouched; `anon` cannot execute.
3. Dart `test/contracts/coach_card_outcome_writer_to_reader_test.dart` (behavioural, the OI's Done-when): a fake cloud holds a reply row with a queued record; the card is applied through the notifier; the outbox pushes; the box is wiped; the row is restored through `coachRowFromCloud`; `settledReplyText` reads `Applied.`. Same for applied in part, nothing changed, dismissed; two cards with one unrecorded -> the neutral line; a card whose push never happened restores as the neutral line and is asserted NOT to read `Applied.`; one applied and one dismissed -> `Applied in part.`; a failed apply, a replay and a sheet card (`sheet_log_...`) record nothing.
4. Dart `test/sync/coach_card_outcome_push_test.dart` (the REAL client through `SyncHarness` + `sync_stub_server.dart` `rpcResponders`, the pattern of `test/sync/coach_chat_cleared_at_sync_test.dart`): true and false remove; a `PostgrestException` answer counts a try and drops at 5; a refused connection keeps the entry; an entry recorded WHILE an RPC is in flight survives the removal (mutation: write back the pre-await list -> red); with `fromSignOut` the box is never written, on success and on failure; two accounts: account A's sign-out push is held INSIDE the RPC responder (`rpcResponders[name] = (_) async { await completer.future; ... }`; `SyncStubServer.hold` matches table requests only), the owner swaps to B, the push resumes: B's outbox and box are untouched and A's entries are not re-created. And `test/ai_coach/coach_card_outcome_outbox_test.dart` (pure, `debugPushOverride`): cap, age, same id replaces, a non-UUID id refused, owner change refused, an answer (true and false) removes, a `PostgrestException` counts a try and drops at 5, another throw keeps the entry with its count, one telemetry event per IST day, `fromSignOut` writes nothing back, the kill switch.
5. Dart `test/sync/coach_card_outcome_restore_test.dart`: `coachRestoredCardLink` over null / object / array shapes and junk elements (a `queued` element with a non-String `intent_id`, the `legacy_log_actions` marker, a tile record: no ref); through `_applyKeyedCoachRows`: a keyed and an unkeyed cloud row get the link, an existing local row is not touched; switch off = byte-identical row.
6. `test/ai_coach/queued_line_settlement_rules_test.dart` extended: the `unrecorded` rule and the four restored words; a ref with no outcome unchanged.
7. Parity: the four outcome strings in the migration, `CoachCardOutcome` and the restore reader are one list (a source test reading the `.sql`); `CoachCardOutcome.fromActionResult` covers every `CoachActionResult` constant (core does not import the feature file, so the strings are pinned by this test).
8. Existing pins updated in the same commit: `test/contracts/sync_service_public_api_snapshot_test.dart` (`expectedPublicApi` gains `pushCoachCardOutcomes` only; `coachRestoredCardLink` is a top-level function); `test/contracts/signout_late_teardown_gate_behavioral_test.dart` (a third teardown pin beside `pushCoachChatClearedAt(` at `:458`).
9. Before any edit: `grep -rn` the test tree for literals on the edited files (`coachRowFromCloud`, `IntentFact`, `toolCallsLog`, line-window pins on `tool-loop.ts`, `sync_coach.dart`, `pending_tool_intents_provider.dart`, `queued_line_settlement.dart`); a pin that moves is repointed, never loosened.
10. `test/contracts/card_outcome_switch_reads_test.dart` (source, the pattern of `custom_food_lock_switch_reads_test.dart`): `disable_card_outcome_sync` is read in exactly the three places of 3e. Deno test 1 also asserts that the `legacy_log_actions` marker record (`ai-proxy/index.ts:1574-1580`, `queued`, no `intent_id`) carries no id.

## 5. Records

Diagnose doc `docs/diagnoses/2026-12-08-coach-card-outcome-lost-at-signout-<id>.md` (full template; tiers: client, Hive, Postgres schema (function), migrations, Edge Function code vs deploy, RLS, client to server contract). SoT registry: a new concept `coach_card_outcome` (writers: the notifier and the push; readers: the restore and the settlement), modelled on the sibling `recent_coach_actions` entry, with `behavioral_test_path:` (Gate 42 `check_sot_behavioral_test_paths.dart`), `sync_methods: [pushCoachCardOutcomes]` (`check_sync_fanout.dart` reads them), and the diagnose doc's `sot_registry_entry` as identifiers only (`check_sot_registry_citations.dart`); the outbox file is checked against `check_hive_first_pattern.dart`. Nested docs: `lib/features/ai_coach/CLAUDE.md` (`coach_queued_line_settlement` row: the residue line becomes the new behaviour), `supabase/functions/CLAUDE.md` if it lists the `tool_calls` record shape, `docs/architecture/sync.md` (the new push), `supabase/migrations/CLAUDE.md` table-writers registry (`ai_coach_interactions` row at `:158` gains the RPC), `docs/naming_conventions.md` (§4.7: the RPC name, the record keys `intent_id` / `intent_type` / `outcome` / `outcome_at`, the coachBox key `card_outcome_outbox`, the switch `disable_card_outcome_sync`). Diagnose tier 8 carries the live `has_function_privilege` result after the apply. OI-663 is closed by the merge (`closes-oi:`), with the device check (apply a card, sign out, sign in, read the bubble) owed by the founder after the apply, the deploy and the next APK.

## 6. Order of going live (each step is harmless without the next)

1. Build, CI green, B-pass (on the code and the draft SQL).
2. Founder go: apply the migration (a function only); the migration file and the ledger entry are committed on this branch; land the PR. `Supabase Integration Tests` runs `test/supabase/` and `test/edge_functions/` against the live project and this unit adds no test there, so the PR does not depend on the apply for a green CI; the apply comes first only because the migration file cannot be committed without it.
3. Founder go: deploy `ai-proxy` (records start to carry ids).
4. The next APK / web deploy starts to push outcomes and to read them at restore.

A client that pushes before step 2 gets a `PostgrestException` per pass and drops the entry at 5 tries (one telemetry event a day, no retry controller); before step 3 the function answers false and the entry is dropped; an old client with the new server stores ids with no outcomes, which reads as the neutral line.

## 7. Stated residue

- An outcome whose push never reached the cloud before the wipe (offline sign-out) reads the neutral line.
- A second device that restored a row BEFORE its outcome reached the cloud keeps the neutral line for that row (an existing local row is not rebuilt; true, never false).
- A card dismissed after its 1 h expiry reads `Dismissed.` on the device (the marker is written unconditionally, `tool_confirm_card.dart:77-81`) and the neutral line after a restore (`reject` records only an actionable card).
- With `kDisableCoachClientKeyRestore` set the legacy restore loop builds no link: the neutral line.
- **An answer of false is final** (the entry is dropped). False means: no row of the caller holds the card, the row is older than 8 days, or the outcome is already there. The one case that loses a real outcome: `ai-proxy`'s own row update failed (`index.ts:1588-1592`, logged only), so the row never got its `tool_calls`; a retry could not help (the record will never appear) and the bubble reads the neutral line.
- A `cloud_restore` row already in a box from a restore made BEFORE this build is not rebuilt, so it stays unlinked (neutral line) until the next sign-out and sign-in.
- The green pill is not re-drawn after a restore (it is a 2-minute, session-only signal by design, audit-fixwave F2); the sentence carries the outcome.
- The coach's own memory of the outcome on the server (the model reading `outcome` in a later turn) is not part of this unit; `recent_actions` (Landing 3c) stays the coach's source.
- OI-664 (other stale-shape texts and the legacy tag cards) is unchanged.
