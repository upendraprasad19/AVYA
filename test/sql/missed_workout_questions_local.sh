#!/usr/bin/env bash
# Local rehearsal of public.missed_workout_questions and record_missed_question (first month 3a) in a throwaway supabase/postgres
# container. Never touches prod. The live default privileges on new tables and functions are in the fixture, so the
# file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/missed_workout_questions_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/missed_workout_questions_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The applied migration, else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_missed_workout_questions.sql 2>/dev/null | head -1)"
DEFAULT_SQL="${DEFAULT_SQL:-$ROOT/supabase/local/drafts/missed_workout_questions.sql}"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="missedq-pgtest-$$"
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

T=public.missed_workout_questions
TODAY="$(q "select (now() at time zone 'Asia/Kolkata')::date")"
W="$(q "select date_trunc('week', date '$TODAY' - 7)::date")"          # last week's Monday
D() { q "select date '$W' + $1"; }
# week, missed_on, part, answer, note, outcome as SQL literals
rec() { as_user authenticated "$1" "SELECT public.record_missed_question($2, $3, $4, $5, $6, $7);"; }
row() { q "select concat_ws('|', missed_on - week_start, coalesce(part_of_day,'-'), coalesce(answer,'-'), coalesce(note,'-'), coalesce(outcome,'-')) from $T where user_id='$1' and week_start='$2'"; }

check "asked" yes "$(has "$(rec $UA "'$W'" "'$(D 1)'" NULL NULL NULL NULL)" '"answer": null')"
check "asked, stored" "1|-|-|-|-" "$(row $UA "$W")"
rec $UA "'$W'" "'$(D 1)'" "'morning'" NULL NULL NULL >/dev/null
check "mornings" "1|morning|-|-|-" "$(row $UA "$W")"
rec $UA "'$W'" "'$(D 1)'" "'evening'" "'other'" "'exam'" NULL >/dev/null
check "answered; the first part of the day stays" "1|morning|other|exam|-" "$(row $UA "$W")"
check "a second phone gets the first answer" yes "$(has "$(rec $UA "'$W'" "'$(D 1)'" NULL "'no_time'" "'x'" "'moved'")" '"answer": "other"')"
check "its answer, note and outcome are dropped" "1|morning|other|exam|-" "$(row $UA "$W")"
rec $UA "'$W'" "'$(D 1)'" NULL "'other'" NULL "'done'" >/dev/null
check "the outcome of the same answer" "1|morning|other|exam|done" "$(row $UA "$W")"
rec $UA "'$W'" "'$(D 1)'" NULL "'other'" NULL "'not_now'" >/dev/null
check "the first outcome stays" "1|morning|other|exam|done" "$(row $UA "$W")"
check "another day of the week gets the first day back" yes "$(has "$(rec $UA "'$W'" "'$(D 3)'" NULL "'forgot'" NULL NULL)" "\"missed_on\": \"$(D 1)\"")"
check "and changes nothing" "1|morning|other|exam|done" "$(row $UA "$W")"
W0="$(q "select date '$W' - 7")"
check "the newest part of the day comes with another week" yes "$(has "$(rec $UA "'$W0'" "'$W0'" NULL NULL NULL NULL)" '"part_of_day": "morning"')"
check "B sees nothing of A" yes "$(has "$(rec $UB "'$W'" "'$(D 2)'" NULL NULL NULL NULL)" '"part_of_day": null')"
check "A sees two rows" 2 "$(as_user authenticated $UA "select count(*) from $T;")"
as_user authenticated $UA "update $T set answer = 'closed';" >/dev/null
check "an update of everything changes A alone" "2|-|-|-|-" "$(row $UB "$W")"

check "not a Monday" yes "$(has "$(rec $UB "'$(D 1)'" "'$(D 2)'" NULL NULL NULL NULL)" week_check)"
check "a Sunday" yes "$(has "$(rec $UB "'$W0'" "date '$W0' + 6" NULL NULL NULL NULL)" day_check)"
check "Saturday is fine" yes "$(has "$(rec $UB "'$W0'" "date '$W0' + 5" NULL NULL NULL NULL)" missed_on)"
check "the week before" yes "$(has "$(rec $UB "'$W'" "date '$W' - 1" NULL NULL NULL NULL)" day_check)"
check "too old" yes "$(has "$(rec $UB "date '$W' - 42" "date '$W' - 42" NULL NULL NULL NULL)" 'out of range')"
check "too far ahead" yes "$(has "$(rec $UB "date '$W' + 14" "date '$TODAY' + 2" NULL NULL NULL NULL)" 'out of range')"
check "no day" yes "$(has "$(rec $UB "'$W'" NULL NULL NULL NULL NULL)" 'out of range')"
W2="$(q "select date '$W' - 14")"
check "part of day" yes "$(has "$(rec $UB "'$W2'" "'$W2'" "'noon'" NULL NULL NULL)" part_check)"
check "answer" yes "$(has "$(rec $UB "'$W2'" "'$W2'" NULL "'bored'" NULL NULL)" answer_check)"
check "outcome" yes "$(has "$(rec $UB "'$W2'" "'$W2'" NULL "'no_time'" NULL "'x'")" outcome_check)"
check "note of 201" yes "$(has "$(rec $UB "'$W2'" "'$W2'" NULL "'other'" "repeat('प', 201)" NULL)" note_check)"
check "note of 200" yes "$(has "$(rec $UB "'$W2'" "'$W2'" NULL "'other'" "repeat('प', 200)" NULL)" '"answer": "other"')"

check "A cannot insert for B" yes "$(has "$(as_user authenticated $UA "insert into $T (user_id, week_start, missed_on) values ('$UB', date '$W' - 21, date '$W' - 21);")" 'row-level security')"
check "A cannot hand a row over" yes "$(has "$(as_user authenticated $UA "update $T set user_id = '$UB';")" 'permission denied')"
check "A cannot move a week" yes "$(has "$(as_user authenticated $UA "update $T set missed_on = missed_on;")" 'permission denied')"
check "no delete" yes "$(has "$(as_user authenticated $UA "delete from $T;")" 'permission denied')"
check "nobody signed in" yes "$(has "$(rec '' "'$W'" "'$W'" NULL NULL NULL NULL)" 'no authenticated user')"
check "anon: function" yes "$(has "$(as_user anon '' "SELECT public.record_missed_question('$W', '$W', NULL, NULL, NULL, NULL);")" 'permission denied')"
check "anon: table" yes "$(has "$(as_user anon '' "SELECT count(*) FROM $T;")" 'permission denied')"
q "delete from public.users where id='$UA'"
check "gone with the account" 0 "$(q "select count(*) from $T where user_id='$UA'")"

[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
