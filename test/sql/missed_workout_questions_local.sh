#!/usr/bin/env bash
# Local rehearsal of public.missed_workout_questions and record_missed_question (first month 3a) and the server's three functions (3e) in a throwaway supabase/postgres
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
CREATE TABLE public.user_profile (user_id uuid PRIMARY KEY, preferred_workout_time text);
CREATE TABLE public.user_day_cards (user_id uuid PRIMARY KEY, days jsonb);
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
# 233: an answer about another day takes the week of a day the server only asked about.
FIX233="${FIX233:-$(ls "$ROOT"/supabase/migrations/233_missed_question_other_day.sql "$ROOT"/supabase/local/drafts/missed_question_other_day.sql 2>/dev/null | head -1)}"
pg < "$FIX233" || { echo "$FIX233 failed to apply"; exit 2; }
pg < "$FIX233" || { echo "$FIX233 is not re-runnable"; exit 2; }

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
check "A cannot move a week" yes "$(has "$(as_user authenticated $UA "update $T set week_start = week_start;")" 'permission denied')"
check "no delete" yes "$(has "$(as_user authenticated $UA "delete from $T;")" 'permission denied')"
check "nobody signed in" yes "$(has "$(rec '' "'$W'" "'$W'" NULL NULL NULL NULL)" 'no authenticated user')"
check "anon: function" yes "$(has "$(as_user anon '' "SELECT public.record_missed_question('$W', '$W', NULL, NULL, NULL, NULL);")" 'permission denied')"
check "anon: table" yes "$(has "$(as_user anon '' "SELECT count(*) FROM $T;")" 'permission denied')"
# ── The server's side (3e) ──
U() { printf 'cccccccc-0000-0000-0000-%012d' "$1"; }
q "truncate $T"
# number, usual time (SQL literal), has day cards, newest answer to mornings or evenings (SQL literal)
person() {
  q "insert into public.users values ('$(U "$1")'); insert into public.user_profile values ('$(U "$1")', $2);"
  [ "$3" = 1 ] && q "insert into public.user_day_cards values ('$(U "$1")', '{}')"
  [ "$4" = NULL ] || q "insert into $T (user_id, week_start, missed_on, part_of_day) values ('$(U "$1")', date '$W' - 7, date '$W' - 7, $4)"
  return 0
}
person 1 "'06:30'" 1 NULL
person 2 "'11:59:59'" 1 "'evening'"
person 3 "'12:00'" 1 "'morning'"
person 4 "'19:15'" 1 NULL
person 5 NULL 1 "'morning'"
person 6 NULL 1 "'evening'"
person 7 NULL 1 NULL
person 8 "'soon'" 1 "'morning'"
person 9 "'06:30'" 0 NULL
person 10 " ' 06:30 '" 1 NULL
due() { q "select coalesce(string_agg(ltrim(right(user_id::text, 12), '0'), ' ' order by user_id), '') from public.missed_question_due($1, $2, ${3:-NULL}, ${4:-NULL}, ${5:-1000})"; }
MON="date '$W'"; TUE="date '$W' + 1"; SAT="date '$W' + 5"; SUN="date '$W' + 6"
check "evening: who trains before noon" "1 2 5 8 10" "$(due "$TUE" true)"
check "the next morning: everybody else" "3 4 6 7" "$(due "$TUE" false)"
q "insert into $T (user_id, week_start, missed_on, part_of_day) values ('$(U 5)', date '$W' - 14, date '$W' - 14, 'evening')"
check "the newest part of the day counts" "1 2 5 8 10" "$(due "$TUE" true)"
check "Saturday is asked" "1 2 5 8 10" "$(due "$SAT" true)"
check "a Sunday is not" "" "$(due "$SUN" true)$(due "$SUN" false)"
check "only among the users given" "1 8" "$(due "$TUE" true "array['$(U 1)','$(U 8)','$(U 4)']::uuid[]")"
check "nobody given" "" "$(due "$TUE" true "'{}'::uuid[]")"
check "a page" "2 5" "$(due "$TUE" true NULL "'$(U 1)'" 2)"
check "a page of nothing is one" "1" "$(due "$TUE" true NULL NULL 0)"

claim() { q "select public.missed_question_claim('$(U "$1")', $2, $3)"; }
told() { q "select concat_ws('|', missed_on - week_start, told_at is not null, coalesce(answer,'-')) from $T where user_id='$(U "$1")' and week_start='$W'"; }
check "a dry claim" "t" "$(claim 1 "$TUE" true)"
check "writes nothing" "" "$(told 1)"
check "the claim" "t" "$(claim 1 "$TUE" false)"
check "takes the week" "1|t|-" "$(told 1)"
check "once" "f" "$(claim 1 "$TUE" false)$(q "select ''")"
check "a dry claim says so too" "f" "$(claim 1 "$TUE" true)"
check "no other day of that week" "ff" "$(claim 1 "$MON" false)$(claim 1 "$SAT" true)"
check "nor in the pick" "2 5 8 10" "$(due "$TUE" true)"
check "nor for another day" "2 5 8 10" "$(due "$SAT" true)"
check "the next week is free" "1 2 5 8 10" "$(due "$TUE + 7" true)"
q "select public.missed_question_release('$(U 1)', $MON)" >/dev/null
check "a release of another day does nothing" "1|t|-" "$(told 1)"
check "the release" "t" "$(q "select public.missed_question_release('$(U 1)', $TUE)")"
check "keeps the week for the day" "1|f|-" "$(told 1)"
check "and the day may be asked again" "1 2 5 8 10|2 5 8 10" "$(due "$TUE" true)|$(due "$SAT" true)"
check "again" "t" "$(claim 1 "$TUE" false)"
check "a release with no row" "f" "$(q "select public.missed_question_release('$(U 7)', $TUE)")"
check "a Sunday is never claimed" "ff" "$(claim 2 "$SUN" false)$(claim 2 "$SUN" true)"
check "nor no day" "f" "$(claim 2 NULL false)"

