#!/bin/sh
# Local proof of the plateau_notices migration (OI-538 Landing 4d-iii, diagnose 4d3a1f). LOCAL ONLY: it creates and
# drops databases inside ONE docker container and never connects to the live project.
#
#   sh test/sql/plateau_notices_local.sh [migration-file]   # default: the minted migration if present, else the draft
#
# Steps (B-pass seat B 2026-12-02: every privilege type, service_role narrowed, shape asserted): (1) container l4d-pgtest (the 4d-i / 4d-ii rehearsals' container) is started if absent; (2) a replica with
# public.users (the supabase image carries the anon / authenticated / service_role roles and the default grants on
# schema public); (3) the migration with --single-transaction, twice; (4) the claim as plateau-alert makes it, as
# service_role: the first insert returns the row, a second `ON CONFLICT DO NOTHING RETURNING` returns none, a delete
# by (user_id, lift_key) re-arms it; anon and authenticated are refused; the cascade from public.users; (5) mutants,
# each on a fresh replica: each must fail the apply or a check.
set -eu

CONTAINER=l4d-pgtest
case "$CONTAINER" in l4d-pgtest) ;; *) echo "REFUSED: container not on the allowlist"; exit 2 ;; esac

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
MIG=$(ls "$ROOT"/supabase/migrations/*_plateau_notices.sql 2>/dev/null | head -1 || true)
DRAFT="$ROOT/test/sql/plateau_notices_draft.sql"
if [ -n "$MIG" ] && [ -f "$MIG" ]; then DEFAULT="$MIG"; else DEFAULT="$DRAFT"; fi
FN="${1:-$DEFAULT}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    docker start "$CONTAINER" >/dev/null
  else
    docker run -d --name "$CONTAINER" -e POSTGRES_PASSWORD=l4dlocal -p 127.0.0.1:54340:5432 \
      public.ecr.aws/supabase/postgres:17.6.1.084 >/dev/null
  fi
  for _ in $(seq 1 60); do docker exec "$CONTAINER" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sleep 5
fi

psql_db() { db=$1; shift; docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

U1=11111111-1111-4111-8111-111111111111
U2=22222222-2222-4222-8222-222222222222

replica() {  # replica <db>
  psql_db postgres -c "drop database if exists $1" >/dev/null
  psql_db postgres -c "create database $1" >/dev/null
  psql_db "$1" >/dev/null <<SQL
-- Supabase's default grants on new tables in schema public (a database created here lacks them, so without this a
-- missing REVOKE would show nothing).
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
CREATE TABLE public.users (id uuid PRIMARY KEY);
INSERT INTO public.users (id) VALUES ('$U1'), ('$U2');
SQL
}

apply() {  # apply <db> <file>
  docker exec -i -e PGOPTIONS=--client-min-messages=warning "$CONTAINER" psql -U postgres -h 127.0.0.1 -q -At \
    -v ON_ERROR_STOP=1 --single-transaction -d "$1" < "$2" > "$WORK/apply.log" 2>&1
}

# The checks, as service_role (the claim, the day rule's read, the release, the cascade) and as anon / authenticated.
checks() {  # checks <db>; non-zero on the first failed check
  db=$1
  got=$(psql_db "$db" <<SQL
SET ROLE service_role;
INSERT INTO public.plateau_notices (user_id, lift_key) VALUES ('$U1', 'Bench Press, (Barbell) "x"')
  ON CONFLICT (user_id, lift_key) DO NOTHING RETURNING lift_key;
SQL
)
  [ "$got" = 'Bench Press, (Barbell) "x"' ] || { echo "check: first claim returned [$got]"; return 1; }
  got=$(psql_db "$db" <<SQL
SET ROLE service_role;
INSERT INTO public.plateau_notices (user_id, lift_key) VALUES ('$U1', 'Bench Press, (Barbell) "x"')
  ON CONFLICT (user_id, lift_key) DO NOTHING RETURNING lift_key;
SQL
)
  [ -z "$got" ] || { echo "check: second claim returned a row [$got]"; return 1; }
  got=$(psql_db "$db" <<SQL
SET ROLE service_role;
INSERT INTO public.plateau_notices (user_id, lift_key) VALUES ('$U1', 'Squat'), ('$U2', 'Bench Press, (Barbell) "x"')
  ON CONFLICT (user_id, lift_key) DO NOTHING RETURNING lift_key;
SELECT count(*) FROM public.plateau_notices;
DELETE FROM public.plateau_notices WHERE user_id = '$U1' AND lift_key = 'Bench Press, (Barbell) "x"';
SELECT count(*) FROM public.plateau_notices;
INSERT INTO public.plateau_notices (user_id, lift_key) VALUES ('$U1', 'Bench Press, (Barbell) "x"')
  ON CONFLICT (user_id, lift_key) DO NOTHING RETURNING 'rearmed';
SQL
)
  [ "$(echo "$got" | tr '\n' '|')" = 'Squat|Bench Press, (Barbell) "x"|3|2|rearmed|' ] || { echo "check: per-key claims [$got]"; return 1; }
  for role in anon authenticated; do
    if psql_db "$db" -c "SET ROLE $role; SELECT count(*) FROM public.plateau_notices;" >/dev/null 2>&1; then
      echo "check: $role can SELECT"; return 1
    fi
    if psql_db "$db" -c "SET ROLE $role; INSERT INTO public.plateau_notices (user_id, lift_key) VALUES ('$U2', 'x');" >/dev/null 2>&1; then
      echo "check: $role can INSERT"; return 1
    fi
  done
  got=$(psql_db "$db" -c "DELETE FROM public.users WHERE id = '$U1'; SELECT count(*) FROM public.plateau_notices WHERE user_id = '$U1';")
  [ "$got" = "0" ] || { echo "check: cascade left [$got] rows"; return 1; }
  return 0
}

# ---- the migration: applied twice, then the checks ----
replica pn_main
apply pn_main "$FN" || { echo "FAIL: first apply"; cat "$WORK/apply.log"; exit 1; }
apply pn_main "$FN" || { echo "FAIL: second apply (not idempotent)"; cat "$WORK/apply.log"; exit 1; }
checks pn_main || { echo "FAIL: checks on the migration"; exit 1; }
echo "OK: migration applied twice, claim / re-arm / grants / cascade checks pass"

# ---- mutants: each must fail the apply or a check ----
mutant() {  # mutant <name> <python-replace-old> <python-replace-new>
  name=$1
  python3 -I - "$FN" "$WORK/m_$name.sql" "$2" "$3" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
old, new = sys.argv[3], sys.argv[4]
assert s.count(old) >= 1, f"mutation target absent: {old!r}"
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(old, new))
PY
  replica pn_mut
  if apply pn_mut "$WORK/m_$name.sql" && checks pn_mut >/dev/null 2>&1; then
    echo "SURVIVED: $name"; return 1
  fi
  echo "RED: $name"
}

FAILED=0
mutant no_primary_key ",
  PRIMARY KEY (user_id, lift_key)" "" || FAILED=1
mutant no_revoke_anon "REVOKE ALL ON TABLE public.plateau_notices FROM anon;" "" || FAILED=1
mutant no_revoke_authenticated "REVOKE ALL ON TABLE public.plateau_notices FROM authenticated;" "" || FAILED=1
mutant rls_off "ALTER TABLE public.plateau_notices ENABLE ROW LEVEL SECURITY;" "" || FAILED=1
mutant no_cascade "ON DELETE CASCADE" "" || FAILED=1
mutant no_service_grant "GRANT SELECT, INSERT, DELETE ON TABLE public.plateau_notices TO service_role;" "REVOKE ALL ON TABLE public.plateau_notices FROM service_role;" || FAILED=1
mutant service_grant_select_only "GRANT SELECT, INSERT, DELETE ON TABLE public.plateau_notices TO service_role;" "GRANT SELECT ON TABLE public.plateau_notices TO service_role;" || FAILED=1
mutant service_keeps_default_all "REVOKE ALL ON TABLE public.plateau_notices FROM service_role;" "" || FAILED=1
mutant anon_update_truncate "GRANT SELECT, INSERT, DELETE ON TABLE public.plateau_notices TO service_role;" "GRANT SELECT, INSERT, DELETE ON TABLE public.plateau_notices TO service_role;
GRANT UPDATE, TRUNCATE ON TABLE public.plateau_notices TO anon;" || FAILED=1
mutant partial_revoke_authenticated "REVOKE ALL ON TABLE public.plateau_notices FROM authenticated;" "REVOKE SELECT, INSERT, DELETE ON TABLE public.plateau_notices FROM authenticated;" || FAILED=1
mutant pushed_at_nullable "pushed_at timestamptz NOT NULL DEFAULT now()" "pushed_at timestamp DEFAULT now()" || FAILED=1
mutant pk_reordered "PRIMARY KEY (user_id, lift_key)" "PRIMARY KEY (lift_key, user_id)" || FAILED=1

psql_db postgres -c "drop database if exists pn_main" >/dev/null
psql_db postgres -c "drop database if exists pn_mut" >/dev/null
[ "$FAILED" -eq 0 ] || { echo "FAIL: a mutant survived"; exit 1; }
echo "OK: every mutant red"
