#!/bin/sh
# Local proof of the workout_reminder_sends migration (AS7, OI-708). LOCAL ONLY: it creates and drops databases inside
# ONE docker container and never connects to the live project.
#
#   sh test/sql/workout_reminder_sends_local.sh [file]   # default: the minted migration if present, else the draft
#
# (1) the file applied twice; (2) the cases in workout_reminder_sends_local_cases.sql; (3) the client roles refused;
# (4) two real sessions claiming one user at once; (5) mutants, each on a fresh database: each must fail (1) to (4).
set -eu
CONTAINER=as7-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG=$(ls "$ROOT"/supabase/migrations/*_workout_reminder_sends.sql 2>/dev/null | head -1 || true)
FN="${1:-${MIG:-$ROOT/supabase/local/drafts/workout_reminder_sends.sql}}"
CASES="$ROOT/test/sql/workout_reminder_sends_local_cases.sql"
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
-- Supabase's default grants (a database created here lacks them, so a missing REVOKE would show nothing).
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
CREATE TABLE public.user_profile (user_id uuid UNIQUE REFERENCES public.users(id) ON DELETE CASCADE,
  preferred_workout_time text, wake_up_time time without time zone);
SQL
}

checks() {  # checks <db> <file>
  db=$1
  for n in 1 2; do psql_db "$db" --single-transaction < "$2" >"$WORK/out" 2>&1 || { echo "apply $n: $(tail -2 "$WORK/out")"; return 1; }; done
  psql_db "$db" < "$CASES" >"$WORK/out" 2>&1 || { echo "cases: $(grep -m1 ERROR "$WORK/out")"; return 1; }
  grep -qx 'cases ok' "$WORK/out" || { echo "cases: did not finish"; return 1; }
  U=00000000-0000-4000-8000-000000000002
  for role in anon authenticated; do
    for q in "SELECT count(*) FROM public.workout_reminder_sends" \
             "SELECT public.workout_reminder_open('19:00', NULL, true, 'early', now())" \
             "SELECT count(*) FROM public.workout_reminder_due(0, 1)" \
             "SELECT public.workout_reminder_claim('$U', current_date, 'evening', true)" \
             "SELECT public.workout_reminder_release('$U', current_date, 'early')"; do
      if psql_db "$db" -c "SET ROLE $role; $q" >"$WORK/out" 2>&1 || ! grep -q 'permission denied' "$WORK/out"; then
        echo "$role is not refused: $q"; return 1
      fi
    done
  done
  # Two sessions at once: the first holds its claim open for 2 s, the second must wait and then lose. First with no row
  # for the user, then with yesterday's row.
  for day in 24 25; do
    claim() { echo "SET ROLE service_role; SELECT public.workout_reminder_claim('$U', '2026-12-$day', '$1', true, false, '2026-12-$day $2+05:30');"; }
    { echo "BEGIN;"; claim early 18:30:00; echo "SELECT pg_sleep(2); COMMIT;"; } | psql_db "$db" >"$WORK/a" 2>&1 &
    pid=$!; sleep 1
    claim early 18:31:00 | psql_db "$db" >"$WORK/b" 2>&1 || { echo "race: $(cat "$WORK/b")"; return 1; }
    wait $pid || { echo "race: $(cat "$WORK/a")"; return 1; }
    [ "$(grep -c '^ok$' "$WORK/a")$(cat "$WORK/b")" = "1taken" ] || { echo "race day $day: [$(tr '\n' ' ' <"$WORK/a")] [$(cat "$WORK/b")]"; return 1; }
  done
}

replica wr_main
checks wr_main "$FN" || { echo "FAIL: $FN"; exit 1; }
echo "OK: applied twice, the rule, the claims, the refusals and two sessions at once"
[ "${NO_MUTANTS:-}" = 1 ] && exit 0

FAILED=0; COUNT=0
mutant() {  # mutant <name> <old> <new>; ONLY='a b' runs just those
  case " ${ONLY:-$1} " in *" $1 "*) ;; *) return 0 ;; esac
  COUNT=$((COUNT + 1))
  python3 -I - "$FN" "$WORK/m.sql" "$2" "$3" <<'PY' || { echo "TARGET ABSENT: $1"; FAILED=1; return 0; }
import sys
s = open(sys.argv[1], encoding="utf-8").read()
if s.count(sys.argv[3]) < 1: sys.exit(1)
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(sys.argv[3], sys.argv[4]))
PY
  replica wr_mut
  if why=$(checks wr_mut "$WORK/m.sql"); then echo "SURVIVED: $1"; FAILED=1; else echo "RED: $1 <- $(echo "$why" | head -1 | cut -c1-130)"; fi
}
mutant message_on_same_quarter 'has_early := f > (w / 15) * 15;' 'has_early := f >= (w / 15) * 15;'
mutant message_off_by_quarter 'has_early := f >= w;' 'has_early := f >= (w / 15) * 15;'
mutant message_off_strict 'has_early := f >= w;' 'has_early := f > w;'
mutant empty_message_is_off 'coalesce(p_morning_on, true)' 'coalesce(p_morning_on, false)'
mutant empty_wake_is_midnight 'extract(minute FROM p_wake), 420)' 'extract(minute FROM p_wake), 0)'
mutant tick_rounded_down 'f := ((u - 30 + 14) / 15) * 15;' 'f := ((u - 30) / 15) * 15;'
mutant by_now_not_by_tick 'has_early := f > (w / 15) * 15;' 'has_early := m > (w / 15) * 15;'
mutant after_midnight_allowed 'OR u < 30 THEN' 'OR u < 0 THEN'
mutant early_at_the_time 'AND m < u;' 'AND m <= u;'
mutant early_too_soon 'm >= u - 30 AND' 'm >= u - 45 AND'
mutant evening_ignores_no_early 'RETURN NOT has_early OR m >= u;' 'RETURN u IS NULL OR m >= u;'
mutant evening_always 'RETURN NOT has_early OR m >= u;' 'RETURN true;'
mutant utc_clock "extract(hour FROM p_now AT TIME ZONE 'Asia/Kolkata')" "extract(hour FROM p_now AT TIME ZONE 'UTC')"
mutant no_trim 't text := btrim(p_usual);' 't text := p_usual;'
mutant loose_pattern '(:[0-5][0-9])?$' ''
mutant due_with_message_on "p.wake_up_time, false, 'early'" "p.wake_up_time, true, 'early'"
mutant due_repeats "AND s.sent_day >= (p_now AT TIME ZONE 'Asia/Kolkata')::date" 'AND false'
mutant due_never_again "AND s.sent_day >= (p_now AT TIME ZONE 'Asia/Kolkata')::date" ''
mutant due_unordered 'OFFSET greatest(p_offset, 0)' ''
mutant due_no_order '  ORDER BY p.user_id' ''
mutant due_no_trim 'substr(btrim(p.preferred_workout_time), 1, 2)' 'substr(p.preferred_workout_time, 1, 2)'
mutant claim_any_day "IF p_day <> (p_now AT TIME ZONE 'Asia/Kolkata')::date THEN" 'IF false THEN'
mutant claim_ignores_message 'v_wake, p_morning_on, p_kind' 'v_wake, false, p_kind'
mutant claim_ignores_wake 'v_usual, v_wake, p_morning_on' "v_usual, '00:00', p_morning_on"
mutant claim_ignores_rule 'IF NOT public.workout_reminder_open(v_usual' 'IF false AND public.workout_reminder_open(v_usual'
mutant claim_same_day_again 'WHERE s.sent_day < excluded.sent_day;' 'WHERE s.sent_day <= excluded.sent_day;'
mutant claim_once_ever 'WHERE s.sent_day < excluded.sent_day;' 'WHERE false;'
mutant claim_keeps_kind 'kind = excluded.kind, ' ''
mutant claim_keeps_time ', claimed_at = excluded.claimed_at' ''
mutant dry_writes 'IF p_dry THEN' 'IF false THEN'
mutant release_any_kind ' AND s.kind = p_kind' ''
mutant release_any_day ' AND s.sent_day = p_day AND' ' AND'
mutant no_cascade ' ON DELETE CASCADE' ''
mutant rls_off 'ALTER TABLE public.workout_reminder_sends ENABLE ROW LEVEL SECURITY;' ''
mutant table_open_to_anon 'FROM PUBLIC, anon, authenticated, service_role;' 'FROM PUBLIC, authenticated, service_role;'
mutant claim_open_to_app 'REVOKE ALL ON FUNCTION public.workout_reminder_claim(uuid, date, text, boolean, boolean, timestamptz) FROM PUBLIC, anon, authenticated;' ''
mutant service_may_delete 'GRANT SELECT, INSERT, UPDATE ON TABLE' 'GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE'
mutant service_no_update 'GRANT SELECT, INSERT, UPDATE ON TABLE' 'GRANT SELECT, INSERT ON TABLE'
[ "$FAILED" = 0 ] || { echo "FAIL: a mutant survived or had no target"; exit 1; }
echo "OK: $COUNT mutants, every one caught"
