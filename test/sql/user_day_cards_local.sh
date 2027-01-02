#!/usr/bin/env bash
# Local rehearsal of public.user_day_cards and record_day_cards (first month 2a-1) in a throwaway supabase/postgres
# container. Never touches prod. The live default privileges on new tables and functions are in the fixture, so the
# file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/user_day_cards_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/user_day_cards_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The applied migration, else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_user_day_cards.sql 2>/dev/null | head -1)"
DEFAULT_SQL="${DEFAULT_SQL:-$ROOT/supabase/local/drafts/user_day_cards.sql}"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="daycards-pgtest-$$"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -f "$FSQL" ] || { echo "MISSING FILE: $FSQL"; exit 2; }
echo "rehearsing: $FSQL"
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -v ON_ERROR_STOP=1 "$@"; }

docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || { echo "docker run failed"; exit 2; }
ok=0
for _ in $(seq 1 120); do
  if pg -c 'select 1' >/dev/null 2>&1; then ok=$((ok + 1)); [ "$ok" -ge 3 ] && break; else ok=0; fi
  sleep 1
done
[ "$ok" -ge 3 ] || { echo "postgres did not become ready"; exit 2; }

UA='aaaaaaaa-0000-0000-0000-00000000000a'
UB='bbbbbbbb-0000-0000-0000-00000000000b'

pg <<SQL || { echo "fixture failed"; exit 2; }
CREATE TABLE public.users (id uuid PRIMARY KEY);
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
CREATE POLICY u_sel ON public.users FOR SELECT USING ((SELECT auth.uid()) = id);
CREATE POLICY u_upd ON public.users FOR UPDATE USING ((SELECT auth.uid()) = id) WITH CHECK ((SELECT auth.uid()) = id);
CREATE POLICY u_del ON public.users FOR DELETE USING ((SELECT auth.uid()) = id);
GRANT SELECT, UPDATE, DELETE ON public.users TO authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated;
INSERT INTO public.users VALUES ('$UA'), ('$UB');
SQL

pg < "$FSQL" || { echo "the SQL file failed to apply"; exit 2; }
pg < "$FSQL" || { echo "the SQL file is not re-runnable"; exit 2; }

# Runs SQL as a role with the given JWT subject inside one transaction; prints the output or the error.
as_user() { # $1 role, $2 sub ('' for none), $3 sql
  local claims='{}'
  [ -n "$2" ] && claims="{\"sub\":\"$2\",\"role\":\"$1\"}"
  pg -t -A 2>&1 <<SQL
BEGIN;
SET LOCAL ROLE $1;
\o /dev/null
SELECT set_config('request.jwt.claims', '$claims', true);
SELECT set_config('request.jwt.claim.sub', '${2}', true);
\o
$3
COMMIT;
SQL
}
q() { pg -t -A -c "$1"; }
check() { # $1 name, $2 expected, $3 actual
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; FAILS=$((FAILS + 1)); fi
}
has() { case "$1" in *"$2"*) echo yes ;; *) echo "no: $1" ;; esac; }

save() { as_user authenticated "$1" "SELECT public.record_day_cards($2);"; }
days() { q "select coalesce((select days::text from public.user_day_cards where user_id='$1'), 'NONE')"; }

check "own row written" t "$(save $UA "'{\"2031-01-01\": {\"w\": \"Push\", \"m\": 48}}'")"
check "what was sent is stored" '{"2031-01-01": {"m": 48, "w": "Push"}}' "$(days $UA)"
q "update public.user_day_cards set updated_at = '2020-01-01' where user_id='$UA'"
check "a second send replaces it" t "$(save $UA "'{}'")"
check "replaced, one row" "{}|1" "$(days $UA)|$(q "select count(*) from public.user_day_cards")"
check "the server says when" t "$(q "select updated_at > now() - interval '1 minute' from public.user_day_cards where user_id='$UA'")"
check "B writes B" t "$(save $UB "'{\"b\": 1}'")"
check "A untouched" "{}" "$(days $UA)"

check "A sees one row" 1 "$(as_user authenticated $UA "select count(*) from public.user_day_cards;")"
check "A cannot change B" "" "$(as_user authenticated $UA "update public.user_day_cards set days = '{\"x\": 1}' where user_id='$UB';")"
check "B unchanged" '{"b": 1}' "$(days $UB)"
# Without a WHERE nothing is read, so only the update policy stands between A and B.
as_user authenticated $UA "update public.user_day_cards set days = '{\"all\": 1}';" >/dev/null
check "an update of everything changes A alone" '{"all": 1}|{"b": 1}' "$(days $UA)|$(days $UB)"
check "A cannot insert for B" yes "$(q "delete from public.user_day_cards where user_id='$UB'"; has "$(as_user authenticated $UA "insert into public.user_day_cards (user_id, days) values ('$UB', '{}');")" 'row-level security')"
check "A cannot hand the row over" yes "$(has "$(as_user authenticated $UA "update public.user_day_cards set user_id = '$UB';")" 'permission denied')"
check "no delete" yes "$(has "$(as_user authenticated $UA "delete from public.user_day_cards;")" 'permission denied')"

for bad in "'[]'" "'1'" "'null'" "NULL" "jsonb_build_object('a', repeat('x', 9000))"; do
  check "refused: $bad" yes "$(has "$(save $UA "$bad")" 'violates')"
done
check "8 KB is enough for 14 long days" t "$(save $UA "(select jsonb_object_agg('2031-01-' || lpad(n::text, 2, '0'), jsonb_build_object('w', repeat('प', 80), 'm', 120, 'x', repeat('प', 80))) from generate_series(1, 14) n)")"

check "nobody signed in" yes "$(has "$(save '' "'{}'")" 'no authenticated user')"
check "anon: function" yes "$(has "$(as_user anon '' "SELECT public.record_day_cards('{}');")" 'permission denied')"
check "anon: table" yes "$(has "$(as_user anon '' "SELECT count(*) FROM public.user_day_cards;")" 'permission denied')"
q "delete from public.users where id='$UA'"
check "gone with the account" 0 "$(q "select count(*) from public.user_day_cards where user_id='$UA'")"

[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
