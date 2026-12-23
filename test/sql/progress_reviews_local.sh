#!/bin/sh
# Local proof of the progress_reviews migration (AS6c, OI-300). LOCAL ONLY: it creates and drops databases inside ONE
# docker container and never connects to the live project.
#
#   sh test/sql/progress_reviews_local.sh [file]   # default: the minted migration if present, else the draft
#
# (1) the file applied twice; (2) the cases below; (3) two real sessions storing one period at once; (4) mutants, each on
# a fresh database: each must fail (1) to (3). NO_MUTANTS=1 stops before (4).
set -eu
CONTAINER=as6c-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG=$(ls "$ROOT"/supabase/migrations/*_progress_reviews.sql 2>/dev/null | head -1 || true)
FILE="${1:-${MIG:-$ROOT/supabase/local/drafts/progress_reviews.sql}}"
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
-- Supabase's default grants (a database created here lacks them, so a missing REVOKE would show nothing).
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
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
  for n in 1 2; do psql_db "$db" --single-transaction < "$2" >"$WORK/out" 2>&1 || { echo "apply $n: $(tail -2 "$WORK/out")"; return 1; }; done
  # is <name> <expected> <sql>: the last line; refused <name> <text of the error> <sql>
  is() { got=$(psql_db "$db" -c "$3" 2>&1 | tail -1); [ "$got" = "$2" ] || { echo "$1: got [$got], expected [$2]"; return 1; }; }
  refused() { got=$(psql_db "$db" -c "$3" 2>&1) && { echo "$1: not refused"; return 1; }; case "$got" in *"$2"*) ;; *) echo "$1: [$got]"; return 1 ;; esac; }
  put() { echo "SET ROLE service_role; INSERT INTO public.progress_reviews (user_id, period_key, review) VALUES ('$1', '$2', '$3')"; }
  OKR='{"headline": {"text": "x"}}'
  # The write of the function: a conflict changes nothing.
  is 'first write' INSERT "$(put $A free_lifetime "$OKR") ON CONFLICT (user_id, period_key) DO NOTHING RETURNING 'INSERT'" || return 1
  is 'second write' '' "$(put $A free_lifetime '{"headline": {"text": "second"}}') ON CONFLICT (user_id, period_key) DO NOTHING RETURNING 'INSERT'" || return 1
  is 'the first stays' 'x|t|t' "SET ROLE service_role; SELECT review -> 'headline' ->> 'text', id IS NOT NULL, created_at IS NOT NULL FROM public.progress_reviews" || return 1
  refused 'the quota' progress_reviews_user_period_key "$(put $A free_lifetime "$OKR")" || return 1
  is 'another period, another user' 3 "$(put $A pro_2026-12 "$OKR"); $(put $B free_lifetime "$OKR"); SELECT count(*) FROM public.progress_reviews" || return 1
  for bad in pro_2026-13 pro_2026-00 pro_26-01 pro_2026-1 free '' xfree_lifetime pro_2026-011; do
    refused "period $bad" progress_reviews_period_check "$(put $B "$bad" "$OKR")" || return 1
  done
  for bad in '[]' '"x"' '{}' '{"headline": "x"}' '{"headline": null}' "{\"headline\": {}, \"x\": \"$(head -c 20001 /dev/zero | tr '\0' a)\"}"; do
    refused "review $(echo "$bad" | cut -c1-30)" progress_reviews_review_check "$(put $B pro_2026-01 "$bad")" || return 1
  done
  is 'a review just under the limit' 1 "$(put $B pro_2026-01 "{\"headline\": {}, \"x\": \"$(head -c 19970 /dev/zero | tr '\0' a)\"}"); SELECT 1" || return 1
  refused 'no such user' 'foreign key' "$(put 00000000-0000-4000-8000-0000000000ff free_lifetime "$OKR")" || return 1
  # Access.
  as() { echo "SET request.jwt.claim.sub = '$1'; SET ROLE authenticated;"; }
  is 'own rows only' "$A|2" "$(as $A) SELECT min(user_id::text), count(*) FROM public.progress_reviews" || return 1
  is 'no user, no row' 0 "SET ROLE authenticated; SELECT count(*) FROM public.progress_reviews" || return 1
  for q in "INSERT INTO public.progress_reviews (user_id, period_key, review) VALUES ('$A', 'pro_2030-01', '$OKR')" \
           "UPDATE public.progress_reviews SET period_key = 'pro_2030-01'" "DELETE FROM public.progress_reviews" "TRUNCATE public.progress_reviews"; do
    refused "authenticated: $q" 'permission denied' "$(as $A) $q" || return 1
    refused "anon: $q" 'permission denied' "SET ROLE anon; $q" || return 1
    case $q in INSERT*) ;; *) refused "service_role: $q" 'permission denied' "SET ROLE service_role; $q" || return 1 ;; esac
  done
  refused 'anon reads' 'permission denied' "SET ROLE anon; SELECT count(*) FROM public.progress_reviews" || return 1
  is 'RLS is on' t "SELECT relrowsecurity FROM pg_class WHERE oid = 'public.progress_reviews'::regclass" || return 1
  # Two sessions at once: the first holds its insert open for 2 s, the second must wait and then store nothing.
  W() { echo "SET ROLE service_role; INSERT INTO public.progress_reviews (user_id, period_key, review) VALUES ('$A', 'pro_2027-01', '{\"headline\": {\"text\": \"$1\"}}') ON CONFLICT (user_id, period_key) DO NOTHING;"; }
  { echo "BEGIN;"; W first; echo "SELECT pg_sleep(2); COMMIT;"; } | psql_db "$db" >"$WORK/a" 2>&1 &
  pid=$!; sleep 1
  { W second; echo "SELECT review -> 'headline' ->> 'text' FROM public.progress_reviews WHERE period_key = 'pro_2027-01';"; } | psql_db "$db" >"$WORK/b" 2>&1 || { echo "race: $(cat "$WORK/b")"; return 1; }
  wait $pid || { echo "race: $(cat "$WORK/a")"; return 1; }
  [ "$(cat "$WORK/b")" = first ] || { echo "race: [$(cat "$WORK/b")]"; return 1; }
  # A deleted account.
  is 'cascade' "$B" "DELETE FROM public.users WHERE id = '$A'; SELECT DISTINCT user_id FROM public.progress_reviews" || return 1
}

replica pr_main
checks pr_main "$FILE" || { echo "FAIL: $FILE"; exit 1; }
echo "OK: applied twice, the quota, the checks, the access, two sessions at once, the cascade"
[ "${NO_MUTANTS:-}" = 1 ] && exit 0

FAILED=0; COUNT=0
mutant() {  # mutant <name> <old> <new>
  COUNT=$((COUNT + 1))
  OLD="$2" NEW="$3" python3 - "$FILE" "$WORK/mutant.sql" <<'PY'
import os, sys
s = open(sys.argv[1]).read(); old, new = os.environ['OLD'], os.environ['NEW']
assert s.count(old) == 1, f'{s.count(old)} x {old!r}'
open(sys.argv[2], 'w').write(s.replace(old, new))
PY
  replica pr_mutant
  if out=$(checks pr_mutant "$WORK/mutant.sql"); then echo "SURVIVED: $1"; FAILED=1; else echo "caught: $1 ($(echo "$out" | head -1 | cut -c1-90))"; fi
}
mutant unique 'period_key UNIQUE (user_id, period_key)' 'period_key UNIQUE (id, user_id, period_key)'
mutant cascade 'ON DELETE CASCADE' ''
mutant month_13 '1[0-2]))$' '1[0-3]))$'
mutant month_00 '0[1-9]' '0[0-9]'
mutant period_start "'^(free" "'(free"
mutant period_end "1[0-2]))\$'" "1[0-2]))'"
mutant headline "AND jsonb_typeof(review -> 'headline') IS NOT DISTINCT FROM 'object'" ''
mutant headline_null "IS NOT DISTINCT FROM 'object'" "= 'object'"
mutant size '<= 20000)' '<= 30000)'
mutant size_low '<= 20000)' '<= 19000)'
mutant rls 'ALTER TABLE public.progress_reviews ENABLE ROW LEVEL SECURITY;' ''
mutant own_rows 'USING ((SELECT auth.uid()) = user_id)' 'USING (true)'
mutant revoke_anon 'PUBLIC, anon, authenticated, service_role;' 'PUBLIC, authenticated, service_role;'
mutant revoke_service 'PUBLIC, anon, authenticated, service_role;' 'PUBLIC, anon, authenticated;'
mutant grant_client 'GRANT SELECT ON TABLE public.progress_reviews TO authenticated;' ''
mutant grant_service 'GRANT SELECT, INSERT ON TABLE' 'GRANT SELECT ON TABLE'
mutant twice 'CREATE TABLE IF NOT EXISTS' 'CREATE TABLE'
mutant twice_policy 'DROP POLICY IF EXISTS progress_reviews_select_own ON public.progress_reviews;' ''
[ $FAILED = 0 ] || { echo "FAIL: a mutant survived"; exit 1; }
echo "OK: $COUNT mutants caught"
