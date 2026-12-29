#!/usr/bin/env bash
# Local rehearsal of public.user_sick_days and record_sick_days (first month 3b) in a throwaway supabase/postgres
# container. Never touches prod. The live default privileges on new tables and functions are in the fixture, so the
# file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/user_sick_days_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/user_sick_days_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The applied migration, else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_user_sick_days.sql 2>/dev/null | head -1)"
DEFAULT_SQL="${DEFAULT_SQL:-$ROOT/supabase/local/drafts/user_sick_days.sql}"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="sickdays-pgtest-$$"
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

T=public.user_sick_days
NOW="$(q "select (extract(epoch from clock_timestamp()) * 1000)::bigint")"
rec() { as_user authenticated "$1" "SELECT public.record_sick_days($2, $3);"; }
row() { q "select coalesce((select days::text || '|' || changed_at from $T where user_id='$1'), 'NONE')"; }
A1="'{\"2031-01-01\": {\"p\": true}}'"
A2="'{\"2031-01-02\": {\"p\": false}}'"

check "nothing stored, only asked" "" "$(rec $UA NULL NULL)"
check "and nothing written" NONE "$(row $UA)"
check "first days" '{"at": 1000, "days": {"2031-01-01": {"p": true}}, "kept": true}' "$(rec $UA "$A1" 1000)"
check "asked again" '{"at": 1000, "days": {"2031-01-01": {"p": true}}, "kept": false}' "$(rec $UA NULL NULL)"
check "an older change loses and gets the newer days" '{"at": 1000, "days": {"2031-01-01": {"p": true}}, "kept": false}' "$(rec $UA "$A2" 999)"
check "nor does one of the same moment win" '{"at": 1000, "days": {"2031-01-01": {"p": true}}, "kept": false}' "$(rec $UA "$A2" 1000)"
check "the same days again are kept" yes "$(has "$(rec $UA "$A1" 1000)" '"kept": true')"
rec $UA "$A1" 7 >/dev/null
check "and never make the change older" "{\"2031-01-01\": {\"p\": true}}|1000" "$(row $UA)"
check "a newer change wins" '{"at": 1001, "days": {"2031-01-02": {"p": false}}, "kept": true}' "$(rec $UA "$A2" 1001)"
rec $UA "$A1" 99999999999999 >/dev/null
check "a clock far ahead is set back to the server's" t "$(q "select changed_at between $NOW and $NOW + 60000 from $T where user_id='$UA'")"
sleep 1
check "so the next change still wins" yes "$(has "$(rec $UA "$A2" 99999999999999)" '"kept": true')"
check "B has none" "" "$(rec $UB NULL NULL)"
rec $UB "$A1" 5 >/dev/null
check "B stored" '{"2031-01-01": {"p": true}}|5' "$(row $UB)"
check "A sees one row" 1 "$(as_user authenticated $UA "select count(*) from $T;")"
as_user authenticated $UA "update $T set days = '{}';" >/dev/null
check "an update of everything changes A alone" '{"2031-01-01": {"p": true}}|5' "$(row $UB)"

for bad in "'[]'" "'1'" "'null'" "jsonb_build_object('a', repeat('x', 263000))"; do
  check "refused: ${bad%%(*}" yes "$(has "$(rec $UA "$bad" 99999999999999)" 'violates')"
done
check "days without a time" yes "$(has "$(rec $UA "'{}'" NULL)" '"kept": ')"
q "delete from $T where user_id='$UA'"
check "days without a time are stored under the server's" t "$(rec $UA "'{}'" NULL >/dev/null; q "select changed_at >= $NOW from $T where user_id='$UA'")"

check "A cannot insert for B" yes "$(q "delete from $T where user_id='$UB'"; has "$(as_user authenticated $UA "insert into $T (user_id, days, changed_at) values ('$UB', '{}', 1);")" 'row-level security')"
check "a time no clock reaches" yes "$(has "$(as_user authenticated $UA "update $T set changed_at = 9223372036854775807;")" changed_at_check)"
check "A cannot hand the row over" yes "$(has "$(as_user authenticated $UA "update $T set user_id = '$UB';")" 'permission denied')"
check "no delete" yes "$(has "$(as_user authenticated $UA "delete from $T;")" 'permission denied')"
check "nobody signed in" yes "$(has "$(rec '' "'{}'" 1)" 'no authenticated user')"
check "anon: function" yes "$(has "$(as_user anon '' "SELECT public.record_sick_days('{}', 1);")" 'permission denied')"
check "anon: table" yes "$(has "$(as_user anon '' "SELECT count(*) FROM $T;")" 'permission denied')"
q "delete from public.users where id='$UA'"
check "gone with the account" 0 "$(q "select count(*) from $T where user_id='$UA'")"

[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
