#!/usr/bin/env bash
# Local rehearsal of the OI-683 schema drop (test/sql/remove_telegram_schema_draft.sql) in a
# throwaway supabase/postgres container. Never touches prod.
#
# Usage: bash test/sql/remove_telegram_schema_local.sh      (exit 0 = every case passed)
#        FSQL=<file> bash test/sql/remove_telegram_schema_local.sh   (a mutated copy)
set -u -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
FSQL="${FSQL:-$HERE/remove_telegram_schema_draft.sql}"
C="${REMOVE_TG_CONTAINER:-oi683-pgtest}"
IMG="public.ecr.aws/supabase/postgres:17.6.1.084"
FAILS=0

cleanup() { docker rm -f "$C" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -f "$FSQL" ] || { echo "MISSING FILE: $FSQL"; exit 2; }
command -v docker >/dev/null 2>&1 || { echo "docker is not installed: rehearsal NOT run"; exit 2; }
docker image inspect "$IMG" >/dev/null 2>&1 || { echo "image $IMG is not present locally (no pull attempted)"; exit 2; }

pg() { docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$C" psql -U postgres -X -q -t -A -v ON_ERROR_STOP=1 "$@"; }

docker rm -f "$C" >/dev/null 2>&1 || true
docker run -d --name "$C" -e POSTGRES_PASSWORD=x "$IMG" >/dev/null || { echo "docker run failed"; exit 2; }
ok=0
for _ in $(seq 1 120); do
  if pg -c 'select 1' >/dev/null 2>&1; then ok=$((ok + 1)); [ "$ok" -ge 3 ] && break; else ok=0; fi
  sleep 1
done
[ "$ok" -ge 3 ] || { echo "postgres did not become ready"; exit 2; }

pg <<'SQL' || { echo "fixture failed"; exit 2; }
CREATE TABLE public.users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email text, full_name text, telegram_chat_id text, telegram_connected bool DEFAULT false,
  created_at timestamptz DEFAULT now(), last_active_at timestamptz
);
CREATE TABLE public.telegram_connections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  phone text, chat_id text, connected_at timestamptz DEFAULT now(), is_active bool DEFAULT true,
  CONSTRAINT telegram_connections_user_id_unique UNIQUE (user_id)
);
ALTER TABLE public.telegram_connections ENABLE ROW LEVEL SECURITY;
CREATE POLICY telegram_connections_select_own ON public.telegram_connections FOR SELECT USING ((select auth.uid()) = user_id);
INSERT INTO public.users (id, email, full_name) VALUES ('00000000-0000-0000-0000-000000000001', 'a@x.test', 'A');
SQL

check() { # name, actual, expected
  if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got '$2' want '$3'"; FAILS=$((FAILS + 1)); fi
}
apply() { pg < "$FSQL" >/dev/null 2>&1; echo $?; }
shape() {
  pg -c "select coalesce(to_regclass('public.telegram_connections')::text, 'gone') || '/' ||
    (select count(*) from information_schema.columns where table_schema='public' and table_name='users' and column_name like 'telegram%')"
}

pg -c "insert into public.telegram_connections (user_id) values ('00000000-0000-0000-0000-000000000001')"
check "G1 a connection row refuses the drop" "$([ "$(apply)" != 0 ] && echo refused)" refused
check "G1 nothing was dropped" "$(shape)" "telegram_connections/2"
pg -c 'delete from public.telegram_connections'

pg -c "update public.users set telegram_connected = true"
check "G2 a connected user refuses the drop" "$([ "$(apply)" != 0 ] && echo refused)" refused
check "G2 nothing was dropped" "$(shape)" "telegram_connections/2"
pg -c "update public.users set telegram_connected = false, telegram_chat_id = '42'"
check "G3 a saved chat id refuses the drop" "$([ "$(apply)" != 0 ] && echo refused)" refused
pg -c "update public.users set telegram_chat_id = null"

check "A1 the file applies" "$(apply)" 0
check "A1 table and columns are gone" "$(shape)" "gone/0"
check "A2 a second apply is a no-op" "$(apply)" 0
check "A3 the admin bot's users select still runs" \
  "$(pg -c 'select id, email, full_name, created_at, last_active_at from public.users' | wc -l | tr -d ' ')" 1

echo "failures: $FAILS"
[ "$FAILS" -eq 0 ]
