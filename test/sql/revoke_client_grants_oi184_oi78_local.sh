#!/usr/bin/env bash
# Local rehearsal of the OI-184 + OI-78 grant revoke in a throwaway supabase/postgres container.
# Never touches prod. Fixture = the 6 tables + 4 functions (stub bodies) created the way live creates them
# (as postgres, so the platform default privileges apply), then the SQL file is applied VERBATIM, twice.
# Usage: bash test/sql/revoke_client_grants_oi184_oi78_local.sh   (exit 0 = every case passed)
#        FSQL=<mutated copy> bash ...                             (must go red)
set -u -o pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_revoke_client_grants_oi184_oi78.sql 2>/dev/null | head -1)"
FSQL="${FSQL:-$DEFAULT_SQL}"; VERIFY="$HERE/revoke_client_grants_oi184_oi78_live_verify.sql"
C="oi184-pgtest"; IMG="public.ecr.aws/supabase/postgres:17.6.1.084"; FAILS=0
trap 'docker rm -f "$C" >/dev/null 2>&1 || true' EXIT
[ -f "$FSQL" ] || { echo "MISSING FILE: $FSQL"; exit 2; }
echo "rehearsing: $FSQL"
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image missing"; exit 2; }
pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }
docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || exit 2
ok=0; for _ in $(seq 1 120); do if pg -c 'select 1' >/dev/null 2>&1; then ok=$((ok+1)); [ $ok -ge 3 ] && break; else ok=0; fi; sleep 1; done
[ $ok -ge 3 ] || { echo "postgres not ready"; exit 2; }
UA='aaaaaaaa-0000-0000-0000-00000000000a'; UB='bbbbbbbb-0000-0000-0000-00000000000b'
pg <<SQL || { echo "fixture failed"; exit 2; }
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;
CREATE TABLE public.usage_counters (id serial primary key, user_id uuid, used int);
CREATE TABLE public.account_deletion_log (id serial primary key);
CREATE TABLE public.admin_metrics_daily (id serial primary key);
CREATE TABLE public.cron_call_log (id serial primary key);
CREATE TABLE public.subscriptions (id serial primary key, user_id uuid, status text);
CREATE TABLE public.promo_code_uses (id serial primary key, user_id uuid);
ALTER TABLE public.usage_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.account_deletion_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_metrics_daily ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cron_call_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.promo_code_uses ENABLE ROW LEVEL SECURITY;
CREATE POLICY subscriptions_select_own ON public.subscriptions FOR SELECT USING ((select auth.uid()) = user_id);
CREATE POLICY own_promo ON public.promo_code_uses FOR SELECT USING ((select auth.uid()) = user_id);
INSERT INTO public.subscriptions(user_id,status) VALUES ('$UA','active'),('$UB','active');
INSERT INTO public.usage_counters(user_id,used) VALUES ('$UA',1);
CREATE FUNCTION public.get_users_with_message_count(int) RETURNS int LANGUAGE sql STABLE AS 'select 1';
CREATE FUNCTION public.match_memories(uuid, extensions.vector, int, float8) RETURNS int LANGUAGE sql STABLE AS 'select 1';
CREATE FUNCTION public.morning_alert_pick_quarter(date,text,boolean,int,int) RETURNS int LANGUAGE sql STABLE AS 'select 1';
CREATE FUNCTION public.cleanup_usage_counters() RETURNS void LANGUAGE sql AS 'delete from public.usage_counters where false';
-- the platform default gives service_role EXECUTE on every new function; strip it so only the
-- migration's own GRANT ... TO service_role can restore it (else that line is unprotected)
REVOKE EXECUTE ON FUNCTION public.get_users_with_message_count(int), public.match_memories(uuid, extensions.vector, int, float8),
  public.morning_alert_pick_quarter(date,text,boolean,int,int), public.cleanup_usage_counters() FROM PUBLIC, service_role;
