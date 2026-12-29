#!/bin/sh
# The fixture of "will a reminder reach this person, and when" (first month 2c) against the real database function,
# in the local container of workout_morning_message_local.sh. LOCAL ONLY.
#
#   sh test/sql/workout_reminder_reach_fixture.sh          # fails when the fixture is not what the function answers
#   UPDATE=1 sh test/sql/workout_reminder_reach_fixture.sh # writes it
set -eu
CONTAINER=as7-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT="$ROOT/supabase/functions/_shared/testdata/workout_reminder_reach_fixture.json"
# The newest file that creates it, as the Dart test picks it.
SRC=$(cd "$ROOT/supabase" && LC_ALL=C grep -l '^CREATE OR REPLACE FUNCTION public.workout_reminder_open(' migrations/[0-9][0-9][0-9]_*.sql migrations/[0-9][0-9][0-9][a-z]_*.sql local/drafts/*.sql 2>/dev/null |
  sed "s|^migrations|0/&|; s|^local|1/&|" | LC_ALL=C sort | tail -1 | cut -c3-)
SRC="$ROOT/supabase/$SRC"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
sed -n '/^CREATE OR REPLACE FUNCTION public.workout_reminder_open(/,/^\$function\$;/p' "$SRC" > "$WORK/fn.sql"
RULE=$(sha256sum "$WORK/fn.sql" | cut -d' ' -f1)
db() { docker exec -i "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$1"; }
echo 'DROP DATABASE IF EXISTS reach_fixture' | db postgres
echo 'CREATE DATABASE reach_fixture' | db postgres
{ cat "$WORK/fn.sql"; cat <<SQL
WITH cases AS (
  SELECT row_number() OVER () AS n, usual, wake, morning_on
  FROM unnest(ARRAY[NULL, '', 'soon', '6:00', '24:00', '00:15', '00:29', '00:30', '03:45', '03:46', '04:00', '04:01', '05:00',
    '06:00', ' 06:00 ', '06:00:30', '06:40', '07:15', '07:16', '07:30', '07:31', '07:45', '07:46', '08:00', '12:00',
    '12:15', '12:16', '12:30', '18:00', '22:45', '23:59']) usual
  CROSS JOIN unnest(ARRAY[NULL, '00:00', '03:30', '05:30', '6:30', '06:50', '07:00', '07:14', '09:00', '12:45', '23:00']) wake
  CROSS JOIN unnest(ARRAY[true, false]) morning_on
), first AS (
  SELECT DISTINCT ON (n) n, m, kind FROM cases
  CROSS JOIN generate_series(0, 1425, 15) m CROSS JOIN unnest(ARRAY['early', 'morning']) kind
  WHERE public.workout_reminder_open(usual, wake::time, morning_on, kind,
    timestamptz '2031-03-10 00:00+05:30' + m * interval '1 minute')
  ORDER BY n, m
)
SELECT '{' || E'\n  "about": "What public.workout_reminder_open answers, asked every quarter of an hour: the first quarter in which a reminder is open, and its kind. Written by test/sql/workout_reminder_reach_fixture.sh from the real function; read by test/contracts/workout_reminder_reach_parity_test.dart. rule_sha256 is the function text it was asked of.",'
  || E'\n  "rule_sha256": "$RULE",' || E'\n  "cases": [\n' ||
  string_agg('    ' || json_build_object('usual', usual, 'wake', wake, 'morning_on', morning_on, 'minute', m, 'kind', kind)::text, E',\n' ORDER BY n)
  || E'\n  ]\n}' FROM cases LEFT JOIN first USING (n);
SQL
} | db reach_fixture > "$WORK/fixture.json"
echo 'DROP DATABASE reach_fixture' | db postgres
if [ "${UPDATE:-}" = 1 ]; then cp "$WORK/fixture.json" "$OUT"; echo "written: $OUT"; exit 0; fi
cmp "$WORK/fixture.json" "$OUT" && echo "OK: the fixture is what the function answers"
