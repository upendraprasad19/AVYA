#!/usr/bin/env bash
# Local rehearsal of public.user_open_days and record_open_day (diagnose 7d1a04) in a throwaway supabase/postgres
# container. Never touches prod. Fixture: public.users with the live own-row policies, and the live default privileges
# on new tables and functions, so the file's REVOKEs are tested. The SQL file is applied VERBATIM, twice.
#
# Usage: bash test/sql/user_open_days_local.sh        (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/user_open_days_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# The migration once it exists (after the founder's apply go), else the draft.
DEFAULT_SQL="$(ls "$ROOT"/supabase/migrations/[0-9][0-9][0-9]_user_open_days.sql 2>/dev/null | head -1)"
[ -n "$DEFAULT_SQL" ] || DEFAULT_SQL="$ROOT/supabase/local/drafts/user_open_days.sql"
FSQL="${FSQL:-$DEFAULT_SQL}"
C="opendays-pgtest-$$"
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
CREATE TABLE public.users (id uuid PRIMARY KEY, last_active_at timestamptz);
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
CREATE POLICY u_sel ON public.users FOR SELECT USING ((SELECT auth.uid()) = id);
CREATE POLICY u_upd ON public.users FOR UPDATE USING ((SELECT auth.uid()) = id) WITH CHECK ((SELECT auth.uid()) = id);
CREATE POLICY u_del ON public.users FOR DELETE USING ((SELECT auth.uid()) = id);
GRANT SELECT, UPDATE, DELETE ON public.users TO authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated;
INSERT INTO public.users VALUES ('$UA', NULL), ('$UB', NULL);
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

TODAY="(now() at time zone 'Asia/Kolkata')::date"
call() { # $1 sub, $2 date sql, $3 opened_at sql
  as_user authenticated "$1" "SELECT public.record_open_day($2, $3, 'android', '1.0.0+54');"
}
rows() { q "select count(*) from public.user_open_days where user_id='$1'"; }
active() { q "select coalesce(last_active_at::text,'NULL') from public.users where id='$1'"; }

# C1 today.
check "C1 returns true" "t" "$(call "$UA" "$TODAY" "now()")"
check "C1 one row" "1" "$(rows "$UA")"
check "C1 last_active_at is now" "t" "$(q "select last_active_at > now() - interval '1 minute' from public.users where id='$UA'")"
FIRST=$(q "select first_opened_at from public.user_open_days where user_id='$UA'")
check "C2 a second call keeps one row" "t" "$(call "$UA" "$TODAY" "now()")"
check "C2 rows" "1" "$(rows "$UA")"
check "C2 first_opened_at unchanged" "$FIRST" "$(q "select first_opened_at from public.user_open_days where user_id='$UA'")"

# C3 a late day: 7 back is taken, never "now", never backwards.
BEFORE=$(active "$UA")
check "C3 seven days back" "t" "$(call "$UA" "$TODAY - 7" "NULL")"
check "C3 no first_opened_at for a late send that cannot say" "t" "$(q "select first_opened_at is null from public.user_open_days where user_id='$UA' and opened_on=$TODAY - 7")"
check "C3 last_active_at did not move back" "$BEFORE" "$(active "$UA")"
check "C3 B late day sets that day, not now" "t" "$(call "$UB" "$TODAY - 3" "NULL")"
check "C3 B last_active_at is the day's first IST moment" "t" "$(q "select last_active_at = (($TODAY - 3)::timestamp at time zone 'Asia/Kolkata') from public.users where id='$UB'")"
AT="(($TODAY - 2)::timestamp + interval '21 hours') at time zone 'Asia/Kolkata'"
check "C4 a late day with its open time" "t" "$(call "$UB" "$TODAY - 2" "$AT")"
check "C4 first_opened_at is that time" "t" "$(q "select first_opened_at = ($AT) from public.user_open_days where user_id='$UB' and opened_on=$TODAY - 2")"
check "C4 last_active_at moved forward to it" "t" "$(q "select last_active_at = ($AT) from public.users where id='$UB'")"
check "C4 a time of another day is not stored" "t" "$(call "$UB" "$TODAY - 1" "now() - interval '5 days'")"
check "C4 stored null" "t" "$(q "select first_opened_at is null from public.user_open_days where user_id='$UB' and opened_on=$TODAY - 1")"
q "update public.users set last_active_at = now() + interval '1 day' where id='$UB'" >/dev/null
AHEAD=$(active "$UB")
check "C5 today's call" "t" "$(call "$UB" "$TODAY" "now()")"
check "C5 never moves back" "$AHEAD" "$(active "$UB")"
q "delete from public.user_open_days where user_id='$UB' and opened_on=$TODAY" >/dev/null
check "C5 an open time in the future is accepted" "t" "$(call "$UB" "$TODAY" "now() + interval '1 hour'")"
check "C5 and not stored as sent" "t" "$(q "select first_opened_at <= now() from public.user_open_days where user_id='$UB' and opened_on=$TODAY")"

