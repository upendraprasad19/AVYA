#!/bin/sh
# Local proof of the user_proposal_decisions migration (AS3b-1, plan docs/plans/athlete-state-as3b1-decision-log.md
# D3), the pattern of user_session_changes_local.sh and its container. LOCAL ONLY: it creates and drops databases
# inside ONE docker container and never connects to the live project.
#
#   sh test/sql/user_proposal_decisions_local.sh [migration-file]   # default: the applied migration
#
# Steps: (1) the container is started if absent; (2) a replica with public.users, `private`, the default grants of a
# Supabase project and auth.uid() reading the request claim; (3) the file once, with no transaction around it; a second
# apply is refused; it gives up on a held lock; (4) the checks as user 1, user 2, anon and the owner; (5) mutants on
# fresh replicas, each of which must fail the apply or a check.
set -eu

CONTAINER=oi718-pgtest
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FN="${1:-$ROOT/supabase/migrations/218_user_proposal_decisions.sql}"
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
S3=cccccccc-cccc-4ccc-8ccc-cccccccccccc

replica() {  # replica <db>
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<SQL
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres GRANT EXECUTE ON FUNCTIONS TO anon, authenticated;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE SCHEMA IF NOT EXISTS auth;
CREATE SCHEMA IF NOT EXISTS private;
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
T=public.user_proposal_decisions
insert_row() {  # insert_row <user> <id> <code> <key> <kind> <variant|NULL> <seq> <accept|NULL> <payload>: a plain INSERT
  v=NULL; [ "$6" = NULL ] || v="'$6'"; a=NULL; [ "$8" = NULL ] || a="'$8'"
  echo "INSERT INTO $T (user_id, id, code, proposal_key, kind, variant, ist_day, seq, accept_id, payload)
        VALUES ('$1', '$2', '$3', '$4', '$5', $v, '2026-12-22', $7, $a, '$9')"
}
push() { echo "$(insert_row "$@") ON CONFLICT (user_id, id) DO NOTHING"; }  # what PostgREST builds for ignoreDuplicates
refused() {  # refused <label> <needle> <db> <uid> <sql>: must fail AND for the stated reason
  label=$1; needle=$2; shift 2
  if out=$(as_user "$@" 2>&1); then echo "check: $label was accepted"; return 1; fi
  case "$out" in *"$needle"*) return 0 ;; esac
  echo "check: $label failed for another reason: $out"; return 1
}
owner_value() { psql_db "$1" -c "$2"; }

bad() {  # bad <db> <label> <constraint> <code> <key> <kind> <variant> <seq> <accept> <payload>
  db_=$1; label_=$2; con_=$3; shift 3
  refused "$label_" "user_proposal_decisions_$con_" "$db_" "$U1" "$(push "$U1" "$S2" "$@")"
}
good() {  # good <db> <label> <code> <key> <kind> <variant> <seq> <accept> <payload>: accepted, then removed
  db_=$1; label_=$2; shift 2
  as_user "$db_" "$U1" "$(push "$U1" "$S2" "$@")" || { echo "check: $label_ was refused"; return 1; }
  owner_value "$db_" "DELETE FROM $T WHERE id = '$S2'"
}

