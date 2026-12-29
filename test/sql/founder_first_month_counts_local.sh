#!/usr/bin/env bash
# Local rehearsal of public.founder_first_month_counts (first month 6) in a throwaway supabase/postgres
# container. Never touches prod. The live default privileges on new tables and functions are in the fixture, so the
# file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/founder_first_month_counts_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/founder_first_month_counts_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The applied migration, else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_founder_first_month_counts.sql 2>/dev/null | head -1)"
DEFAULT_SQL="${DEFAULT_SQL:-$ROOT/supabase/local/drafts/founder_first_month_counts.sql}"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="firstmonth-pgtest-$$"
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


pg <<SQL || { echo "fixture failed"; exit 2; }
CREATE TABLE public.users (id uuid PRIMARY KEY, created_at timestamptz, onboarding_completed boolean, is_deleted boolean);
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
CREATE POLICY u_sel ON public.users FOR SELECT USING ((SELECT auth.uid()) = id);
CREATE POLICY u_upd ON public.users FOR UPDATE USING ((SELECT auth.uid()) = id) WITH CHECK ((SELECT auth.uid()) = id);
CREATE POLICY u_del ON public.users FOR DELETE USING ((SELECT auth.uid()) = id);
GRANT SELECT, UPDATE, DELETE ON public.users TO authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated;
CREATE TABLE public.user_open_days (user_id uuid, opened_on date);
CREATE TABLE public.user_first_weeks (user_id uuid, marks jsonb);
CREATE TABLE public.workout_logs (user_id uuid, date date);
CREATE TABLE public.nutrition_logs (user_id uuid, entries jsonb);
CREATE TABLE public.missed_workout_questions (user_id uuid, missed_on date, answer text, note text);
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


# Today is 2031-03-31. u N: who joined N days ago at noon IST.
u() { printf '00000000-0000-0000-0000-%012d' "$1"; }
join() { q "insert into public.users values ('$(u "$1")', '2031-03-31T12:00:00+05:30'::timestamptz - interval '$2 days', ${3:-true}, ${4:-null})"; }
n() { q "select public.founder_first_month_counts('2031-03-31')->>'$1'"; }

check "nothing: zeros, and nothing known of opening" "0||0|0||{}" "$(n joined)|$(n next_day)|$(n signed_up)|$(n three_workouts)|$(n month_here)|$(n missed)"

join 1 1; join 2 2; join 8 8; join 9 9; join 3 3 false; join 4 4; join 5 5; join 6 6 true true
q "insert into public.users values ('$(u 80)', '2031-03-23T00:00:00+05:30', true), ('$(u 81)', '2031-03-22T23:59:00+05:30', true)"
check "joined 8 to 2 days ago, by the Indian day; not a deleted one" 6 "$(n joined)"
check "finished sign-up" 5 "$(n signed_up)"
q "insert into public.test_accounts (user_id) values ('$(u 5)')"
check "a test account counts nowhere" "5|4" "$(n joined)|$(n signed_up)"

q "insert into public.user_open_days values ('$(u 4)', '2031-03-28'), ('$(u 8)', '2031-03-23'), ('$(u 5)', '2031-03-27')"
check "the next day: not the first, nor a later one" "1" "$(q "insert into public.user_open_days values ('$(u 2)', '2031-03-31')"; n next_day)"
q "delete from public.user_open_days where opened_on < '2031-03-25'"
check "not said while a next day is older than the first day recorded" "" "$(n next_day)"
q "insert into public.user_open_days values ('$(u 99)', '2031-03-24')"
check "said from then on" 1 "$(n next_day)"
check "no day recorded, or the first one after the next day: not known; a test account is not one of them" "4|1" "$(n next_unknown)|$(n marked)"
q "insert into public.user_open_days values ('$(u 3)', '2031-03-28')"
check "opened on the day of joining only: known, and not back" "3|1" "$(n next_unknown)|$(n next_day)"
q "delete from public.user_open_days where user_id = '$(u 3)'"

