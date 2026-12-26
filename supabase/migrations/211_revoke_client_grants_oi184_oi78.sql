-- Intent: Narrow the raw privileges that `anon` / `authenticated` hold by platform default
--   on 6 tables (OI-184) and the EXECUTE they hold on 4 plain-SQL functions (OI-78 + one
--   found live while measuring: cleanup_usage_counters), so default-deny RLS stops being
--   the ONLY thing between a client key and these objects.
-- Destructive?: no -- only REVOKEs privileges no client path uses; no row, column or
--   function body changes. Every real caller was verified (2026-12-15) to be service_role,
--   the table owner (pg_cron) or a SECURITY DEFINER function:
--     usage_counters / account_deletion_log / admin_metrics_daily / cron_call_log -- no
--       lib/ reference; Edge Functions use the service_role client; cleanup jobs run as
--       the owner from cron job db_maintenance_nightly.
--     subscriptions -- the app SELECTs its own rows (razorpay_service.dart, subscription_service.dart),
--       so `authenticated` KEEPS SELECT (RLS policy subscriptions_select_own scopes it).
--     promo_code_uses -- no lib/ reference; `authenticated` KEEPS SELECT to match the live
--       policy "Users can see own promo uses".
--     get_users_with_message_count / match_memories / morning_alert_pick_quarter -- sole callers
--       rolling-context, ai-proxy (via _shared/memory_retrieval) and morning-alert, all built
--       with createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY).
--     cleanup_usage_counters -- called only by the owner-run cron job; it DELETEs repo-wide.
--   Sequences cron_call_log_id_seq and admin_metrics_daily_id_seq (the only two behind these
--     tables) held anon/authenticated rwU live; Part 2b revokes them.
--   Client-write trigger path is UNCHANGED: the three SECURITY INVOKER cap triggers on
--     ai_coach_interactions return early for client-written channels and already hit 42501 on
--     consume_quota for 'app' (migration 130, 153:57-59); they keep SELECT on subscriptions.
-- Rollback strategy: inline -- see commented block at end of file
-- Linked diagnose-doc: docs/diagnoses/2026-12-15-revoke-client-grants-oi184-oi78-c4d9e1.md
--
-- WHY ROLES, NOT PUBLIC: Supabase provisions anon/authenticated with DIRECT grants (and
-- ALTER DEFAULT PRIVILEGES), so `REVOKE ... FROM PUBLIC` is a no-op for them (migration 130,
-- diagnose a9d3f1, feedback_revoke_from_public_not_role). Name the roles.
-- TRUNCATE is not covered by RLS at all; after this, anon/authenticated hold none.
-- Measured before this migration (live, read-only): all 6 tables gave anon AND authenticated
-- all 7 privileges (DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE), and the 4
-- functions were EXECUTE-able by both.

BEGIN;
SET LOCAL lock_timeout = '5s';

-- ============================================================================
-- Part 1 -- four RLS-on, zero-policy tables: nothing client-side may touch them.
-- service_role's grants are left exactly as they are.
-- ============================================================================
REVOKE ALL ON TABLE public.usage_counters       FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.account_deletion_log FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.admin_metrics_daily  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.cron_call_log        FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- Part 2 -- two tables with a real own-row SELECT policy: keep SELECT for
-- authenticated only, drop everything else (anon gets nothing).
-- ============================================================================
REVOKE ALL ON TABLE public.subscriptions    FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.subscriptions  TO authenticated;
REVOKE ALL ON TABLE public.promo_code_uses  FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.promo_code_uses TO authenticated;

-- ============================================================================
-- Part 2b -- the two serial sequences behind the tables above. REVOKE ON TABLE does not
-- reach them; live ACL gave anon + authenticated rwU (nextval/setval) on both. The other
-- four tables have no sequence (live, 2026-12-15).
-- ============================================================================
REVOKE ALL ON SEQUENCE public.cron_call_log_id_seq, public.admin_metrics_daily_id_seq
  FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- Part 3 -- four plain-SQL functions, service_role only (pattern of 090/091/117/130).
-- ============================================================================
REVOKE EXECUTE ON FUNCTION public.get_users_with_message_count(integer)
  FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.get_users_with_message_count(integer) TO service_role;

REVOKE EXECUTE ON FUNCTION public.match_memories(uuid, extensions.vector, integer, double precision)
  FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.match_memories(uuid, extensions.vector, integer, double precision) TO service_role;

REVOKE EXECUTE ON FUNCTION public.morning_alert_pick_quarter(date, text, boolean, integer, integer)
  FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.morning_alert_pick_quarter(date, text, boolean, integer, integer) TO service_role;

REVOKE EXECUTE ON FUNCTION public.cleanup_usage_counters()
  FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.cleanup_usage_counters() TO service_role;

COMMIT;

-- Rollback (NOT executed; restores the platform-default ACL if this must be undone):
-- GRANT ALL ON TABLE public.usage_counters, public.account_deletion_log,
--   public.admin_metrics_daily, public.cron_call_log, public.subscriptions,
--   public.promo_code_uses TO anon, authenticated;
-- GRANT ALL ON SEQUENCE public.cron_call_log_id_seq, public.admin_metrics_daily_id_seq
--   TO anon, authenticated;
-- GRANT EXECUTE ON FUNCTION public.get_users_with_message_count(integer),
--   public.match_memories(uuid, extensions.vector, integer, double precision),
--   public.morning_alert_pick_quarter(date, text, boolean, integer, integer),
--   public.cleanup_usage_counters() TO PUBLIC, anon, authenticated;
