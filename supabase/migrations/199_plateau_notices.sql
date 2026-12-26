-- Intent: OI-538 Landing 4d-iii: plateau_notices, one row per (user, lift) the plateau push has fired for, so the push fires once per lift per plateau (founder decision 5); plateau-alert claims a row before it sends and clears it when the lift is no longer flat.
-- Destructive?: no   -- a new table; no existing row or column touched
-- Rollback strategy: inline   -- DROP TABLE public.plateau_notices; (plateau-alert must be rolled back to its previous payload first)
-- Linked diagnose-doc: docs/diagnoses/2026-12-02-plateau-push-once-per-lift-4d3a1f.md

-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed
-- here (test/sql/plateau_notices_local.sh). Then copied byte for byte to its minted number
-- (`sh scripts/mint_migration.sh plateau_notices`), applied with MCP apply_migration (one transaction), and committed
-- with backups/applied_migrations.json and a regenerated backups/live_schema_columns.json.
--
-- Service role only: RLS on with no policy, and every privilege revoked from PUBLIC, anon and authenticated. The app
-- never reads it. `lift_key` is the exact stored `exercise_name` the scan groups by. `delete-account` relies on the
-- cascade from public.users (delete-account/index.ts:411-419).

CREATE TABLE IF NOT EXISTS public.plateau_notices (
  user_id   uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  lift_key  text        NOT NULL,
  pushed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, lift_key)
);

ALTER TABLE public.plateau_notices ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.plateau_notices FROM PUBLIC;
REVOKE ALL ON TABLE public.plateau_notices FROM anon;
REVOKE ALL ON TABLE public.plateau_notices FROM authenticated;
-- Supabase's default privileges grant ALL on a new public table to service_role too; revoke first so the grant below
-- is the whole set (the claim is INSERT ... ON CONFLICT DO NOTHING RETURNING: INSERT + SELECT; cleanup is DELETE).
REVOKE ALL ON TABLE public.plateau_notices FROM service_role;
GRANT SELECT, INSERT, DELETE ON TABLE public.plateau_notices TO service_role;

DO $check$
DECLARE
  r text;
  p text;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] LOOP
      IF has_table_privilege(r, 'public.plateau_notices', p) THEN
        RAISE EXCEPTION 'plateau_notices: % still holds %', r, p;
      END IF;
    END LOOP;
  END LOOP;
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'DELETE'] LOOP
    IF NOT has_table_privilege('service_role', 'public.plateau_notices', p) THEN
      RAISE EXCEPTION 'plateau_notices: service_role is missing %', p;
    END IF;
  END LOOP;
  FOREACH p IN ARRAY ARRAY['UPDATE', 'TRUNCATE', 'REFERENCES', 'TRIGGER'] LOOP
    IF has_table_privilege('service_role', 'public.plateau_notices', p) THEN
      RAISE EXCEPTION 'plateau_notices: service_role holds % beyond SELECT, INSERT, DELETE', p;
    END IF;
  END LOOP;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.plateau_notices'::regclass) THEN
    RAISE EXCEPTION 'plateau_notices: row level security is off';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
    WHERE i.indrelid = 'public.plateau_notices'::regclass AND i.indisprimary
      AND (SELECT array_agg(a.attname::text ORDER BY k.ord)
           FROM unnest(i.indkey) WITH ORDINALITY k(attnum, ord)
           JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum) = ARRAY['user_id', 'lift_key']
  ) THEN
    RAISE EXCEPTION 'plateau_notices: primary key is not (user_id, lift_key)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'plateau_notices'
                 AND column_name = 'pushed_at' AND data_type = 'timestamp with time zone' AND is_nullable = 'NO') THEN
    RAISE EXCEPTION 'plateau_notices: pushed_at is not timestamptz NOT NULL';
  END IF;
END
$check$;

-- Rollback (inline):
-- DROP TABLE public.plateau_notices;
