#!/usr/bin/env bash
# OI-632: a throwaway Supabase on a CI runner, with the live project's structure.
#   local_supabase.sh up        start it, load supabase/local/live_structure.sql, block outside calls
#   local_supabase.sh compare   dump it with the live queries; any difference fails
#   local_supabase.sh migrate   apply the repository's migrations that are newer than the structure file, then
#                               check the columns against backups/live_schema_columns.json
#                               (and supabase/local/drafts/, see there)
#   local_supabase.sh bundle    the reload in one statement against its reads (restore_bundle_check.py)
#   local_supabase.sh delete    an account with a row in every table that hangs on a user can be deleted (delete_account_check.py)
#   local_supabase.sh user      create the QA user and print KEY=value lines for the tests
# Holds no live secret and needs no login.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${LOCAL_SUPABASE_DIR:-/tmp/avya-ci}
DB=postgresql://postgres:postgres@127.0.0.1:54322/postgres
ADMIN=postgresql://supabase_admin:postgres@127.0.0.1:54322/postgres
QA_ID=039b8eb3-f9e9-4673-b7eb-7f14c1a53bc4   # the one id supabase_test_helper.dart may delete rows of
QA_EMAIL=qa@example.com

up() {
  mkdir -p "$WORK/supabase"
  cp "$ROOT/supabase/local/config.toml" "$WORK/supabase/config.toml"
  cp -r "$ROOT/supabase/functions" "$WORK/supabase/functions"
  # Dummy values. A key that cannot work makes the coach answer its own "could not reach the model" reply.
  printf '%s\n' GEMINI_API_KEY=ci-dummy RAZORPAY_KEY_ID=ci-dummy RAZORPAY_KEY_SECRET=ci-dummy CRON_SECRET=ci-dummy \
    DISABLE_GEMINI_FAILURE_ALERT=true > "$WORK/supabase/functions/.env"
  # The registry sometimes answers "rate exceeded"; the output holds the throwaway keys, so it goes to a file.
  local try
  for try in 1 2 3; do
    if (cd "$WORK" && supabase start -x studio,imgproxy,vector,logflare,supavisor) > "$WORK/start.log" 2>&1; then break; fi
    if [ "$try" = 3 ]; then tail -30 "$WORK/start.log" | grep -viE 'key|secret'; return 1; fi
    echo "start failed (try $try), again in 20 s"; sleep 20
  done
  echo "== load the structure"
  psql "$DB" -X -q -v ON_ERROR_STOP=0 -f "$ROOT/supabase/local/live_structure.sql" 2>&1 \
    | grep -E "ERROR|FATAL" | sed 's/^psql:[^:]*live_structure.sql://' | tee "$WORK/load_errors.txt" || true
  echo "load errors: $(wc -l < "$WORK/load_errors.txt")"
  [ ! -s "$WORK/load_errors.txt" ] || return 1
  echo "== block outside calls from the database"
  psql "$ADMIN" -X -q -v ON_ERROR_STOP=1 <<'SQL'
DO $$
DECLARE f record;
BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'net' AND p.proname IN ('http_post', 'http_get', 'http_delete') LOOP
    EXECUTE format('ALTER FUNCTION %s RENAME TO blocked_in_ci', f.sig);
  END LOOP;
END $$;
SQL
  # Prove it: a call must fail because the function is gone, not for another reason.
  local answer
  answer=$(psql "$DB" -X -At -c "select net.http_post(url := 'http://127.0.0.1:9')" 2>&1) && { echo "the database can still call out"; return 1; }
  case "$answer" in *"does not exist"*) echo "calls out of the database are blocked" ;; *) echo "unexpected: $answer"; return 1 ;; esac
  psql "$DB" -X -q -c "NOTIFY pgrst, 'reload schema'"
}

compare() {
  python3 "$ROOT/scripts/ci/dump_live_structure.py" --local "$DB" "$WORK/local_structure.sql" > /dev/null
  strip() { grep -vE '^-- (includes migrations|=====)' "$1"; }
  if diff <(strip "$ROOT/supabase/local/live_structure.sql") <(strip "$WORK/local_structure.sql") > "$WORK/diff.txt"; then
    echo "same structure as live"
  else
    echo "lines only on live: $(grep -c '^<' "$WORK/diff.txt"), only local: $(grep -c '^>' "$WORK/diff.txt")"
    head -120 "$WORK/diff.txt"
    return 1
  fi
}