-- stand-in for the live SECURITY INVOKER cap triggers: read subscriptions as the caller
CREATE FUNCTION public.cap_probe() RETURNS bigint LANGUAGE sql STABLE AS 'select count(*) from public.subscriptions where status = ''active''';
GRANT EXECUTE ON FUNCTION public.cap_probe() TO authenticated;
SQL
chk() { # name, expected, actual
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (expected '$2', got '$3')"; FAILS=$((FAILS+1)); fi; }
asrole() { # role uid sql  -> full output (stdout+stderr), one session so SET ROLE + claims persist
  printf "set role %s;\nselect set_config('request.jwt.claim.sub','%s',false) \\g /dev/null\n%s;\n" "$1" "$2" "$3" \
   | docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -t -A -v ON_ERROR_STOP=0 2>&1; }
val() { asrole "$@" | grep -v '^$' | tail -1 | tr -d ' '; }
den() { asrole "$@" | grep -q 'permission denied' && echo denied || echo allowed; }
n=$(pg -t -A < "$VERIFY" | grep -c .); chk "premise: platform default leaves violations BEFORE apply" "yes" "$([ "$n" -gt 0 ] && echo yes || echo no)"
echo "   (violations before: $n)"
pg < "$FSQL" || { echo "apply 1 failed"; exit 1; }
pg < "$FSQL" || { echo "apply 2 (idempotent re-run) failed"; exit 1; }
chk "verify returns 0 violations after apply" "0" "$(pg -t -A < "$VERIFY" | grep -c .)"
chk "authenticated: subscriptions SELECT own row only" "1" "$(val authenticated $UA 'select count(*) from public.subscriptions')"
chk "authenticated: invoker cap probe still reads subscriptions (own row via RLS)" "1" "$(val authenticated $UA 'select public.cap_probe()')"
chk "authenticated: subscriptions INSERT denied" "denied" "$(den authenticated $UA "insert into public.subscriptions(user_id,status) values ('$UA','active')")"
chk "authenticated: subscriptions TRUNCATE denied" "denied" "$(den authenticated $UA 'truncate public.subscriptions')"
chk "authenticated: promo_code_uses SELECT allowed" "0" "$(val authenticated $UA 'select count(*) from public.promo_code_uses')"
for t in usage_counters account_deletion_log admin_metrics_daily cron_call_log; do
  chk "authenticated: $t SELECT denied" "denied" "$(den authenticated $UA "select count(*) from public.$t")"
  chk "anon: $t SELECT denied" "denied" "$(den anon $UA "select count(*) from public.$t")"
done
chk "anon: subscriptions SELECT denied" "denied" "$(den anon $UA 'select count(*) from public.subscriptions')"
chk "authenticated: cleanup_usage_counters denied" "denied" "$(den authenticated $UA 'select public.cleanup_usage_counters()')"
chk "anon: match_memories denied" "denied" "$(den anon $UA "select public.match_memories('$UA'::uuid, null::extensions.vector, 1, 0.5)")"
for fn in "get_users_with_message_count(1)" "morning_alert_pick_quarter(current_date,'x',true,1,1)" "match_memories('$UA'::uuid, null::extensions.vector, 1, 0.5)"; do
  chk "authenticated: $fn denied" "denied" "$(den authenticated $UA "select public.$fn")"
  chk "service_role: $fn runs" "ok" "$(asrole service_role $UA "select public.$fn" | grep -q 'permission denied' && echo denied || echo ok)"
done
chk "authenticated: cleanup_usage_counters denied" "denied" "$(den authenticated $UA 'select public.cleanup_usage_counters()')"
chk "anon: promo_code_uses SELECT denied" "denied" "$(den anon $UA 'select count(*) from public.promo_code_uses')"
chk "anon: cron_call_log sequence nextval denied" "denied" "$(den anon $UA "select nextval('public.cron_call_log_id_seq')")"
chk "authenticated: admin_metrics_daily sequence setval denied" "denied" "$(den authenticated $UA "select setval('public.admin_metrics_daily_id_seq', 1000)")"
chk "service_role: usage_counters SELECT" "1" "$(val service_role $UA 'select count(*) from public.usage_counters')"
chk "service_role: cleanup_usage_counters runs" "" "$(val service_role $UA 'select public.cleanup_usage_counters()')"
chk "postgres (cron owner): cleanup_usage_counters runs" "" "$(pg -t -A -c 'select public.cleanup_usage_counters()')"
echo; [ "$FAILS" -eq 0 ] && { echo "ALL PASSED"; exit 0; } || { echo "$FAILS FAILED"; exit 1; }