q "insert into public.user_first_weeks values ('$(u 2)', '{\"started\": \"x\", \"time_set\": \"x\", \"push_on\": \"x\"}'), ('$(u 4)', '{\"time_set\": \"x\"}'), ('$(u 9)', '{\"time_set\": \"x\"}'), ('$(u 5)', '{\"time_set\": \"x\"}')"
check "time, permission, and who has an older app" "2|1|2" "$(n time_set)|$(n push_on)|$(n older_app)"
q "insert into public.workout_logs values ('$(u 2)', '2031-03-30'), ('$(u 2)', '2031-03-31'), ('$(u 9)', '2031-03-30'), ('$(u 5)', '2031-03-30')"
check "a first workout" 1 "$(n first_workout)"
q "insert into public.nutrition_logs values ('$(u 2)', '[]'), ('$(u 3)', '[{}]'), ('$(u 4)', null), ('$(u 5)', '[{}]')"
check "a first meal: an emptied one is none" 2 "$(n first_meal)"

for i in 13 14 21 22; do join $i $i; for d in 1 2 3; do q "insert into public.workout_logs select '$(u $i)', '2031-03-31'::date - $i + $d"; done; done
check "14 to 21 days ago" "2|2" "$(n fortnight)|$(n three_workouts)"
q "delete from public.workout_logs where user_id = '$(u 21)'; insert into public.workout_logs values ('$(u 21)', '2031-03-10'), ('$(u 21)', '2031-03-10'), ('$(u 21)', '2031-03-23')"
check "three days, not three rows" "2|1" "$(n fortnight)|$(n three_workouts)"
q "insert into public.workout_logs values ('$(u 21)', '2031-03-24')"
check "within their 14 days" 1 "$(n three_workouts)"

for i in 28 29 35 36; do join $i $i; done
check "four weeks: left out while the record is younger" "|" "$(n month_joined)|$(n month_here)"
q "insert into public.user_open_days values ('$(u 99)', '2031-03-03'), ('$(u 29)', '2031-03-24'), ('$(u 35)', '2031-03-23'), ('$(u 28)', '2031-03-30')"
check "joined 35 to 29 days ago, here in the last seven days" "2|1|0" "$(n month_joined)|$(n month_here)|$(n month_unknown)"
q "delete from public.user_open_days where user_id = '$(u 35)'"
check "one of them on an older app" 1 "$(n month_unknown)"

q "insert into public.missed_workout_questions values ('$(u 1)', '2031-03-24', 'no_time', 'my words'), ('$(u 2)', '2031-03-30', 'no_time', null), ('$(u 2)', '2031-03-23', 'sick', null), ('$(u 3)', '2031-03-31', 'sick', null), ('$(u 3)', '2031-03-28', 'closed', null), ('$(u 3)', '2031-03-28', null, null), ('$(u 4)', '2031-03-28', 'other', 'my words'), ('$(u 5)', '2031-03-28', 'hurt', null), ('$(u 6)', '2031-03-28', 'hurt', null)"
check "why workouts were missed" '{"other": 1, "no_time": 2}' "$(n missed)"
check "never the words, nor an id" "0" "$(q "select count(*) from (select public.founder_first_month_counts('2031-03-31')::text t) x where t like '%words%' or t like '%0000-0000%'")"

for role in anon authenticated; do
  check "$role: function" yes "$(has "$(as_user $role "$(u 1)" "select public.founder_first_month_counts();")" 'permission denied')"
  check "$role: list" yes "$(has "$(as_user $role "$(u 1)" "select count(*) from public.test_accounts;")" 'permission denied')"
done
check "the service role runs it" yes "$(has "$(q "grant select on all tables in schema public to service_role; grant usage on schema public to service_role; begin; set local role service_role; select public.founder_first_month_counts('2031-03-31'); commit;")" '"joined": 5')"

[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
