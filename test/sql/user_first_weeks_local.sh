#!/usr/bin/env bash
# Local rehearsal of public.user_first_weeks and record_first_week (first month 4) in a throwaway supabase/postgres
# container. Never touches prod. The live default privileges on new tables and functions are in the fixture, so the
# file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/user_first_weeks_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/user_first_weeks_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The applied migration, else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_user_first_weeks.sql 2>/dev/null | head -1)"
DEFAULT_SQL="${DEFAULT_SQL:-$ROOT/supabase/local/drafts/user_first_weeks.sql}"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="firstweeks-pgtest-$$"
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

save() { as_user authenticated "$1" "SELECT public.record_first_week($2);"; }
marks() { q "select coalesce((select marks::text from public.user_first_weeks where user_id='$1'), 'NONE')"; }

check "an account of before asks: nothing" "{}|NONE" "$(save $UA "'{}'")|$(marks $UA)"
check "and gets no row by a mark either" "{}|NONE" "$(save $UA "'{\"meal\": \"2021-01-02\"}'")|$(marks $UA)"
check "sign-up" '{"started": "2021-01-01"}' "$(save $UA "'{\"started\": \"2021-01-01\"}'")"
check "a later mark is added" '{"meal": "2021-01-02", "started": "2021-01-01"}' "$(save $UA "'{\"meal\": \"2021-01-02\"}'")"
q "update public.user_first_weeks set updated_at = '2020-01-01' where user_id='$UA'"
check "the first day stands, and comes back" '{"meal": "2021-01-02", "started": "2021-01-01"}' "$(save $UA "'{\"meal\": \"2021-01-03\", \"started\": \"2021-02-01\"}'")"
check "nothing new, nothing written" "2020" "$(q "select extract(year from updated_at) from public.user_first_weeks where user_id='$UA'")"
check "asking writes nothing" '{"meal": "2021-01-02", "started": "2021-01-01"}|2020' "$(save $UA "'{}'")|$(q "select extract(year from updated_at) from public.user_first_weeks where user_id='$UA'")"
check "what is no mark is left out" '{"meal": "2021-01-02", "coach": "2021-01-03", "started": "2021-01-01"}' "$(save $UA "'{\"coach\": \"2021-01-03\", \"x\": \"2021-01-03\", \"workout\": 5, \"push_on\": \"soon\", \"time_set\": null, \"all_done\": \"2021-01-03x\", \"rest_asked\": [\"2021-01-03\"]}'")"
check "the server says when" t "$(q "select updated_at > now() - interval '1 minute' from public.user_first_weeks where user_id='$UA'")"
save $UB "'{\"started\": \"2021-01-05\", \"meal\": \"2021-01-06\"}'" >/dev/null
check "an earlier day brought late" '{"meal": "2021-01-04", "coach": "2021-01-07", "started": "2021-01-05"}' "$(save $UB "'{\"meal\": \"2021-01-04\", \"coach\": \"2021-01-07\"}'")"
D() { q "select ((now() at time zone 'Asia/Kolkata')::date + $1)::text"; }
check "no day after tomorrow" "{\"meal\": \"2021-01-04\", \"coach\": \"2021-01-07\", \"push_on\": \"$(D 1)\", \"started\": \"2021-01-05\"}" "$(save $UB "'{\"push_on\": \"$(D 1)\", \"workout\": \"$(D 2)\"}'")"
q "delete from public.user_first_weeks where user_id='$UB'"
for bad in "'[]'" "'1'" "'null'" "NULL"; do
  check "no object: $bad" '{"meal": "2021-01-02", "coach": "2021-01-03", "started": "2021-01-01"}' "$(save $UA "$bad")"
done
ALL="(select jsonb_object_agg(k, '2021-01-09') from unnest(array['started','rest_asked','time_asked','time_set','push_on','workout','meal','coach','all_done']) k)"
save $UB "$ALL" >/dev/null
check "every mark is taken" 9 "$(q "select count(*) from public.user_first_weeks f, jsonb_object_keys(f.marks) where user_id='$UB'")"
check "A untouched" 3 "$(q "select count(*) from public.user_first_weeks f, jsonb_object_keys(f.marks) where user_id='$UA'")"

check "A sees one row" 1 "$(as_user authenticated $UA "select count(*) from public.user_first_weeks;")"
as_user authenticated $UA "update public.user_first_weeks set marks = '{\"coach\": 1}';" >/dev/null
check "an update of everything changes A alone" '{"coach": 1}|9' "$(marks $UA)|$(q "select count(*) from public.user_first_weeks f, jsonb_object_keys(f.marks) where user_id='$UB'")"
check "A cannot insert for B" yes "$(q "delete from public.user_first_weeks where user_id='$UB'"; has "$(as_user authenticated $UA "insert into public.user_first_weeks (user_id, marks) values ('$UB', '{}');")" 'row-level security')"
check "A cannot hand the row over" yes "$(has "$(as_user authenticated $UA "update public.user_first_weeks set user_id = '$UB';")" 'permission denied')"
check "no delete" yes "$(has "$(as_user authenticated $UA "delete from public.user_first_weeks;")" 'permission denied')"
check "size" yes "$(has "$(as_user authenticated $UA "update public.user_first_weeks set marks = jsonb_build_object('meal', repeat('x', 1100));")" marks_check)"
check "no other name" yes "$(has "$(as_user authenticated $UA "update public.user_first_weeks set marks = '{\"x\": \"2021-01-01\"}';")" marks_check)"

check "nobody signed in" yes "$(has "$(save '' "'{}'")" 'no authenticated user')"
check "anon: function" yes "$(has "$(as_user anon '' "SELECT public.record_first_week('{}');")" 'permission denied')"
check "anon: table" yes "$(has "$(as_user anon '' "SELECT count(*) FROM public.user_first_weeks;")" 'permission denied')"
q "delete from public.users where id='$UA'"
check "gone with the account" 0 "$(q "select count(*) from public.user_first_weeks where user_id='$UA'")"

[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