checks() {  # checks <db>
  db=$1
  as_user "$db" "$U1" "$(push "$U1" "$S1" n1 k1 accepted full 1 NULL '{"value": -8}')" || return 1
  got=$(owner_value "$db" "SELECT (created_at > now() - interval '1 hour') || ' ' || (updated_at = created_at) || ' ' || (deleted_at IS NULL) FROM $T")
  [ "$got" = "true true true" ] || { echo "check: the server times [$got]"; return 1; }
  before=$(owner_value "$db" "SELECT d.xmin || ' ' || d::text FROM $T d")
  as_user "$db" "$U1" "$(push "$U1" "$S1" n1 k1 accepted gentle 9 NULL '{"value": -4}')" || { echo "check: a duplicate raised"; return 1; }
  after=$(owner_value "$db" "SELECT d.xmin || ' ' || d::text FROM $T d")
  [ -n "$before" ] && [ "$before" = "$after" ] || { echo "check: a duplicate changed the row"; return 1; }
  as_user "$db" "$U2" "$(push "$U2" "$S1" n1 k1 stop NULL 1 NULL '{}')" || { echo "check: user 2 cannot store the same id"; return 1; }
  got=$(as_user "$db" "$U1" "SELECT count(*) || ' ' || min(user_id::text) FROM $T")
  [ "$got" = "1 $U1" ] || { echo "check: user 1 sees [$got]"; return 1; }

  refused "another user's push" "row-level security" "$db" "$U1" "$(push "$U2" "$S2" n1 k stop NULL 1 NULL '{}')" || return 1
  refused "another user's plain insert" "row-level security" "$db" "$U1" "$(insert_row "$U2" "$S2" n1 k stop NULL 1 NULL '{}')" || return 1
  refused "an update" "permission denied" "$db" "$U1" "UPDATE $T SET seq = 5" || return 1
  refused "a delete" "permission denied" "$db" "$U1" "DELETE FROM $T" || return 1
  refused "a truncate" "permission denied" "$db" "$U1" "TRUNCATE $T" || return 1
  if psql_db "$db" -c "SET ROLE anon; SELECT count(*) FROM $T" >/dev/null 2>&1; then echo "check: anon can read"; return 1; fi

  K200=$(printf '%0200d' 0); C24=abcdefghijklmnopqrstuvwx
  good "$db" "a 24 letter code" "$C24" k stop NULL 1 NULL '{}' || return 1
  bad "$db" "a 25 letter code" code_check "${C24}y" k stop NULL 1 NULL '{}' || return 1
  bad "$db" "an upper-case code" code_check N1 k stop NULL 1 NULL '{}' || return 1
  bad "$db" "an empty code" code_check "" k stop NULL 1 NULL '{}' || return 1
  bad "$db" "the fixture" code_check fixture k stop NULL 1 NULL '{}' || return 1
  good "$db" "a 200 letter key" n1 "$K200" stop NULL 1 NULL '{}' || return 1
  bad "$db" "a 201 letter key" key_check n1 "${K200}0" stop NULL 1 NULL '{}' || return 1
  bad "$db" "an empty key" key_check n1 "" stop NULL 1 NULL '{}' || return 1
  bad "$db" "an unknown kind" kind_check n1 k maybe NULL 1 NULL '{}' || return 1
  for k in not_now too_much stop resume; do good "$db" "$k" n1 k "$k" NULL 1 NULL '{}' || return 1; done
  good "$db" "a gentle accept" n1 k accepted gentle 1 NULL '{}' || return 1
  bad "$db" "an accept with no variant" variant_check n1 k accepted NULL 1 NULL '{}' || return 1
  bad "$db" "a third variant" variant_check n1 k accepted half 1 NULL '{}' || return 1
  bad "$db" "a stop with a variant" variant_check n1 k stop full 1 NULL '{}' || return 1
  good "$db" "an outcome" n1 k outcome NULL 1 "$S1" '{}' || return 1
  good "$db" "a revert" n1 k revert NULL 1 "$S1" '{}' || return 1
  bad "$db" "a revert of nothing" accept_check n1 k revert NULL 1 NULL '{}' || return 1
  as_user "$db" "$U1" "$(push "$U1" "$S2" n1 k outcome NULL 1 "$S1" '{}')" || return 1
  as_user "$db" "$U1" "$(push "$U1" "$S2" n1 k outcome NULL 7 "$S1" '{"other": 1}')" || { echo "check: the same outcome from a second device raised"; return 1; }
  got=$(owner_value "$db" "SELECT seq || ' ' || payload::text FROM $T WHERE id = '$S2'"); [ "$got" = '1 {}' ] || { echo "check: the first outcome did not win [$got]"; return 1; }
  refused "a second outcome of one accept" "uq_user_proposal_decisions_outcome" "$db" "$U1" "$(push "$U1" "$S3" n1 k outcome NULL 2 "$S1" '{}')" || return 1
  as_user "$db" "$U1" "$(push "$U1" "$S3" n1 k revert NULL 2 "$S1" '{}')" || { echo "check: a revert beside an outcome was refused"; return 1; }
  owner_value "$db" "DELETE FROM $T WHERE id IN ('$S2', '$S3')"
  bad "$db" "an outcome of nothing" accept_check n1 k outcome NULL 1 NULL '{}' || return 1
  bad "$db" "a stop with an accept" accept_check n1 k stop NULL 1 "$S1" '{}' || return 1
  bad "$db" "seq 0" seq_check n1 k stop NULL 0 NULL '{}' || return 1
  bad "$db" "a list" payload_check n1 k stop NULL 1 NULL '[]' || return 1
  # {"n": ""} is 9 bytes as jsonb text.
  big() { printf '{"n": "%s"}' "$(printf "%0$1d" 0)"; }
  good "$db" "4096 bytes" n1 k stop NULL 1 NULL "$(big 4087)" || return 1
  bad "$db" "4097 bytes" payload_check n1 k stop NULL 1 NULL "$(big 4088)" || return 1

  # Characters for the key, bytes for the payload: 200 two-byte letters pass, 2,044 of them (4,097 bytes) do not.
  E200=$(printf '%0200d' 0 | sed 's/0/é/g'); E2044=$(printf '%02044d' 0 | sed 's/0/é/g')
  good "$db" "a key of 200 accented letters" n1 "$E200" stop NULL 1 NULL '{}' || return 1
  bad "$db" "4097 bytes in 2053 characters" payload_check n1 k stop NULL 1 NULL "{\"n\": \"$E2044\"}" || return 1
  for c in code proposal_key kind ist_day seq payload created_at updated_at; do
    refused "a null $c" "null value in column \"$c\"" "$db" "$U1" "INSERT INTO $T (user_id, id, code, proposal_key, kind, ist_day, seq$(case $c in payload|created_at|updated_at) echo ", $c";; esac))
      SELECT '$U1', '$S2', $(for f in code proposal_key kind ist_day seq; do [ $f = $c ] && printf 'NULL' || case $f in code) printf "'n1'";; proposal_key) printf "'k'";; kind) printf "'stop'";; ist_day) printf "'2026-12-22'::date";; seq) printf 1;; esac; [ $f = seq ] || printf ', '; done)$(case $c in payload|created_at|updated_at) echo ", NULL";; esac)" || return 1
  done
  as_user "$db" "$U1" "INSERT INTO $T (user_id, id, code, proposal_key, kind, ist_day, seq) VALUES ('$U1', '$S2', 'n1', 'k', 'stop', '2026-12-22', 1)" || return 1
  got=$(owner_value "$db" "SELECT payload FROM $T WHERE id = '$S2'"); [ "$got" = '{}' ] || { echo "check: the default payload is [$got]"; return 1; }
  psql_db "$db" -c "SET ROLE service_role; UPDATE $T SET deleted_at = now() WHERE id = '$S2'" || { echo "check: service_role cannot mark a row"; return 1; }
  got=$(owner_value "$db" "SELECT deleted_at IS NOT NULL FROM $T WHERE id = '$S2'"); [ "$got" = t ] || { echo "check: service_role marked nothing"; return 1; }
  owner_value "$db" "DELETE FROM $T WHERE id = '$S2'"

  owner_value "$db" "UPDATE $T SET updated_at = '2020-01-01' WHERE user_id = '$U1'" # the trigger stamps over it
  got=$(owner_value "$db" "SELECT updated_at > now() - interval '1 minute' FROM $T WHERE user_id = '$U1'")
  [ "$got" = t ] || { echo "check: an update did not stamp updated_at"; return 1; }
  before=$(owner_value "$db" "SELECT xmin FROM $T WHERE user_id = '$U1'")
  owner_value "$db" "UPDATE $T SET seq = seq WHERE user_id = '$U1'"
  after=$(owner_value "$db" "SELECT xmin FROM $T WHERE user_id = '$U1'")
  [ -n "$before" ] && [ "$before" = "$after" ] || { echo "check: an identical update rewrote the row"; return 1; }
  got=$(owner_value "$db" "SELECT count(*) FROM pg_indexes WHERE tablename = 'user_proposal_decisions' AND indexdef LIKE '%(user_id, updated_at)'")
  [ "$got" = 1 ] || { echo "check: the pull index is missing"; return 1; }
  got=$(owner_value "$db" "SELECT has_function_privilege('authenticated', 'private.user_proposal_decisions_touch()', 'EXECUTE')")
  [ "$got" = f ] || { echo "check: the trigger function is callable"; return 1; }

  got=$(owner_value "$db" "DELETE FROM public.users WHERE id = '$U1'; SELECT count(*) || ' ' || min(user_id::text) FROM $T")
  [ "$got" = "1 $U2" ] || { echo "check: the cascade left [$got]"; return 1; }
  return 0
}

