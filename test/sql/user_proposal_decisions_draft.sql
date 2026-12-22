-- Intent: AS3b-1 decision log: public.user_proposal_decisions, one row per tap on a suggestion card (accepted, not now, too much, stop, resume), per change taken back (revert) or per measured outcome, so the answer survives a reinstall and reaches the user's other devices.
-- Destructive?: no   -- one new table with its policies, two indexes, one new trigger function in `private`; no existing table, row, column, function or grant is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end of this file; the client writes only with enable_proposals on (default OFF)
-- Linked diagnose-doc: n/a   -- a new store, not a bug fix; plan docs/plans/athlete-state-as3b1-decision-log.md section D3

-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed
-- here (test/sql/user_proposal_decisions_local.sh); after the founder's go it is copied byte for byte to its minted number.

-- ONE block, so the lock cap holds however the file is applied: the FK takes a SHARE ROW EXCLUSIVE lock on public.users
-- while the constraint is added; give up after 5 s instead of queueing app queries behind it. Any failure rolls the
-- whole file back, so a failed apply can be retried; after a successful one a second apply is refused (plain CREATE).
DO $mig$
DECLARE
  p text;
BEGIN
  SET LOCAL lock_timeout = '5s';

  -- 1. The table. An event is never edited: the client inserts with ON CONFLICT DO NOTHING on the primary key.
  --    `created_at` (the server's receipt time) orders the log across devices; the client never sends it, nor
  --    `updated_at`. `code` has no list, so a new suggestion needs no migration; the debug `fixture` is refused.
  CREATE TABLE public.user_proposal_decisions (
    user_id      uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    id           uuid        NOT NULL,
    code         text        NOT NULL,
    proposal_key text        NOT NULL,
    kind         text        NOT NULL,
    variant      text,
    ist_day      date        NOT NULL,
    seq          integer     NOT NULL,
    accept_id    uuid,
    payload      jsonb       NOT NULL DEFAULT '{}'::jsonb,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    deleted_at   timestamptz,
    PRIMARY KEY (user_id, id),
    CONSTRAINT user_proposal_decisions_code_check CHECK (code ~ '^[a-z][a-z0-9_]{0,23}$' AND code <> 'fixture'),
    CONSTRAINT user_proposal_decisions_key_check CHECK (char_length(proposal_key) BETWEEN 1 AND 200),
    CONSTRAINT user_proposal_decisions_kind_check CHECK (
      kind IN ('accepted', 'not_now', 'too_much', 'stop', 'resume', 'revert', 'outcome')),
    CONSTRAINT user_proposal_decisions_variant_check CHECK (
      (kind = 'accepted') = (variant IS NOT NULL) AND (variant IS NULL OR variant IN ('full', 'gentle'))),
    CONSTRAINT user_proposal_decisions_accept_check CHECK ((kind IN ('outcome', 'revert')) = (accept_id IS NOT NULL)),
    CONSTRAINT user_proposal_decisions_seq_check CHECK (seq >= 1),
    CONSTRAINT user_proposal_decisions_payload_check CHECK (
      jsonb_typeof(payload) = 'object' AND octet_length(payload::text) <= 4096)
  );

  -- One outcome per accept, whichever device measured it.
  CREATE UNIQUE INDEX uq_user_proposal_decisions_outcome
    ON public.user_proposal_decisions (user_id, accept_id) WHERE kind = 'outcome';

  -- The pull of what changed since a time (the founder's rule for every new synced table).
  CREATE INDEX idx_user_proposal_decisions_user_updated
    ON public.user_proposal_decisions (user_id, updated_at);

  -- 2. Own rows only: select and insert. No update or delete privilege: the log is append-only for the app; account
  --    deletion removes the rows through the FK cascade.
  ALTER TABLE public.user_proposal_decisions ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.user_proposal_decisions FROM PUBLIC;
  REVOKE ALL ON TABLE public.user_proposal_decisions FROM anon;
  REVOKE ALL ON TABLE public.user_proposal_decisions FROM authenticated;
  GRANT SELECT, INSERT ON TABLE public.user_proposal_decisions TO authenticated;

  CREATE POLICY user_proposal_decisions_select_own ON public.user_proposal_decisions
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  CREATE POLICY user_proposal_decisions_insert_own ON public.user_proposal_decisions
    FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);

  -- 3. updated_at follows every real change (an owner-side correction, a deleted_at); an identical update is dropped.
  CREATE FUNCTION private.user_proposal_decisions_touch()
  RETURNS trigger
  LANGUAGE plpgsql
  SECURITY INVOKER
  SET search_path = public, pg_temp
  AS $fn$
  BEGIN
    IF NEW IS NOT DISTINCT FROM OLD THEN
      RETURN NULL;
    END IF;
    NEW.updated_at := now();
    RETURN NEW;
  END;
  $fn$;
  REVOKE ALL ON FUNCTION private.user_proposal_decisions_touch() FROM PUBLIC, anon, authenticated;

  CREATE TRIGGER trg_user_proposal_decisions_touch
    BEFORE UPDATE ON public.user_proposal_decisions
    FOR EACH ROW EXECUTE FUNCTION private.user_proposal_decisions_touch();

  -- 4. The one part that depends on the project and not on this file: the default privileges a new table receives.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.user_proposal_decisions', p) THEN
      RAISE EXCEPTION 'user_proposal_decisions: anon holds %', p;
    END IF;
    IF has_table_privilege('authenticated', 'public.user_proposal_decisions', p) <> (p IN ('SELECT', 'INSERT')) THEN
      RAISE EXCEPTION 'user_proposal_decisions: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
END
$mig$;

-- Rollback (commented):
-- DROP TABLE public.user_proposal_decisions;
-- DROP FUNCTION private.user_proposal_decisions_touch();
