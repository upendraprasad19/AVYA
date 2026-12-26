-- Intent: OI-663 - add the function set_coach_card_outcome(uuid, text), the one writer of a coach card's outcome (applied, applied_in_part, nothing_changed, dismissed) onto the card's own element of ai_coach_interactions.tool_calls, so a sign-out and sign-in can read it back
-- Destructive?: no   -- adds one function; no table, column, index or row is changed at apply time
-- Rollback strategy: inline
-- Linked diagnose-doc: 6c3d9e

-- WHY. A coach reply that queues a card ("Queued. Tap APPLY to log it.") is stored
-- with its tool call as {name, status: "queued", args}. Whether the user then applied
-- or dismissed the card lived only on the phone (the coach box), which a sign-out
-- wipes; after the next sign-in the restored bubble could only say "That card is no
-- longer open." (OI-654 residue, filed as OI-663). Founder decision 2026-12-08: record
-- the outcome in the cloud, on the message, in the existing tool_calls column.
-- Plan: docs/plan-reviews/oi663-coach-card-outcome.md (v4, three review rounds).
--
-- ai-proxy now stores the card's identity on the queued element (intent_id,
-- intent_type). This function adds `outcome` and `outcome_at` to that ONE element.
--
--   * SECURITY INVOKER + auth.uid() (the shape of migration 177): the caller's own-row
--     RLS applies (policy ai_coach_interactions_update_own) and the row is found by the
--     session user, never by a caller-supplied user id. `authenticated` already holds
--     UPDATE on its own rows; this narrows the write to one field of one element.
--   * Only an element that is an object with this intent_id AND status 'queued' is
--     touched; every other element, and the order, is kept as it is. tool_calls that
--     is not a JSON array (NULL, or the object proactive-coach-promotion writes) never
--     matches.
--   * FIRST WRITE WINS (NOT (e ? 'outcome')): a recorded outcome never changes. The
--     client only sends a terminal outcome, and a card cannot be applied after it was
--     dismissed.
--   * Returns true when the outcome was written. Returns false when no row of the
--     caller holds the card, the row is older than 8 days, or the outcome is already
--     there (the SET is then a no-op, the built-in suppress_redundant_updates_trigger
--     skips the row and ROW_COUNT is 0). The client treats both answers as final.
--   * 8 days bounds the scan to idx_ai_coach_user_created (user_id, created_at DESC).
--     The bound is on the REPLY row's age. A card can be applied or dismissed for one
--     hour after its reply (the client's intent TTL), and the client keeps an unsent
--     outcome for 7 days after the tap, so a pending outcome's reply is at most 7 days
--     and 1 hour old. An older reply returns false on purpose.
--   * Two cards of one row written at the same moment: under READ COMMITTED the second
--     UPDATE waits on the row lock and re-evaluates its SET on the new row version, so
--     neither outcome is lost (rehearsed, test/sql/coach_card_outcome_local.sh).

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

COMMENT ON FUNCTION public.set_coach_card_outcome(uuid, text) IS
  'Records the outcome of ONE coach card (applied, applied_in_part, nothing_changed, '
  'dismissed) on its queued element of ai_coach_interactions.tool_calls, for the session '
  'user, first write wins. Returns true when written. SECURITY INVOKER + auth.uid(). OI-663.';

-- Rollback (inline):
-- DROP FUNCTION IF EXISTS public.set_coach_card_outcome(uuid, text);