replica upd_main
apply upd_main "$FN" || { echo "FAIL: first apply"; cat "$WORK/apply.log"; exit 1; }
if apply upd_main "$FN" || ! grep -q 'already exists' "$WORK/apply.log"; then echo "FAIL: a second apply was not refused"; exit 1; fi
checks upd_main || { echo "FAIL: checks on the migration"; exit 1; }
# Control: the reading the duplicate check compares must see a real change.
replica upd_ctl; apply upd_ctl "$FN"
as_user upd_ctl "$U1" "$(push "$U1" "$S1" n1 k1 stop NULL 1 NULL '{}')"
r1=$(owner_value upd_ctl "SELECT d.xmin || ' ' || d::text FROM $T d")
owner_value upd_ctl "UPDATE $T SET seq = 2"
r2=$(owner_value upd_ctl "SELECT d.xmin || ' ' || d::text FROM $T d")
[ -n "$r1" ] && [ "$r1" != "$r2" ] || { echo "FAIL: the row reading cannot see a change"; exit 1; }
echo "OK: applied, second apply refused; push, duplicate, isolation, privileges, checks and cascade pass"

# A writer on public.users holds its lock for 9 s: the migration must give up at 5 s and leave no table.
lock_case() {  # lock_case <file>: 0 when it gave up in time and left nothing
  replica upd_lock
  psql_db upd_lock -c "BEGIN; UPDATE public.users SET id = id; SELECT pg_sleep(9); COMMIT" >/dev/null &
  holder=$!
  sleep 1
  t0=$(date +%s)
  if apply upd_lock "$1"; then rc=1; elif grep -q 'lock timeout' "$WORK/apply.log"; then rc=0; else rc=1; fi
  t1=$(date +%s)
  wait "$holder"
  [ $((t1 - t0)) -le 7 ] || rc=1
  [ "$(owner_value upd_lock "SELECT to_regclass('public.user_proposal_decisions') IS NULL")" = t ] || rc=1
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
replica upd_nocheck
apply upd_nocheck "$WORK/nocheck.sql" && checks upd_nocheck || { echo "FAIL: control without the self-check"; exit 1; }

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
    replica upd_mut
    if [ "$side" = self ]; then
      if apply upd_mut "$WORK/m.sql"; then echo "SURVIVED self-check: $name"; FAILED=1; else echo "RED self-check: $name: $(grep -m1 ERROR "$WORK/apply.log" | cut -c1-110)"; fi
    else
      if ! apply upd_mut "$WORK/m.sql"; then echo "BROKEN mutant (apply failed): $name"; FAILED=1
      elif why=$(checks upd_mut 2>&1); then echo "SURVIVED checks: $name"; FAILED=1
      else echo "RED checks: $name: $(echo "$why" | tail -1 | cut -c1-110)"; fi
    fi
  done
}

