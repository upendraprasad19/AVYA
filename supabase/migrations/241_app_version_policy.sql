-- Intent: public.app_version_policy, the oldest Android build our servers still work with (OI-668), 0 = every build
-- Destructive?: no   -- one new table
-- Rollback strategy: inline   -- instant: UPDATE public.app_version_policy SET min_supported_build = 0; full: the block at the end
-- Linked diagnose-doc: n/a   -- a new store, not a bug fix; plan docs/plans/android-update-prompt.md

-- Rehearsed by test/sql/app_version_policy_local.sh. A second run changes nothing. How to use it: docs/operations/VERSION_FLOOR.md

DO $mig$
DECLARE
  p text;
  r text;
BEGIN
  SET LOCAL lock_timeout = '5s';

  -- A floor above what is out would lock everybody out with nothing to install: the check refuses it.
  -- 'android_test' is read only by a build made for trying the screen on a phone.
  CREATE TABLE IF NOT EXISTS public.app_version_policy (
    platform               text    PRIMARY KEY CHECK (platform IN ('android', 'android_test')),
    min_supported_build    integer NOT NULL DEFAULT 0,
    latest_published_build integer NOT NULL DEFAULT 0,
    CONSTRAINT app_version_policy_floor_is_out CHECK (min_supported_build BETWEEN 0 AND latest_published_build)
  );
  INSERT INTO public.app_version_policy (platform) VALUES ('android'), ('android_test') ON CONFLICT (platform) DO NOTHING;

  -- Asked before sign-in, with the public key; nothing in it is private. Nobody writes it over the API.
  ALTER TABLE public.app_version_policy ENABLE ROW LEVEL SECURITY;
  DROP POLICY IF EXISTS app_version_policy_read ON public.app_version_policy;
  CREATE POLICY app_version_policy_read ON public.app_version_policy FOR SELECT TO anon, authenticated USING (true);
  REVOKE ALL ON TABLE public.app_version_policy FROM PUBLIC, anon, authenticated, service_role;
  GRANT SELECT ON TABLE public.app_version_policy TO anon, authenticated;

  -- What depends on the project and not on this file: the default privileges a new table receives.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    FOREACH r IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
      IF has_table_privilege(r, 'public.app_version_policy', p) <> (p = 'SELECT' AND r <> 'service_role') THEN
        RAISE EXCEPTION 'app_version_policy: % privilege % is wrong', r, p;
      END IF;
    END LOOP;
  END LOOP;
END
$mig$;

-- Rollback, full:
-- DROP TABLE IF EXISTS public.app_version_policy;