migrate() {
  local list file
  # Scheduled jobs are not part of the structure file, and must not run here. A stand-in takes what a migration does to them.
  psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$ROOT/supabase/local/cron_stand_in.sql"
  # Into a variable first: an error in the list must stop the job, not read as "nothing to apply".
  list=$(python3 "$ROOT/scripts/ci/pick_migrations.py" "$ROOT/supabase/local/live_structure.sql" "$ROOT/supabase/migrations")
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    echo "apply $(basename "$file")"
    psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$file"
  done <<< "$list"
  echo "newer migrations applied: $(grep -c . <<< "$list" || true)"
  # A migration under review cannot be in supabase/migrations/ before it is live (supabase/migrations/CLAUDE.md).
  for file in "$ROOT"/supabase/local/drafts/*.sql; do
    [ -e "$file" ] || continue
    echo "apply the draft $(basename "$file")"
    psql "$DB" -X -q -v ON_ERROR_STOP=1 -f "$file"
  done
  psql "$DB" -X -q -c "NOTIFY pgrst, 'reload schema'"
  psql "$DB" -X -At -F, -c "select table_name, column_name from information_schema.columns where table_schema = 'public'" > "$WORK/columns.csv"
  python3 - "$ROOT/backups/live_schema_columns.json" "$WORK/columns.csv" <<'PY'
import json, sys
snapshot = json.load(open(sys.argv[1], encoding="utf-8"))
tables = next(v for k, v in snapshot.items() if k != "_meta" and isinstance(v, dict) and "client_errors" in v)
have = {tuple(line.strip().split(",")) for line in open(sys.argv[2])}
missing = sorted((t, c) for t, cols in tables.items() for c in cols if (t, c) not in have)
extra = sorted(t for t in {t for t, _ in have} - set(tables))
if extra:
    print("tables on live that this branch does not know yet:", ", ".join(extra))
if missing:
    sys.exit(f"columns in live_schema_columns.json that this database lacks: {missing}")
print("every column in live_schema_columns.json is here")
PY
}

# last_lines <part>...: for a red check, what the services said last
last_lines() {
  local part
  for part in "$@"; do
    echo "== the last lines of $part"; docker logs --tail 25 "supabase_${part}_avya-ci" 2>&1 | sed -E 's/(eyJ|sb_(secret|publishable)_)[A-Za-z0-9._-]+/***/g' | cut -c1-300 || true
  done
}

bundle() {
  eval "$(cd "$WORK" && supabase status -o env 2>/dev/null | grep -E '^(API_URL|ANON_KEY|SERVICE_ROLE_KEY)=')"
  python3 "$ROOT/scripts/ci/restore_bundle_check.py" "$API_URL" "$ANON_KEY" "$SERVICE_ROLE_KEY" "$ADMIN" && return 0
  last_lines rest db edge_runtime
  return 1
}

delete() {
  eval "$(cd "$WORK" && supabase status -o env 2>/dev/null | grep -E '^(API_URL|SERVICE_ROLE_KEY)=')"
  python3 "$ROOT/scripts/ci/delete_account_check.py" "$API_URL/auth/v1" "$SERVICE_ROLE_KEY" "$ADMIN" && return 0
  last_lines db auth
  return 1
}

user() {
  eval "$(cd "$WORK" && supabase status -o env 2>/dev/null | grep -E '^(API_URL|ANON_KEY|SERVICE_ROLE_KEY)=')"
  case "$ANON_KEY" in eyJ*) ;; *) echo "ANON_KEY is not a JWT" >&2; return 1 ;; esac
  local password; password=$(openssl rand -hex 16)
  # Worthless after this run, but the log is public.
  printf '::add-mask::%s\n' "$password" "$ANON_KEY" "$SERVICE_ROLE_KEY" >&2
  curl -sS --fail-with-body -X POST "$API_URL/auth/v1/admin/users" -H "apikey: $SERVICE_ROLE_KEY" \
    -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H 'Content-Type: application/json' \
    -d "{\"id\":\"$QA_ID\",\"email\":\"$QA_EMAIL\",\"password\":\"$password\",\"email_confirm\":true}" >&2
  echo >&2
  psql "$DB" -X -At -c "select 'public.users row: ' || count(*) from public.users where id = '$QA_ID'" >&2
  printf '%s\n' "SUPABASE_URL=$API_URL" "SUPABASE_ANON_KEY=$ANON_KEY" "SUPABASE_TEST_EMAIL=$QA_EMAIL" "SUPABASE_TEST_PASSWORD=$password"
}

"$@"