# C6 refused dates, by the function and by a direct insert.
N=$(rows "$UA")
check "C6 tomorrow refused" "yes" "$(has "$(call "$UA" "$TODAY + 1" "now()")" "outside the last 8 IST days")"
check "C6 8 days back refused" "yes" "$(has "$(call "$UA" "$TODAY - 8" "NULL")" "outside the last 8 IST days")"
check "C6 null day refused" "yes" "$(has "$(call "$UA" "NULL" "NULL")" "outside the last 8 IST days")"
ins() { as_user authenticated "$1" "INSERT INTO public.user_open_days (user_id, opened_on, platform, app_version) VALUES ('$2', $3, 'web', '1');"; }
check "C6 direct insert of tomorrow refused" "yes" "$(has "$(ins "$UA" "$UA" "$TODAY + 1")" "row-level security")"
check "C6 direct insert 8 back refused" "yes" "$(has "$(ins "$UA" "$UA" "$TODAY - 8")" "row-level security")"
check "C6 nothing added" "$N" "$(rows "$UA")"
check "C6 direct insert inside the window works" "" "$(ins "$UA" "$UA" "$TODAY - 5")"

# C7 another user's days: not written, not read.
NB=$(rows "$UB")
check "C7 A cannot insert for B" "yes" "$(has "$(ins "$UA" "$UB" "$TODAY - 4")" "row-level security")"
check "C7 B's rows unchanged" "$NB" "$(rows "$UB")"
check "C7 A reads only its own" "$(rows "$UA")" "$(as_user authenticated "$UA" "select count(*) from public.user_open_days;")"

# C8 no delete, no update, nothing for anon or without a session.
check "C8 no delete" "yes" "$(has "$(as_user authenticated "$UA" "delete from public.user_open_days;")" "permission denied")"
check "C8 no update" "yes" "$(has "$(as_user authenticated "$UA" "update public.user_open_days set platform='ios';")" "permission denied")"
check "C8 no truncate" "yes" "$(has "$(as_user authenticated "$UA" "truncate public.user_open_days;")" "permission denied")"
check "C8 anon reads nothing" "yes" "$(has "$(as_user anon "" "select * from public.user_open_days;")" "permission denied")"
check "C8 anon cannot call" "yes" "$(has "$(as_user anon "" "select public.record_open_day($TODAY, now(), 'web', '1');")" "permission denied")"
check "C8 no session refused" "yes" "$(has "$(call "" "$TODAY" "now()")" "no authenticated user")"
check "C8 a bad platform is refused" "yes" "$(has "$(as_user authenticated "$UA" "select public.record_open_day($TODAY - 6, NULL, 'tv', '1');")" "user_open_days_platform_check")"
check "C8 function runs as the caller" "f" "$(q "select prosecdef from pg_proc where proname='record_open_day'")"

# C9 deleting the user removes their days, and only theirs.
NB=$(rows "$UB")
q "delete from public.users where id='$UA'" >/dev/null
check "C9 A's days are gone" "0" "$(rows "$UA")"
check "C9 B's days stay" "$NB" "$(rows "$UB")"

echo "fails: $FAILS"
[ "$FAILS" -eq 0 ]
