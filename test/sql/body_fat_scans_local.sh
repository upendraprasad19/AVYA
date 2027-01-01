#!/bin/sh
# Local proof of the body_fat_scans migration. LOCAL ONLY: it creates and drops databases inside ONE docker container
# and never connects to the live project.
#
#   sh test/sql/body_fat_scans_local.sh [file]
set -eu
CONTAINER=as6c-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG=$(ls "$ROOT"/supabase/migrations/*_body_fat_scans.sql 2>/dev/null | head -1 || true)
FILE="${1:-${MIG:-$ROOT/supabase/local/drafts/body_fat_scans.sql}}"
# The later rule (PRO: 3 a day) is applied on top, as it was live.
DAILY=$(ls "$ROOT"/supabase/migrations/*_body_fat_scans_pro_daily.sql 2>/dev/null | head -1 || true)
DAILY="${DAILY:-$ROOT/supabase/local/drafts/body_fat_scans_pro_daily.sql}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=as6clocal public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

A=00000000-0000-4000-8000-00000000000a
B=00000000-0000-4000-8000-00000000000b

replica() {
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<SQL
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS \$\$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid \$\$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
INSERT INTO public.users VALUES ('$A'), ('$B');
SQL
}

checks() {  # checks <db> <file>
  db=$1
  for n in 1 2; do cat "$2" "$DAILY" | psql_db "$db" --single-transaction >"$WORK/out" 2>&1 || { echo "apply $n: $(tail -2 "$WORK/out")"; return 1; }; done
  is() { got=$(psql_db "$db" -c "$3" 2>&1 | tail -1); [ "$got" = "$2" ] || { echo "$1: got [$got], expected [$2]"; return 1; }; }
  refused() { got=$(psql_db "$db" -c "$3" 2>&1) && { echo "$1: not refused"; return 1; }; case "$got" in *"$2"*) ;; *) echo "$1: [$got]"; return 1 ;; esac; }
  S="SET ROLE service_role;"
  res() { echo "$S SELECT outcome FROM public.body_fat_scan_reserve('$1', $2, $3)"; }
  tok() { psql_db "$db" -c "SELECT reserved_token FROM public.body_fat_scans WHERE user_id = '$1'"; }
  fin() { echo "$S SELECT public.body_fat_scan_finish('$1', '$2', $3, $4)"; }
  set_() { echo "UPDATE public.body_fat_scans SET $2 WHERE user_id = '$1'; SELECT 'set'"; }
  R="'{\"bf_low\": 15}'"

  is 'first free' ok "$(res $A false NULL)" || return 1
  is 'while running' in_progress "$(res $A false NULL)" || return 1
  is 'wrong token' f "$(fin $A $B false "$R")" || return 1
  is 'release' t "$(fin $A "$(tok $A)" false NULL)" || return 1
  is 'released uses nothing' 't|t|1' "SELECT free_used_at IS NULL, reserved_token IS NULL AND reserved_at IS NULL, attempts FROM public.body_fat_scans WHERE user_id = '$A'" || return 1
  is 'again' ok "$(res $A false NULL)" || return 1
  is 'success' t "$(fin $A "$(tok $A)" false "$R")" || return 1
  is 'spent, cleared' 't|t|15' "SELECT free_used_at IS NOT NULL, reserved_token IS NULL AND reserved_at IS NULL, last_result ->> 'bf_low' FROM public.body_fat_scans WHERE user_id = '$A'" || return 1
  is 'free used' 'free_used|15|t' "$S SELECT outcome, result ->> 'bf_low', counted_at IS NOT NULL FROM public.body_fat_scan_reserve('$A', false, NULL)" || return 1
  is 'a new PRO scans at once' ok "$(res $A true NULL)" || return 1
  is 'PRO 1' t "$(fin $A "$(tok $A)" true "$R")" || return 1
  is 'second' ok "$(res $A true NULL)" || return 1
  is 'a failed PRO try' t "$(fin $A "$(tok $A)" true NULL)" || return 1
  is 'still second' ok "$(res $A true NULL)" || return 1
  is 'PRO 2' t "$(fin $A "$(tok $A)" true "$R")" || return 1
  is 'third' ok "$(set_ $A "attempts = 0"); $(res $A true NULL)" || return 1
  is 'PRO 3' t "$(fin $A "$(tok $A)" true "$R")" || return 1
  is 'fourth is refused' 'rate_limited|15' "$S SELECT outcome, result ->> 'bf_low' FROM public.body_fat_scan_reserve('$A', true, NULL)" || return 1
  is 'a new day' ok "$(set_ $A "pro_day = pro_day - 1, attempt_day = attempt_day - 1"); $(res $A true NULL)" || return 1
  is 'PRO after midnight' t "$(fin $A "$(tok $A)" true "$R")" || return 1
  is 'counts from one again' 1 "SELECT pro_results FROM public.body_fat_scans WHERE user_id = '$A'" || return 1
  # A PRO who then lapses has never used a free one.
  is 'PRO spends no free one' ok "$(res $B true NULL)" || return 1
  is 'B success' t "$(fin $B "$(tok $B)" true "$R")" || return 1
  is 'lapsed PRO has the free one' ok "$(res $B false NULL)" || return 1
  is 'B release' t "$(fin $B "$(tok $B)" false NULL)" || return 1
  is 'a free try' ok "$(res $B false NULL)" || return 1
  old=$(tok $B)
  is 'a stale reservation is taken over' ok "$(set_ $B "reserved_at = now() - interval '6 minutes'"); $(res $B false NULL)" || return 1
  is 'the old token finishes nothing' f "$(fin $B "$old" false "$R")" || return 1
  is 'B release 2' t "$(fin $B "$(tok $B)" false NULL)" || return 1
  is 'fifth' ok "$(set_ $B "attempts = 4, attempt_day = (now() AT TIME ZONE 'Asia/Kolkata')::date"); $(res $B false NULL)" || return 1
  is 'B release 3' t "$(fin $B "$(tok $B)" false NULL)" || return 1
  is 'sixth' too_many "$(res $B false NULL)" || return 1
  is 'a new day' ok "$(set_ $B "attempt_day = attempt_day - 1"); $(res $B false NULL)" || return 1
  is 'counts from one' 1 "SELECT attempts FROM public.body_fat_scans WHERE user_id = '$B'" || return 1
  is 'B release 3b' t "$(fin $B "$(tok $B)" false NULL)" || return 1
  is 'fifteen free tries in all' too_many "$(set_ $B "free_attempts = 15, attempts = 0"); $(res $B false NULL)" || return 1
  is 'not for PRO' ok "$(res $B true NULL)" || return 1
  is 'B release 4' t "$(fin $B "$(tok $B)" true NULL)" || return 1
  is 'own row only' 1 "SET ROLE authenticated; SET request.jwt.claim.sub = '$A'; SELECT count(*) FROM public.body_fat_scans" || return 1
  refused 'no write by a user' 'permission denied' "SET ROLE authenticated; UPDATE public.body_fat_scans SET free_used_at = NULL" || return 1
  refused 'no reserve by a user' 'permission denied' "SET ROLE authenticated; SELECT * FROM public.body_fat_scan_reserve('$A', true, NULL)" || return 1
  refused 'no finish by a user' 'permission denied' "SET ROLE anon; SELECT public.body_fat_scan_finish('$A', '$A', false, NULL)" || return 1
  is 'account deletion' 1 "DELETE FROM public.users WHERE id = '$A'; SELECT count(*) FROM public.body_fat_scans" || return 1
}

replica bf_main
checks bf_main "$FILE" && echo "all checks green"
