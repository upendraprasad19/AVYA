#!/usr/bin/env bash
# OI-632: a throwaway Supabase on a CI runner, with the live project's structure.
#   local_supabase.sh up        start it, load supabase/local/live_structure.sql, block outside calls
#   local_supabase.sh compare   dump it with the live queries and show every difference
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
  (cd "$WORK" && supabase start -x studio,imgproxy,vector,logflare,supavisor)
  echo "== load the structure"
  psql "$DB" -X -q -v ON_ERROR_STOP=0 -f "$ROOT/supabase/local/live_structure.sql" 2>&1 \
    | grep -E "ERROR|FATAL" | sed 's/^psql:[^:]*live_structure.sql://' | tee "$WORK/load_errors.txt" || true
  echo "load errors: $(wc -l < "$WORK/load_errors.txt")"
  echo "== block outside calls from the database"
  psql "$ADMIN" -X -q -v ON_ERROR_STOP=1 <<'SQL'
DO $$
DECLARE f record;
BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'net' AND p.proname IN ('http_post', 'http_get', 'http_delete') LOOP
    EXECUTE format('ALTER FUNCTION %s RENAME TO blocked_in_ci', f.sig);
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
             WHERE n.nspname = 'net' AND p.proname LIKE 'http\_%' AND p.prokind = 'f' AND p.proname IN ('http_post','http_get','http_delete')) THEN
    RAISE EXCEPTION 'net.http_* is still callable';
  END IF;
END $$;
SQL
  psql "$DB" -X -q -c "NOTIFY pgrst, 'reload schema'"
}

compare() {
  python3 "$ROOT/scripts/ci/dump_live_structure.py" --local "$DB" "$WORK/local_structure.sql" > /dev/null
  strip() { grep -vE '^-- (newest migrations|=====)' "$1"; }
  if diff <(strip "$ROOT/supabase/local/live_structure.sql") <(strip "$WORK/local_structure.sql") > "$WORK/diff.txt"; then
    echo "same structure as live"
  else
    echo "lines only on live: $(grep -c '^<' "$WORK/diff.txt"), only local: $(grep -c '^>' "$WORK/diff.txt")"
    head -120 "$WORK/diff.txt"
    return 1
  fi
}

user() {
  eval "$(cd "$WORK" && supabase status -o env 2>/dev/null | grep -E '^(API_URL|ANON_KEY|SERVICE_ROLE_KEY)=')"
  case "$ANON_KEY" in eyJ*) ;; *) echo "ANON_KEY is not a JWT" >&2; return 1 ;; esac
  local password; password=$(openssl rand -hex 16)
  curl -sS --fail-with-body -X POST "$API_URL/auth/v1/admin/users" -H "apikey: $SERVICE_ROLE_KEY" \
    -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H 'Content-Type: application/json' \
    -d "{\"id\":\"$QA_ID\",\"email\":\"$QA_EMAIL\",\"password\":\"$password\",\"email_confirm\":true}" >&2
  echo >&2
  psql "$DB" -X -At -c "select 'public.users row: ' || count(*) from public.users where id = '$QA_ID'" >&2
  printf '%s\n' "SUPABASE_URL=$API_URL" "SUPABASE_ANON_KEY=$ANON_KEY" "SUPABASE_TEST_EMAIL=$QA_EMAIL" "SUPABASE_TEST_PASSWORD=$password"
}

"$@"