mutant rls_off "ALTER TABLE public.user_proposal_decisions ENABLE ROW LEVEL SECURITY;" "" checks
mutant no_revoke_anon "REVOKE ALL ON TABLE public.user_proposal_decisions FROM anon;" ""
mutant no_revoke_authenticated "REVOKE ALL ON TABLE public.user_proposal_decisions FROM authenticated;" ""
mutant grant_update "GRANT SELECT, INSERT ON" "GRANT SELECT, INSERT, UPDATE ON"
mutant no_insert_grant "GRANT SELECT, INSERT ON" "GRANT SELECT ON"
mutant select_policy_open "FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id)" "FOR SELECT TO authenticated USING (true)" checks
mutant insert_policy_open "FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id)" "FOR INSERT TO authenticated WITH CHECK (true)" checks
mutant no_cascade " ON DELETE CASCADE" "" checks
mutant pk_id_only "PRIMARY KEY (user_id, id)" "PRIMARY KEY (id), UNIQUE (user_id, id)" checks
mutant code_longer "{0,23}" "{0,24}" checks
mutant code_shorter "{0,23}" "{0,22}" checks
mutant code_not_anchored "'^[a-z]" "'[a-z]" checks
mutant code_end_open "{0,23}\$'" "{0,23}'" checks
mutant fixture_allowed " AND code <> 'fixture'" "" checks
mutant key_empty "BETWEEN 1 AND 200" "BETWEEN 0 AND 200" checks
mutant key_longer "BETWEEN 1 AND 200" "BETWEEN 1 AND 201" checks
mutant key_shorter "BETWEEN 1 AND 200" "BETWEEN 1 AND 199" checks
mutant any_kind "kind IN ('accepted', 'not_now', 'too_much', 'stop', 'resume', 'revert', 'outcome')" "true" checks
mutant no_resume "'resume', " "" checks
mutant variant_optional "(kind = 'accepted') = (variant IS NOT NULL) AND " "" checks
mutant any_variant " AND (variant IS NULL OR variant IN ('full', 'gentle'))" "" checks
mutant accept_optional "(kind IN ('outcome', 'revert')) = (accept_id IS NOT NULL)" "kind IN ('outcome', 'revert') OR accept_id IS NULL" checks
mutant accept_anywhere "(kind IN ('outcome', 'revert')) = (accept_id IS NOT NULL)" "kind NOT IN ('outcome', 'revert') OR accept_id IS NOT NULL" checks
mutant seq_zero "seq >= 1" "seq >= 0" checks
mutant any_payload "jsonb_typeof(payload) = 'object' AND " "" checks
mutant size_plus_one "<= 4096" "<= 4097" checks
mutant size_minus_one "<= 4096" "<= 4095" checks
mutant no_stamp "NEW.updated_at := now();" "" checks
mutant no_noop_guard "IF NEW IS NOT DISTINCT FROM OLD THEN" "IF false THEN" checks
mutant trigger_after "BEFORE UPDATE ON" "AFTER UPDATE ON" checks
mutant function_public "REVOKE ALL ON FUNCTION private.user_proposal_decisions_touch() FROM PUBLIC, anon, authenticated;" "" checks
mutant function_public_only "FROM PUBLIC, anon, authenticated;" "FROM PUBLIC;" checks
mutant two_outcomes "CREATE UNIQUE INDEX uq_" "CREATE INDEX uq_" checks
mutant one_accept_one_event " WHERE kind = 'outcome';" ";" checks
mutant key_in_bytes "char_length(proposal_key)" "octet_length(proposal_key)" checks
mutant payload_in_letters "octet_length(payload::text)" "char_length(payload::text)" checks
mutant no_default_payload "DEFAULT '{}'::jsonb" "" checks
mutant null_code "code         text        NOT NULL" "code         text" checks
mutant null_key "proposal_key text        NOT NULL" "proposal_key text" checks
mutant null_kind "kind         text        NOT NULL" "kind         text" checks
mutant null_day "ist_day      date        NOT NULL" "ist_day      date" checks
mutant null_seq "seq          integer     NOT NULL" "seq          integer" checks
mutant null_payload "payload      jsonb       NOT NULL" "payload      jsonb" checks
mutant null_created "created_at   timestamptz NOT NULL" "created_at   timestamptz" checks
mutant null_updated "updated_at   timestamptz NOT NULL" "updated_at   timestamptz" checks
mutant no_index "ON public.user_proposal_decisions (user_id, updated_at)" "ON public.user_proposal_decisions (user_id)" checks
mutant wrong_default "created_at   timestamptz NOT NULL DEFAULT now()" "created_at   timestamptz NOT NULL DEFAULT '2000-01-01'" checks

python3 -I - "$FN" "$WORK/nocap.sql" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
a = "  SET LOCAL lock_timeout = '5s';\n"
assert s.count(a) == 1
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(a, ""))
PY
if lock_case "$WORK/nocap.sql"; then echo "SURVIVED: no_lock_cap"; FAILED=1; else echo "RED: no_lock_cap"; fi

[ "$FAILED" = 0 ] && echo "OK: every mutant red" || { echo "FAIL: see SURVIVED / BROKEN above"; exit 1; }
