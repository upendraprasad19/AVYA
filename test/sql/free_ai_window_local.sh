#!/usr/bin/env bash
# Local rehearsal of free_ai_windows, free_ai_config and their functions in a throwaway supabase/postgres container.
# Never touches prod. Fixture: the columns the functions read, own-row policies, and the live default privileges on new
# tables and functions, so the file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/free_ai_window_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/free_ai_window_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_free_ai_window.sql "$HERE/free_ai_window_draft.sql" 2>/dev/null | head -1)"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="freeai-pgtest-$$"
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

u() { printf 'aaaaaaaa-0000-0000-0000-%012d' "$1"; }
docker exec -i -e PGPASSWORD=x "$C" psql -h localhost -U supabase_admin -d postgres -X -q -v ON_ERROR_STOP=1 <<'SQL' || { echo "auth fixture failed"; exit 2; }
CREATE TABLE IF NOT EXISTS auth.users (id uuid PRIMARY KEY, created_at timestamptz);
GRANT ALL ON auth.users TO postgres;
SQL
pg <<SQL || { echo "fixture failed"; exit 2; }
CREATE TABLE public.users (id uuid PRIMARY KEY, created_at timestamptz DEFAULT now());
CREATE TABLE public.user_profile (user_id uuid UNIQUE REFERENCES public.users(id) ON DELETE CASCADE, onboarding_completed_at timestamptz);
CREATE TABLE public.user_progress (user_id uuid UNIQUE REFERENCES public.users(id) ON DELETE CASCADE, phase_started_at timestamptz);
CREATE TABLE public.subscriptions (user_id uuid, status text, end_date timestamptz);
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
INSERT INTO auth.users (id, created_at) VALUES ('$(u 90)', '2025-12-31 10:00+05:30');
INSERT INTO public.users VALUES ('$(u 90)', '2025-12-31 10:00+05:30');
INSERT INTO public.user_profile VALUES ('$(u 90)', '2025-12-31 10:00+05:30');
INSERT INTO public.user_progress VALUES ('$(u 90)', '2025-12-31 00:00+00');
SQL
pg < "$FSQL" >/dev/null || { echo "the SQL file failed to apply"; exit 2; }
pg < "$FSQL" >/dev/null || { echo "the SQL file is not re-runnable"; exit 2; }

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
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; FAILS=$((FAILS + 1)); fi; }
has() { case "$1" in *"$2"*) echo yes ;; *) echo "no: $1" ;; esac; }
# A user: $1 number, $2 onboarded, $3 phase_started_at ('-' = no progress row, 'NULL' = a bare one), $4 sign-up.
mk() {
  q "insert into auth.users (id, created_at) values ('$(u "$1")', '${4:-2025-12-30 12:00+05:30}')" >/dev/null
  q "insert into public.users values ('$(u "$1")', '2025-12-30 12:00+05:30')" >/dev/null
  q "insert into public.user_profile values ('$(u "$1")', $([ "$2" = NULL ] && echo NULL || echo "'$2'"))" >/dev/null
  [ "$3" = "-" ] || q "insert into public.user_progress values ('$(u "$1")', $([ "$3" = NULL ] && echo NULL || echo "'$3'"))" >/dev/null
}
IST="'YYYY-MM-DD HH24:MI'"
ends() { q "select to_char(public.free_ai_window_of('$(u "$1")') at time zone 'Asia/Kolkata', $IST)"; }
stored() { q "select coalesce((select to_char(ends_at at time zone 'Asia/Kolkata', $IST) from public.free_ai_windows where user_id='$(u "$1")'), 'none')"; }
mine() { as_user authenticated "$1" "select coalesce(to_char(public.my_free_ai_ends_at() at time zone 'Asia/Kolkata', $IST), 'NULL');"; }

check "backfill dated the existing account" "2026-01-26 00:00" "$(stored 90)"
check "the switch starts off" "f" "$(q 'select is_on from public.free_ai_config')"

# The shared fixture: start day -> end.
while IFS='|' read -r day end <&3; do
  case "$day" in ''|'#'*) continue ;; esac
  check "window of $day" "$end 00:00" "$(q "select to_char(public.free_ai_window_end('$day') at time zone 'Asia/Kolkata', $IST)")"
done 3< "$ROOT/test/fixtures/free_ai_window_ends.txt"

# Dates of a year ago: a finished onboarding in the future counts as now. Signed up on Wednesday 31 December, three start choices (the phone sends midnight without a zone, read as UTC).
mk 1 '2025-12-31 10:00+05:30' '2025-12-31 00:00+00'; check "start today" "2026-01-26 00:00" "$(ends 1)"
mk 2 '2025-12-31 10:00+05:30' '2025-12-29 00:00+00'; check "start this Monday" "2026-01-26 00:00" "$(ends 2)"
mk 3 '2025-12-31 10:00+05:30' '2026-01-05 00:00+00'; check "start next Monday" "2026-02-02 00:00" "$(ends 3)"
check "stored" "2026-02-02 00:00" "$(stored 3)"

