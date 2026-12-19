-- OI-624 / migration 203: the ROLLBACK as ONE DO block (diagnose 02f70d, Hermes L35 seat).
-- Not a migration. Use this instead of the commented BEGIN/COMMIT block at the end of
-- supabase/migrations/203_community_vote_integrity.sql when the SQL goes through a tool that may
-- wrap or split statements: a bare SET LOCAL outside one transaction only warns, and then each
-- DROP TRIGGER below would wait for ACCESS EXCLUSIVE on the supautils-listed auth, realtime and
-- storage tables with no cap. Inside one DO block the 5 s cap holds whatever the tool does.
-- It cannot restore the votes the purge already deleted. After running it by hand, record it:
-- backups/applied_migrations.json still says 203 is applied, so add a ledger note (or a
-- migration 204 holding this same text).
-- Lock-free emergency variant (no ACCESS EXCLUSIVE; run the DROPs off-peak afterwards): CREATE OR
-- REPLACE both functions with a body of RETURN NEW, then the two GRANTs below.
DO $rb$
BEGIN
  SET LOCAL lock_timeout = '5s';
  DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_foods;
  DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_foods;
  DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_exercises;
  DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_exercises;
  DROP TRIGGER IF EXISTS trg_refuse_own_community_vote ON public.community_reviews;
  DROP FUNCTION IF EXISTS public.purge_orphan_community_votes();
  DROP FUNCTION IF EXISTS public.refuse_own_community_vote();
  GRANT UPDATE ON public.community_reviews TO anon, authenticated;
  GRANT DELETE ON public.users TO anon, authenticated;
END
$rb$;