# Who is asked when: the fixture the app's own rule is held to.
FIX="$ROOT/supabase/functions/_shared/testdata/missed_question_person_fixture.json"
q "insert into public.users select ('dddddddd-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid from generate_series(1, 60) n"
pg <<SQL
CREATE TEMP TABLE f AS SELECT n, c->>'usual' usual, c->>'said' said, ('dddddddd-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid u
  FROM jsonb_array_elements(\$f\$$(cat "$FIX")\$f\$::jsonb->'cases') WITH ORDINALITY x(c, n);
INSERT INTO public.user_profile SELECT u, usual FROM f;
INSERT INTO public.user_day_cards SELECT u, '{}' FROM f;
INSERT INTO $T (user_id, week_start, missed_on, part_of_day) SELECT u, date '$W' - 7, date '$W' - 7, said FROM f WHERE said IS NOT NULL;
SQL
WANT="$(q "select string_agg(n::text, ' ' order by n) from jsonb_array_elements(\$f\$$(cat "$FIX")\$f\$::jsonb->'cases') with ordinality x(c, n) where (c->>'evening')::bool")"
D_IDS="(select array_agg(user_id) from public.user_profile where user_id::text like 'dddd%')"
check "the fixture: the evening" "$WANT" "$(due "$TUE" true "$D_IDS")"
check "the fixture: everybody is asked once" "$(q "select count(*) from public.user_profile where user_id::text like 'dddd%'")" "$(( $(due "$TUE" true "$D_IDS" | wc -w) + $(due "$TUE" false "$D_IDS" | wc -w) ))"
q "delete from public.user_day_cards where user_id::text like 'dddd%'"

# The card came first.
q "insert into $T (user_id, week_start, missed_on) values ('$(U 2)', '$W', $TUE), ('$(U 5)', '$W', $MON), ('$(U 8)', '$W', $TUE), ('$(U 10)', '$W', $TUE)"
q "update $T set answer='closed' where user_id='$(U 8)' and week_start='$W'; update $T set outcome='done' where user_id='$(U 10)' and week_start='$W'"
check "asked on Home, not answered: the message may go" "2" "$(due "$TUE" true)"
check "dry and real: only that one" "tfff tfff" "$(for d in true false; do for u in 2 5 8 10; do printf %s "$(claim $u "$TUE" $d)"; done; printf ' '; done | sed 's/ $//')"
check "an answered row is left as it was" "1|f|closed" "$(told 8)"

# The phone and the message meet in the row.
G="$(as_user authenticated "$(U 1)" "SELECT public.record_missed_question('$W', $TUE, NULL, 'no_time', NULL, NULL);")"
check "the answer to a message" yes "$(has "$G" '"answer": "no_time"')"
check "keeps that it was asked by one" "1|t|no_time" "$(told 1)"
q "insert into public.users values ('$(U 11)')"
check "asked about Tuesday" "t" "$(claim 11 "$TUE" false)"
other() { as_user authenticated "$(U 11)" "SELECT public.record_missed_question('$W', $SAT, $1, $2, NULL, $3);"; }
check "asked at Home about another day: the week stays" "1|t|-" "$(other NULL NULL NULL >/dev/null; told 11)"
check "nor does the part of the day move it" "1|t|-" "$(other "'evening'" NULL NULL >/dev/null; told 11)"
check "its answer takes the week" yes "$(has "$(other "'evening'" "'no_time'" NULL)" "\"missed_on\": \"$(q "select $SAT")\"")"
check "with all of it" "5|t|no_time" "$(told 11)"
as_user authenticated "$(U 11)" "SELECT public.record_missed_question('$W', $TUE, NULL, 'forgot', NULL, 'done');" >/dev/null
check "an answered week moves no more" "5|t|no_time" "$(told 11)"
check "a phone cannot write told_at" yes "$(has "$(as_user authenticated "$(U 1)" "update $T set told_at = NULL;")" 'permission denied')"
check "nor insert it" yes "$(has "$(as_user authenticated "$(U 7)" "insert into $T (user_id, week_start, missed_on, told_at) values ('$(U 7)', '$W', '$W', now());")" 'permission denied')"
for r in anon authenticated; do
  check "$r: due" yes "$(has "$(as_user $r "$(U 1)" "select * from public.missed_question_due($TUE, true, NULL, NULL, 10);")" 'permission denied')"
  check "$r: claim" yes "$(has "$(as_user $r "$(U 1)" "select public.missed_question_claim('$(U 1)', $TUE, false);")" 'permission denied')"
  check "$r: release" yes "$(has "$(as_user $r "$(U 1)" "select public.missed_question_release('$(U 1)', $TUE);")" 'permission denied')"
done
check "service_role: pick, claim, release" "tt" "$(q "begin; set local role service_role; select count(*) >= 0 from public.missed_question_due($TUE, false, NULL, NULL, 10); select public.missed_question_claim('$(U 4)', $TUE, false) and public.missed_question_release('$(U 4)', $TUE); rollback;" | tr -d '\n')"

q "insert into $T (user_id, week_start, missed_on) values ('$UA', '$W', '$W')"
q "delete from public.users where id='$UA'"
check "gone with the account" 0 "$(q "select count(*) from $T where user_id='$UA'")"

[ "$FAILS" = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
