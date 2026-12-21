#!/bin/sh
# Local proof of the user_session_changes migration (OI-718, plan docs/plans/athlete-state-as1c-session-changes-sync.md
# D1). LOCAL ONLY: it creates and drops databases inside ONE docker container and never connects to the live project.
#
#   sh test/sql/user_session_changes_local.sh [migration-file]   # default: the minted migration if present, else the draft
#
# Steps: (1) the container is started if absent; (2) a replica with public.users, the default grants of a Supabase
# project on schema public and auth.uid() reading the request claim; (3) the migration once, without a transaction around it (its own block must be
# enough); a second apply is refused and changes nothing; it gives up on a held lock;
# (4) the checks as authenticated user 1 and user 2, anon and the owner; (5) mutants on fresh replicas, each of which
# must fail the apply or a check.
set -eu

CONTAINER=oi718-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG=$(ls "$ROOT"/supabase/migrations/*_user_session_changes.sql 2>/dev/null | head -1 || true)
DRAFT="$ROOT/test/sql/user_session_changes_draft.sql"
if [ -n "$MIG" ] && [ -f "$MIG" ]; then DEFAULT="$MIG"; else DEFAULT="$DRAFT"; fi
FN="${1:-$DEFAULT}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=oi718local \
      public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

U1=11111111-1111-4111-8111-111111111111
U2=22222222-2222-4222-8222-222222222222
S1=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa
S2=bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb

replica() {  # replica <db>
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<SQL
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE
  AS \$f\$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid \$f\$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated;
CREATE TABLE public.users (id uuid PRIMARY KEY);
INSERT INTO public.users (id) VALUES ('$U1'), ('$U2');
SQL
}

apply() {  # apply <db> <file>
  docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At \
    -v ON_ERROR_STOP=1 -d "$1" < "$2" > "$WORK/apply.log" 2>&1
}

as_user() {  # as_user <db> <uid> <sql>
  psql_db "$1" -c "SET request.jwt.claim.sub = '$2'; SET ROLE authenticated; $3"
}
upsert() {  # upsert <user> <id> <date> <version> <payload>: the statement PostgREST builds for the client's call
  echo "INSERT INTO public.user_session_changes (user_id, id, session_date, shape_version, payload)
        VALUES ('$1', '$2', '$3', $4, '$5')
        ON CONFLICT (user_id, id) DO UPDATE SET user_id = EXCLUDED.user_id, id = EXCLUDED.id,
          session_date = EXCLUDED.session_date, shape_version = EXCLUDED.shape_version, payload = EXCLUDED.payload;"
}
refused() {  # refused <label> <needle> <db> <uid> <sql>: must fail AND for the stated reason
  label=$1; needle=$2; shift 2
  if out=$(as_user "$@" 2>&1); then echo "check: $label was accepted"; return 1; fi
  case "$out" in *"$needle"*) return 0 ;; esac
  echo "check: $label failed for another reason: $out"; return 1
}
owner_value() { psql_db "$1" -c "$2"; }

checks() {  # checks <db>
  db=$1
  P="{\"id\": \"$S1\", \"final\": [], \"planned\": []}"
  as_user "$db" "$U1" "$(upsert "$U1" "$S1" 2026-12-20 1 "$P")" || return 1
  got=$(owner_value "$db" "SELECT created_at > now() - interval '1 hour' FROM public.user_session_changes")
  [ "$got" = t ] || { echo "check: created_at is not the receipt time"; return 1; }
  before=$(owner_value "$db" "SELECT xmin || ' ' || created_at FROM public.user_session_changes")
  as_user "$db" "$U1" "$(upsert "$U1" "$S1" 2026-12-20 1 "$P")" || return 1
  after=$(owner_value "$db" "SELECT xmin || ' ' || created_at FROM public.user_session_changes")
  [ "$before" = "$after" ] || { echo "check: an identical re-send rewrote the row"; return 1; }
  as_user "$db" "$U1" "$(upsert "$U1" "$S1" 2026-12-20 1 "{\"id\": \"$S1\", \"final\": [1], \"planned\": []}")" || return 1
  got=$(owner_value "$db" "SELECT count(*) || ' ' || (min(payload::text) LIKE '%[1]%') FROM public.user_session_changes")
  [ "$got" = "1 true" ] || { echo "check: a changed row was not replaced [$got]"; return 1; }
  # The same session id for another user is that user's own row.
  as_user "$db" "$U2" "$(upsert "$U2" "$S1" 2026-12-20 1 "$P")" || { echo "check: user 2 cannot store the same id"; return 1; }
  got=$(as_user "$db" "$U1" "SELECT count(*) || ' ' || min(user_id::text) FROM public.user_session_changes")
  [ "$got" = "1 $U1" ] || { echo "check: user 1 sees [$got]"; return 1; }

  refused "another user's insert" "row-level security" "$db" "$U1" "$(upsert "$U2" "$S2" 2026-12-20 1 "{\"id\": \"$S2\"}")" || return 1
  # A plain INSERT and an UPDATE that reads no column meet only their own policy (an upsert or a WHERE also meets the
  # select policy, which would hide an open insert or update policy).
  refused "another user's plain insert" "row-level security" "$db" "$U1" "INSERT INTO public.user_session_changes (user_id, id, session_date, shape_version, payload) VALUES ('$U2', '$S2', '2026-12-20', 1, '{\"id\": \"$S2\"}')" || return 1
  as_user "$db" "$U2" "UPDATE public.user_session_changes SET session_date = '2020-01-01'" || { echo "check: user 2's update reached another user's row"; return 1; }
  refused "giving a row away" "row-level security" "$db" "$U1" "UPDATE public.user_session_changes SET user_id = '$U2', id = '$S2', payload = '{\"id\": \"$S2\"}'" || return 1
  as_user "$db" "$U2" "UPDATE public.user_session_changes SET session_date = '2020-01-01' WHERE user_id = '$U1'" || return 1
  got=$(owner_value "$db" "SELECT session_date FROM public.user_session_changes WHERE user_id = '$U1'")
  [ "$got" = "2026-12-20" ] || { echo "check: user 2 changed user 1's row"; return 1; }
  refused "a delete" "permission denied" "$db" "$U1" "DELETE FROM public.user_session_changes" || return 1
  refused "a truncate" "permission denied" "$db" "$U1" "TRUNCATE public.user_session_changes" || return 1
  if psql_db "$db" -c "SET ROLE anon; SELECT count(*) FROM public.user_session_changes" >/dev/null 2>&1; then
    echo "check: anon can read"; return 1
  fi

  refused "a payload with another id" "user_session_changes_payload_check" "$db" "$U1" "$(upsert "$U1" "$S2" 2026-12-20 1 "$P")" || return 1
  refused "a payload with no id" "user_session_changes_payload_check" "$db" "$U1" "$(upsert "$U1" "$S2" 2026-12-20 1 '{"final": []}')" || return 1
  refused "a payload that is a list" "user_session_changes_payload_check" "$db" "$U1" "$(upsert "$U1" "$S2" 2026-12-20 1 '[]')" || return 1
  refused "version 0" "user_session_changes_shape_version_check" "$db" "$U1" "$(upsert "$U1" "$S2" 2026-12-20 0 "{\"id\": \"$S2\"}")" || return 1
  as_user "$db" "$U1" "$(upsert "$U1" "$S2" 2026-12-20 2 "{\"id\": \"$S2\"}")" || { echo "check: version 2 refused"; return 1; }
  # {"n": "", "id": "<36>"} is 55 bytes as jsonb text, so 65481 letters make exactly 65536.
  as_user "$db" "$U1" "UPDATE public.user_session_changes SET payload = jsonb_build_object('id', id::text, 'n', repeat('x', 65481)) WHERE id = '$S2'" || { echo "check: 65536 bytes refused"; return 1; }
  got=$(owner_value "$db" "SELECT octet_length(payload::text) FROM public.user_session_changes WHERE id = '$S2'")
  [ "$got" = "65536" ] || { echo "check: the size fixture is $got bytes"; return 1; }
  refused "65537 bytes" "user_session_changes_payload_size_check" "$db" "$U1" "UPDATE public.user_session_changes SET payload = jsonb_build_object('id', id::text, 'n', repeat('x', 65482)) WHERE id = '$S2'" || return 1

  got=$(owner_value "$db" "DELETE FROM public.users WHERE id = '$U1'; SELECT count(*) || ' ' || min(user_id::text) FROM public.user_session_changes")
  [ "$got" = "1 $U2" ] || { echo "check: the cascade left [$got]"; return 1; }
  return 0
}

replica usc_main
apply usc_main "$FN" || { echo "FAIL: first apply"; cat "$WORK/apply.log"; exit 1; }
if apply usc_main "$FN" || ! grep -q 'already exists' "$WORK/apply.log"; then echo "FAIL: a second apply was not refused"; exit 1; fi
checks usc_main || { echo "FAIL: checks on the migration"; exit 1; }
echo "OK: applied, second apply refused; push, re-send, isolation, privileges, checks and cascade pass"

# A writer on public.users holds its lock for 9 s: the migration must give up at 5 s and leave no table.
lock_case() {  # lock_case <file>: 0 when it gave up in time and left nothing
  replica usc_lock
  psql_db usc_lock -c "BEGIN; UPDATE public.users SET id = id; SELECT pg_sleep(9); COMMIT" >/dev/null &
  holder=$!
  sleep 1
  t0=$(date +%s)
  if apply usc_lock "$1"; then rc=1; elif grep -q 'lock timeout' "$WORK/apply.log"; then rc=0; else rc=1; fi
  t1=$(date +%s)
  wait "$holder"
  [ $((t1 - t0)) -le 7 ] || rc=1
  [ "$(owner_value usc_lock "SELECT to_regclass('public.user_session_changes') IS NULL")" = t ] || rc=1
  return $rc
}
lock_case "$FN" || { echo "FAIL: the lock cap"; cat "$WORK/apply.log"; exit 1; }
echo "OK: gave up on a held lock after 5 s and left nothing"

# Mutants run on the side that must catch them: `self` = the file's own privilege check aborts the apply; `checks` = the
# checks above, on a copy without that privilege check.
python3 -I - "$FN" "$WORK/nocheck.sql" <<'PY'
import re, sys
s = open(sys.argv[1], encoding="utf-8").read()
n, k = re.subn(r"  FOREACH p IN .*?END LOOP;\n", "", s, flags=re.S)
assert k == 1
open(sys.argv[2], "w", encoding="utf-8").write(n)
PY
replica usc_nocheck
apply usc_nocheck "$WORK/nocheck.sql" && checks usc_nocheck || { echo "FAIL: control without the self-check"; exit 1; }

FAILED=0
mutant() {  # mutant <name> <old> <new> [both|self|checks]: which side must catch it (default both)
  name=$1; want=${4:-both}
  for side in self checks; do
    [ "$want" = both ] || [ "$want" = "$side" ] || continue
    src=$FN; [ "$side" = checks ] && src=$WORK/nocheck.sql
    python3 -I - "$src" "$WORK/m.sql" "$2" "$3" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
old, new = sys.argv[3], sys.argv[4]
assert s.count(old) >= 1, f"mutation target absent: {old!r}"
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(old, new, 1))
PY
    replica usc_mut
    if [ "$side" = self ]; then
      if apply usc_mut "$WORK/m.sql"; then echo "SURVIVED self-check: $name"; FAILED=1; else echo "RED self-check: $name: $(grep -m1 ERROR "$WORK/apply.log" | cut -c1-110)"; fi
    else
      if ! apply usc_mut "$WORK/m.sql"; then echo "BROKEN mutant (apply failed): $name"; FAILED=1
      elif why=$(checks usc_mut 2>&1); then echo "SURVIVED checks: $name"; FAILED=1
      else echo "RED checks: $name: $(echo "$why" | tail -1 | cut -c1-110)"; fi
    fi
  done
}

mutant rls_off "ALTER TABLE public.user_session_changes ENABLE ROW LEVEL SECURITY;" "" checks
mutant no_revoke_anon "REVOKE ALL ON TABLE public.user_session_changes FROM anon;" ""
mutant no_revoke_authenticated "REVOKE ALL ON TABLE public.user_session_changes FROM authenticated;" ""
mutant partial_revoke_authenticated "REVOKE ALL ON TABLE public.user_session_changes FROM authenticated;" "REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLE public.user_session_changes FROM authenticated;" self
mutant no_grant "GRANT SELECT, INSERT, UPDATE ON" "GRANT SELECT, INSERT ON"
mutant select_policy_open "FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id)" "FOR SELECT TO authenticated USING (true)" checks
mutant insert_policy_open "FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id)" "FOR INSERT TO authenticated WITH CHECK (true)" checks
mutant update_using_open "FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id)" "FOR UPDATE TO authenticated USING (true)" checks
mutant update_check_open "    WITH CHECK ((SELECT auth.uid()) = user_id);

  -- 3." "    WITH CHECK (true);

  -- 3." checks
mutant no_update_policy "FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id)" "FOR SELECT TO authenticated USING (false)" checks
mutant no_cascade " ON DELETE CASCADE" "" checks
mutant pk_id_only "PRIMARY KEY (user_id, id)" "PRIMARY KEY (id), UNIQUE (user_id, id)" checks
mutant equals_for_distinct "IS NOT DISTINCT FROM id::text" "= id::text" checks
mutant no_object_check "jsonb_typeof(payload) = 'object' AND (payload->>'id') IS NOT DISTINCT FROM id::text" "true" checks
mutant size_plus_one "<= 65536" "<= 65537" checks
mutant size_minus_one "<= 65536" "<= 65535" checks
mutant version_zero "shape_version >= 1" "shape_version >= 0" checks
mutant version_one_only "shape_version >= 1" "shape_version = 1" checks
mutant no_trigger "CREATE TRIGGER trg_suppress_redundant_updates
    BEFORE UPDATE ON public.user_session_changes
    FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger();" "" checks
mutant trigger_after "BEFORE UPDATE ON" "AFTER UPDATE ON" checks
mutant wrong_default "DEFAULT now()" "DEFAULT '2000-01-01'" checks

python3 -I - "$FN" "$WORK/nocap.sql" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
a = "  SET LOCAL lock_timeout = '5s';\n"
assert s.count(a) == 1
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(a, ""))
PY
if lock_case "$WORK/nocap.sql"; then echo "SURVIVED: no_lock_cap"; FAILED=1; else echo "RED: no_lock_cap"; fi

[ "$FAILED" = 0 ] && echo "OK: every mutant red" || { echo "FAIL: see SURVIVED / BROKEN above"; exit 1; }
