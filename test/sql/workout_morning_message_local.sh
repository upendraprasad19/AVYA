#!/bin/sh
# Local proof of the workout_morning_message migration (first month 2a-2). LOCAL ONLY: it creates and drops databases
# inside ONE docker container and never connects to the live project.
#
#   sh test/sql/workout_morning_message_local.sh [file]   # default: the minted migration if present, else the draft
#
# On a database with 220 and user_day_cards: (1) the file applied twice; (2) the cases in
# workout_morning_message_local_cases.sql, 220's own cases included; (3) the client roles refused; (4) the rollback
# block, with a `morning` row present, gives 220 back; (5) mutants, each on a fresh database: each must fail.
set -eu
CONTAINER=as7-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG=$(ls "$ROOT"/supabase/migrations/*_workout_morning_message.sql 2>/dev/null | head -1 || true)
FN="${1:-${MIG:-$ROOT/supabase/local/drafts/workout_morning_message.sql}}"
CARDS=$(ls "$ROOT"/supabase/migrations/*_user_day_cards.sql "$ROOT"/supabase/local/drafts/user_day_cards.sql 2>/dev/null | head -1)
BASE="$ROOT/supabase/migrations/220_workout_reminder_sends.sql"
CASES="$ROOT/test/sql/workout_morning_message_local_cases.sql"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=as7local public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

replica() {
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<'SQL'
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS 'SELECT NULL::uuid';
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.user_profile (user_id uuid UNIQUE REFERENCES public.users(id) ON DELETE CASCADE,
  preferred_workout_time text, wake_up_time time without time zone);
SQL
  psql_db "$1" --single-transaction < "$BASE" >/dev/null
  psql_db "$1" --single-transaction < "$CARDS" >/dev/null
  # 220's own answers, kept beside the new ones to compare with.
  sed -n '/^CREATE OR REPLACE FUNCTION public.workout_reminder_open(/,/^\$function\$;/p' "$BASE" \
    | sed 's/public\.workout_reminder_open(/public.open_220(/' | psql_db "$1" >/dev/null
}

checks() {  # checks <db> <file>
  db=$1
  for n in 1 2; do psql_db "$db" --single-transaction < "$2" >"$WORK/out" 2>&1 || { echo "apply $n: $(tail -2 "$WORK/out")"; return 1; }; done
  psql_db "$db" < "$CASES" >"$WORK/out" 2>&1 || { echo "cases: $(grep -m1 ERROR "$WORK/out")"; return 1; }
  grep -qx 'cases ok' "$WORK/out" || { echo "cases: did not finish"; return 1; }
  for role in anon authenticated; do
    if psql_db "$db" -c "SET ROLE $role; SELECT count(*) FROM public.workout_morning_due(0, 1)" >"$WORK/out" 2>&1 \
      || ! grep -q 'permission denied for function' "$WORK/out"; then echo "$role is not refused"; return 1; fi
  done
  # The rollback block, as somebody would run it.
  sed -n '/^-- Rollback (inline)/,$p' "$2" | sed '1d; s/^-- \{0,1\}//' > "$WORK/back.sql"
  psql_db "$db" -c "INSERT INTO public.users VALUES ('00000000-0000-4000-8000-0000000000aa');
    INSERT INTO public.workout_reminder_sends VALUES ('00000000-0000-4000-8000-0000000000aa', '2031-01-01', 'morning', now())"
  psql_db "$db" --single-transaction < "$WORK/back.sql" >"$WORK/out" 2>&1 || { echo "rollback: $(grep -m1 ERROR "$WORK/out")"; return 1; }
  after=$(psql_db "$db" -c "SELECT (SELECT kind FROM public.workout_reminder_sends WHERE user_id = '00000000-0000-4000-8000-0000000000aa')
    || '|' || (SELECT string_agg(md5(pg_get_functiondef(p.oid)), ',' ORDER BY proname) FROM pg_proc p WHERE proname IN ('workout_reminder_open', 'workout_reminder_claim'))")
  [ "$after" = "early|$DEFS" ] || { echo "rollback: not 220's functions"; return 1; }
}

replica mm_main
DEFS=$(psql_db mm_main -c "SELECT string_agg(md5(pg_get_functiondef(p.oid)), ',' ORDER BY proname) FROM pg_proc p WHERE proname IN ('workout_reminder_open', 'workout_reminder_claim')")
checks mm_main "$FN" || { echo "FAIL: $FN"; exit 1; }
echo "OK: applied twice, 220's answers unchanged, the morning kind, the claims, the refusals, the rollback"
[ "${NO_MUTANTS:-}" = 1 ] && exit 0

FAILED=0; COUNT=0
mutant() {  # mutant <name> <old> <new>; the first occurrence; ONLY='a b' runs just those
  case " ${ONLY:-$1} " in *" $1 "*) ;; *) return 0 ;; esac
  COUNT=$((COUNT + 1))
  python3 -I - "$FN" "$WORK/m.sql" "$2" "$3" <<'PY' || { echo "TARGET ABSENT: $1"; FAILED=1; return 0; }
import sys
s = open(sys.argv[1], encoding="utf-8").read()
if s.count(sys.argv[3]) < 1: sys.exit(1)
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(sys.argv[3], sys.argv[4], 1))
PY
  replica mm_mut
  if why=$(checks mm_mut "$WORK/m.sql"); then echo "SURVIVED: $1"; FAILED=1; else echo "RED: $1 <- $(echo "$why" | head -1 | cut -c1-130)"; fi
}
mutant both_kinds 'coalesce(NOT has_early AND f' 'coalesce(true AND f'
mutant from_0345 'BETWEEN 210 AND' 'BETWEEN 211 AND'
mutant before_0330 'BETWEEN 210 AND' 'BETWEEN 0 AND'
mutant after_1145 'AND 705 AND' 'AND 720 AND'
mutant until_1130 'AND 705 AND' 'AND 704 AND'
mutant too_soon 'm >= f AND m < u' 'm >= f - 15 AND m < u'
mutant at_the_time 'm >= f AND m < u' 'm >= f AND m <= u'
mutant after_the_message 'm / 15 <= w / 15' 'm / 15 <= w / 15 + 1'
mutant not_in_its_quarter 'm / 15 <= w / 15' 'm / 15 < w / 15'
mutant limit_when_off 'NOT on_ OR m' 'false OR m'
mutant null_answer "'morning' THEN
    -- f is NULL without a usual time: not open. 210 is 03:30, 705 is 11:45.
    RETURN coalesce(" "'morning' THEN
    RETURN nullif("
mutant takeover_any_kind "s.kind = 'morning' AND excluded.kind = 'evening'" "excluded.kind = 'evening'"
mutant takeover_by_any "s.kind = 'morning' AND excluded.kind = 'evening'" "s.kind = 'morning'"
mutant no_takeover "OR (s.sent_day = excluded.sent_day AND s.kind = 'morning' AND excluded.kind = 'evening')" ''
mutant dry_no_takeover "AND NOT (s.sent_day = p_day AND s.kind = 'morning' AND p_kind = 'evening')" ''
mutant dry_any_kind "AND s.kind = 'morning' AND p_kind = 'evening')" "AND p_kind = 'evening')"
mutant pick_message_on_only "OR public.workout_reminder_open(p.preferred_workout_time, p.wake_up_time, false, 'morning', p_now)" ''
mutant pick_message_off_only "public.workout_reminder_open(p.preferred_workout_time, p.wake_up_time, true, 'morning', p_now)
         OR " ''
mutant pick_any_card "c.days ? to_char(p_now AT TIME ZONE 'Asia/Kolkata', 'YYYY-MM-DD')" 'true'
mutant pick_utc_day "c.days ? to_char(p_now AT TIME ZONE 'Asia/Kolkata'" "c.days ? to_char(p_now AT TIME ZONE 'UTC'"
mutant pick_repeats "WHERE s.user_id = p.user_id AND s.sent_day >= (p_now AT TIME ZONE 'Asia/Kolkata')::date" 'WHERE false'
mutant pick_unordered 'OFFSET greatest(p_offset, 0)' ''
mutant pick_open_to_app 'REVOKE ALL ON FUNCTION public.workout_morning_due(int, int, timestamptz) FROM PUBLIC, anon, authenticated;' ''
mutant kind_refused "CHECK (kind IN ('early', 'morning', 'evening'))" "CHECK (kind IN ('early', 'evening'))"
[ "$FAILED" = 0 ] || { echo "FAIL: a mutant survived or had no target"; exit 1; }
echo "OK: $COUNT mutants, every one caught"