# Around Sunday midnight in India.
mk 4 '2026-01-04 23:59+05:30' '2026-01-04 00:00+00'; check "Sunday 23:59" "2026-01-26 00:00" "$(ends 4)"
mk 5 '2026-01-05 00:00+05:30' '2026-01-05 00:00+00'; check "Monday 00:00" "2026-02-02 00:00" "$(ends 5)"
mk 6 '2026-01-04 23:59+05:30' '2026-01-12 00:00+00'; check "sign-up crossed midnight, next Monday" "2026-02-09 00:00" "$(ends 6)"

# A bare progress row in the first 14 days: answered, not stored; then the start arrives.
week() { q "select to_char(date_trunc('week', now() at time zone 'Asia/Kolkata') + interval '$1 days', $IST)"; }
next="$(q "select (date_trunc('week', now() at time zone 'Asia/Kolkata') + interval '7 days')::date")"
mk 7 now NULL now
check "bare row answers" "$(week 28)" "$(ends 7)"; check "bare row not stored" "none" "$(stored 7)"
q "update public.user_progress set phase_started_at='$next 00:00+00' where user_id='$(u 7)'" >/dev/null
check "the start arrived" "$(week 35)" "$(ends 7)"; check "now stored" "$(week 35)" "$(stored 7)"
mk 8 now - now
check "no progress row answers" "$(week 28)" "$(ends 8)"; check "and is not stored" "none" "$(stored 8)"
ago() { q "select now() - interval '$1 days'"; }
mk 24 now NULL "$(ago 13)"; ends 24 >/dev/null; check "13 days after the sign-up: not stored" "none" "$(stored 24)"
mk 25 now NULL "$(ago 15)"; ends 25 >/dev/null; check "15 days after it: stored" "$(week 28)" "$(stored 25)"

# Held near the sign-up.
mk 9 '2025-12-31 10:00+05:30' '2026-02-04 00:00+00'; check "a start 5 weeks on is held at 14 days" "2026-02-09 00:00" "$(ends 9)"
mk 10 '2025-12-31 10:00+05:30' '2099-01-01 00:00+00'; check "a far future start" "2026-02-09 00:00" "$(ends 10)"
mk 11 '2025-12-31 10:00+05:30' '2020-01-01 00:00+00'; check "a start before the sign-up week" "2026-01-26 00:00" "$(ends 11)"

mk 17 '2026-01-05 00:00+05:30' '2020-01-01 00:00+00'; check "the sign-up week is India's" "2026-02-02 00:00" "$(ends 17)"

# Once stored it never moves.
q "update public.user_progress set phase_started_at='2026-01-12 00:00+00' where user_id='$(u 1)'" >/dev/null
check "a second plan does not move it" "2026-01-26 00:00" "$(ends 1)"
q "delete from public.user_progress where user_id='$(u 3)'" >/dev/null
check "a deleted progress row does not move it" "2026-02-02 00:00" "$(ends 3)"

# What the owner can write over the API does not buy time.
far="$(week 42)"
mk 20 '2099-01-01 00:00+00' '2099-01-01 00:00+00'; check "an onboarding in 2099 counts as now" "$far" "$(ends 20)"
mk 21 NULL -; q "update public.users set created_at='2099-01-01' where id='$(u 21)'" >/dev/null
check "a forged users.created_at" "2026-01-26 00:00" "$(ends 21)"
mk 22 '2025-12-31 10:00+05:30' NULL; check "no start 14 days after the sign-up" "2026-01-26 00:00" "$(ends 22)"
check "is stored" "2026-01-26 00:00" "$(stored 22)"
q "update public.user_profile set onboarding_completed_at=now() where user_id='$(u 22)'" >/dev/null
check "so a later onboarding does not move it" "2026-01-26 00:00" "$(ends 22)"

mk 26 '-infinity' '2025-12-31 00:00+00'; check "an onboarding before the sign-up counts as the sign-up" "2026-01-26 00:00" "$(ends 26)"
mk 27 infinity infinity; check "infinity" "$far" "$(ends 27)"
mk 28 '-infinity' '-infinity'; check "minus infinity" "2026-01-26 00:00" "$(ends 28)"

mk 29 '294276-12-31 23:59:59+00' '294276-12-31 23:59:59+00'; check "the last date there is" "$far" "$(ends 29)"
mk 30 '4713-01-01 00:00:00+00 BC' '4713-01-01 00:00:00+00 BC'; check "the first date there is" "2026-01-26 00:00" "$(ends 30)"

# In a read-only transaction the answer comes, nothing is stored.
mk 23 '2025-12-31 10:00+05:30' '2025-12-31 00:00+00'
check "read-only answers" "2026-01-26" "$(pg -t -A -c "begin read only; select (public.free_ai_window_of('$(u 23)') at time zone 'Asia/Kolkata')::date; commit;")"
check "and stores nothing" "none" "$(stored 23)"

