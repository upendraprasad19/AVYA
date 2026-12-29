#!/usr/bin/env bash
# Local rehearsal of public.user_weekly_aims and record_weekly_aims (first month 5) in a throwaway supabase/postgres
# container. Never touches prod. The live default privileges on new tables and functions are in the fixture, so the
# file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/user_weekly_aims_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/user_weekly_aims_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The applied migration, else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_user_weekly_aims.sql 2>/dev/null | head -1)"
DEFAULT_SQL="${DEFAULT_SQL:-$ROOT/supabase/local/drafts/user_weekly_aims.sql}"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="weeklyaims-pgtest-$$"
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

save() { as_user authenticated "$1" "SELECT public.record_weekly_aims($2);"; }
aims() { q "select coalesce((select aims::text from public.user_weekly_aims where user_id='$1'), 'NONE')"; }
D() { q "select ((now() at time zone 'Asia/Kolkata')::date + $1)::text"; }

check "asking: nothing, and no row" "{}|NONE" "$(save $UA "'{}'")|$(aims $UA)"
check "the first aim" '{"2021-01-04": {"g": 4, "k": "protein"}}' "$(save $UA "'{\"2021-01-04\": {\"k\": \"protein\", \"g\": 4}}'")"
check "an aim that was taken stands, a new week is added" '{"2021-01-04": {"g": 4, "k": "protein"}, "2021-01-11": {"d": "2021-01-11", "g": 1, "k": "workout", "n": "Push"}}' "$(save $UA "'{\"2021-01-04\": {\"k\": \"restart\", \"g\": 1}, \"2021-01-11\": {\"k\": \"workout\", \"g\": 1, \"d\": \"2021-01-11\", \"n\": \"Push\", \"x\": 5}}'")"
q "update public.user_weekly_aims set updated_at = '2020-01-01' where user_id='$UA'"
save $UA "'{\"2021-01-04\": {\"k\": \"restart\", \"g\": 1}}'" >/dev/null
check "nothing new, nothing written" "2020" "$(q "select extract(year from updated_at) from public.user_weekly_aims where user_id='$UA'")"
check "what is no aim is left out" '{"2021-02-08": {"g": 3, "k": "protein"}}' "$(save $UB "'{\"2021-02-08\": {\"k\": \"protein\", \"g\": 3}, \"soon\": {\"k\": \"protein\", \"g\": 3}, \"2021-02-01\": 5, \"2021-02-15\": {\"k\": \"win\", \"g\": 3}, \"2021-02-22\": {\"k\": \"protein\", \"g\": 9}, \"2021-03-01\": {\"k\": \"protein\", \"g\": \"3\"}, \"2021-03-08\": {\"k\": \"protein\"}, \"2021-03-15\": {\"k\": \"protein\", \"g\": [3]}, \"2021-03-22\": null}'")"
check "a name that is too long is left out" '{"2021-02-08": {"g": 3, "k": "protein"}}' "$(save $UB "jsonb_build_object('2021-02-15', jsonb_build_object('k', 'workout', 'g', 1, 'n', repeat('x', 400)))")"
check "next week and no later" "{\"2021-02-08\": {\"g\": 3, \"k\": \"protein\"}, \"$(D 8)\": {\"g\": 4, \"k\": \"protein\"}}" "$(save $UB "'{\"$(D 8)\": {\"k\": \"protein\", \"g\": 4}, \"$(D 9)\": {\"k\": \"protein\", \"g\": 4}}'")"
for i in 01 02 03 04 05 06 07 08 09; do save $UB "'{\"2022-01-$i\": {\"k\": \"protein\", \"g\": 4}}'" >/dev/null; done
check "the eight newest weeks" "8|2022-01-03" "$(q "select count(*), min(k) from public.user_weekly_aims a, jsonb_object_keys(a.aims) k where user_id='$UB'")"
check "the server says when" t "$(q "select updated_at > now() - interval '1 minute' from public.user_weekly_aims where user_id='$UB'")"
for bad in "'[]'" "'1'" "'null'" "NULL"; do
  check "no object: $bad" 2 "$(save $UA "$bad" >/dev/null; q "select count(*) from public.user_weekly_aims a, jsonb_object_keys(a.aims) where user_id='$UA'")"
done

q "delete from public.user_weekly_aims where user_id='$UB'"
check "at once too: the eight newest" "8|2022-01-03" "$(save $UB "(select jsonb_object_agg('2022-01-' || lpad(i::text, 2, '0'), '{\"k\": \"protein\", \"g\": 4}'::jsonb) from generate_series(1, 10) i)" >/dev/null; q "select count(*), min(k) from public.user_weekly_aims a, jsonb_object_keys(a.aims) k where user_id='$UB'")"

check "A sees one row" 1 "$(as_user authenticated $UA "select count(*) from public.user_weekly_aims;")"
as_user authenticated $UA "update public.user_weekly_aims set aims = '{}';" >/dev/null
check "an update of everything changes A alone" "{}|8" "$(aims $UA)|$(q "select count(*) from public.user_weekly_aims a, jsonb_object_keys(a.aims) where user_id='$UB'")"
check "A cannot insert for B" yes "$(q "delete from public.user_weekly_aims where user_id='$UB'"; has "$(as_user authenticated $UA "insert into public.user_weekly_aims (user_id, aims) values ('$UB', '{}');")" 'row-level security')"
check "A cannot hand the row over" yes "$(has "$(as_user authenticated $UA "update public.user_weekly_aims set user_id = '$UB';")" 'permission denied')"
check "no delete" yes "$(has "$(as_user authenticated $UA "delete from public.user_weekly_aims;")" 'permission denied')"
check "size" yes "$(has "$(as_user authenticated $UA "update public.user_weekly_aims set aims = jsonb_build_object('n', repeat('x', 5000));")" aims_check)"
check "an object" yes "$(has "$(as_user authenticated $UA "update public.user_weekly_aims set aims = '[]';")" aims_check)"

check "nobody signed in" yes "$(has "$(save '' "'{}'")" 'no authenticated user')"
check "anon: function" yes "$(has "$(as_user anon '' "SELECT public.record_weekly_aims('{}');")" 'permission denied')"
check "anon: table" yes "$(has "$(as_user anon '' "SELECT count(*) FROM public.user_weekly_aims;")" 'permission denied')"
q "delete from public.users where id='$UA'"
check "gone with the account" 0 "$(q "select count(*) from public.user_weekly_aims where user_id='$UA'")"

[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
