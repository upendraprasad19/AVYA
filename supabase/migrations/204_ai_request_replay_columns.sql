-- Intent: OI-428 - add ai_coach_interactions.client_request_id (the id of ONE tap on a food, scan or cart AI call), replay_body (the exact response text of the finished run) and a UNIQUE partial index on (user_id, channel, client_request_id), so a re-send of the same tap can never reserve a second daily unit
-- Destructive?: no   -- adds two nullable columns, one CHECK that NULL passes, and one partial unique index over rows that are all NULL today; no row is rewritten
-- Rollback strategy: inline
-- Linked diagnose-doc: 5b1e0a

-- WHY. A gateway 502/503/504 that arrives AFTER the handler ran made the client send the
-- same request again (up to three more times), and every send INSERTed a new reservation
-- row, whose BEFORE INSERT trigger spent a daily unit (food text 10 free / 200 PRO,
-- scan + cart 4 free / 20 PRO, one shared budget). Founder decision 2026-12-06 (OI-428):
-- a request that failed at the gateway does not use up a daily unit; the retry is sent
-- once. Plan: docs/plans/ai-gateway-retry-no-double-spend.md (v4, three review rounds).
--
-- * The app sends one client_request_id per tap (req_ + 20 lowercase hex) on every send of
--   that tap; ai-proxy stores it on the reservation row and, for a re-send, answers from the
--   first run's row (replay_body) or refuses, and never INSERTs again.
-- * The UNIQUE index makes that structural: a second INSERT with the same (user, channel,
--   id) raises 23505 from the index AFTER the quota trigger ran in the same statement, and
--   the statement's own transaction rolls the trigger's consume_quota back, so the loser of
--   two concurrent first sends spends nothing (harness cases C5 and C5d, the second one with
--   two real sessions).
--   At the daily cap the trigger's P0001 answers first; nothing is spent either way.
-- * Nullable, no backfill: every existing row and every request from an app build without
--   the id stays NULL, and a partial index ignores NULLs, so two rows with no id never collide.
-- * replay_body holds the envelope {"h": sha256 of the full input, "b": the response text}.
--   It is written only for a request that carried an accepted id. ai_response and model_used
--   keep their meaning (rolling-context embeds ai_response into coach memory; two source
--   pins read the "success" stamp), so replay needs its own column.
-- * The CHECK mirrors _shared/request_replay.ts REQUEST_ID_PATTERN. The function drops a
--   malformed id before the INSERT, so the CHECK never rejects a request.
-- * No trigger change: the three BEFORE INSERT rate-limit triggers and
--   trg_suppress_redundant_updates read no column list. RLS is row-level only, so a client
--   can UPDATE these columns on its own rows (self only: lookups filter user_id; a forged
--   body only re-serves the caller's own earlier result and makes no model call).
-- * ONLY a plain INSERT is rolled back by the 23505. An upsert (INSERT ... ON CONFLICT DO
--   NOTHING, PostgREST resolution=ignore-duplicates) fires the BEFORE INSERT trigger before the
--   conflict check and SPENDS a unit per duplicate (harness case C14). The two reservation
--   sites in ai-proxy therefore use a plain insert, and a source pin keeps it so.
-- * lock_timeout: a blocked ACCESS EXCLUSIVE lock aborts instead of queueing every food,
--   scan and chat insert behind it (the OI-473 hang). The table is about 400 rows.

SET lock_timeout = '5s';

ALTER TABLE public.ai_coach_interactions
  ADD COLUMN IF NOT EXISTS client_request_id text NULL
    CONSTRAINT ai_coach_interactions_client_request_id_format
    CHECK (client_request_id IS NULL OR client_request_id ~ '^req_[0-9a-f]{20}$'),
  ADD COLUMN IF NOT EXISTS replay_body text NULL;

COMMENT ON COLUMN public.ai_coach_interactions.client_request_id IS
  'The id of one tap on a food, scan or cart AI call (req_ + 20 lowercase hex), sent by the app '
  'as client_request_id on every send of the tap and stored by ai-proxy on the reservation row. '
  'NULL = no id (older app builds, chat, server rows). Unique per (user_id, channel) while set. '
  'Not client_key (a coach turn key) and not the request_id of an error response. OI-428.';

COMMENT ON COLUMN public.ai_coach_interactions.replay_body IS
  'The envelope {"h": sha256 of the full input, "b": the exact response text} of a FINISHED '
  'request that carried a client_request_id; a re-send of the same tap with the same input '
  'is answered from it with no model call and no new unit. NULL otherwise. OI-428.';

CREATE UNIQUE INDEX IF NOT EXISTS uq_ai_coach_interactions_user_channel_request
  ON public.ai_coach_interactions (user_id, channel, client_request_id)
  WHERE client_request_id IS NOT NULL;

RESET lock_timeout;

-- Rollback (inline). Run after ai-proxy is redeployed to its previous version or
-- ENABLE_REQUEST_REPLAY is off (the function retries an INSERT once without the id when the
-- column is missing, but a clean order costs nothing). DROP COLUMN takes ACCESS EXCLUSIVE:
-- SET lock_timeout = '5s';
-- DROP INDEX IF EXISTS public.uq_ai_coach_interactions_user_channel_request;
-- ALTER TABLE public.ai_coach_interactions
--   DROP COLUMN IF EXISTS replay_body,
--   DROP COLUMN IF EXISTS client_request_id;
-- RESET lock_timeout;