# Not onboarded; nobody.
mk 12 NULL -; check "not onboarded" "2026-01-26 00:00" "$(ends 12)"; check "not stored" "none" "$(stored 12)"
check "an unknown user" "" "$(ends 13)"

# Two calls at once: the second waits for the first and answers its row.
mk 14 '2025-12-31 10:00+05:30' '2025-12-31 00:00+00'
pg -c "begin; insert into public.free_ai_windows (user_id, ends_at) values ('$(u 14)', '2030-01-01 00:00+05:30'); select pg_sleep(1.2); commit;" >/dev/null &
sleep 0.5
check "a concurrent first call wins" "2030-01-01 00:00" "$(ends 14)"
wait
# The other call holds its lock for longer than the timeout: the answer comes, nothing is stored by this call.
mk 15 '2025-12-31 10:00+05:30' '2025-12-31 00:00+00'
pg -c "begin; insert into public.free_ai_windows (user_id, ends_at) values ('$(u 15)', '2030-01-01 00:00+05:30'); select pg_sleep(5); rollback;" >/dev/null &
sleep 0.5
check "a held lock still answers" "2026-01-26 00:00" "$(ends 15)"
wait
check "and stored nothing" "none" "$(stored 15)"

# The app's door.
mk 16 '2025-12-31 10:00+05:30' '2026-01-05 00:00+00'
check "off: NULL" "NULL" "$(mine "$(u 16)")"; check "off: stored all the same" "2026-02-02 00:00" "$(stored 16)"
q "update public.free_ai_config set is_on = true" >/dev/null
check "on: the date" "2026-02-02 00:00" "$(mine "$(u 16)")"
check "on: another user, own date" "2026-01-26 00:00" "$(mine "$(u 1)")"
mk 31 '2025-12-31 10:00+05:30' '2025-12-31 00:00+00'
q "insert into public.subscriptions values ('$(u 31)', 'cancelled', now() + interval '9 days'), ('$(u 31)', 'active', now() - interval '1 day'), ('$(u 16)', 'active', now() + interval '9 days')" >/dev/null
check "on: PRO hears no date" "NULL" "$(mine "$(u 16)")"
check "on: a lapsed PRO does" "2026-01-26 00:00" "$(mine "$(u 31)")"
q "delete from public.subscriptions where user_id='$(u 16)'; insert into public.subscriptions values ('$(u 32)', 'active', now() + interval '9 days')" >/dev/null
mk 32 '2025-12-31 10:00+05:30' '2025-12-31 00:00+00'; mine "$(u 32)" >/dev/null
check "PRO: stored all the same" "2026-01-26 00:00" "$(stored 32)"
check "on: nobody signed in" "NULL" "$(mine "")"
q "update public.free_ai_config set is_on = false" >/dev/null
check "off again: NULL" "NULL" "$(mine "$(u 16)")"
check "one switch row" "yes" "$(has "$(pg -c 'insert into public.free_ai_config values (false, true)' 2>&1)" "check constraint")"

# Privileges, as the roles themselves.
for r in anon authenticated; do
  check "$r reads no window" "yes" "$(has "$(as_user "$r" "$(u 1)" 'select * from public.free_ai_windows;')" "permission denied")"
  check "$r reads no switch" "yes" "$(has "$(as_user "$r" "$(u 1)" 'select * from public.free_ai_config;')" "permission denied")"
  check "$r changes no switch" "yes" "$(has "$(as_user "$r" "$(u 1)" 'update public.free_ai_config set is_on = false;')" "permission denied")"
 for f in free_ai_window_of free_ai_ends_at; do
  check "$r has no $f" "yes" "$(has "$(as_user "$r" "$(u 1)" "select public.$f('$(u 3)');")" "permission denied")"
 done
done
check "anon has no app door" "yes" "$(has "$(as_user anon "" 'select public.my_free_ai_ends_at();')" "permission denied")"
srv() { as_user service_role "" "select coalesce((public.free_ai_ends_at('$(u "$1")') at time zone 'Asia/Kolkata')::date::text, 'NULL');"; }
mk 18 '2025-12-31 10:00+05:30' '2026-01-05 00:00+00'
check "service_role, off: NULL" "NULL" "$(srv 18)"; check "and stored" "2026-02-02 00:00" "$(stored 18)"
q "update public.free_ai_config set is_on = true" >/dev/null
check "service_role, on: the date" "2026-02-02" "$(srv 18)"
q "update public.free_ai_config set is_on = false" >/dev/null
check "service_role reads the switch" "f" "$(as_user service_role "" 'select is_on from public.free_ai_config;')"
check "service_role cannot turn it" "yes" "$(has "$(as_user service_role "" 'update public.free_ai_config set is_on = true;')" "permission denied")"
check "row security on both" "2" "$(q "select count(*) from pg_class where relname in ('free_ai_windows','free_ai_config') and relrowsecurity")"

q "delete from public.users where id='$(u 3)'" >/dev/null
check "a deleted account takes its row" "none" "$(stored 3)"

echo "failures: $FAILS"
[ "$FAILS" -eq 0 ]
